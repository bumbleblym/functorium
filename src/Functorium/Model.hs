-- These codecs run once per export. Specialising the generic Aeson
-- machinery costs several seconds in each clean build.
{-# OPTIONS_GHC -O0 #-}
{-# LANGUAGE DeriveGeneric #-}
{-# LANGUAGE OverloadedStrings #-}

-- | Domain vocabulary and version 2 of the JSON interchange format.
module Functorium.Model
  ( Catalogue (..), schemaVersion
  , ClassId (..), PresentationId (..), ConceptId (..), conceptName
  , publication, relatedClass, Atlas (..), Superclass (..)
  , Package (..), Concept (..), Source (..), Documentation, DocumentationFor (..)
  , module Functorium.Law
  , Instance (..), Example (..), Relationship (..), Basis (..), Comparison (..)
  ) where

import Control.Monad (unless)
import Data.Aeson
import Data.Foldable (toList)
import Data.List (nub)
import qualified Data.Set as Set
import Data.Char (toLower)
import Data.Map.Strict (Map)
import qualified Data.Map.Strict as Map
import Data.Maybe (listToMaybe)
import Data.Text (Text)
import qualified Data.Text as Text
import Functorium.Evidence (providers)
import Functorium.Declarations (classPackage, classModule, declaration, packageVersions)
import Functorium.Identifiers
import Functorium.Law
import Functorium.LawExchange (encodeBook, readBook)
import qualified Functorium.Laws as Book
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
data Source = BasedOn ClassId | PaperSource Citation DocumentLocation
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

-- | A complete version 2 catalogue. The maps are indexed by stable IDs.
data Catalogue = Catalogue
  { packages :: Map Package Text
  , lawSources :: Map ConceptId LawSource
  , lawSets :: [LawSet]
  , lawRecord :: LawRecord
  , lawCases :: [LawCase]
  , concepts :: Map ConceptId Concept
  , relationships :: [Relationship]
  , comparisons :: [Comparison]
  , atlas :: Atlas
  } deriving (Eq, Show)

-- | The schema accepted and emitted by the Aeson instances.
schemaVersion :: Int
schemaVersion = 2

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

-- Projection for the hierarchy. The work, location and class are already
-- determined by the law statements and the equivalence relation.
publication :: LawRecord -> PresentationId -> Source
publication record f = case nub
  [PaperSource c at | (LawRef (PresentationOwner g) _,ls) <- Map.toList (lawLocations record), g == f,
                      Publication c at <- Set.toList ls] of
    [] -> BasedOn (Book.formOwner f)
    [src] -> src
    _ -> error ("Ambiguous presentation source for " ++ show f)

-- Only teaching material belongs to the concept. Class provenance,
-- presentation references and the laws themselves have other owners.
teaching :: Concept -> Value
teaching c = object
  [ "kind" .= String (case c of Typeclass{} -> "class"; Presentation{} -> "presentation")
  , "operations" .= operations d, "description" .= description d
  , "definition" .= definition d, "alternative" .= alternative d
  , "instances" .= instances d, "example" .= example d, "detail" .= detail d ]
  where d = documentation c

instance ToJSON Catalogue where
  toJSON c = object
    [ "schemaVersion" .= schemaVersion, "packages" .= packages c
    , "lawBook" .= encodeBook (lawSources c) (lawRecord c) (lawCases c) groups
    , "concepts" .= fmap teaching (concepts c), "relationships" .= relationships c
    , "comparisons" .= comparisons c, "atlas" .= atlas c ]
    where
      who (Class k) = ClassOwner k
      who (Form f) = PresentationOwner f
      groups = Map.fromList $
        [(who k,laws (documentation entry)) | (k,entry) <- Map.toList (concepts c)] ++
        [(SetOwner (lawSetId set),toList (conditions set)) | set <- lawSets c]

instance FromJSON Catalogue where
  parseJSON = withObject "catalogue" $ \o -> do
    version <- o .: "schemaVersion"
    unless (version == schemaVersion && length o == 7) (fail "Unsupported catalogue schema")
    versions <- o .: "packages"
    unless (versions == Map.fromList packageVersions) (fail "Package versions differ from the current reading")
    (sources,record,cases,groups,sets) <- o .: "lawBook" >>= readBook versions
    edges <- o .: "relationships"
    let project key = withObject "teaching material" $ \item -> do
          let fill ls = Documentation <$> item .: "operations" <*> item .: "description"
                         <*> item .: "definition" <*> item .: "alternative" <*> pure ls
                         <*> item .: "instances" <*> item .: "example" <*> item .: "detail"
          tag <- item .: "kind"
          unless (length item == 8) (fail "Unexpected concept metadata")
          case (key,tag :: Text) of
            (Class k,"class") -> let d = declaration k in
              Typeclass (classPackage d) (classModule d) <$> fill (groups Map.! ClassOwner k)
            (Form f,"presentation") -> do
              unless ([k | Equivalence k g _ <- edges, g == f] == [Book.formOwner f])
                (fail "Ambiguous presentation owner")
              Presentation (publication record f) <$> fill (groups Map.! PresentationOwner f)
            _ -> fail "Concept ID and kind disagree"
    items <- o .: "concepts" >>= Map.traverseWithKey project
    unless (Map.keys items == map Class [minBound..maxBound] ++ map Form [minBound..maxBound])
      (fail "Incomplete hierarchy")
    let valid c src = src == Book.classSource c &&
          all (not . Text.null . Text.strip) (notes src) &&
          methodCoverage c (concatMap identifiers (groups Map.! ClassOwner c)) (lawless src) == Right ()
        known (LawRef (ClassOwner k) _) h =
          length [() | i <- instances (documentation (items Map.! Class k)),
                       last (Text.splitOn " => " (instanceType i)) == h] == 1
        known _ _ = False
    unless (Map.keys sources == map Class [minBound..maxBound] &&
            and [valid c src | (Class c,src) <- Map.toList sources]) (fail "Invalid law source")
    either (fail . Text.unpack) pure (validateArticles record [(c,s) | (Class c,s) <- Map.toList sources])
    either (fail . Text.unpack) pure (validateEvidence known record cases)
    Catalogue versions sources sets record cases items edges <$> o .: "comparisons" <*> o .: "atlas"
