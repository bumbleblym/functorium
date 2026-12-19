{-# LANGUAGE OverloadedStrings #-}

module Main (main) where

import Control.Monad (unless)
import Data.Aeson (eitherDecode, encode, fromJSON, toJSON, Result (..))
import Data.Either (isLeft)
import qualified Data.Map.Strict as Map
import Functorium

check :: String -> Bool -> IO ()
check label ok = unless ok (fail label)

main :: IO ()
main = do
  check "Aeson byte round trip" (eitherDecode (encode catalogue) == Right catalogue)
  check "Aeson value round trip" (fromJSON (toJSON catalogue) == Success catalogue)
  check "all class and presentation IDs have matching entries" $
    Map.keys (concepts catalogue) == map Class [minBound .. maxBound] ++ map Form [minBound .. maxBound]
  check "complete package metadata" (Map.keys (packages catalogue) == [minBound .. maxBound])
  check "declared parents only" (superclasses catalogue Monad == [Applicative])
  check "multiple parents" (superclasses catalogue Traversable == [Functor, Foldable])
  check "pairing" (equivalentForms catalogue Alt == [SumPairing])
  check "punctuation" (conceptName (Form UnitAndJoin) == "Unit & join")
  check "unknown class" (isLeft (eitherDecode "\"Unknown\"" :: Either String ClassId))
  check "a form cannot be a superclass" $
    isLeft (eitherDecode "{\"kind\":\"superclass\",\"superclass\":\"Monoidal\",\"subclass\":\"Monad\",\"constraint\":\"Monoidal m\"}" :: Either String Relationship)
  check "incompatible schema" $
    isLeft (eitherDecode "{\"schemaVersion\":2,\"packages\":{},\"concepts\":{},\"relationships\":[],\"comparisons\":[]}" :: Either String Catalogue)
