-- These codecs run once per export. Specialising the generic Aeson
-- machinery costs several seconds in each clean build.
{-# OPTIONS_GHC -O0 #-}
{-# LANGUAGE DeriveGeneric #-}
{-# LANGUAGE OverloadedStrings #-}

-- | Domain vocabulary and version 1 of the JSON interchange format.
module Functorium.Model
  ( Catalogue (..), schemaVersion
  , ClassId (..), PresentationId (..), ConceptId (..), conceptName
  , relatedClass, Atlas (..), Superclass (..)
  , Package (..), Concept (..), Source (..), Documentation, DocumentationFor (..)
  , Law (..), name, equation, identifiers, LawIdentifier (..), spelling, Instance (..), Example (..), Relationship (..), Basis (..), Comparison (..)
  ) where

import Control.Monad (unless)
import Data.Aeson
import Data.Aeson.Types (Parser)
import Data.Char (toLower)
import Data.Map.Strict (Map)
import qualified Data.Map.Strict as Map
import Data.Maybe (listToMaybe)
import Data.Text (Text)
import Functorium.Evidence (providers)
import Functorium.Identifiers
import Functorium.Operations (Operation, operationTerm)
import GHC.Generics (Generic)

-- | Primary graph destination for the binary operation.
relatedClass :: Operation -> Maybe ClassId
relatedClass = listToMaybe . providers . operationTerm

data Concept
  = Typeclass { package :: Package, moduleName :: Text, documentation :: Documentation }
  | Presentation { source :: Source, documentation :: Documentation }
  deriving (Eq, Show)

-- | Provenance of a presentation, either a class or a published paper.
data Source = BasedOn ClassId | Paper { title :: Text, url :: Text }
  deriving (Eq, Show)

-- | Teaching material shared by classes and presentations.
type Documentation = DocumentationFor Law

data DocumentationFor law = Documentation
  { operations :: [Text]
  , description :: Text
  , definition :: Text
  , alternative :: Text
  , laws :: [law]
  , instances :: [Instance]
  , example :: Example
  , detail :: Text
  } deriving (Eq, Show, Generic)

-- | Only a declared inverse supplies evidence to the atlas. An ordinary
-- equation can have exactly the same spelling and references.
data Law = Equation Text Text [LawIdentifier]
         | LeftInverse Text LawIdentifier LawIdentifier
  deriving (Eq, Show)

name :: Law -> Text
name (Equation label _ _) = label
name (LeftInverse label _ _) = label

equation :: Law -> Text
equation (Equation _ body _) = body
equation (LeftInverse _ f g) = spelling f <> " . " <> spelling g <> " = id"

identifiers :: Law -> [LawIdentifier]
identifiers (Equation _ _ refs) = refs
identifiers (LeftInverse _ f g) = [f, Builtin ".", g, Builtin "id"]

spelling :: LawIdentifier -> Text
spelling (MethodRef _ n) = n
spelling (MethodAlias alias _ _) = alias
spelling (PresentationRef _ n) = n
spelling (Builtin n) = n

data LawIdentifier = MethodRef ClassId Text | MethodAlias Text ClassId Text
                   | PresentationRef ClassId Text | Builtin Text
  deriving (Eq, Show)

instance ToJSON LawIdentifier where
  toJSON (MethodRef cls n) = object ["kind" .= String "method","class" .= cls,"name" .= n]
  toJSON (MethodAlias alias cls n) =
    object ["kind" .= String "method","class" .= cls,"name" .= n,"alias" .= alias]
  toJSON (PresentationRef cls n) = object ["kind" .= String "presentation","class" .= cls,"name" .= n]
  toJSON (Builtin n) = object ["kind" .= String "builtin","name" .= n]

instance FromJSON LawIdentifier where
  parseJSON = withObject "law identifier" $ \o -> do
    k <- o .: "kind" :: Parser Text
    case k of
      "method" -> do
        alias <- o .:? "alias"
        maybe MethodRef MethodAlias alias <$> o .: "class" <*> o .: "name"
      "presentation" -> PresentationRef <$> o .: "class" <*> o .: "name"
      "builtin" -> Builtin <$> o .: "name"
      _ -> fail "Unknown law identifier kind"
-- | A concrete type and an explanation of its behavior.
data Instance = Instance { instanceType :: Text, instanceDescription :: Text } deriving (Eq, Show)
-- | A GHCi example with the imports it needs.
data Example = Example { code :: Text, imports :: Text } deriving (Eq, Show, Generic)

-- | A direct GHC constraint lives only in the atlas.
data Superclass = Superclass
  { superclass :: ClassId, subclass :: ClassId, constraint :: Text
  , binders :: [Text], arguments :: [Text], classParent :: Bool }
  deriving (Eq, Show, Generic)

-- | Authored links between concepts.
data Relationship
  = Equivalence { classId :: ClassId, presentationId :: PresentationId, assumptions :: Text }
  | Conceptual { basis :: Basis, from :: ConceptId, to :: ConceptId, reason :: Text }
  deriving (Eq, Show, Generic)

-- | The reason for a conceptual link, independent of any constraint.
data Basis = Extension | Analogy deriving (Eq, Show, Generic)
-- | A short explanation of how two concepts differ or correspond.
data Comparison = Comparison { left :: ConceptId, right :: ConceptId, text :: Text }
  deriving (Eq, Show, Generic)

-- | Keep the hierarchy typed for Haskell clients of the decoded catalogue.
data Atlas = Atlas
  { atlasSuperclasses :: [Superclass]
  , atlasOperations :: [Value]
  , atlasProvisions :: [Value]
  , atlasDerivedCoverage :: Text
  , atlasSlices :: [Value]
  , atlasPairs :: Value
  , atlasInteractions :: Value
  , atlasStatuses :: Map Text Text
  , atlasMissingComparison :: Text
  , atlasRoundTripCases :: Value
  , atlasDisagreements :: Value
  } deriving (Eq, Show, Generic)

atlasOptions :: Options
atlasOptions = defaultOptions { fieldLabelModifier = lowerFirst . drop (length ("atlas" :: String)) }
  where
    lowerFirst (x:xs) = toLower x : xs
    lowerFirst [] = []

instance ToJSON Atlas where toJSON = genericToJSON atlasOptions
instance FromJSON Atlas where parseJSON = genericParseJSON atlasOptions

-- | A complete version 1 catalogue. The maps are indexed by stable IDs.
data Catalogue = Catalogue
  { packages :: Map Package Text
  , concepts :: Map ConceptId Concept
  , relationships :: [Relationship]
  , comparisons :: [Comparison]
  , atlas :: Atlas
  } deriving (Eq, Show)

-- | The schema accepted and emitted by the Aeson instances.
schemaVersion :: Int
schemaVersion = 1

instance ToJSON Law where
  toJSON law = object $
    ["name" .= name law, "equation" .= equation law, "identifiers" .= identifiers law] ++
    case law of
      Equation {} -> []
      LeftInverse {} -> ["kind" .= String "leftInverse"]

instance FromJSON Law where
  parseJSON = withObject "law" $ \o -> do
    label <- o .: "name"
    body <- o .: "equation"
    refs <- o .: "identifiers"
    kind <- o .:? "kind" :: Parser (Maybe Text)
    case (kind,refs) of
      (Nothing,_) -> pure (Equation label body refs)
      (Just "leftInverse",[f,Builtin ".",g,Builtin "id"]) -> do
        let law = LeftInverse label f g
        unless (equation law == body) (fail "Inconsistent left inverse")
        pure law
      _ -> fail "Invalid law declaration"

instance ToJSON Example
instance FromJSON Example
instance ToJSON a => ToJSON (DocumentationFor a)
instance FromJSON a => FromJSON (DocumentationFor a)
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
instance ToJSON Superclass where toJSON = genericToJSON tagged { tagSingleConstructors = True }
instance FromJSON Superclass where parseJSON = genericParseJSON tagged { tagSingleConstructors = True }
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
    , "comparisons" .= comparisons c, "atlas" .= atlas c
    ]
  -- Encode maps in declaration order to keep sidebar links in the same order.
  toEncoding c = pairs
    (  "schemaVersion" .= schemaVersion <> "packages" .= packages c
    <> "concepts" .= concepts c <> "relationships" .= relationships c
    <> "comparisons" .= comparisons c <> "atlas" .= atlas c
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
    Catalogue <$> o .: "packages" <*> pure entries <*> o .: "relationships" <*> o .: "comparisons" <*> o .: "atlas"
