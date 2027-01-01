{-# LANGUAGE OverloadedStrings #-}
module Review.Hash (digest, archiveWire, decodeCatalogue, semantic, atlasFingerprint, edition) where

import qualified Crypto.Hash.SHA256 as SHA
import Data.Aeson
import qualified Data.ByteString as BS
import qualified Data.ByteString.Lazy as BL
import Data.Char (isAscii, isAlphaNum)
import Data.List (sortOn)
import Data.Text (Text)
import qualified Data.Text as T
import qualified Data.Text.Encoding as UTF8
import Numeric (showHex)
import Functorium.Model (Catalogue)
import qualified Functorium.Atlas.Types as A
import qualified Functorium.Model as C
import qualified Functorium.Shapes as S

digest :: BL.ByteString -> Text
digest = T.pack . concatMap (drop 1 . flip showHex "" . (+ (256::Int)) . fromIntegral)
         . BS.unpack . SHA.hashlazy

-- Audit the wire before projecting away any compiler-dependent details.
decodeCatalogue :: Value -> Either String Catalogue
decodeCatalogue wire = case fromJSON wire of
  Error e -> Left ("Invalid catalogue: " ++ e)
  Success catalogue
    | toJSON catalogue == wire -> Right catalogue
    | otherwise -> Left "Catalogue did not round trip before comparison"

semantic :: Catalogue -> Text
semantic = digest . encode . C.catalogueJSON material atlasFingerprint
  where
    material d =
      (toJSON (filter authored (T.lines (C.definition d))),
       toJSON [(k,desc) | C.DeclaredInstance k _ desc <- C.instances d, not (T.null desc)])
    authored line = case T.stripPrefix "  " line of
      Nothing -> False
      Just t -> let (name,rest) = T.span (\c -> isAscii c && (isAlphaNum c || c == '_')) t
                in "type " `T.isPrefixOf` t || (not (T.null name) && " = " `T.isPrefixOf` rest)

-- Include every parent-child pair, independent of constraint syntax.
-- GHC determines the rows of tables without authored seeds.
atlasFingerprint :: C.Atlas -> Value
atlasFingerprint a = toJSON a
  { C.atlasSuperclasses = [(parent,child) | C.Superclass parent child _ _ _ _ <- C.atlasSuperclasses a]
  , C.atlasOperations = sortOn A.nodeId (C.atlasOperations a)
  , C.atlasProvisions = filter ((== A.Derived) . A.provisionBasis) (C.atlasProvisions a)
  , C.atlasSlices = map slice (C.atlasSlices a) }
  where
    slice s = fmap (\rows -> if seeded then Just rows else Nothing) s
      where seeded = A.sliceId s `elem` [k | (k,_,_,_) <- S.seeds]

archiveWire :: C.Archive -> Either String Value
archiveWire (C.Archive catalogue _operations _guide _comparisons) =
  eitherDecodeStrict' (UTF8.encodeUtf8 catalogue)

edition :: BL.ByteString -> Either String Value
edition bytes = do
  catalogue <- eitherDecode bytes >>= archiveWire
  key <- semantic <$> decodeCatalogue catalogue
  pure (object ["sha256" .= digest bytes,"semantic" .= key])
