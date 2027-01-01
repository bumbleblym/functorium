{-# LANGUAGE OverloadedStrings #-}
module Review.Hash (digest, decodeCatalogue, semantic, edition, archive) where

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
semantic = fingerprint . toJSON

-- The pinned semantic digest spans even the predecessor's older encoding.
-- Retain complete payloads except for compiler-dependent class syntax,
-- instance variables, inferred rows and version-specific prerequisites.
fingerprint :: Value -> Text
fingerprint = digest . encode . over "concepts" (values concept) . over "atlas" atlas
  where
    concept c
      | get c "kind" == String "class" =
          put "definition" (toJSON (filter authored (T.lines (str (get c "definition"))))) $
          put "instances" (toJSON [[get i "key",d] | i <- many "instances" c,
                       let d = get i "description", d /= String ""]) c
      | otherwise = c
    authored line = case T.stripPrefix "  " line of
      Nothing -> False
      Just t -> let (name,rest) = T.span (\c -> isAscii c && (isAlphaNum c || c == '_')) t
                in "type " `T.isPrefixOf` t || (not (T.null name) && " = " `T.isPrefixOf` rest)
    atlas a = put "superclasses" (toJSON [[get e "superclass",get e "subclass"]
                      | e <- many "superclasses" a,
                        get e "subclass" `notElem` map String ["Unzip","Semialign","WitherableWithIndex"]]) $
              put "operations" (toJSON (sortOn (\o -> get o "id") (many "operations" a))) $
              put "provisions" (toJSON [e | e <- many "provisions" a,get e "basis" == String "derived"]) $
              over "slices" (values slice) a
    slice s | get s "id" `elem` map String ["fixed","distributive"] = without ["rows"] s
            | otherwise = s

edition :: BL.ByteString -> Either String Value
edition = hashes (fmap semantic . decodeCatalogue)

-- Verify an immutable archive before migrating its wire encoding to
-- today's Catalogue. Only the current type can mint a new publication.
archive :: BL.ByteString -> Either String Value
archive = hashes (Right . fingerprint)

hashes :: (Value -> Either String Text) -> BL.ByteString -> Either String Value
hashes meaning bytes = do
  files <- eitherDecode bytes
  catalogue <- eitherDecodeStrict' (UTF8.encodeUtf8 (str (get files "catalogue.json")))
  key <- meaning catalogue
  pure (object ["sha256" .= digest bytes,"semantic" .= key])
