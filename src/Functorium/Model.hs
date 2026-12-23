{-# LANGUAGE DeriveGeneric #-}
{-# LANGUAGE OverloadedStrings #-}

-- | Domain vocabulary and version 1 of the JSON interchange format.
module Functorium.Model
  ( Catalogue (..), schemaVersion
  , ClassId (..), PresentationId (..), ConceptId (..), conceptName
  , relatedClass, operationJSON
  , Package (..), Concept (..), Source (..), Documentation (..)
  , Law (..), Instance (..), Example (..), Relationship (..), Basis (..), Comparison (..)
  ) where

import Control.Monad (unless)
import Data.Aeson
import Data.Aeson.Types (Parser, toJSONKeyText)
import Data.Char (toLower)
import Data.Map.Strict (Map)
import qualified Data.Map.Strict as Map
import Data.Text (Text)
import Functorium.Identifiers
import Functorium.Operations (Operation (..), Orientation (..), Side (..), operationFields)
import Functorium.Term (Tensor (..))
import GHC.Generics (Generic)

-- | Explicit links to related operations in the class catalogue.
relatedClass :: Operation -> Maybe ClassId
relatedClass (Operation (Side o t) (Side Id Product)) = Just $ case (o,t) of
  (Id, Product) -> Apply
  (Id, Sum) -> Alt
  (Dual, Product) -> Divise
  (Dual, Sum) -> Decide
relatedClass _ = Nothing

-- | Include the catalogue link, even when the operation has no class.
operationJSON :: Operation -> Value
operationJSON op = object (("relatedClass" .= relatedClass op) : operationFields op)

-- | The source packages whose versions are pinned in the catalogue.
data Package = Base | Semigroupoids | ComonadPackage | ContravariantPackage | Profunctors
  | InvariantPackage | FunctorCombinators | SemialignPackage | Keys | Adjunctions
  | WitherablePackage | DistributivePackage | IndexedTraversable
  deriving (Eq, Ord, Show, Enum, Bounded)

data Concept
  = Typeclass { package :: Package, moduleName :: Text, documentation :: Documentation }
  | Presentation { source :: Source, documentation :: Documentation }
  deriving (Eq, Show)

-- | Provenance of a presentation, either a class or a published paper.
data Source = BasedOn ClassId | Paper { title :: Text, url :: Text }
  deriving (Eq, Show)

-- | Teaching material shared by classes and presentations.
data Documentation = Documentation
  { operations :: [Text]
  , description :: Text
  , definition :: Text
  , alternative :: Text
  , laws :: [Law]
  , instances :: [Instance]
  , example :: Example
  , detail :: Text
  } deriving (Eq, Show, Generic)

-- | A named equation or coherence condition.
data Law = Law { name :: Text, equation :: Text } deriving (Eq, Show, Generic)
-- | A concrete type and an explanation of its behavior.
data Instance = Instance { instanceType :: Text, instanceDescription :: Text } deriving (Eq, Show)
-- | A GHCi example with the imports it needs.
data Example = Example { code :: Text, imports :: Text } deriving (Eq, Show, Generic)

-- | Only 'Superclass' imposes a GHC constraint. Equivalences always
-- connect a class to a presentation. Conceptual links accept either kind.
data Relationship
  = Superclass { superclass :: ClassId, subclass :: ClassId, constraint :: Text }
  | Equivalence { classId :: ClassId, presentationId :: PresentationId, assumptions :: Text }
  | Conceptual { basis :: Basis, from :: ConceptId, to :: ConceptId, reason :: Text }
  deriving (Eq, Show, Generic)

-- | The reason for a conceptual link, independent of any constraint.
data Basis = Extension | Compatibility | Analogy deriving (Eq, Show, Generic)
-- | A short explanation of how two concepts differ or correspond.
data Comparison = Comparison { left :: ConceptId, right :: ConceptId, text :: Text }
  deriving (Eq, Show, Generic)

-- | A complete version 1 catalogue. The maps are indexed by stable IDs.
data Catalogue = Catalogue
  { packages :: Map Package Text
  , concepts :: Map ConceptId Concept
  , relationships :: [Relationship]
  , comparisons :: [Comparison]
  } deriving (Eq, Show)

-- | The schema accepted and emitted by the Aeson instances.
schemaVersion :: Int
schemaVersion = 1

packageName :: Package -> Text
packageName Base = "base"
packageName Semigroupoids = "semigroupoids"
packageName ComonadPackage = "comonad"
packageName ContravariantPackage = "contravariant"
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
instance FromJSON Package where parseJSON = withText "package" (parseName packageName)
instance ToJSONKey Package where toJSONKey = toJSONKeyText packageName
instance FromJSONKey Package where fromJSONKey = FromJSONKeyTextParser (parseName packageName)

instance ToJSON Law
instance FromJSON Law
instance ToJSON Example
instance FromJSON Example
instance ToJSON Documentation
instance FromJSON Documentation
instance ToJSON Comparison
instance FromJSON Comparison

instance ToJSON Instance where
  toJSON (Instance typ desc) = object ["type" .= typ, "description" .= desc]
instance FromJSON Instance where
  parseJSON = withObject "instance" $ \o -> Instance <$> o .: "type" <*> o .: "description"

tagged :: Options
tagged = defaultOptions
  { constructorTagModifier = map toLower
  , sumEncoding = TaggedObject "kind" "contents"
  }

instance ToJSON Basis where toJSON = genericToJSON tagged
instance FromJSON Basis where parseJSON = genericParseJSON tagged
instance ToJSON Relationship where toJSON = genericToJSON tagged
instance FromJSON Relationship where parseJSON = genericParseJSON tagged

instance ToJSON Source where
  toJSON (BasedOn c) = object ["kind" .= String "class", "id" .= c]
  toJSON (Paper t u) = object ["kind" .= String "paper", "title" .= t, "url" .= u]
instance FromJSON Source where
  parseJSON = withObject "source" $ \o -> do
    kind <- o .: "kind" :: Parser Text
    case kind of
      "class" -> BasedOn <$> o .: "id"
      "paper" -> Paper <$> o .: "title" <*> o .: "url"
      _ -> fail "Unknown source kind"

-- The browser expects the documentation fields beside the discriminator.
instance ToJSON Concept where
  toJSON c = object (origin ++ fields)
    where
      origin = case c of
        Typeclass pkg m _ -> ["kind" .= String "class", "package" .= pkg, "module" .= m]
        Presentation src _ -> ["kind" .= String "presentation", "source" .= src]
      d = documentation c
      fields =
        [ "operations" .= operations d, "description" .= description d
        , "definition" .= definition d, "alternative" .= alternative d
        , "laws" .= laws d, "instances" .= instances d
        , "example" .= example d, "detail" .= detail d
        ]

instance FromJSON Concept where
  parseJSON v = withObject "concept" (\o -> do
    kind <- o .: "kind" :: Parser Text
    case kind of
      "class" -> Typeclass <$> o .: "package" <*> o .: "module" <*> parseJSON v
      "presentation" -> Presentation <$> o .: "source" <*> parseJSON v
      _ -> fail "Unknown concept kind") v

instance ToJSON Catalogue where
  toJSON c = object
    [ "schemaVersion" .= schemaVersion, "packages" .= packages c
    , "concepts" .= concepts c, "relationships" .= relationships c
    , "comparisons" .= comparisons c
    ]
  -- Encode maps in declaration order to keep sidebar links in the same order.
  toEncoding c = pairs
    (  "schemaVersion" .= schemaVersion <> "packages" .= packages c
    <> "concepts" .= concepts c <> "relationships" .= relationships c
    <> "comparisons" .= comparisons c
    )

instance FromJSON Catalogue where
  parseJSON = withObject "catalogue" $ \o -> do
    version <- o .: "schemaVersion"
    unless (version == schemaVersion) (fail "Unsupported catalogue schema version")
    entries <- o .: "concepts"
    let matches (Class _, Typeclass {}) = True
        matches (Form _, Presentation {}) = True
        matches _ = False
    unless (all matches (Map.toList entries)) (fail "Concept ID and kind disagree")
    Catalogue <$> o .: "packages" <*> pure entries <*> o .: "relationships" <*> o .: "comparisons"
