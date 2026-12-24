{-# LANGUAGE OverloadedStrings #-}

-- | The syntax of operation signatures, independent of any coordinate chart.
module Functorium.Term
  ( Name, mkName, singletonName, nameText
  , Variance (..), subsumes, Kind (..), subkind, Binder (..)
  , Tensor (..), Former (..), formerKind, Head (..)
  , Quantifier (..), FixedPoint (..), Term (..)
  , KindError (..), kindOf
  , unit, tensor, fun, splitUniversal, renderTerm
  ) where

import Control.Monad (foldM)
import qualified Data.Map.Strict as Map
import Data.Text (Text)
import qualified Data.Text as T
import Functorium.Dual (Dual (..))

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

-- Reversing an arrow swaps the two actions. Having neither or both is fixed.
instance Dual Variance where
  dual Invariant = Invariant
  dual Covariant = Contravariant
  dual Contravariant = Covariant
  dual Phantom = Phantom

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

instance Dual Tensor where
  dual Product = Sum
  dual Sum = Product

data Former = Unit Tensor | Tensor Tensor | Fun deriving (Eq, Ord, Show)
data Head = Var Name | Former Former deriving (Eq, Ord, Show)

data Quantifier = Universal | Existential deriving (Eq, Ord, Show, Enum, Bounded)

instance Dual Quantifier where
  dual Universal = Existential
  dual Existential = Universal

data FixedPoint = Least | Greatest deriving (Eq, Ord, Show, Enum, Bounded)

instance Dual FixedPoint where
  dual Least = Greatest
  dual Greatest = Least

-- | A fixed point binds one recursive variable of kind Type.
-- Its interpretation requires a positive body (Pistone & Tranchini, §2).
data Term
  = App Head [Term]
  | Quant Quantifier [Binder] Term
  | Fix FixedPoint Name Term
  deriving (Eq, Ord, Show)

formerKind :: Former -> Kind
formerKind (Unit _) = Type
formerKind (Tensor _) = Arrow Covariant Type (Arrow Covariant Type Type)
formerKind Fun = Arrow Contravariant Type (Arrow Covariant Type Type)

data KindError
  = DuplicateBinder Name
  | UnboundName Name
  | TooManyArguments Term
  | KindMismatch Term Kind Kind  -- ^ Term, expected kind, actual kind.
  deriving (Eq, Ord, Show)

-- | Each quantifier introduces a fresh scope. Local names can shadow
-- outer names, but must be distinct within a binder group.
kindOf :: [Binder] -> Term -> Either KindError Kind
kindOf binders term = do
  scope <- bindings binders
  infer scope term
  where
    bindings = foldM bind Map.empty
    bind scope (Binder n k)
      | Map.member n scope = Left (DuplicateBinder n)
      | otherwise = Right (Map.insert n k scope)

    infer scope (Quant _ bs body) = do
      local <- bindings bs
      check (Map.union local scope) body Type
      pure Type
    infer scope (Fix _ n body) = do
      check (Map.insert n Type scope) body Type
      pure Type
    infer scope app@(App h args) = do
      k <- case h of
        Former f -> Right (formerKind f)
        Var n -> maybe (Left (UnboundName n)) Right (Map.lookup n scope)
      foldM apply k args
      where
        apply Type _ = Left (TooManyArguments app)
        apply (Arrow _ expected result) arg = check scope arg expected >> pure result

    check scope t expected = do
      actual <- infer scope t
      if subkind actual expected
        then Right ()
        else Left (KindMismatch t expected actual)

unit :: Tensor -> Term
unit t = App (Former (Unit t)) []

tensor :: Tensor -> Term -> Term -> Term
tensor t x y = App (Former (Tensor t)) [x,y]

fun :: Term -> Term -> Term
fun x y = App (Former Fun) [x,y]

-- | Inspect just the outer binder group, leaving nested scopes intact.
splitUniversal :: Term -> ([Binder], Term)
splitUniversal (Quant Universal bs body) = (bs,body)
splitUniversal t = ([],t)

-- Haskell arrows associate to the right. Application binds more tightly.
data TyPrec = TopPrec | FunPrec | AppPrec deriving (Eq, Ord)

renderHead :: Head -> Text
renderHead (Var n) = nameText n
renderHead (Former (Unit Product)) = "()"
renderHead (Former (Unit Sum)) = "Void"
renderHead (Former (Tensor Product)) = "(,)"
renderHead (Former (Tensor Sum)) = "Either"
renderHead (Former Fun) = "(->)"

renderTerm :: Term -> Text
renderTerm = render TopPrec
  where
    render :: TyPrec -> Term -> Text
    render p (Quant q bs body) = binder p (quantifier q) [nameText n | Binder n _ <- bs] body
    render p (Fix fp n body) = binder p (fixedPoint fp) [nameText n] body
    render _ (App (Former (Tensor Product)) [x,y]) =
      "(" <> render TopPrec x <> ", " <> render TopPrec y <> ")"
    render p (App (Former Fun) [x,y]) =
      parens (p >= FunPrec) (render FunPrec x <> " -> " <> render TopPrec y)
    render _ (App h []) = renderHead h
    render p (App h args) = parens (p >= AppPrec) (T.unwords (renderHead h : map (render AppPrec) args))
    binder p tag names body =
      parens (p >= FunPrec) (T.unwords (tag : names) <> ". " <> render TopPrec body)
    quantifier Universal = "forall"
    quantifier Existential = "exists"
    fixedPoint Least = "μ"
    fixedPoint Greatest = "ν"
    parens True s = "(" <> s <> ")"
    parens False s = s
