{-# LANGUAGE PackageImports, TemplateHaskell #-}
{-# OPTIONS_GHC -Wno-unused-imports -O0 #-}

-- | The import boundary fixes the instance environment. Only class
-- identities and public source modules are selected here.
module Functorium.Reading (reading) where

import Functorium.Inventory
import Functorium.Identifiers
import Functorium.Reify (readCatalogue)
import Data.Key (Key)
import Data.Functor.Contravariant (Predicate (..), Op (..), Comparison (..), Equivalence (..))
import Data.List.NonEmpty (NonEmpty (..))
import Data.Functor.Const (Const (..))
import Data.Functor.Identity (Identity (..))
import Data.Monoid (Endo (..), Sum (..), Product (..))
import Data.Proxy (Proxy (..))
import Data.These (These (..))
import qualified Data.IntMap
import qualified Data.Sequence
import Text.ParserCombinators.ReadP (ReadP)
import Language.Haskell.TH (reify)
import qualified Control.Comonad.Store
import qualified Control.Applicative
import qualified Control.Arrow
import qualified Control.Category
import qualified Control.Comonad
import qualified Control.Comonad.Env.Class
import qualified Control.Comonad.Store.Class
import qualified Control.Comonad.Traced.Class
import qualified Control.Monad
import qualified Control.Monad.Fail
import qualified Control.Monad.Fix
import qualified Control.Monad.Zip
import qualified Data.Align
import qualified Data.Bifoldable
import qualified Data.Bifunctor
import qualified Data.Bitraversable
import qualified Data.Crosswalk
import qualified Data.Distributive
import qualified Data.Foldable
import qualified Data.Foldable.WithIndex
import qualified Data.Foldable1
import qualified Data.Functor
import qualified Data.Functor.Adjunction
import qualified Data.Functor.Alt
import qualified Data.Functor.Apply
import qualified Data.Functor.Bind
import qualified Data.Functor.Contravariant
import qualified Data.Functor.Contravariant.Adjunction
import qualified "semigroupoids" Data.Functor.Contravariant.Conclude
import qualified "semigroupoids" Data.Functor.Contravariant.Decide
import qualified "semigroupoids" Data.Functor.Contravariant.Divise
import qualified Data.Functor.Contravariant.Divisible
import qualified Data.Functor.Contravariant.Rep
import qualified Data.Functor.Extend
import qualified Data.Functor.Invariant
import qualified Data.Functor.Invariant.Inplicative
import qualified Data.Functor.Invariant.Internative
import qualified Data.Functor.Plus
import qualified Data.Functor.Rep
import qualified Data.Functor.WithIndex
import qualified Data.Key
import qualified Data.Monoid
import qualified Data.Profunctor
import qualified Data.Semialign.Indexed
import qualified Data.Semigroup
import qualified Data.Semigroup.Traversable
import qualified Data.Semigroupoid
import qualified Data.Traversable
import qualified Data.Traversable.WithIndex
import qualified Data.Zip
import qualified Witherable

-- Since base 4.20 ReadP is re-exported from ghc-internal. Load its
-- defining interface before the open instance queries. The query results
-- alone determine whether ReadP enters the constructor inventory.
$(reify ''ReadP >> readCatalogue
  [ (Functor, Base, "Data.Functor", ''Data.Functor.Functor)
  , (Apply, Semigroupoids, "Data.Functor.Apply", ''Data.Functor.Apply.Apply)
  , (Applicative, Base, "Control.Applicative", ''Control.Applicative.Applicative)
  , (Alt, Semigroupoids, "Data.Functor.Alt", ''Data.Functor.Alt.Alt)
  , (Plus, Semigroupoids, "Data.Functor.Plus", ''Data.Functor.Plus.Plus)
  , (Bind, Semigroupoids, "Data.Functor.Bind", ''Data.Functor.Bind.Bind)
  , (Monad, Base, "Control.Monad", ''Control.Monad.Monad)
  , (Alternative, Base, "Control.Applicative", ''Control.Applicative.Alternative)
  , (MonadPlus, Base, "Control.Monad", ''Control.Monad.MonadPlus)
  , (MonadFail, Base, "Control.Monad.Fail", ''Control.Monad.Fail.MonadFail)
  , (MonadFix, Base, "Control.Monad.Fix", ''Control.Monad.Fix.MonadFix)
  , (MonadZip, Base, "Control.Monad.Zip", ''Control.Monad.Zip.MonadZip)
  , (Semigroup, Base, "Data.Semigroup", ''Data.Semigroup.Semigroup)
  , (Monoid, Base, "Data.Monoid", ''Data.Monoid.Monoid)
  , (Foldable, Base, "Data.Foldable", ''Data.Foldable.Foldable)
  , (Foldable1, Base, "Data.Foldable1", ''Data.Foldable1.Foldable1)
  , (Traversable, Base, "Data.Traversable", ''Data.Traversable.Traversable)
  , (Traversable1, Semigroupoids, "Data.Semigroup.Traversable", ''Data.Semigroup.Traversable.Traversable1)
  , (Bifunctor, Base, "Data.Bifunctor", ''Data.Bifunctor.Bifunctor)
  , (Bifoldable, Base, "Data.Bifoldable", ''Data.Bifoldable.Bifoldable)
  , (Bitraversable, Base, "Data.Bitraversable", ''Data.Bitraversable.Bitraversable)
  , (Extend, Semigroupoids, "Data.Functor.Extend", ''Data.Functor.Extend.Extend)
  , (Comonad, ComonadPackage, "Control.Comonad", ''Control.Comonad.Comonad)
  , (Semigroupoid, Semigroupoids, "Data.Semigroupoid", ''Data.Semigroupoid.Semigroupoid)
  , (Category, Base, "Control.Category", ''Control.Category.Category)
  , (Arrow, Base, "Control.Arrow", ''Control.Arrow.Arrow)
  , (ArrowChoice, Base, "Control.Arrow", ''Control.Arrow.ArrowChoice)
  , (ArrowApply, Base, "Control.Arrow", ''Control.Arrow.ArrowApply)
  , (ArrowLoop, Base, "Control.Arrow", ''Control.Arrow.ArrowLoop)
  , (ArrowZero, Base, "Control.Arrow", ''Control.Arrow.ArrowZero)
  , (ArrowPlus, Base, "Control.Arrow", ''Control.Arrow.ArrowPlus)
  , (Contravariant, Base, "Data.Functor.Contravariant", ''Data.Functor.Contravariant.Contravariant)
  , (Divise, Semigroupoids, "Data.Functor.Contravariant.Divise", ''Data.Functor.Contravariant.Divise.Divise)
  , (Divisible, ContravariantPackage, "Data.Functor.Contravariant.Divisible", ''Data.Functor.Contravariant.Divisible.Divisible)
  , (Decide, Semigroupoids, "Data.Functor.Contravariant.Decide", ''Data.Functor.Contravariant.Decide.Decide)
  , (Conclude, Semigroupoids, "Data.Functor.Contravariant.Conclude", ''Data.Functor.Contravariant.Conclude.Conclude)
  , (Decidable, ContravariantPackage, "Data.Functor.Contravariant.Divisible", ''Data.Functor.Contravariant.Divisible.Decidable)
  , (Profunctor, Profunctors, "Data.Profunctor", ''Data.Profunctor.Profunctor)
  , (Invariant, InvariantPackage, "Data.Functor.Invariant", ''Data.Functor.Invariant.Invariant)
  , (Inply, FunctorCombinators, "Data.Functor.Invariant.Inplicative", ''Data.Functor.Invariant.Inplicative.Inply)
  , (Inplicative, FunctorCombinators, "Data.Functor.Invariant.Inplicative", ''Data.Functor.Invariant.Inplicative.Inplicative)
  , (Inalt, FunctorCombinators, "Data.Functor.Invariant.Internative", ''Data.Functor.Invariant.Internative.Inalt)
  , (Inplus, FunctorCombinators, "Data.Functor.Invariant.Internative", ''Data.Functor.Invariant.Internative.Inplus)
  , (Internative, FunctorCombinators, "Data.Functor.Invariant.Internative", ''Data.Functor.Invariant.Internative.Internative)
  , (Unzip, SemialignPackage, "Data.Zip", ''Data.Zip.Unzip)
  , (Zip, SemialignPackage, "Data.Zip", ''Data.Zip.Zip)
  , (Repeat, SemialignPackage, "Data.Zip", ''Data.Zip.Repeat)
  , (Semialign, SemialignPackage, "Data.Align", ''Data.Align.Semialign)
  , (Align, SemialignPackage, "Data.Align", ''Data.Align.Align)
  , (Unalign, SemialignPackage, "Data.Align", ''Data.Align.Unalign)
  , (Crosswalk, SemialignPackage, "Data.Crosswalk", ''Data.Crosswalk.Crosswalk)
  , (Keyed, Keys, "Data.Key", ''Data.Key.Keyed)
  , (KeyZip, Keys, "Data.Key", ''Data.Key.Zip)
  , (ZipWithKey, Keys, "Data.Key", ''Data.Key.ZipWithKey)
  , (Lookup, Keys, "Data.Key", ''Data.Key.Lookup)
  , (Indexable, Keys, "Data.Key", ''Data.Key.Indexable)
  , (Adjustable, Keys, "Data.Key", ''Data.Key.Adjustable)
  , (FoldableWithKey, Keys, "Data.Key", ''Data.Key.FoldableWithKey)
  , (FoldableWithKey1, Keys, "Data.Key", ''Data.Key.FoldableWithKey1)
  , (TraversableWithKey, Keys, "Data.Key", ''Data.Key.TraversableWithKey)
  , (TraversableWithKey1, Keys, "Data.Key", ''Data.Key.TraversableWithKey1)
  , (FunctorWithIndex, IndexedTraversable, "Data.Functor.WithIndex", ''Data.Functor.WithIndex.FunctorWithIndex)
  , (FoldableWithIndex, IndexedTraversable, "Data.Foldable.WithIndex", ''Data.Foldable.WithIndex.FoldableWithIndex)
  , (TraversableWithIndex, IndexedTraversable, "Data.Traversable.WithIndex", ''Data.Traversable.WithIndex.TraversableWithIndex)
  , (SemialignWithIndex, SemialignPackage, "Data.Semialign.Indexed", ''Data.Semialign.Indexed.SemialignWithIndex)
  , (ZipWithIndex, SemialignPackage, "Data.Semialign.Indexed", ''Data.Semialign.Indexed.ZipWithIndex)
  , (RepeatWithIndex, SemialignPackage, "Data.Semialign.Indexed", ''Data.Semialign.Indexed.RepeatWithIndex)
  , (Filterable, WitherablePackage, "Witherable", ''Witherable.Filterable)
  , (Witherable, WitherablePackage, "Witherable", ''Witherable.Witherable)
  , (FilterableWithIndex, WitherablePackage, "Witherable", ''Witherable.FilterableWithIndex)
  , (WitherableWithIndex, WitherablePackage, "Witherable", ''Witherable.WitherableWithIndex)
  , (Distributive, DistributivePackage, "Data.Distributive", ''Data.Distributive.Distributive)
  , (Representable, Adjunctions, "Data.Functor.Rep", ''Data.Functor.Rep.Representable)
  , (Adjunction, Adjunctions, "Data.Functor.Adjunction", ''Data.Functor.Adjunction.Adjunction)
  , (ContraRepresentable, Adjunctions, "Data.Functor.Contravariant.Rep", ''Data.Functor.Contravariant.Rep.Representable)
  , (ContraAdjunction, Adjunctions, "Data.Functor.Contravariant.Adjunction", ''Data.Functor.Contravariant.Adjunction.Adjunction)
  , (ComonadApply, ComonadPackage, "Control.Comonad", ''Control.Comonad.ComonadApply)
  , (ComonadEnv, ComonadPackage, "Control.Comonad.Env.Class", ''Control.Comonad.Env.Class.ComonadEnv)
  , (ComonadStore, ComonadPackage, "Control.Comonad.Store.Class", ''Control.Comonad.Store.Class.ComonadStore)
  , (ComonadTraced, ComonadPackage, "Control.Comonad.Traced.Class", ''Control.Comonad.Traced.Class.ComonadTraced)
  ])
