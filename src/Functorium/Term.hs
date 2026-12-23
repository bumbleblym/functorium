{-# LANGUAGE OverloadedStrings #-}

-- | The syntax of operation signatures, independent of any coordinate chart.
module Functorium.Term
  ( Tensor (..), Variable (..), Term (..), renderTerm, renderSignature
  ) where

import Data.Text (Text)

data Tensor = Product | Sum deriving (Eq, Ord, Show, Enum, Bounded)
data Variable = A | B deriving (Eq, Show)

data Term
  = Var Variable
  | F Term
  | Unit Tensor
  | Tensor Tensor Term Term
  | Fun Term Term
  deriving (Eq, Show)

-- Haskell arrows associate to the right. Application binds more tightly.
data Precedence = Arrow | Application | Atom deriving (Eq, Ord)

renderTerm :: Term -> Text
renderTerm = render Arrow
  where
    render _ (Var A) = "a"
    render _ (Var B) = "b"
    render p (F x) = parens (p > Application) ("f " <> render Atom x)
    render _ (Unit Product) = "()"
    render _ (Unit Sum) = "Void"
    render _ (Tensor Product x y) = "(" <> render Arrow x <> ", " <> render Arrow y <> ")"
    render p (Tensor Sum x y) = parens (p > Application) ("Either " <> render Atom x <> " " <> render Atom y)
    render p (Fun x y) = parens (p > Arrow) (render Application x <> " -> " <> render Arrow y)
    parens True s = "(" <> s <> ")"
    parens False s = s

-- | Render a complete operation signature using the same rules as any subterm.
renderSignature :: Term -> Text
renderSignature = renderTerm
