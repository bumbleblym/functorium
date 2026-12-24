{-# LANGUAGE DeriveGeneric #-}
{-# LANGUAGE OverloadedStrings #-}

-- | Shared identities for the catalogue and its operation witnesses.
module Functorium.Identifiers
  ( ClassId (..), PresentationId (..), ConceptId (..), conceptName, parseName
  ) where

import Control.Applicative ((<|>))
import Data.Aeson
import Data.Aeson.Types (Parser, toJSONKeyText)
import Data.List (find)
import Data.Text (Text)
import qualified Data.Text as T
import GHC.Generics (Generic)
import Functorium.Universe (universe)

-- | Names of Haskell classes, distinct from mathematical presentations.
data ClassId
  = Functor | Apply | Applicative | Alt | Plus | Bind | Monad | Alternative
  | MonadPlus | MonadFail | MonadFix | MonadZip | Semigroup | Monoid
  | Foldable | Foldable1 | Traversable | Traversable1
  | Bifunctor | Bifoldable | Bitraversable | Extend | Comonad
  | Semigroupoid | Category | Arrow | ArrowChoice | ArrowApply | ArrowLoop
  | ArrowZero | ArrowPlus | Contravariant | Divise | Divisible
  | Decide | Conclude | Decidable | Profunctor
  | Invariant | Inply | Inplicative | Inalt | Inplus | Internative | Unzip | Zip
  | Repeat | Semialign | Align | Unalign | Crosswalk | Keyed | KeyZip | ZipWithKey
  | Lookup | Indexable | Adjustable | FoldableWithKey | FoldableWithKey1
  | TraversableWithKey | TraversableWithKey1 | FunctorWithIndex | FoldableWithIndex
  | TraversableWithIndex | SemialignWithIndex | ZipWithIndex | RepeatWithIndex
  | Filterable | Witherable | FilterableWithIndex | WitherableWithIndex | Distributive
  | Representable | Adjunction | ContraRepresentable | ContraAdjunction | ComonadApply
  | ComonadEnv | ComonadStore | ComonadTraced
  deriving (Eq, Ord, Show, Enum, Bounded, Generic)

-- | Names of the six equivalent mathematical presentations.
data PresentationId = Semigroupal | Monoidal | SumPairing | SumUnit | Join | UnitAndJoin
  deriving (Eq, Ord, Show, Enum, Bounded)

-- | A reference to either kind of catalogue entry.
data ConceptId = Class ClassId | Form PresentationId
  deriving (Eq, Ord, Show)

-- | A stable URL and JSON key, including the original punctuation.
conceptName :: ConceptId -> Text
-- Qualify only collisions. These spellings are shared by values, map keys
-- and routes. The module still links to the original unqualified class.
conceptName (Class KeyZip) = "Key.Zip"
conceptName (Class ContraRepresentable) = "Contra.Representable"
conceptName (Class ContraAdjunction) = "Contra.Adjunction"
conceptName (Class c) = T.pack (show c)
conceptName (Form SumPairing) = "Sum pairing"
conceptName (Form SumUnit) = "Sum unit"
conceptName (Form UnitAndJoin) = "Unit & join"
conceptName (Form f) = T.pack (show f)

parseName :: (Bounded a, Enum a) => (a -> Text) -> Text -> Parser a
parseName label key = case find ((== key) . label) universe of
  Just value -> pure value
  Nothing -> fail ("Unknown ID: " ++ T.unpack key)

parseConceptId :: Text -> Parser ConceptId
parseConceptId key = (Class <$> parseName (conceptName . Class) key)
                 <|> (Form <$> parseName (conceptName . Form) key)

instance ToJSON ClassId where toJSON = String . conceptName . Class
instance FromJSON ClassId where
  parseJSON = withText "class ID" (parseName (conceptName . Class))
instance ToJSON PresentationId where toJSON = String . conceptName . Form
instance FromJSON PresentationId where
  parseJSON = withText "presentation ID" (parseName (conceptName . Form))
instance ToJSON ConceptId where toJSON = String . conceptName
instance FromJSON ConceptId where parseJSON = withText "concept ID" parseConceptId
instance ToJSONKey ConceptId where toJSONKey = toJSONKeyText conceptName
instance FromJSONKey ConceptId where fromJSONKey = FromJSONKeyTextParser parseConceptId
