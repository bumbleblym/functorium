{-# LANGUAGE OverloadedStrings #-}

module Main (main) where

import Control.Monad (unless)
import Data.Aeson (eitherDecode, encode, fromJSON, toJSON, Result (..))
import Data.Either (isLeft)
import qualified Data.Map.Strict as Map
import Functorium
import qualified Data.Set as Set
import Functorium.Operations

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

  check "two independent squares" $ length binaryOperations == 16 && Set.size (Set.fromList binaryOperations) == 16
  check "two variances for each arrow type" $
    Set.size (Set.fromList [(variance op, signature op) | op <- binaryOperations]) == 16
  let at c inner d outer = Operation (Side c inner) (Side d outer)
  check "domain tensor inside, codomain outside" $
    signature (at Dual Sum Id Product) == "(f a, f b) -> f (Either a b)"
  check "dual codomain reverses the arrow" $
    signature (at Id Product Dual Sum) == "f (a, b) -> Either (f a) (f b)"
  check "double dual is covariant and oplax" $
    let op = at Dual Product Dual Product in variance op == Covariant && direction op == Oplax
  check "related classes are explicit" $
    [c | op <- binaryOperations, Just c <- [relatedClass op]] == [Apply, Alt, Divise, Decide]
