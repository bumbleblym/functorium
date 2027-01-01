{-# LANGUAGE DeriveGeneric, OverloadedStrings #-}
{-# OPTIONS_GHC -Werror=incomplete-patterns #-}
-- | Source coordinates. An authored quotation has neither line nor
-- address. Only the cited edition can supply the missing coordinates.
module Functorium.Law.Source
  ( Source(..), Quote(..), Slot(..), load, subjects, packageOf, address
  , local, reviewed, identify, digest, sha, choose, matches, decodeFile, readTyped, readSourceAt
  ) where

import Control.Monad (unless)
import qualified Crypto.Hash.SHA256 as SHA
import Data.Aeson
import Data.Aeson.Types (parseEither)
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

address :: [Value] -> Maybe Site -> Text -> Address
address parts at txt = Address (sha (BL.toStrict (encode (parts,at)) <> "\0" <> UTF8.encodeUtf8 txt))

identify :: Slot -> Quote -> Int -> Window
identify slot (Quote txt viaPin) line =
  let place = Site line viaPin
      parts = case slot of
        ModuleSlot _ ks _ -> ks
        DocumentSlot p k l -> [toJSON p,String k,toJSON l]
        Own{} -> error "Local statements have no line"
  in Window (address parts (Just place) txt) txt (Just place)

-- Only inherited receipts use the original sequence-based allocation.
local :: [Batch a] -> Int -> Text -> Quote -> Either String Window
local _ _ _ (Quote _ (Just _)) = Left "Stored coordinates on a local observation"
local ledger i day (Quote txt Nothing) =
  let prior = S.fromList [passage j | b <- ledger, j <- toList (judgements b), Repository{} <- [recorded j]]
      legacy = address ["functorium",toJSON i,String day] Nothing txt
      key = if legacy `S.member` prior then legacy else address ["functorium",String day] Nothing txt
  in Right (Window key txt Nothing)

-- Include two lines to either side, bounded by the source file.
digest :: Text -> Int -> Text -> Text
digest body line quote =
  let start = max 0 (line-3)
      stop = line + T.count "\n" quote + 2
  in sha (UTF8.encodeUtf8 (T.intercalate "\n" (take (stop-start) (drop start (T.splitOn "\n" body)))))

-- Include overlapping matches but count a given source line only once.
matches :: Text -> Int -> Text -> [Int]
matches txt = go
  where
    go line input = case T.breakOn txt input of
      (_,rest) | T.null rest -> []
      (before,rest) -> let at = line + T.count "\n" before
                       in at : go (if T.head rest == '\n' then at+1 else at) (T.tail rest)

choose :: M.Map Text Text -> Slot -> Quote -> [(Text,Int,Text)] -> Either String (Text,Window)
choose baseline slot q@(Quote txt _) candidates =
  let hits = M.fromList [((url,i),identify slot q i) | (url,start,body) <- candidates, i <- matches txt start body]
      accepted = M.filter (\(Window (Address k) _ _) -> M.member k baseline) hits
      found = if M.size hits <= 1 then hits else accepted
  in case M.toList found of
    [((url,_),p)] -> Right (url,p)
    _ | M.null hits -> Left ("Missing quotation at " ++ show slot ++ ": " ++ T.unpack txt)
      | otherwise -> Left ("Ambiguous quotation at " ++ show slot ++ ": " ++ show (M.keys hits))

-- Review a published position only when it reconstructs the full
-- identity in the ledger as well as the abbreviation in the catalogue.
reviewed :: Source -> [Batch a] -> [(Text,Site,Text)] -> Either String Record
reviewed raw@(Source _ _ waiting _) ledger positions = do
  let (now,old) = subjects raw
      index = M.fromListWith (++) [(txt,[(at,k)]) | (txt,at,k) <- positions]
      recover (Own i day,q) = local ledger i day q
      recover (slot,q@(Quote txt hint)) =
        case S.toList (S.fromList [line | (Site line viaPin,k) <- M.findWithDefault [] txt index,
              viaPin == hint, let Window (Address key) _ _ = identify slot q line, T.take 16 key == k]) of
          [line] -> Right (identify slot q line)
          _ -> Left ("Missing or ambiguous published position at " ++ show slot)
  record <- Record <$> traverse (traverse recover) now <*> traverse (traverse recover) old <*> pure waiting
  _ <- parseEither (resolve record) ledger
  pure record
