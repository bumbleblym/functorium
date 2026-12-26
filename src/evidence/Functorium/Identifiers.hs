-- The derived instances are also compiled by Haddock. Keep
-- their code generation small and share the public-name lookups.
{-# OPTIONS_GHC -O0 #-}
{-# LANGUAGE DeriveDataTypeable #-}
{-# LANGUAGE DeriveGeneric, PackageImports, TemplateHaskell #-}
{-# LANGUAGE OverloadedStrings #-}

-- | Shared identities for the catalogue and its operation witnesses.
module Functorium.Identifiers
  ( Package (..), packageName, classSources, ClassId (..), PresentationId (..), ConceptId (..), conceptName, parseName
  ) where

import Data.Ord (comparing)
import Data.Aeson
import Data.Data (Data)
import Data.Aeson.Types (Parser, toJSONKeyText)
import qualified Data.Map.Strict as Map
import Data.Text (Text)
import qualified Data.Text as T
import Functorium.Universe (localIds)

import Functorium.ClassNames (declareClasses)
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
import qualified Data.Profunctor.Product
import qualified Data.Profunctor.Mapping
import qualified Data.Profunctor.Traversing
import qualified Data.Profunctor.Closed
import qualified Data.Profunctor.Choice
import qualified Data.Profunctor.Strong
import qualified Data.Semialign.Indexed
import qualified Data.Semigroup
import qualified Data.Semigroup.Traversable
import qualified Data.Semigroupoid
import qualified Data.Traversable
import qualified Data.Traversable.WithIndex
import qualified Data.Zip
import qualified Witherable

-- | The source packages whose versions are pinned in the catalogue.
data Package = Base | Semigroupoids | ComonadPackage | ContravariantPackage | Profunctors | ProductProfunctors
  | InvariantPackage | FunctorCombinators | SemialignPackage | Keys | Adjunctions
  | WitherablePackage | DistributivePackage | IndexedTraversable | ExternalPackage Text
  deriving (Data, Eq, Show)

-- | Each resolved class contributes one constructor and one source row.
$(declareClasses ''Package
  [ ('Base, "Data.Functor", ''Data.Functor.Functor)
  , ('Semigroupoids, "Data.Functor.Apply", ''Data.Functor.Apply.Apply)
  , ('Base, "Control.Applicative", ''Control.Applicative.Applicative)
  , ('Semigroupoids, "Data.Functor.Alt", ''Data.Functor.Alt.Alt)
  , ('Semigroupoids, "Data.Functor.Plus", ''Data.Functor.Plus.Plus)
  , ('Semigroupoids, "Data.Functor.Bind", ''Data.Functor.Bind.Bind)
  , ('Base, "Control.Monad", ''Control.Monad.Monad)
  , ('Base, "Control.Applicative", ''Control.Applicative.Alternative)
  , ('Base, "Control.Monad", ''Control.Monad.MonadPlus)
  , ('Base, "Control.Monad.Fail", ''Control.Monad.Fail.MonadFail)
  , ('Base, "Control.Monad.Fix", ''Control.Monad.Fix.MonadFix)
  , ('Base, "Control.Monad.Zip", ''Control.Monad.Zip.MonadZip)
  , ('Base, "Data.Semigroup", ''Data.Semigroup.Semigroup)
  , ('Base, "Data.Monoid", ''Data.Monoid.Monoid)
  , ('Base, "Data.Foldable", ''Data.Foldable.Foldable)
  , ('Base, "Data.Foldable1", ''Data.Foldable1.Foldable1)
  , ('Base, "Data.Traversable", ''Data.Traversable.Traversable)
  , ('Semigroupoids, "Data.Semigroup.Traversable", ''Data.Semigroup.Traversable.Traversable1)
  , ('Base, "Data.Bifunctor", ''Data.Bifunctor.Bifunctor)
  , ('Base, "Data.Bifoldable", ''Data.Bifoldable.Bifoldable)
  , ('Base, "Data.Bitraversable", ''Data.Bitraversable.Bitraversable)
  , ('Semigroupoids, "Data.Functor.Extend", ''Data.Functor.Extend.Extend)
  , ('ComonadPackage, "Control.Comonad", ''Control.Comonad.Comonad)
  , ('Semigroupoids, "Data.Semigroupoid", ''Data.Semigroupoid.Semigroupoid)
  , ('Base, "Control.Category", ''Control.Category.Category)
  , ('Base, "Control.Arrow", ''Control.Arrow.Arrow)
  , ('Base, "Control.Arrow", ''Control.Arrow.ArrowChoice)
  , ('Base, "Control.Arrow", ''Control.Arrow.ArrowApply)
  , ('Base, "Control.Arrow", ''Control.Arrow.ArrowLoop)
  , ('Base, "Control.Arrow", ''Control.Arrow.ArrowZero)
  , ('Base, "Control.Arrow", ''Control.Arrow.ArrowPlus)
  , ('Base, "Data.Functor.Contravariant", ''Data.Functor.Contravariant.Contravariant)
  , ('Semigroupoids, "Data.Functor.Contravariant.Divise", ''Data.Functor.Contravariant.Divise.Divise)
  , ('ContravariantPackage, "Data.Functor.Contravariant.Divisible", ''Data.Functor.Contravariant.Divisible.Divisible)
  , ('Semigroupoids, "Data.Functor.Contravariant.Decide", ''Data.Functor.Contravariant.Decide.Decide)
  , ('Semigroupoids, "Data.Functor.Contravariant.Conclude", ''Data.Functor.Contravariant.Conclude.Conclude)
  , ('ContravariantPackage, "Data.Functor.Contravariant.Divisible", ''Data.Functor.Contravariant.Divisible.Decidable)
  , ('Profunctors, "Data.Profunctor", ''Data.Profunctor.Profunctor)
  , ('ProductProfunctors, "Data.Profunctor.Product", ''Data.Profunctor.Product.SumProfunctor)
  , ('ProductProfunctors, "Data.Profunctor.Product", ''Data.Profunctor.Product.ProductProfunctor)
  , ('Profunctors, "Data.Profunctor.Mapping", ''Data.Profunctor.Mapping.Mapping)
  , ('Profunctors, "Data.Profunctor.Traversing", ''Data.Profunctor.Traversing.Traversing)
  , ('Profunctors, "Data.Profunctor.Closed", ''Data.Profunctor.Closed.Closed)
  , ('Profunctors, "Data.Profunctor.Choice", ''Data.Profunctor.Choice.Cochoice)
  , ('Profunctors, "Data.Profunctor.Choice", ''Data.Profunctor.Choice.Choice)
  , ('Profunctors, "Data.Profunctor.Strong", ''Data.Profunctor.Strong.Costrong)
  , ('Profunctors, "Data.Profunctor.Strong", ''Data.Profunctor.Strong.Strong)
  , ('InvariantPackage, "Data.Functor.Invariant", ''Data.Functor.Invariant.Invariant)
  , ('FunctorCombinators, "Data.Functor.Invariant.Inplicative", ''Data.Functor.Invariant.Inplicative.Inply)
  , ('FunctorCombinators, "Data.Functor.Invariant.Inplicative", ''Data.Functor.Invariant.Inplicative.Inplicative)
  , ('FunctorCombinators, "Data.Functor.Invariant.Internative", ''Data.Functor.Invariant.Internative.Inalt)
  , ('FunctorCombinators, "Data.Functor.Invariant.Internative", ''Data.Functor.Invariant.Internative.Inplus)
  , ('FunctorCombinators, "Data.Functor.Invariant.Internative", ''Data.Functor.Invariant.Internative.Internative)
  , ('SemialignPackage, "Data.Zip", ''Data.Zip.Unzip)
  , ('SemialignPackage, "Data.Zip", ''Data.Zip.Zip)
  , ('SemialignPackage, "Data.Zip", ''Data.Zip.Repeat)
  , ('SemialignPackage, "Data.Align", ''Data.Align.Semialign)
  , ('SemialignPackage, "Data.Align", ''Data.Align.Align)
  , ('SemialignPackage, "Data.Align", ''Data.Align.Unalign)
  , ('SemialignPackage, "Data.Crosswalk", ''Data.Crosswalk.Crosswalk)
  , ('Keys, "Data.Key", ''Data.Key.Keyed)
  , ('Keys, "Data.Key", ''Data.Key.Zip)
  , ('Keys, "Data.Key", ''Data.Key.ZipWithKey)
  , ('Keys, "Data.Key", ''Data.Key.Lookup)
  , ('Keys, "Data.Key", ''Data.Key.Indexable)
  , ('Keys, "Data.Key", ''Data.Key.Adjustable)
  , ('Keys, "Data.Key", ''Data.Key.FoldableWithKey)
  , ('Keys, "Data.Key", ''Data.Key.FoldableWithKey1)
  , ('Keys, "Data.Key", ''Data.Key.TraversableWithKey)
  , ('Keys, "Data.Key", ''Data.Key.TraversableWithKey1)
  , ('IndexedTraversable, "Data.Functor.WithIndex", ''Data.Functor.WithIndex.FunctorWithIndex)
  , ('IndexedTraversable, "Data.Foldable.WithIndex", ''Data.Foldable.WithIndex.FoldableWithIndex)
  , ('IndexedTraversable, "Data.Traversable.WithIndex", ''Data.Traversable.WithIndex.TraversableWithIndex)
  , ('SemialignPackage, "Data.Semialign.Indexed", ''Data.Semialign.Indexed.SemialignWithIndex)
  , ('SemialignPackage, "Data.Semialign.Indexed", ''Data.Semialign.Indexed.ZipWithIndex)
  , ('SemialignPackage, "Data.Semialign.Indexed", ''Data.Semialign.Indexed.RepeatWithIndex)
  , ('WitherablePackage, "Witherable", ''Witherable.Filterable)
  , ('WitherablePackage, "Witherable", ''Witherable.Witherable)
  , ('WitherablePackage, "Witherable", ''Witherable.FilterableWithIndex)
  , ('WitherablePackage, "Witherable", ''Witherable.WitherableWithIndex)
  , ('DistributivePackage, "Data.Distributive", ''Data.Distributive.Distributive)
  , ('Adjunctions, "Data.Functor.Rep", ''Data.Functor.Rep.Representable)
  , ('Adjunctions, "Data.Functor.Adjunction", ''Data.Functor.Adjunction.Adjunction)
  , ('Adjunctions, "Data.Functor.Contravariant.Rep", ''Data.Functor.Contravariant.Rep.Representable)
  , ('Adjunctions, "Data.Functor.Contravariant.Adjunction", ''Data.Functor.Contravariant.Adjunction.Adjunction)
  , ('ComonadPackage, "Control.Comonad", ''Control.Comonad.ComonadApply)
  , ('ComonadPackage, "Control.Comonad.Env.Class", ''Control.Comonad.Env.Class.ComonadEnv)
  , ('ComonadPackage, "Control.Comonad.Store.Class", ''Control.Comonad.Store.Class.ComonadStore)
  , ('ComonadPackage, "Control.Comonad.Traced.Class", ''Control.Comonad.Traced.Class.ComonadTraced)
  ])

-- | Names of the six equivalent mathematical presentations.
data PresentationId = Semigroupal | Monoidal | SumPairing | SumUnit | Join | UnitAndJoin | ExternalForm Text
  deriving (Data, Eq, Show)

-- | A reference to either kind of catalogue entry.
data ConceptId = Class ClassId | Form PresentationId
  deriving (Data, Eq, Ord, Show)

-- | A stable URL and JSON key, including the original punctuation.
conceptName :: ConceptId -> Text
-- Qualify only collisions. These spellings are shared by values, map keys
-- and routes. The module still links to the original unqualified class.
conceptName (Class KeyZip) = "Key.Zip"
conceptName (Class ContraRepresentable) = "Contra.Representable"
conceptName (Class ContraAdjunction) = "Contra.Adjunction"
conceptName (Class (ExternalClass t)) = t
conceptName (Class c) = T.pack (show c)
conceptName (Form SumPairing) = "Sum pairing"
conceptName (Form SumUnit) = "Sum unit"
conceptName (Form UnitAndJoin) = "Unit & join"
conceptName (Form (ExternalForm t)) = t
conceptName (Form f) = T.pack (show f)

-- Wire order is independent of the declaration order in either build.
instance Ord ClassId where compare = comparing (conceptName . Class)
instance Ord PresentationId where compare = comparing (conceptName . Form)
instance Ord Package where compare = comparing packageName

parseName :: (Ord a, Data a) => (a -> Text) -> (Text -> a) -> Text -> Parser a
parseName label external = parse
  where
    names = Map.fromList [(label value,value) | value <- localIds]
    parse key
      | T.null (T.strip key) = fail "Empty identifier"
      | otherwise = pure (Map.findWithDefault (external key) key names)

parseClass :: Text -> Parser ClassId
parseClass = parseName (conceptName . Class) ExternalClass

parsePresentation :: Text -> Parser PresentationId
parsePresentation = parseName (conceptName . Form) ExternalForm

-- Bare links are resolved against the document's owner table by Model.
parseConceptId :: Text -> Parser ConceptId
parseConceptId key = do
  f <- parsePresentation key
  case f of
    ExternalForm{} -> Class <$> parseClass key
    _ -> pure (Form f)

instance ToJSON ClassId where toJSON = String . conceptName . Class
instance FromJSON ClassId where
  parseJSON = withText "class ID" parseClass
instance ToJSON PresentationId where toJSON = String . conceptName . Form
instance FromJSON PresentationId where
  parseJSON = withText "presentation ID" parsePresentation
instance ToJSON ConceptId where toJSON = String . conceptName
instance FromJSON ConceptId where parseJSON = withText "concept ID" parseConceptId
instance ToJSONKey ConceptId where toJSONKey = toJSONKeyText conceptName
instance FromJSONKey ConceptId where fromJSONKey = FromJSONKeyTextParser parseConceptId

packageName :: Package -> Text
packageName (ExternalPackage t) = t
packageName Base = "base"
packageName Semigroupoids = "semigroupoids"
packageName ComonadPackage = "comonad"
packageName ContravariantPackage = "contravariant"
packageName ProductProfunctors = "product-profunctors"
packageName Profunctors = "profunctors"
packageName InvariantPackage = "invariant"
packageName FunctorCombinators = "functor-combinators"
packageName SemialignPackage = "semialign"
packageName Keys = "keys"
packageName Adjunctions = "adjunctions"
packageName WitherablePackage = "witherable"
packageName DistributivePackage = "distributive"
packageName IndexedTraversable = "indexed-traversable"

instance ToJSON Package where toJSON = String . packageName
instance FromJSON Package where parseJSON = withText "package" (parseName packageName ExternalPackage)
instance ToJSONKey Package where toJSONKey = toJSONKeyText packageName
instance FromJSONKey Package where fromJSONKey = FromJSONKeyTextParser (parseName packageName ExternalPackage)
