{-# LANGUAGE PatternSynonyms, TemplateHaskell #-}

module Functorium.Constructor.Registry (registry) where

import Data.Functor.Const (Const)
import Data.Functor.Contravariant (Predicate)
import qualified Data.Functor.Contravariant.Rep as Contra
import qualified Data.Functor.Rep as Cov
import Data.Key (Key)
import Data.List.NonEmpty (NonEmpty)
import Data.Monoid (Endo)
import Data.Proxy (Proxy)
import Data.These (These)
import Data.Void (Void)
import Functorium.Constructor.Infer
import Functorium.Term (Kind (..))
import Functorium.Variance (Polarity (..), pattern Invariant, pattern Covariant)

-- Only abstract constructors take witnesses. Visible constructors get
-- their actions from their fields even if they also have instances.
registry :: [Spec]
registry =
  [ Spec "Bool" ''Bool [] Visible
  , Spec "Int" ''Int [] Visible
  , Spec "String" ''String [] Visible
  , Spec "Char" ''Char [] Visible
  , Spec "[]" ''[] [Type] Visible
  , Spec "Void" ''Void [] Visible
  , Spec "Either" ''Either [Type,Type] Visible
  , Spec "Maybe" ''Maybe [Type] Visible
  , Spec "NonEmpty" ''NonEmpty [Type] Visible
  , Spec "These" ''These [Type,Type] Visible
  , Spec "Key" ''Key [unary] Family
  , Spec "Rep" ''Cov.Rep [unary] Family
  , Spec "Contra.Rep" ''Contra.Rep [unary] Family
  , Spec "Proxy" ''Proxy [Type] Visible
  , Spec "Const" ''Const [Type,Type] Visible
  , Spec "Endo" ''Endo [Type] Visible
  , Spec "Predicate" ''Predicate [Type] Visible
  , Spec "IO" ''IO [Type] (Abstract Covariant [(Positive,''Functor)])
  ]
  where unary = Arrow Invariant Type Type
