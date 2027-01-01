{-# LANGUAGE OverloadedStrings #-}
{-# OPTIONS_GHC -Werror=incomplete-patterns #-}
-- | Compare the candidate with the immutable published reading and
-- ledger. Git authenticates the cited dates and the release's ancestry.
module Review.History (check, editionAt) where

import Control.Monad (forM_,unless)
import Data.Aeson.Types (parseEither)
import qualified Data.Set as S
import qualified Data.ByteString as BS
import Data.Char (isHexDigit)
import Data.Either (isLeft)
import Data.Foldable (toList)
import Data.List (isPrefixOf)
import Data.List.NonEmpty (NonEmpty(..))
import qualified Data.Map.Strict as M
import Data.Maybe (fromMaybe, isJust)
import Data.Text (Text)
import qualified Data.Text.Encoding
import qualified Data.Text as T
import Data.Time.Clock.POSIX (posixSecondsToUTCTime)
import Data.Time.Format (defaultTimeLocale, formatTime)
import Functorium.Law (OtherClass(..), ClassF(..), DocumentF(Document), ModuleF(..), Reading(..), Dated(..), Proposal(..), IntroductionBasis(..))
import qualified Functorium.Law
import qualified Functorium.Laws as L
import Functorium.Laws (Ledger)
import qualified Functorium.Model as C
import qualified Functorium.Hierarchy as H
import Functorium.Law.Facts (Proposition(..), indexRecord)
import qualified Functorium.Law.Record as R
import qualified Functorium.Law.Source as Source
import Functorium.Research (Journey(..), Milestone(..), Extension(..))
import qualified Functorium.Findings as N
import qualified Review.Migration as Migration
import Review.Stored (Snapshot, publishedRecord)
import System.Environment (getEnv)
import System.Process (readProcess)

git :: [String] -> IO String
git args = readProcess "git" args ""

readAt :: String -> FilePath -> IO BS.ByteString
readAt rev path = Data.Text.Encoding.encodeUtf8 . T.pack <$> git ["show","--end-of-options",rev ++ ":" ++ path]

-- A submitted mapping must be the exact file first committed at the cut.
-- History checks its old side against the released ledger. The comparison
-- independently derives both sides from the published words and sites.
editionAt :: Bool -> String -> IO Snapshot
editionAt released rev = do
  require (length rev == 40 && all isHexDigit rev) "Expected full edition revision"
  let path = "src/laws/passage-migration.json"
  first <- lines <$> git ["log","--first-parent","--reverse","--format=%H","HEAD","--",path]
  initial <- case first of
    start:_ -> readAt start path
    [] -> fail "Missing committed address migration"
  submitted <- BS.readFile path
  either fail pure (Migration.frozen initial submitted)
  (migration,_) <- Source.readTyped (const (pure initial)) path
  files@(L.RecordFiles _ ledger _ _) <- L.readRecordFiles (readAt rev) "src/laws"
  let keys = S.fromList [k | b <- ledger, j <- toList (R.judgements b), let R.Address k = R.passage j]
  either fail pure (Migration.boundary released migration keys)
  pure (if released then migration else M.empty,files)

utc :: String -> Text
utc = T.pack . formatTime defaultTimeLocale "%Y-%m-%dT%H:%M:%SZ" . posixSecondsToUTCTime . fromInteger . read

require :: Bool -> String -> IO ()
require condition why = unless condition (fail why)

-- The released ledger attests prior introductions. A new FirstCommit
-- citation must show the introduced class appearing in that revision.
introductions :: Ledger -> IO [(R.Address,Text)]
introductions batches = do
  revisions <- either fail pure (parseEither R.current batches)
  pure [(k,n) | (k,R.Revision _ _ body) <- M.toList revisions,
        R.Assertion (Hierarchy (Introduce n _),_) <- toList body]

bases :: H.Evidence -> Ledger -> R.Record -> Ledger -> IO ()
bases hierarchy prior r js = do
  known <- introductions prior
  let aliases = M.fromList (H.renames hierarchy)
  rows <- either fail pure (parseEither (R.resolve r) js)
  forM_ [(k,name,day,basis) | LocalReading xs <- rows,
         Dated day basis _ (R.Window k _ _,R.Revision _ _ body) <- xs,
         R.Assertion (Hierarchy (Introduce name _),_) <- toList body] $ \(k,name,day,basis) -> case basis of
    Just DesignNotes -> pure ()
    Just (FirstCommit sha) -> do
      let rev = T.unpack sha
          failure = "Unverified introduction " ++ T.unpack name ++ " at " ++ rev
      _ <- git ["merge-base","--is-ancestor",rev,"HEAD"]
      date <- T.strip . T.pack <$> git ["show","-s","--format=%as",rev]
      require (day == date) failure
      unless ((k,name) `elem` known) $ do
        let names at = map snd <$> (L.readBatchesAt (readAt at) "src/laws" >>= introductions . fst)
        prev <- names (rev ++ "^")
        here <- names rev
        require (any (\n -> n `notElem` prev && M.findWithDefault n n aliases == name) here) failure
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
retain (Source.Source old archived targets labels, prior) (Source.Source now earlier waiting currentLabels, written) = do
  let allEditions = now ++ earlier
      retained r@LocalReading{} = any (continues r) now
      retained r = any (continues r) allEditions
      docs = [(k,p) | DocumentReading (Document k _ p _) <- allEditions]
  unless (labels `M.isSubmapOf` currentLabels) (Left "Edited source slot")
  unless (all retained (old ++ archived)) (Left "Lost historical reading")
  unless (all (\t -> t `elem` waiting || t `elem` docs) targets) (Left "Lost unread target")
  unless (prior `isPrefixOf` written) (Left "Edited judgement")
  forM_ (drop (length prior) written) $ \(R.Batch _ _ _ js) ->
    forM_ js $ \(R.Judgement _ _ _ receipt) -> case receipt of
      R.Repository{} -> Left "New judgements need a named reviewer"
      R.Judged{} -> pure ()

check :: IO ()
check = do
  base <- getEnv "FUNCTORIUM_BASE"
  require (length base == 40 && all isHexDigit base) "Expected full published revision"
  _ <- git ["merge-base","--is-ancestor",base,"HEAD"]
  (migration,L.RecordFiles priorTree oldLog _ _) <- editionAt True base
  let priorLog = Migration.upgradeLedger migration oldLog
  L.RecordFiles raw batches _ _ <- L.readRecordFiles BS.readFile "src/laws"
  either fail pure (retain (priorTree,priorLog) (raw,batches))
  catalogue <- getEnv "FUNCTORIUM_CATALOGUE" >>= Source.decodeFile
  let journey = N.publishedJourney (C.findings catalogue)
  timeline <- M.fromList . map (\line -> case words line of
    [instant,k] -> (T.pack k,T.take 10 (utc instant))
    _ -> error "Invalid Git timestamp") . lines <$> git ["rev-list","--timestamp","HEAD"]
  forM_ (milestones journey) $ \m ->
    require (milestone timeline m) ("Unverified milestone " ++ T.unpack (milestoneId m))
  controls
  current <- either fail pure (publishedRecord raw batches (indexRecord (C.lawRecord catalogue) (C.lawCases catalogue)))
  bases (C.proposalEvidence catalogue) priorLog current batches
  let bad = current { R.readings = R.readings current ++ take 1 (R.readings current) }
  require (isLeft (parseEither (R.resolve current) ([] :: Ledger)) &&
           isLeft (parseEither (R.resolve bad) batches) &&
           isLeft (parseEither (R.resolve current) (batches ++ batches))) "Invalid join passed"
  putStrLn ("Verified receipts, readings and judgements since " ++ base ++ ", introductions and journey")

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
  let pending = Source.Source [] [] [("paper",Functorium.Law.Doi "doi" "hash")] M.empty
      batch receipt = R.Batch "Reader" "2027-01-01" "Review"
        (R.Judgement (R.Address (T.replicate 64 "a")) Nothing
         (R.Reference (Functorium.Law.ModuleTarget "M") "See M" :| []) receipt :| [])
      published = batch (R.Repository (T.replicate 40 "a") "2026-12-31T23:59:59Z")
      added = batch (R.Judged "Reader" "2027-01-01T00:00:00Z")
      kept rows = retain (new,[published]) (new,rows)
  require (isLeft (retain (pending,[]) (erased,[]))) "Lost unread target"
  require (kept [published,added] == Right () && isLeft (kept []) &&
           isLeft (kept [added]) && isLeft (kept [published,published]))
          "Edited, deleted or forged a published judgement"
