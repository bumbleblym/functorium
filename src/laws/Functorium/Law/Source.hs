{-# LANGUAGE DeriveGeneric, OverloadedStrings #-}
{-# OPTIONS_GHC -Werror=incomplete-patterns #-}
-- | A content address names a quotation in its subject slot. Its source
-- line is separately derived when the pinned edition is proved.
module Functorium.Law.Source
  ( Source(..), Quote(..), Slot(..), load, subjects, packageOf, address
  , local, reviewed, identify, contentAddress, Context(..), contextDigest, sha, choose, matches, decodeFile
  , loadMigration, aliases, upgradeLedger, readTyped, readSourceAt
  ) where

import Control.Monad (unless)
import qualified Crypto.Hash.SHA256 as SHA
import Data.Aeson
import Data.Aeson.Types (Parser,parseEither)
import qualified Data.Aeson.KeyMap as KM
import qualified Data.ByteString as BS
import qualified Data.ByteString.Lazy as BL
import Data.Foldable (toList)
import qualified Data.Map.Strict as M
import qualified Data.Set as S
import Data.Text (Text)
import qualified Data.Text as T
import qualified Data.Text.Encoding as UTF8
import Functorium.Identifiers (ClassId, packageName)
import Functorium.Law.Reading hiding (unread, site, quotationText)
import Functorium.Law.Record hiding (address)
import GHC.Generics (Generic)
import Numeric (showHex)
import System.FilePath ((</>))

data Quote = Quote Text (Maybe Pin) deriving (Eq,Show)
instance ToJSON Quote where
  toJSON (Quote t hint) = object (["quotationText" .= t] ++ ["site" .= object ["via" .= p] | Just p <- [hint]])
instance FromJSON Quote where
  parseJSON = withObject "quotation" $ \o -> do
    unless (all (`elem` ["quotationText","site"]) (KM.keys o)) (fail "Stored passage coordinates")
    viaPin <- case KM.lookup "site" o of
      Nothing -> pure Nothing
      Just (Object at) | KM.size at == 1 -> Just <$> at .: "via"
      _ -> fail "Expected a re-export, not stored coordinates"
    txt <- o .: "quotationText"
    unless (not (T.null (T.strip txt))) (fail "Blank quotation")
    pure (Quote txt viaPin)

data Source = Source [Reading Quote] [Reading Quote] [(Text,Pin)] (M.Map (ClassId,Text) Text)
instance FromJSON Source where
  parseJSON val = do
    (now,old,waiting,names) <- parseSource val
    pure (Source now old waiting names)

decodeFile :: FromJSON a => FilePath -> IO a
decodeFile path = either (fail . ((path ++ ": ") ++)) pure =<< eitherDecodeFileStrict' path

-- The exporter owns the paths and codecs. A revision reader can change
-- where bytes come from, never the interpretation of those bytes.
readTyped :: FromJSON a => (FilePath -> IO BS.ByteString) -> FilePath -> IO (a,Value)
readTyped reader path = do
  bytes <- reader path
  either (fail . ((path ++ ": ") ++)) pure $ do
    value <- eitherDecodeStrict' bytes
    typed <- parseEither parseJSON value
    pure (typed,value)

readSourceAt :: (FilePath -> IO BS.ByteString) -> FilePath -> IO (Source,Value)
readSourceAt reader root = readTyped reader (root </> "readings.json")

load :: FilePath -> IO Source
load root = fst <$> readSourceAt BS.readFile root

-- The first two alternatives have a pin and a subject. Only an instance
-- slot can quote the implementation itself instead of a Haddock comment.
data Slot = ModuleSlot Pin [Value] Bool | DocumentSlot Pin Text DocumentLocation | Own Int Text
  deriving (Eq,Show,Generic)
instance ToJSON Slot where toJSON = genericToJSON opts
instance FromJSON Slot where parseJSON = closedTag (genericParseJSON opts)

packageOf :: Pin -> Maybe Text
packageOf p = case p of
  ModuleSource pkg _ _ -> Just pkg
  Release pkg _ -> Just pkg
  ReleaseFile pkg _ _ -> Just pkg
  Doi{} -> Nothing
  GitRevision{} -> Nothing
  ArXiv{} -> Nothing
  Retrieved{} -> Nothing

subjects :: Source -> ([Reading (Slot,Quote)],[Reading (Slot,Quote)])
subjects (Source now old _ labels) = (map annotate now, map annotate old)
  where
    annotate (ModuleReading pkg ver (ModuleDocs mdl hdr sections classes instances others functions)) =
      let origin = ModuleSource (packageName pkg) ver mdl
          tag isCode ks = (,) (ModuleSlot origin (map String ([packageName pkg,ver,mdl] ++ ks)) isCode)
          section (k,xs) = (k,map (tag False ["sections",k]) xs)
          example (k,xs) = (k,map (tag True ["instances",k]) xs)
          function (k,xs) = (k,fmap (map (tag False ["functions",k])) xs)
          cls (ClassDocs c xs ms) =
            let home = ["class",labels M.! (c,ver)]
            in ClassDocs c (map (tag False home) xs) [(m,map (tag False (home ++ [m])) ps) | (m,ps) <- ms]
          extra (OtherClass c xs ms) =
            let home = ["additional",c]
            in OtherClass c (fmap (map (tag False home)) xs)
                [(m,fmap (map (tag False (home ++ [m]))) ps) | (m,ps) <- ms]
      in ModuleReading pkg ver (ModuleDocs mdl (map (tag False ["header"]) hdr)
         (map section sections) (map cls classes) (map example instances) (map extra others) (map function functions))
    annotate (DocumentReading (Document key cite edition es)) =
      DocumentReading (Document key cite edition [(loc,fmap ((,) (DocumentSlot edition key loc)) ps) | (loc,ps) <- es])
    annotate (LocalReading xs) =
      LocalReading [fmap ((,) (Own i (obsDate x))) x | (i,x) <- zip [1..] xs]

sha :: BS.ByteString -> Text
sha = T.pack . concatMap hex . BS.unpack . SHA.hash
  where hex n = (if n < 16 then "0" else "") ++ showHex n ""

address :: [Value] -> Maybe Pin -> Text -> Address
address parts through txt = Address (sha (BL.toStrict (encode (parts,through)) <> "\0" <> UTF8.encodeUtf8 txt))

-- The edition identifier forms part of the subject. Integrity digests
-- and mirrors authenticate a retrieval independently of that identifier.
contentAddress :: Slot -> Quote -> Address
contentAddress slot (Quote txt through) = address parts through txt
  where
    parts = case slot of
      ModuleSlot _ ks _ -> ks
      DocumentSlot p k l -> [edition p,String k,toJSON l]
      Own{} -> error "Local statements use the observation log"
    edition p = case p of
      Doi key _ -> toJSON ("doi" :: Text,key)
      ArXiv key _ -> toJSON ("arXiv" :: Text,key)
      Retrieved uri day _ _ -> toJSON ("retrieved" :: Text,uri,day)
      GitRevision{} -> toJSON p
      ModuleSource{} -> toJSON p
      ReleaseFile{} -> toJSON p
      Release{} -> toJSON p

identify :: Slot -> Quote -> Int -> Window
identify slot q@(Quote txt viaPin) line =
  Window (contentAddress slot q) txt (Just (Site line viaPin))

-- Existing links retain their issued public IDs. Every new passage
-- takes its public ID from its content address directly.
type Migration = M.Map Text Text

loadMigration :: FilePath -> IO Migration
loadMigration root = decodeFile (root </> "passage-migration.json")

aliases :: Migration -> Either String Migration
aliases migration = do
  let reverseKeys = M.fromList [(new,old) | (old,new) <- M.toList migration]
  unless (M.size reverseKeys == M.size migration && M.disjoint migration reverseKeys)
    (Left "Passage migration is not one-to-one")
  mapM_ (parseEither (parseJSON :: Value -> Parser Address) . String)
    (M.keys migration ++ M.keys reverseKeys)
  pure reverseKeys

upgradeLedger :: Migration -> [Batch a] -> [Batch a]
upgradeLedger migration = map upgrade
  where
    upgrade b = b {judgements = fmap rekey (judgements b)}
    rekey j = let Address a = passage j in j {passage=Address (M.findWithDefault a a migration)}

-- Only inherited receipts use the original sequence-based allocation.
local :: [Batch a] -> Int -> Text -> Quote -> Either String Window
local _ _ _ (Quote _ (Just _)) = Left "Stored coordinates on a local observation"
local ledger i day (Quote txt Nothing) =
  let prior = S.fromList [passage j | b <- ledger, j <- toList (judgements b), Repository{} <- [recorded j]]
      legacy = address ["functorium",toJSON i,String day] Nothing txt
      key = if legacy `S.member` prior then legacy else address ["functorium",String day] Nothing txt
  in Right (Window key txt Nothing)

-- Preserve the two-line digest even when repeated text also needs
-- a wider context. Both windows are bounded by the original file.
data Context = Nearby Text | Wider Text Int Text deriving (Eq,Show)
instance ToJSON Context where
  toJSON (Nearby d) = String d
  toJSON (Wider d radius extra) = object ["digest" .= d, "radius" .= radius, "context" .= extra]
instance FromJSON Context where
  parseJSON (String d) = pure (Nearby d)
  parseJSON v = withObject "extended context" (\o -> do
      radius <- o .: "radius"
      unless (KM.size o == 3 && radius > 2) (fail "Invalid extended context")
      Wider <$> o .: "digest" <*> pure radius <*> o .: "context") v

contextDigest :: Maybe Context -> Text -> Int -> Text -> Context
contextDigest target body line quote =
  let ls = T.splitOn "\n" body
      hashAround r = let start = max 0 (line-1-r)
                         stop = line + T.count "\n" quote + r
                     in sha (UTF8.encodeUtf8 (T.intercalate "\n" (take (stop-start) (drop start ls))))
  in case target of
    Just (Wider _ r _) -> Wider (hashAround 2) r (hashAround r)
    _ -> Nearby (hashAround 2)

-- Count all occurrences, even overlapping matches on the same line.
matches :: Text -> Int -> Text -> [Int]
matches txt = go
  where
    go line input = case T.breakOn txt input of
      (_,rest) | T.null rest -> []
      (before,rest) -> let at = line + T.count "\n" before
                       in at : go (if T.head rest == '\n' then at+1 else at) (T.tail rest)

-- The text we search may be the lexed comment body. Hash the window
-- in the original file, keeping its unmodified context for review.
choose :: M.Map Text Context -> Slot -> Quote -> [(Text,Int,Text,Text)] -> Either String (Text,Window)
choose baseline slot q@(Quote txt _) candidates =
  let Address key = contentAddress slot q
      hits = [(link,i,full) | (link,start,body,full) <- candidates, i <- matches txt start body]
      wanted = M.lookup key baseline
      approved (_,i,full) = wanted == Just (contextDigest wanted full i txt)
      -- Suggest the smallest distinguishing window, without accepting it.
      proposal (link,i,full) =
        let others = [(j,body) | (path,j,body) <- hits, (link,i) /= (path,j)]
            unique d = all (\(j,body) -> d /= contextDigest (Just d) body j txt) others
            sizes = Nothing : [Just (Wider "" r "") | r <- [3..1+T.count "\n" full]]
        in (link,i,take 1 [d | size <- sizes, let d = contextDigest size full i txt, unique d])
      -- A single candidate may still be reported for manual review.
      found = case hits of [_] -> hits; _ -> filter approved hits
  in case found of
    [(link,i,_)] -> Right (link,identify slot q i)
    _ | null hits -> Left ("Missing quotation at " ++ show slot ++ ": " ++ T.unpack txt)
      | otherwise -> Left ("No unique reviewed occurrence at " ++ show slot ++ ": " ++
          T.unpack (UTF8.decodeUtf8 (BL.toStrict (encode (map proposal hits)))))

-- Resolve the site against its edition's public abbreviation, then
-- require the full content address in the migrated judgement ledger.
reviewed :: Migration -> Source -> [Batch a] -> [(Text,Site,Text)] -> Either String Record
reviewed migration input@(Source _ _ waiting _) ledger positions = do
  public <- aliases migration
  let (now,old) = subjects input
      index = M.fromListWith (++) [(txt,[(at,k)]) | (txt,at,k) <- positions]
      recover (Own i day,q) = local ledger i day q
      recover (slot,q@(Quote txt hint)) =
        case S.toList (S.fromList [line | (Site line viaPin,k) <- M.findWithDefault [] txt index,
              viaPin == hint, let Address key = contentAddress slot q,
              T.take 16 (M.findWithDefault key key public) == k]) of
          [line] -> Right (identify slot q line)
          _ -> Left ("Missing or ambiguous published position at " ++ show slot)
  record <- Record <$> traverse (traverse recover) now <*> traverse (traverse recover) old <*> pure waiting
  _ <- parseEither (resolve record) ledger
  pure record
