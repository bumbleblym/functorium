{-# LANGUAGE ScopedTypeVariables #-}

-- | Private to one build. The encoder runs in the splice and its decoder
-- is compiled against the very same declarations. No external wire format.
module Functorium.Encoding (encodeReading, decodeReading, writeValue, readValue, pack, unpack) where

import Data.Binary (get, put)
import Data.Binary.Get (Get, getWord8, runGetOrFail)
import Data.Binary.Put (Put, putWord8, runPut)
import qualified Data.ByteString as B
import qualified Data.ByteString.Lazy as L
import Data.Data
import Data.Text (Text)
import Functorium.Inventory (Reading)

-- One byte per constructor, followed by the fields in declaration order.
-- Treat text and strings (including the parts of GHC Names) as atoms.
encodeReading :: Reading -> B.ByteString
encodeReading = pack . writeValue

pack :: Put -> B.ByteString
pack = L.toStrict . runPut

writeValue :: Data a => a -> Put
writeValue x
  | Just t <- cast x :: Maybe Text = put t
  | Just s <- cast x :: Maybe String = put s
  | otherwise = do
      let tag = constrIndex (toConstr x)
      if tag > 255 then error "constructor tag too large"
                   else putWord8 (fromIntegral tag)
      sequence_ (gmapQ writeValue x)

decodeReading :: B.ByteString -> Reading
decodeReading = unpack readValue

unpack :: Get a -> B.ByteString -> a
unpack parser bytes = case runGetOrFail parser (L.fromStrict bytes) of
  Right (rest,_,reading) | L.null rest -> reading
  Right _ -> error "trailing bytes in splice"
  Left (_,_,message) -> error ("invalid splice: " ++ message)

readValue :: forall a. Data a => Get a
readValue
  | Just action <- cast (get :: Get Text) = action
  | Just action <- cast (get :: Get String) = action
  | otherwise = do
      tag <- getWord8
      let ty = dataTypeOf (undefined :: a)
      fromConstrM readValue (indexConstr ty (fromIntegral tag))
