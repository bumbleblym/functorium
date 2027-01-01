{-# LANGUAGE OverloadedStrings #-}
module Review.Hash (digest, decodeCatalogue, semantic, atlasFingerprint, edition) where

import qualified Crypto.Hash.SHA256 as SHA
import Data.Aeson
import qualified Data.Aeson.Key as K
import qualified Data.ByteString as BS
import qualified Data.ByteString.Lazy as BL
import Data.Char (isAscii, isAlphaNum)
import Data.List (sortOn)
import Data.Text (Text)
import qualified Data.Text as T
import qualified Data.Text.Encoding as UTF8
import Numeric (showHex)
import Functorium.Model (Catalogue)
import qualified Functorium.Atlas as A
import qualified Functorium.Model as C
import qualified Functorium.Shapes as S
import Review.Print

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
-- The remaining open payloads share field names with their constructors.
atlasFingerprint :: C.Atlas -> Value
atlasFingerprint a = toJSON a
  { C.atlasSuperclasses = [(parent,child) | C.Superclass parent child _ _ _ _ <- C.atlasSuperclasses a]
  , C.atlasOperations = sortOn entry (C.atlasOperations a)
  , C.atlasProvisions = filter derived (C.atlasProvisions a)
  , C.atlasSlices = map slice (C.atlasSlices a) }
  where
    entry x = get x (K.toText A.entryId)
    derived p = case get p (K.toText A.provisionBasis) of
      String "declared" -> False
      String "derived" -> True
      x -> error ("Unknown provision basis: " ++ show x)
    slice s
      | entry s `elem` map (String . S.sliceId) [S.Fixed,S.Distributive] =
          get s rows `seq` without [rows] s
      | otherwise = s
    rows = K.toText A.sliceRows

edition :: BL.ByteString -> Either String Value
edition bytes = do
  files <- eitherDecode bytes
  catalogue <- eitherDecodeStrict' (UTF8.encodeUtf8 (str (get files "catalogue.json")))
  key <- semantic <$> decodeCatalogue catalogue
  pure (object ["sha256" .= digest bytes,"semantic" .= key])
