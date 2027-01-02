-- The two tiny coordinate graphs are exported once. Skip optimiser work on the builders.
{-# OPTIONS_GHC -O0 -fno-ignore-interface-pragmas #-}
{-# LANGUAGE OverloadedStrings #-}

-- | Geometry describes differences. No implication or law is inferred.
module Functorium.Edges
  ( Chart (..), Axis (..), Pair, pair, endpoints, operationId, pairId
  , flipAxis, differences, reversed, pairs, edges, comparisons
  ) where

import Data.Aeson (ToJSON (..))
import qualified Functorium.Atlas.Types as A
import Data.List (tails)
import Data.Text (Text)
import qualified Data.Text as T
import Functorium.Dual (Dual (..))
import Functorium.Operations
import Functorium.Ty (Former (Fun), Head (Former), Ty (App), fun, splitUniversal)
import Functorium.Universe (universe)

data Chart = OperationalChart | CategoricalChart deriving (Eq, Ord, Show, Enum, Bounded)
data Axis = X | Y | Z | W deriving (Eq, Ord, Show, Enum, Bounded)

-- | Constructor is private. The ID is a sorted pair of categorical keys.
data Pair = Pair Operation Operation deriving (Eq, Ord, Show)

operationId :: Operation -> Text
operationId (Operation c d) = key c <> "." <> key d
  where key (Side o t) = T.toLower (T.pack (show o <> "-" <> show t))

pair :: Operation -> Operation -> Maybe Pair
pair a b = case compare (operationId a) (operationId b) of
  EQ -> Nothing
  LT -> Just (Pair a b)
  GT -> Just (Pair b a)

endpoints :: Pair -> (Operation, Operation)
endpoints (Pair a b) = (a,b)

pairId :: Pair -> Text
pairId (Pair a b) = operationId a <> "~" <> operationId b

-- | Dualise exactly one coordinate in the chosen chart.
flipAxis :: Chart -> Axis -> Operation -> Operation
flipAxis chart axis op = case chart of
  OperationalChart ->
    let Operational x y z w = toOperational op
    in toCategorical (Operational (at X x) (at Y y) (at Z z) (at W w))
  CategoricalChart ->
    let Operation (Side y x) (Side z w) = op
    in Operation (Side (at Y y) (at X x)) (Side (at Z z) (at W w))
  where
    at :: Dual a => Axis -> a -> a
    at i = if axis == i then dual else id

differences :: Chart -> Pair -> [Axis]
differences chart (Pair a b) = [axis | (axis,True) <- zip universe flags]
  where
    flags = case chart of
      OperationalChart ->
        let Operational x y z w = toOperational a
            Operational x' y' z' w' = toOperational b
        in [x/=x',y/=y',z/=z',w/=w']
      CategoricalChart ->
        let Operation (Side y x) (Side z w) = a
            Operation (Side y' x') (Side z' w') = b
        in [x/=x',y/=y',z/=z',w/=w']

-- | Syntactic reversal. The functor and its actions must also be compatible
-- before the arrows can be compared as natural transformations.
reversed :: Pair -> Bool
reversed (Pair a b) = all opposite [operationTy,unitTy]
  where
    opposite sig = case body a of
      App (Former Fun) [x,y] -> body b == fun y x
      _ -> False
      where body = snd . splitUniversal . sig

pairs :: [Pair]
pairs = [p | a:rest <- tails binaryOperations, b <- rest, Just p <- [pair a b]]

edges :: Chart -> [Pair]
edges chart =
  [p | op <- binaryOperations, axis <- universe
     , Just p@(Pair first _) <- [pair op (flipAxis chart axis op)], first == op]

comparison :: Pair -> A.Flip
comparison p@(Pair a b) = A.Flip (pairId p) (operationId a) (operationId b)
  (map fromEnum (differences OperationalChart p))
  (map fromEnum (differences CategoricalChart p)) (reversed p)

instance ToJSON Pair where
  toJSON = toJSON . comparison

comparisons :: [A.Flip]
comparisons = map comparison pairs
