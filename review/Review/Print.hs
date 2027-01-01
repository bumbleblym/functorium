{-# LANGUAGE OverloadedStrings #-}
-- | The only untyped values here are interchange cells. A line has a
-- nonempty, structured key. Row order is irrelevant, argument order isn't.
module Review.Print where

import Control.Monad (unless)
import Data.Aeson
import qualified Data.Aeson.Key as K
import qualified Data.Aeson.KeyMap as KM
import qualified Data.ByteString.Lazy as BL
import Data.List (sort, sortOn)
import qualified Data.Map.Strict as M
import Data.Text (Text)
import qualified Data.Text as T
import qualified Data.Text.Encoding as UTF8

type Fact = ([Value],Value)
type Layers = M.Map Text Text

json :: Value -> Text
json = UTF8.decodeUtf8 . BL.toStrict . encode

render :: [Fact] -> Text
render = T.unlines . sort . map (\(k,v) -> json (toJSON k) <> "\t" <> json v)

parseRows :: Text -> Either String [Fact]
parseRows s = do
  unless (T.null s || "\n" `T.isSuffixOf` s) (Left "Truncated review")
  facts <- traverse row (T.lines s)
  unless (M.size (M.fromList facts) == length facts) (Left "Duplicate fact")
  pure facts
  where
    row line = case T.splitOn "\t" line of
      [key,value] -> do
        k <- eitherDecodeStrict' (UTF8.encodeUtf8 key)
        unless (not (null k)) (Left "Empty fact key")
        v <- eitherDecodeStrict' (UTF8.encodeUtf8 value)
        pure (k,v)
      _ -> Left "Malformed review row"

printWith :: ([Fact] -> Text) -> [Fact] -> Either String Text
printWith printer facts = do
  let output = printer facts
  back <- parseRows output
  unless (sort facts == sort back) (Left "Review did not preserve the facts")
  pure output

checked :: [Fact] -> Either String Text
checked = printWith render

sorted :: [Value] -> Value
sorted = toJSON . sortOn json

-- Some exporter fields are opaque JSON (for example interaction metadata).
-- Keep them whole or classify every member before splitting an object.
fields :: Value -> [(Text,Value)]
fields (Object o) = [(K.toText k,v) | (k,v) <- KM.toList o]
fields v = error ("Expected object, got " ++ take 96 (show v))

requireFields :: [Text] -> Value -> Value
requireFields names v = case [k | (k,_) <- fields v,k `notElem` names] of
  [] -> v
  extra -> error ("Unclassified fields " ++ show extra)

get :: Value -> Text -> Value
get (Object o) k | Just v <- KM.lookup (K.fromText k) o = v
get _ k = error ("Missing field " ++ T.unpack k)

opt :: Value -> Text -> Maybe Value
opt (Object o) k = KM.lookup (K.fromText k) o
opt _ _ = Nothing

without :: [Text] -> Value -> Value
without ks (Object o) = Object (foldr (KM.delete . K.fromText) o ks)
without _ v = error ("Expected object, got " ++ take 96 (show v))

put :: Text -> Value -> Value -> Value
put k x (Object o) = Object (KM.insert (K.fromText k) x o)
put k _ _ = error ("Expected object at " ++ T.unpack k)

over :: Text -> (Value -> Value) -> Value -> Value
over k f row = maybe row (\v -> put k (f v) row) (opt row k)

decodeAs :: FromJSON a => Value -> a
decodeAs v = case fromJSON v of
  Success a -> a
  Error e -> error e

str :: Value -> Text
str = decodeAs

items :: Value -> [Value]
items = decodeAs

index :: Text -> Value -> [(Text,Value)]
index k o = fields (get o k)

many :: Text -> Value -> [Value]
many k o = items (get o k)

values :: (Value -> Value) -> Value -> Value
values f (Array a) = Array (fmap f a)
values f (Object o) = Object (fmap f o)
values _ x = x

-- The semantic views deliberately abstract from such things as display
-- names and array order. Keep an independent lossless view of the typed
-- output so a change in any of those fields is still visible. Object keys
-- are strings and array indices are numbers. Keep empty containers too.
exportRows :: Value -> [Fact]
exportRows = go ["export"]
  where
    go path v@(Object o)
      | not (KM.null o) && any nested o =
          concat [go (String k:path) x | (k,x) <- fields v]
    go path (Array a) | not (null a) && any nested a =
          concat [go (toJSON i:path) x | (i,x) <- zip [0::Int ..] (foldr (:) [] a)]
    go path x = [(reverse path,x)]
    nested Array{} = True
    nested Object{} = True
    nested _ = False
