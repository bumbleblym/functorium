{-# LANGUAGE OverloadedStrings #-}

-- | The syntax of operation signatures, independent of any coordinate chart.
module Functorium.Term
  ( Name, mkName, singletonName, nameText
  , Variance (..), subsumes, Kind (..), subkind, Binder (..)
  , Tensor (..), Former (..), formerKind, Head (..), Term (..)
  , KindError (..), kindOf
  , unit, tensor, fun, renderTerm
  ) where

import Control.Monad (foldM)
import qualified Data.Map.Strict as Map
import Data.Text (Text)
import qualified Data.Text as T

-- | A nonempty name. Its spelling does not determine its arity.
newtype Name = Name Text deriving (Eq, Ord, Show)

mkName :: Text -> Maybe Name
mkName t
  | T.null t = Nothing
  | otherwise = Just (Name t)

singletonName :: Char -> Name
singletonName = Name . T.singleton

nameText :: Name -> Text
nameText (Name t) = t

data Variance = Invariant | Covariant | Contravariant | Phantom
  deriving (Eq, Ord, Show, Enum, Bounded)

-- | Can the available variance supply the required mapping?
-- 'Ord' orders syntax. This partial order compares capabilities.
subsumes :: Variance -> Variance -> Bool
subsumes Phantom _ = True
subsumes _ Invariant = True
subsumes available required = available == required

data Kind = Type | Arrow Variance Kind Kind deriving (Eq, Ord, Show)
data Binder = Binder Name Kind deriving (Eq, Ord, Show)

-- | An available constructor must accept every required input and
-- provide at least the required result and mapping capabilities.
subkind :: Kind -> Kind -> Bool
subkind Type Type = True
subkind (Arrow v a b) (Arrow w c d) =
  subsumes v w && subkind c a && subkind b d
subkind _ _ = False

data Tensor = Product | Sum deriving (Eq, Ord, Show, Enum, Bounded)
data Former = Unit Tensor | Tensor Tensor | Fun deriving (Eq, Ord, Show)
data Head = Bound Name | Former Former deriving (Eq, Ord, Show)
data Term = App Head [Term] deriving (Eq, Ord, Show)

formerKind :: Former -> Kind
formerKind (Unit _) = Type
formerKind (Tensor _) = Arrow Covariant Type (Arrow Covariant Type Type)
formerKind Fun = Arrow Contravariant Type (Arrow Covariant Type Type)

data KindError
  = DuplicateBinder Name
  | UnboundName Name
  | TooManyArguments Term
  | KindMismatch Term Kind Kind  -- ^ Argument, expected kind, actual kind.
  deriving (Eq, Ord, Show)

-- | Check a term in a single scope. A partial application retains the
-- kind of the remaining arguments.
kindOf :: [Binder] -> Term -> Either KindError Kind
kindOf binders term = do
  scope <- foldM bind Map.empty binders
  infer scope term
  where
    bind scope (Binder n k)
      | Map.member n scope = Left (DuplicateBinder n)
      | otherwise = Right (Map.insert n k scope)

    infer scope app@(App h args) = do
      k <- case h of
        Former f -> Right (formerKind f)
        Bound n -> maybe (Left (UnboundName n)) Right (Map.lookup n scope)
      foldM apply k args
      where
        apply Type _ = Left (TooManyArguments app)
        apply (Arrow _ expected result) arg = do
          actual <- infer scope arg
          if subkind actual expected
            then Right result
            else Left (KindMismatch arg expected actual)

unit :: Tensor -> Term
unit t = App (Former (Unit t)) []

tensor :: Tensor -> Term -> Term -> Term
tensor t x y = App (Former (Tensor t)) [x,y]

fun :: Term -> Term -> Term
fun x y = App (Former Fun) [x,y]

-- Haskell arrows associate to the right. Application binds more tightly.
data TyPrec = TopPrec | FunPrec | AppPrec deriving (Eq, Ord)

renderHead :: Head -> Text
renderHead (Bound n) = nameText n
renderHead (Former (Unit Product)) = "()"
renderHead (Former (Unit Sum)) = "Void"
renderHead (Former (Tensor Product)) = "(,)"
renderHead (Former (Tensor Sum)) = "Either"
renderHead (Former Fun) = "(->)"

renderTerm :: Term -> Text
renderTerm = render TopPrec
  where
    render :: TyPrec -> Term -> Text
    render _ (App (Former (Tensor Product)) [x,y]) =
      "(" <> render TopPrec x <> ", " <> render TopPrec y <> ")"
    render p (App (Former Fun) [x,y]) =
      parens (p >= FunPrec) (render FunPrec x <> " -> " <> render TopPrec y)
    render _ (App h []) = renderHead h
    render p (App h args) = parens (p >= AppPrec) (T.unwords (renderHead h : map (render AppPrec) args))
    parens True s = "(" <> s <> ")"
    parens False s = s
