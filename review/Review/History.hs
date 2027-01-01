{-# LANGUAGE OverloadedStrings #-}
{-# OPTIONS_GHC -Werror=incomplete-patterns #-}
-- | Verify Git receipts against their original objects. Historical encodings
-- are replayed only at the transitions. Current checks use the same typed
-- record as the exporter and the journey actually present in the export.
module Review.History (check) where

import Control.Monad (foldM,forM,forM_,unless,when)
import Data.Aeson
import qualified Data.Aeson.KeyMap as KM
import Data.Aeson.Types (parseEither)
import qualified Data.ByteString.Lazy as BL
import Data.Either (isLeft)
import Data.Foldable (toList)
import Data.List (isPrefixOf)
import qualified Data.Map.Strict as M
import Data.Maybe (fromMaybe, isJust)
import Data.Text (Text)
import qualified Data.Text.Encoding
import qualified Data.Text as T
import Data.Time.Clock.POSIX (posixSecondsToUTCTime)
import Data.Time.Format (defaultTimeLocale, formatTime)
import Functorium.Law (OtherClass(..), ClassF(..), DocumentF(Document), ModuleF(..), Reading(..), Dated(..), Proposal(..), IntroductionBasis(..))
import qualified Functorium.Law
import qualified Functorium.Law.Locate
import qualified Functorium.Laws
import Functorium.Law.Facts (Proposition(..), CreditF, Selection)
import qualified Functorium.Law.Record as R
import qualified Functorium.Law.Source as Source
import Functorium.Research (Journey(..), Milestone(..), Extension(..))
import Review.Legacy
import Review.Print
import System.Environment (getEnv)
import System.Process (readProcess)

type Ledger = [R.Batch (Proposition,CreditF Selection)]
type Snapshot = (Value,Value)

git :: [String] -> IO String
git args = readProcess "git" args ""

readAt :: String -> String -> IO Value
readAt rev path = either fail pure . eitherDecodeStrict' . Data.Text.Encoding.encodeUtf8 . T.pack
                =<< git ["show",rev ++ ":" ++ path]

record, ledger :: String
record = "src/laws/readings.json"
ledger = "src/laws/judgements.json"

utc :: String -> Text
utc = T.pack . formatTime defaultTimeLocale "%Y-%m-%dT%H:%M:%SZ" . posixSecondsToUTCTime . fromInteger . read

require :: Bool -> String -> IO ()
require condition why = unless condition (fail why)

-- Only an unvisited slot can turn null into a list. An addressed
-- passage or a constructor-valued pin is indivisible.
extends :: Value -> Value -> Bool
extends Null Array{} = True
extends (Array xs) (Array ys) = length xs <= length ys && and (zipWith extends (toList xs) (toList ys))
extends (Object a) (Object b)
  | not (any (`KM.member` a) ["kind","address","quotationText"]) =
      KM.keys a == KM.keys b && all (\(k,v) -> maybe False (extends v) (KM.lookup k b)) (KM.toList a)
extends x y = x == y

preserve :: Snapshot -> Snapshot -> Either String ()
preserve (old,prior) (new,batches) = do
  let kept r = case opt r "functorium" of
        Nothing -> any (extends r) (layers new)
        Just xs -> any (\a -> maybe False (isPrefixOf (items xs) . items) (opt a "functorium")) (many "readings" new)
      documents = [(get d "documentId",get d "pin") | r <- layers new, Just d <- [opt r "document"]]
      added = drop (length (items prior)) (items batches)
  unless (items prior `isPrefixOf` items batches) (Left "Edited judgement history")
  unless (and [opt (get j "recorded") "kind" == Just "judged" | b <- added,j <- many "judgements" b])
    (Left "New judgements need a named reviewer and timestamp")
  unless (all kept (layers old)) (Left "Edited or removed source reading")
  unless (all (\p -> p `elem` many "unread" new || decodeAs p `elem` documents) (many "unread" old))
    (Left "Lost unread target")

compact :: Value -> Bool
compact r = all (not . isJust . flip opt "address" . snd) (passages r)

-- The one-time transfer committed the complete statements. Recompute
-- their first appearances from the inline record, including edited ones.
firstSeen :: String -> Value -> IO (M.Map Value R.Recorded)
firstSeen lastInline first = do
  logRows <- lines <$> git ["log","--first-parent","--reverse","--format=%H %ct",lastInline,"--",record]
  snapshots <- forM logRows $ \line -> do
    [sha,time] <- pure (words line)
    old <- readAt sha record
    pure [(T.pack sha,utc time,old) | isJust (opt old "readings"), hasClaims old]
  pure (attest first (concat snapshots))
  where hasClaims (Object o) = KM.member "attributions" o || any hasClaims o
        hasClaims (Array a) = any hasClaims a
        hasClaims _ = False

unmark :: Value -> Value
unmark v = case items v of
  a:bs -> toJSON (without ["inheritedFrom"] a : bs)
  [] -> v

positions :: R.Record -> [(Text,Functorium.Law.Site,Text)]
positions (R.Record rs old _) = [(txt,site,T.take 16 k) | r <- rs ++ old,
    R.Window (R.Address k) txt (Just site) <- toList r]

restore :: Value -> Value -> [(Text,Functorium.Law.Site,Text)] -> Either String R.Record
restore input batches = Source.reviewed (BL.toStrict (encode input)) (either (error . ("legacy ledger " ++)) id (eitherDecode (encode (unmark batches))) :: Ledger)

replay :: M.Map Value R.Recorded -> Snapshot -> Snapshot -> IO Snapshot
replay stamps (prior,before) after@(now,batches) = do
  let old = corrections prior
      hasReceipt v = case concatMap (many "judgements") (items v) of
        j:_ -> isJust (opt j "recorded")
        [] -> False
      moved = if not (hasReceipt before) && hasReceipt batches then transfer old stamps before else before
      marked = if any (isJust . flip opt "inheritedFrom") (items batches) then moved else unmark moved
      qualified = if items marked `isPrefixOf` items batches then marked else qualify old marked
      reducing = not (compact old) && compact now
      expected = if reducing then condense old else old
  whenReduced reducing old expected qualified
  unless (compact now) $ require (checkAddresses now) "Changed legacy passage coordinates"
  either fail pure (preserve (expected,qualified) after)
  when (compact now) $
    either fail pure (retain (typed (expected,qualified)) (typed after))
  pure after
  where
    whenReduced False _ _ _ = pure ()
    whenReduced True old expected written = do
      (active,archived,pending,_) <- either fail pure (parseEither R.parseSource old)
      let original = R.Record active archived pending
          coords = positions original
      require (restore expected written coords == Right original) "Reading reduction lost a position"
      require (isLeft (restore expected written [])) "Accepted missing positions"

-- Old names are read only at the introducing commit and its parent.
introduced :: String -> IO [Text]
introduced sha = do
  raw <- readAt sha record
  rows <- if isJust (opt raw "archive") then do
      logs <- readAt sha ledger
      let claims = M.fromList [(get j "passage",many "statements" j) | b <- items logs,j <- many "judgements" b]
          statements i row =
            let entry = get row "entry"
                key = fromMaybe (toJSON (Source.address ["functorium",toJSON i,get row "date"] Nothing
                    (str (get entry "quotationText")))) (opt entry "address")
            in M.findWithDefault [] key claims
      pure (concat (zipWith statements [1::Int ..] (entries raw)))
    else pure (concatMap (signed . getEntry) (entries raw))
  pure [T.takeWhileEnd (/='/') n | s <- rows,get s "kind" == "assertion",
        p:_ <- [many "contents" s], get p "kind" == "hierarchy",
        let prop = get p "contents", get prop "kind" == "introduce",String n:_ <- [many "contents" prop]]
  where getEntry x = fromMaybe x (opt x "entry")

bases :: R.Record -> Ledger -> IO ()
bases r js = do
  aliases <- M.fromList <$> Source.decodeFile "web/renames.json"
  rows <- either fail pure (parseEither (R.resolve r) js)
  forM_ [(name,day,basis) | LocalReading xs <- rows, Dated day basis _ (_,R.Revision _ _ body) <- xs,
         R.Assertion (Hierarchy (Introduce name _),_) <- toList body] $ \(name,day,basis) -> case basis of
    Just DesignNotes -> pure ()
    Just (FirstCommit sha) -> do
      let rev = T.unpack sha
      _ <- git ["merge-base","--is-ancestor",rev,"HEAD"]
      date <- T.strip . T.pack <$> git ["show","-s","--format=%as",rev]
      prev <- introduced (rev ++ "^")
      here <- introduced rev
      require (date == day && any (\n -> n `notElem` prev && M.findWithDefault n n aliases == name) here)
        ("Unverified introduction " ++ T.unpack name ++ " at " ++ rev)
    Nothing -> fail ("Missing introduction basis for " ++ T.unpack name)

milestone :: M.Map Text Text -> Milestone -> Bool
milestone timeline (Milestone _ _ _ _ _ rev day _ extensions _) = case rev of
  Nothing -> day == Nothing && extensions == Nothing
  Just k -> isJust day && M.lookup k timeline == day &&
            all ((`M.member` timeline) . revision) (fromMaybe [] extensions)

-- A visit may complete a pending slot. Every visited prefix, original
-- subject, pending target and superseded decision must still be present.
prefix :: (a -> a -> Bool) -> [a] -> [a] -> Bool
prefix ok xs ys = length xs <= length ys && and (zipWith ok xs ys)

named :: Eq k => (a -> a -> Bool) -> (k,a) -> (k,a) -> Bool
named ok (k,a) (l,b) = k == l && ok a b

visit :: Eq a => Maybe [a] -> Maybe [a] -> Bool
visit Nothing _ = True
visit (Just xs) (Just ys) = xs `isPrefixOf` ys
visit (Just _) Nothing = False

continues :: Eq a => Reading a -> Reading a -> Bool
continues (LocalReading a) (LocalReading b) = a `isPrefixOf` b
continues (DocumentReading (Document k c p xs)) (DocumentReading (Document l d q ys)) =
  (k,c,p) == (l,d,q) && prefix (named (\x y -> toList x `isPrefixOf` toList y)) xs ys
continues (ModuleReading p v (ModuleDocs m h ss cs is os fs))
          (ModuleReading q w (ModuleDocs n g tt ds js ps gs)) =
  (p,v,m) == (q,w,n) && h `isPrefixOf` g && prefix (named isPrefixOf) ss tt &&
  prefix cls cs ds && prefix (named isPrefixOf) is js && prefix other os ps &&
  prefix (named visit) fs gs
  where cls (ClassDocs a xs ms) (ClassDocs b ys ns) =
          a == b && xs `isPrefixOf` ys && prefix (named isPrefixOf) ms ns
        other (OtherClass a xs ms) (OtherClass b ys ns) =
          a == b && visit xs ys && prefix (named visit) ms ns
continues _ _ = False

retain :: (Source.Source,Ledger) -> (Source.Source,Ledger) -> Either String ()
retain (Source.Source old archived targets _, prior) (Source.Source now earlier waiting _, written) = do
  let allEditions = now ++ earlier
      retained r@LocalReading{} = any (continues r) now
      retained r = any (continues r) allEditions
      docs = [(k,p) | DocumentReading (Document k _ p _) <- allEditions]
  unless (all retained (old ++ archived)) (Left "Lost historical reading")
  unless (all (\t -> t `elem` waiting || t `elem` docs) targets) (Left "Lost unread target")
  unless (prior `isPrefixOf` written) (Left "Edited judgement")
  forM_ (drop (length prior) written) $ \(R.Batch _ _ _ js) ->
    forM_ js $ \(R.Judgement _ _ _ receipt) -> case receipt of
      R.Repository{} -> Left "New judgements need a named reviewer"
      R.Judged{} -> pure ()

typed :: Snapshot -> (Source.Source, Ledger)
typed (tree,logbook) = (readAs "reading" tree,readAs "judgements" (unmark logbook))
  where readAs label v = either (error . ((label ++ " ") ++)) id (eitherDecode (encode v))

check :: IO ()
check = do
  catalogue <- getEnv "FUNCTORIUM_CATALOGUE" >>= Source.decodeFile
  let journey = decodeAs (get (get catalogue "findings") "journey")
  timeline <- M.fromList . map (\line -> case words line of
    [instant,k] -> (T.pack k,T.take 10 (utc instant))
    _ -> error "Invalid Git timestamp") . lines <$> git ["rev-list","--timestamp","HEAD"]
  forM_ (milestones journey) $ \m ->
    require (milestone timeline m) ("Unverified milestone " ++ T.unpack (milestoneId m))
  controls
  let history = ["log","--reverse","--first-parent","--format=%H"]
  first:_ <- lines <$> git (history ++ ["--diff-filter=A","--",ledger])
  let source = first ++ "^"
      snapshot rev = (,) <$> readAt rev record <*> readAt rev ledger
  inline <- readAt source record
  initial@(tree,logbook) <- snapshot first
  require (split inline tree logbook) "Missing field or judgement in first split"
  receipts <- firstSeen source tree
  revisions <- lines <$> git (history ++ [first ++ "..HEAD","--",record,ledger])
  let step old rev = putStrLn ("Checking " ++ rev) >> snapshot rev >>= replay receipts old
  prior <- foldM step initial revisions
  -- Check the decoded snapshot used by the exporter too, even in a
  -- dirty development tree. A new local entry must use its content key.
  raw <- Source.load "src/laws"
  batches <- Functorium.Laws.loadBatches "src/laws"
  either fail pure (retain (typed prior) (raw,batches))
  let (priorTree,priorLog) = typed prior
  require (isLeft (retain (priorTree,priorLog) (raw,drop 1 batches))) "Missing batch accepted"
  current <- Functorium.Law.Locate.locate "src/laws" batches
  bases current batches
  let bad = current { R.readings = R.readings current ++ take 1 (R.readings current) }
  require (isLeft (parseEither (R.resolve current) ([] :: Ledger)) &&
           isLeft (parseEither (R.resolve bad) batches) &&
           isLeft (parseEither (R.resolve current) (batches ++ batches))) "Invalid join passed"
  putStrLn "Verified the split, judgement receipts, append-only editions, introductions and journey"

controls :: IO ()
controls = do
  let t = M.fromList [("before",T.take 10 (utc "1798761599")),("after",T.take 10 (utc "1798761600"))]
      event = Milestone "m" "" "" [] [] (Just "before") (Just "2026-12-31") Nothing
                          (Just [Extension "after" ""]) Nothing
      changed k = not (milestone (M.delete k t) event)
  require (milestone t event && changed "before" && changed "after" &&
    not (milestone t event{milestoneRevision=Nothing}) &&
    not (milestone t event{milestoneDate=Just "2027-01-01"})) "Milestone UTC or extension control"
  let q = Source.Quote "quoted" Nothing
      local x = LocalReading [Dated "2026-12-31" Nothing Nothing x]
      new = Source.Source [local q] [] [] M.empty
      lost = Source.Source [local (Source.Quote "edited" Nothing)] [] [] M.empty
      erased = Source.Source [] [] [] M.empty
  require (isLeft (retain (new,[]) (lost,[])) && isLeft (retain (new,[]) (erased,[])) &&
           visit Nothing (Just [q]) && not (visit (Just [q]) Nothing)) "Lost typed reading"
  let fixture txt = object ["readings" .= [object ["functorium" .= [String txt]]],"unread" .= ([] :: [Value])]
      signedAt time = toJSON [object ["judgements" .= [object ["recorded" .=
          R.Repository "rev" time]]]]
      prior = signedAt "earlier"
      a = fixture "quotation"
  require (extends Null (toJSON ([] :: [Value])) && not (extends (toJSON ([] :: [Value])) Null) &&
    isLeft (preserve (a,prior) (fixture "edited",prior)) &&
    isLeft (preserve (a,prior) (a,signedAt "later")) &&
    isLeft (preserve (a,prior) (a,toJSON (items prior ++ items prior)))) "Accepted rewritten history"
