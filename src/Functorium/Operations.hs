{-# LANGUAGE OverloadedStrings #-}

-- | The sixteen coordinates for binary maps. A point of this space makes no
-- assertion that an implementation exists, or that any laws hold.
module Functorium.Operations
  ( Orientation (..), Side (..), Operation (..)
  , Variance (..), toVariance, Direction (..), toOrientation, toDirection
  , Operational (..), toOperational, toCategorical, className, operationName
  , functorBinder, unitBinders, operationBinders
  , unitTerm, operationTerm, unitName
  , binaryOperations, variance, direction, signature, operationFields
  ) where

import Data.Aeson (ToJSON (..), object, (.=))
import Data.Aeson.Types (Pair)
import Data.Char (toLower)
import Data.Text (Text)
import qualified Data.Text as T
import Functorium.Dual (Dual (..))
import Functorium.Term hiding (Variance (..))
import Functorium.Variance

data Orientation = Id | Dual deriving (Eq, Ord, Show, Enum, Bounded)
data Direction = Lax | Oplax deriving (Eq, Ord, Show, Enum, Bounded)

instance Dual Orientation where
  dual Id = Dual
  dual Dual = Id

instance Dual Direction where
  dual Lax = Oplax
  dual Oplax = Lax

-- | The codomain orientation determines the direction of both arrows.
toDirection :: Orientation -> Direction
toDirection Id = Lax
toDirection Dual = Oplax

toOrientation :: Direction -> Orientation
toOrientation Lax = Id
toOrientation Oplax = Dual

data Side = Side Orientation Tensor deriving (Eq, Ord, Show)
data Operation = Operation { domain :: Side, codomain :: Side }
  deriving (Eq, Ord, Show)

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
    d = toOrientation z
    c = case y of
      Covariant -> d
      Contravariant -> dual d

lowerHead :: Text -> Text
lowerHead s = maybe s (\(h,t) -> T.cons (toLower h) t) (T.uncons s)

-- | A structural name makes no claim about a Haskell class.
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
direction (Operation _ (Side d _)) = toDirection d

fName, aName, bName :: Name
fName = singletonName 'f'
aName = singletonName 'a'
bName = singletonName 'b'

functorBinder :: Operation -> Binder
functorBinder op = Binder fName (Arrow (toVariance (variance op)) Type Type)

unitBinders, operationBinders :: Operation -> [Binder]
unitBinders = fst . splitUniversal . unitTerm
operationBinders = fst . splitUniversal . operationTerm

direct :: Operation -> Term -> Term -> Term
direct op = case direction op of Lax -> fun; Oplax -> flip fun

applyF :: Term -> Term
applyF x = App (Var fName) [x]

unitTerm, operationTerm :: Operation -> Term
unitTerm op@(Operation (Side _ c) (Side _ d)) =
  Quant Universal [functorBinder op] $
    direct op (unit d) (applyF (unit c))
operationTerm op@(Operation (Side _ c) (Side _ d)) =
  Quant Universal [functorBinder op, Binder aName Type, Binder bName Type] $
    direct op (tensor d (applyF a) (applyF b)) (applyF (tensor c a b))
  where
    a = App (Var aName) []
    b = App (Var bName) []

unitName :: Operation -> Text
unitName op = case w of
  Product -> lowerHead base
  Sum -> "sum" <> base
  where
    Operational x _ z w = toOperational op
    base = case (x,z) of
      (Product,Lax) -> "One"
      (Sum,Lax) -> "Zero"
      (Product,Oplax) -> "Unone"
      (Sum,Oplax) -> "Unzero"

-- Haskell signatures implicitly quantify their outer type variables.
renderSignature :: Term -> Text
renderSignature = renderTerm . snd . splitUniversal

signature :: Operation -> Text
signature = renderSignature . operationTerm

instance ToJSON Side where
  toJSON (Side o t) = object ["orientation" .= show o, "tensor" .= show t]

-- | Fields determined by the coordinates alone.
operationFields :: Operation -> [Pair]
operationFields op =
  [ "domain" .= domain op
  , "codomain" .= codomain op
  , "variance" .= show (variance op)
  , "direction" .= show (direction op)
  , "className" .= className op
  , "operationName" .= operationName op
  , "signature" .= signature op
  , "unitName" .= unitName op
  , "unitSignature" .= renderSignature (unitTerm op)
  ]

instance ToJSON Operation where
  toJSON = object . operationFields
