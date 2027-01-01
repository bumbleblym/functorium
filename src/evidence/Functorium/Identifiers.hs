-- The derived instances are also compiled by Haddock. Keep
-- their code generation small and share the public-name lookups.
{-# OPTIONS_GHC -O0 #-}
{-# OPTIONS_GHC -F -pgmF ./import-modules #-}
{-# LANGUAGE DeriveDataTypeable #-}
{-# LANGUAGE DeriveGeneric, PackageImports, QuasiQuotes #-}
{-# LANGUAGE OverloadedStrings #-}

-- | Shared identities for the catalogue and its operation witnesses.
module Functorium.Identifiers
  ( Package (..), packageName, knownPackage, classSources, classNamespace, publicAddress, ClassId (..), PresentationId (..), ConceptId (..), conceptName, conceptKey, classKey, classRoute, parseName
  ) where

import Data.Ord (comparing)
import Data.Aeson
import qualified Data.Aeson.KeyMap as KM
import Data.Data (Data)
import Data.Aeson.Types (Parser, toJSONKeyText)
import qualified Data.Map.Strict as Map
import Data.Text (Text)
import qualified Data.Text as T
import Functorium.Universe (localIds)
import qualified Language.Haskell.TH as TH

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
[declareClasses|
  Data.Functor.Functor
  Data.Functor.Apply.Apply
  Control.Applicative.Applicative
  Data.Functor.Alt.Alt
  Data.Functor.Plus.Plus
  Data.Functor.Bind.Bind
  Control.Monad.Monad
  Control.Applicative.Alternative
  Control.Monad.MonadPlus
  Control.Monad.Fail.MonadFail
  Control.Monad.Fix.MonadFix
  Control.Monad.Zip.MonadZip
  Data.Semigroup.Semigroup
  Data.Monoid.Monoid
  Data.Foldable.Foldable
  Data.Foldable1.Foldable1
  Data.Traversable.Traversable
  Data.Semigroup.Traversable.Traversable1
  Data.Bifunctor.Bifunctor
  Data.Bifoldable.Bifoldable
  Data.Bitraversable.Bitraversable
  Data.Functor.Extend.Extend
  Control.Comonad.Comonad
  Data.Semigroupoid.Semigroupoid
  Control.Category.Category
  Control.Arrow.Arrow
  Control.Arrow.ArrowChoice
  Control.Arrow.ArrowApply
  Control.Arrow.ArrowLoop
  Control.Arrow.ArrowZero
  Control.Arrow.ArrowPlus
  Data.Functor.Contravariant.Contravariant
  Data.Functor.Contravariant.Divise.Divise
  Data.Functor.Contravariant.Divisible.Divisible
  Data.Functor.Contravariant.Decide.Decide
  Data.Functor.Contravariant.Conclude.Conclude
  Data.Functor.Contravariant.Divisible.Decidable
  Data.Profunctor.Profunctor
  Data.Profunctor.Product.SumProfunctor
  Data.Profunctor.Product.ProductProfunctor
  Data.Profunctor.Mapping.Mapping
  Data.Profunctor.Traversing.Traversing
  Data.Profunctor.Closed.Closed
  Data.Profunctor.Choice.Cochoice
  Data.Profunctor.Choice.Choice
  Data.Profunctor.Strong.Costrong
  Data.Profunctor.Strong.Strong
  Data.Functor.Invariant.Invariant
  Data.Functor.Invariant.Inplicative.Inply
  Data.Functor.Invariant.Inplicative.Inplicative
  Data.Functor.Invariant.Internative.Inalt
  Data.Functor.Invariant.Internative.Inplus
  Data.Functor.Invariant.Internative.Internative
  Data.Zip.Unzip
  Data.Zip.Zip
  Data.Zip.Repeat
  Data.Align.Semialign
  Data.Align.Align
  Data.Align.Unalign
  Data.Crosswalk.Crosswalk
  Data.Key.Keyed
  Data.Key.Zip
  Data.Key.ZipWithKey
  Data.Key.Lookup
  Data.Key.Indexable
  Data.Key.Adjustable
  Data.Key.FoldableWithKey
  Data.Key.FoldableWithKey1
  Data.Key.TraversableWithKey
  Data.Key.TraversableWithKey1
  Data.Functor.WithIndex.FunctorWithIndex
  Data.Foldable.WithIndex.FoldableWithIndex
  Data.Traversable.WithIndex.TraversableWithIndex
  Data.Semialign.Indexed.SemialignWithIndex
  Data.Semialign.Indexed.ZipWithIndex
  Data.Semialign.Indexed.RepeatWithIndex
  Witherable.Filterable
  Witherable.Witherable
  Witherable.FilterableWithIndex
  Witherable.WitherableWithIndex
  Data.Distributive.Distributive
  Data.Functor.Rep.Representable
  Data.Functor.Adjunction.Adjunction
  Data.Functor.Contravariant.Rep.Representable
  Data.Functor.Contravariant.Adjunction.Adjunction
  Control.Comonad.ComonadApply
  Control.Comonad.Env.Class.ComonadEnv
  Control.Comonad.Store.Class.ComonadStore
  Control.Comonad.Traced.Class.ComonadTraced
|]

-- | Names of the six equivalent mathematical presentations.
data PresentationId = Semigroupal | Monoidal | SumPairing | SumUnit | Join | UnitAndJoin | ExternalForm Text
  deriving (Data, Eq, Show)

-- Module exposure is a property of the installed database. A portable
-- address has the additional requirement that it name a stable API,
-- even when the defining library also exposes implementation modules.
-- Check portable identifiers on input too, including a head embedded
-- in a generated support identifier. Display text is not an address.
publicAddress :: Text -> Bool
publicAddress t = not (T.null (T.strip t)) && not (any (`T.isInfixOf` t)
  ["-internal:", "-internal-", ":Internal.", ".Internal."])

-- | A reference to either kind of catalogue entry.
data ConceptId = Class ClassId | Form PresentationId
  deriving (Data, Eq, Ord, Show)

-- | A stable public route, including the original punctuation.
conceptName :: ConceptId -> Text
conceptName (Class c) = classIdentifier c
conceptName (Form SumPairing) = "Sum pairing"
conceptName (Form SumUnit) = "Sum unit"
conceptName (Form UnitAndJoin) = "Unit & join"
conceptName (Form (ExternalForm t)) = t
conceptName (Form f) = T.pack (show f)

-- The installed units are supplied by the same package database as
-- instance discovery. Unit hashes must never enter a public identity.
unitPackages :: [(String,String)]
-- Units and packages.

-- | Cross-release identity of a quoted declaration. Use the module of
-- its public import, including when the defining module is private.
classKey :: ClassId -> Text
classKey (ExternalClass key) = key
classKey c = classKeys Map.! c

classKeys :: Map.Map ClassId Text
classKeys = Map.fromList
      [(k,T.intercalate "/" ["class",T.pack (packages Map.! unit),T.pack home,T.pack (TH.nameBase n)])
      | (k,unit,home,n) <- classSources]
  where packages = Map.fromList unitPackages

conceptKey :: ConceptId -> Text
conceptKey (Class c) = classKey c
conceptKey f = conceptName f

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
parseClass key
  | Just cls <- Map.lookup key classNames = pure cls
  | ["class",p,m,n] <- T.splitOn "/" key, all (not . T.null . T.strip) [p,m,n] = pure (ExternalClass key)
  | ["local",n] <- T.splitOn "/" key, not (T.null (T.strip n)) = pure (ExternalClass key)
  | otherwise = fail ("Unknown class identifier " ++ T.unpack key)

classNames :: Map.Map Text ClassId
classNames = Map.fromList [(k,c) | (c,k) <- Map.toList classKeys]

-- Textual hierarchy vertices also include proposals and operation slots.
-- Convert only complete dictionary path components to current routes.
classRoute :: Text -> Text
classRoute = T.intercalate "/" . go . T.splitOn "/"
  where
    go ("class":p:m:n:rest)
      | Just c <- Map.lookup (T.intercalate "/" ["class",p,m,n]) classNames =
          classIdentifier c : go rest
    go (x:xs) = x : go xs
    go [] = []

parsePresentation :: Text -> Parser PresentationId
parsePresentation = parseName (conceptName . Form) ExternalForm

-- Bare links are resolved against the document's owner table by Model.
parseConceptId :: Text -> Parser ConceptId
parseConceptId key = do
  f <- parsePresentation key
  case f of
    ExternalForm{} | "class/" `T.isPrefixOf` key -> Class <$> parseClass key
    _ -> pure (Form f)

-- Mark class references at their type, including dictionary keys. Stored
-- inputs can name their public key directly.
instance ToJSON ClassId where toJSON c = object ["$class" .= classKey c]
instance FromJSON ClassId where
  parseJSON (Object o) | KM.size o == 1 = o .: "$class" >>= parseClass
  parseJSON v = withText "class ID" parseClass v
instance ToJSON PresentationId where toJSON = String . conceptName . Form
instance FromJSON PresentationId where
  parseJSON = withText "presentation ID" parsePresentation
instance ToJSON ConceptId where
  toJSON (Class c) = toJSON c
  toJSON (Form f) = toJSON f
instance FromJSON ConceptId where
  parseJSON o@Object{} = Class <$> parseJSON o
  parseJSON v = withText "concept ID" parseConceptId v
instance ToJSONKey ConceptId where
  toJSONKey = toJSONKeyText (\k -> case k of Class c -> "$" <> classKey c; Form _ -> conceptKey k)
instance FromJSONKey ConceptId where
  fromJSONKey = FromJSONKeyTextParser (\s -> case T.stripPrefix "$" s of
    Just key -> Class <$> parseClass key
    Nothing -> parseConceptId s)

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

knownPackage :: Text -> Package
knownPackage name = case [p | p <- localIds, packageName p == name] of
  [p] -> p
  _ -> error ("Unknown class source package " ++ T.unpack name)

instance ToJSON Package where toJSON = String . packageName
instance FromJSON Package where parseJSON = withText "package" (parseName packageName ExternalPackage)
instance ToJSONKey Package where toJSONKey = toJSONKeyText packageName
instance FromJSONKey Package where fromJSONKey = FromJSONKeyTextParser (parseName packageName ExternalPackage)
