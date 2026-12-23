{-# LANGUAGE OverloadedStrings #-}

-- | The syntax of operation signatures, independent of any coordinate chart.
module Functorium.Term
  ( Tensor (..), Variable (..), Term (..), renderTerm
  ) where

import Data.Text (Text)

data Tensor = Product | Sum deriving (Eq, Ord, Show, Enum, Bounded)
data Variable = A | B deriving (Eq, Ord, Show)

data Term
  = Var Variable
  | F Term
  | Unit Tensor
  | Tensor Tensor Term Term
  | Fun Term Term
  deriving (Eq, Show)

-- Haskell arrows associate to the right. Application binds more tightly.
data TyPrec = TopPrec | FunPrec | AppPrec deriving (Eq, Ord)

renderTerm :: Term -> Text
renderTerm = render TopPrec
  where
    render :: TyPrec -> Term -> Text
    render _ (Var A) = "a"
    render _ (Var B) = "b"
    render p (F x) = parens (p >= AppPrec) ("f " <> render AppPrec x)
    render _ (Unit Product) = "()"
    render _ (Unit Sum) = "Void"
    render _ (Tensor Product x y) = "(" <> render TopPrec x <> ", " <> render TopPrec y <> ")"
    render p (Tensor Sum x y) = parens (p >= AppPrec) ("Either " <> render AppPrec x <> " " <> render AppPrec y)
    render p (Fun x y) = parens (p >= FunPrec) (render FunPrec x <> " -> " <> render TopPrec y)
    parens True s = "(" <> s <> ")"
    parens False s = s
