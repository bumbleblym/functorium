{-# LANGUAGE OverloadedStrings #-}

-- | The sixteen coordinates for binary maps. A point of this space makes no
-- assertion that an implementation exists, or that any laws hold.
module Functorium.Operations
  ( Orientation (..), Tensor (..), Side (..), Operation (..)
  , Variance (..), Direction (..)
  , Operational (..), toOperational, toCategorical, className, operationName
  , binaryOperations, variance, direction, signature, relatedClass
  ) where

import Data.Aeson (ToJSON (..), object, (.=))
import Data.Char (toLower)
import Data.Text (Text)
import qualified Data.Text as T
import Functorium.Model (ClassId (Apply, Alt, Divise, Decide))

data Orientation = Id | Dual deriving (Eq, Ord, Show, Enum, Bounded)
data Tensor = Product | Sum deriving (Eq, Ord, Show, Enum, Bounded)
data Side = Side Orientation Tensor deriving (Eq, Ord, Show)
data Operation = Operation { domain :: Side, codomain :: Side }
  deriving (Eq, Ord, Show)
data Variance = Covariant | Contravariant deriving (Eq, Ord, Show)
data Direction = Lax | Oplax deriving (Eq, Ord, Show)

-- | The operational chart, in X, Y, Z, W order. 'Operation' remains
-- the identity, independently of the chart being displayed.
data Operational = Operational Tensor Variance Direction Tensor
  deriving (Eq, Ord, Show)

toOperational :: Operation -> Operational
toOperational op@(Operation (Side _ x) (Side _ w)) =
  Operational x (variance op) (direction op) w

toCategorical :: Operational -> Operation
toCategorical (Operational x y z w) = Operation (Side c x) (Side d w)
  where
    d = case z of Lax -> Id; Oplax -> Dual
    c = case (y,d) of
      (Covariant,_) -> d
      (Contravariant,Id) -> Dual
      (Contravariant,Dual) -> Id

lowerHead :: Text -> Text
lowerHead s = maybe s (\(h,t) -> T.cons (toLower h) t) (T.uncons s)

-- | These are structural names. Only 'relatedClass' claims provenance.
className :: Operation -> Text
className op = prefix <> directed
  where
    Operational x y z w = toOperational op
    prefix = case w of Product -> ""; Sum -> "Sum"
    directed = case z of Lax -> root; Oplax -> "Un" <> lowerHead root
    root = case (y,x) of
      (Covariant,Product) -> "Apply"
      (Covariant,Sum) -> "Alt"
      (Contravariant,Product) -> "Divise"
      (Contravariant,Sum) -> "Decide"

operationName :: Operation -> Text
operationName = lowerHead . className

-- | Codomain rows, domain columns. Neither order nor labels identify a point.
binaryOperations :: [Operation]
binaryOperations = [Operation c d | d <- sides, c <- sides]
  where sides = [Side o t | o <- [minBound .. maxBound], t <- [minBound .. maxBound]]

variance :: Operation -> Variance
variance (Operation (Side c _) (Side d _))
  | c == d = Covariant
  | otherwise = Contravariant

direction :: Operation -> Direction
direction (Operation _ (Side Id _)) = Lax
direction (Operation _ (Side Dual _)) = Oplax

-- | Render the arrow in the underlying Haskell category. Domain chooses
-- the tensor inside f. Codomain chooses the tensor between f a and f b.
signature :: Operation -> Text
signature op@(Operation (Side _ inner) (Side _ outer)) =
  case direction op of
    Lax -> separate <> " -> " <> together
    Oplax -> together <> " -> " <> separate
  where
    separate = case outer of
      Product -> "(f a, f b)"
      Sum -> "Either (f a) (f b)"
    together = case inner of
      Product -> "f (a, b)"
      Sum -> "f (Either a b)"

-- | Explicit links to related operations in the class catalogue.
relatedClass :: Operation -> Maybe ClassId
relatedClass (Operation (Side o t) (Side Id Product)) = Just $ case (o,t) of
  (Id, Product) -> Apply
  (Id, Sum) -> Alt
  (Dual, Product) -> Divise
  (Dual, Sum) -> Decide
relatedClass _ = Nothing

instance ToJSON Side where
  toJSON (Side o t) = object ["orientation" .= show o, "tensor" .= show t]

-- | Derived fields are computed from the coordinates on export.
instance ToJSON Operation where
  toJSON op = object
    [ "domain" .= domain op
    , "codomain" .= codomain op
    , "variance" .= show (variance op)
    , "direction" .= show (direction op)
    , "className" .= className op
    , "operationName" .= operationName op
    , "signature" .= signature op
    , "relatedClass" .= relatedClass op
    ]
