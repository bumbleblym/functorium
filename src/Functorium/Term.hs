{-# LANGUAGE OverloadedStrings #-}

-- | The syntax of operation signatures, independent of any coordinate chart.
module Functorium.Term
  ( Tensor (..), Variable (..), Term (..), Signature (..), renderSignature
  ) where

import Data.Text (Text)

data Tensor = Product | Sum deriving (Eq, Ord, Show, Enum, Bounded)
data Variable = A | B deriving (Eq, Show)

data Term
  = Var Variable
  | F Term
  | Unit Tensor
  | Tensor Tensor Term Term
  deriving (Eq, Show)

data Signature = Signature Term Term deriving (Eq, Show)

renderSignature :: Signature -> Text
renderSignature (Signature input output) = render input <> " -> " <> render output
  where
    render (Var A) = "a"
    render (Var B) = "b"
    render (F x) = "f " <> arg x
    render (Unit Product) = "()"
    render (Unit Sum) = "Void"
    render (Tensor Product x y) = "(" <> render x <> ", " <> render y <> ")"
    render (Tensor Sum x y) = "Either " <> arg x <> " " <> arg y
    arg x@(F _) = "(" <> render x <> ")"
    arg x@(Tensor Sum _ _) = "(" <> render x <> ")"
    arg x = render x
