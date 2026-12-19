{-# LANGUAGE OverloadedStrings #-}

-- | The sixteen coordinates for binary maps. A point of this space makes no
-- assertion that an implementation exists, or that any laws hold.
module Functorium.Operations
  ( Orientation (..), Tensor (..), Side (..), Operation (..)
  , Variance (..), Direction (..)
  , Operational (..), toOperational, toCategorical, className, operationName
  , Variable (..), Structure (..), Signature (..)
  , binarySignature, nullarySignature, renderSignature, unitName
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

-- | Structural vocabulary, independent of the Haskell pretty-printer.
data Variable = A | B deriving (Eq, Show)
data Structure = Var Variable | F Structure | Combine Tensor Structure Structure | Unit Tensor
  deriving (Eq, Show)
data Signature = Signature Structure Structure deriving (Eq, Show)

direct :: Operation -> Structure -> Structure -> Signature
direct op = case direction op of Lax -> Signature; Oplax -> flip Signature

binarySignature, nullarySignature :: Operation -> Signature
binarySignature op@(Operation (Side _ c) (Side _ d)) =
  direct op (Combine d (F (Var A)) (F (Var B))) (F (Combine c (Var A) (Var B)))
nullarySignature op@(Operation (Side _ c) (Side _ d)) = direct op (Unit d) (F (Unit c))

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

renderSignature :: Signature -> Text
renderSignature (Signature input output) = render input <> " -> " <> render output
  where
    render (Var A) = "a"
    render (Var B) = "b"
    render (Unit Product) = "()"
    render (Unit Sum) = "Void"
    render (F x) = "f " <> arg x
    render (Combine Product x y) = "(" <> render x <> ", " <> render y <> ")"
    render (Combine Sum x y) = "Either " <> arg x <> " " <> arg y
    arg x@(F _) = "(" <> render x <> ")"
    arg x@(Combine Sum _ _) = "(" <> render x <> ")"
    arg x = render x

signature :: Operation -> Text
signature = renderSignature . binarySignature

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
    , "unitName" .= unitName op
    , "unitSignature" .= renderSignature (nullarySignature op)
    , "relatedClass" .= relatedClass op
    ]
