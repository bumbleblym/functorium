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
  , module Functorium.Law
  , Instance (..), Example (..), Relationship (..), Basis (..), Comparison (..)
  ) where

import Control.Monad (unless)
import Data.Aeson
import Data.Aeson.Types (Parser)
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
import Functorium.Laws (formOwner, transformationOwner)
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

-- | A complete version 1 catalogue. The maps are indexed by stable IDs.
data Catalogue = Catalogue
  { packages :: Map Package Text
  , lawSources :: Map ConceptId LawSource
  , lawSets :: [LawSet]
  , lawRecord :: LawRecord
  , lawCases :: [LawCase]
  , lawCredits :: Map Text (Map Text Status)
  , concepts :: Map ConceptId Concept
  , relationships :: [Relationship]
  , comparisons :: [Comparison]
  , atlas :: Atlas
  } deriving (Eq, Show)

-- | The schema accepted and emitted by the Aeson instances.
schemaVersion :: Int
schemaVersion = 1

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
  toJSON (PaperSource c at) = object ["kind" .= String "paper", "citation" .= c, "location" .= at]
instance FromJSON Source where
  parseJSON = withObject "source" $ \o -> do
    tagName <- o .: "kind" :: Parser Text
    case tagName of
      "class" -> BasedOn <$> o .: "id"
      "paper" -> do
        unless (length o == 3) (fail "Expected a citation and location")
        PaperSource <$> o .: "citation" <*> o .: "location"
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
    tagName <- o .: "kind" :: Parser Text
    case tagName of
      "class" -> Typeclass <$> o .: "package" <*> o .: "module" <*> parseJSON v
      "presentation" -> Presentation <$> o .: "source" <*> parseJSON v
      _ -> fail "Unknown concept kind") v

instance ToJSON Catalogue where
  toJSON c = object
    [ "schemaVersion" .= schemaVersion, "packages" .= packages c
    , "lawSources" .= lawSources c, "lawRecord" .= lawRecord c, "lawCases" .= lawCases c, "lawCredits" .= lawCredits c
    , "lawSets" .= lawSets c, "concepts" .= concepts c, "relationships" .= relationships c
    , "comparisons" .= comparisons c, "atlas" .= atlas c
    ]
  -- Encode maps in declaration order to keep sidebar links in the same order.
  toEncoding c = pairs
    (  "schemaVersion" .= schemaVersion <> "packages" .= packages c
    <> "lawSources" .= lawSources c <> "lawRecord" .= lawRecord c <> "lawCases" .= lawCases c <> "lawCredits" .= lawCredits c
    <> "lawSets" .= lawSets c <> "concepts" .= concepts c <> "relationships" .= relationships c
    <> "comparisons" .= comparisons c <> "atlas" .= atlas c
    )

instance FromJSON Catalogue where
  parseJSON = withObject "catalogue" $ \o -> do
    version <- o .: "schemaVersion"
    unless (version == schemaVersion) (fail "Unsupported catalogue schema version")
    versions <- o .: "packages"
    unless (versions == Map.fromList packageVersions) (fail "Package versions differ from the current reading")
    sources <- o .: "lawSources"
    record <- o .: "lawRecord"
    observations <- o .: "lawCases"
    unless (observations == Book.lawCases) (fail "Changed instance evidence")
    credits <- o .: "lawCredits"
    unless (Map.keysSet credits == Set.fromList (map (conceptName . Form) [minBound..maxBound] ++
            map (Text.pack . show) ([minBound..maxBound] :: [LawSetId]))) (fail "Missing law owner")
    let repaired = Set.fromList [owner | LawReading _ es <- lawReadings record, e <- es,
          Just Erratum{} <- [docCorrection e], Written (LawRef owner _) <- [docDisposition e]]
        original (Own Corrected _) = False
        original _ = True
        validSource (Form _) _ = False
        validSource (Class c) src =
          not (Text.null (Text.strip (passage src))) &&
          not (Map.null (status src)) && status src == status (Book.classSource c) &&
          ((all original (status src) && Set.notMember c repaired) ||
            any (not . Text.null . Text.strip) (notes src))
    -- Reject stale or incomplete metadata before decoding all law trees,
    -- reference spans and instance descriptions.
    unless (Map.keys sources == map Class [minBound..maxBound] &&
            and (Map.mapWithKey validSource sources)) (fail "Invalid class law source")
    items <- o .: "concepts"
    let matches (Class _, Typeclass {}) = True
        matches (Form _, Presentation {}) = True
        matches _ = False
    let reviewed f = nub
          [PaperSource (citation d) at | d <- documents record, kind d == Paper,
            (at,ps) <- entries d, e <- flatten (toList ps), Written (LawRef _ (PresentationLaw g _)) <- [docDisposition e], f == g]
    unless (and [case (src,reviewed f) of
                   (BasedOn _,[]) -> True
                   (_,sourcesForForm) -> [src] == sourcesForForm
                | (Form f,Presentation src _) <- Map.toList items]) (fail "Unreviewed paper")
    unless (all matches (Map.toList items)) (fail "Concept ID and kind disagree")
    let checked = either (fail . Text.unpack) pure
    sets <- o .: "lawSets" >>= checked . validateLawSets
    mapM_ (checked . uniqueLaws . laws . documentation) items
    let classes = Map.filter isClass items
        isClass Typeclass{} = True
        isClass Presentation{} = False
        covered (Form _) _ = False
        covered k@(Class c) src = let entry = classes Map.! k
                                      ls = laws (documentation entry)
                                  in moduleName entry == classModule (declaration c) &&
                                     package entry == classPackage (declaration c) &&
                                     methodCoverage c (concatMap identifiers ls) (lawless src) == Right () &&
                                     Map.keysSet (status src) == Set.fromList (map name ls)
    unless (Map.keysSet classes == Map.keysSet sources &&
            and (Map.mapWithKey covered sources)) (fail "Incomplete class law sources")
    let extra =
          [(conceptName (Form f),formOwner f,PresentationLaw f,laws (documentation e))
          | (Form f,e) <- Map.toList items] ++
          [(Text.pack (show k),transformationOwner k,TransformationLaw k,toList (conditions s))
          | s <- sets, let k = lawSetId s]
        rows c qualify labels ls =
          [(LawRef c (qualify (name l)), labels Map.! name l, equation l) | l <- ls]
    unless (credits == Book.supplementary && Map.fromList [(k,Set.fromList (map name ls)) | (k,_,_,ls) <- extra] == fmap Map.keysSet credits)
      (fail "Incomplete supplementary law credits")
    checked $ validateReadings record $ concat $
      [rows c ClassLaw (status src) (laws (documentation (classes Map.! k))) | (k@(Class c),src) <- Map.toList sources] ++
      [rows c qualify (credits Map.! k) ls | (k,c,qualify,ls) <- extra]
    let known test = case caseLaw test of
          LawRef c (ClassLaw label) ->
            let k = Class c
                matchesHead i = last (Text.splitOn " => " (instanceType i)) == caseInstance test
            in Map.member label (status (sources Map.! k)) &&
               length (filter matchesHead (instances (documentation (classes Map.! k)))) == 1
          _ -> False
        casesFor r = filter ((==r) . caseLaw) observations
        supported r s = let outcomes = [caseOutcome t | t <- casesFor r] in case s of
          Refuted -> Differs `elem` outcomes
          Convention -> Differs `elem` outcomes && Agrees `elem` outcomes
          _ -> True
    unless (all known observations && and
      [supported (LawRef c (ClassLaw n)) s | (Class c,src) <- Map.toList sources, (n,s) <- Map.toList (status src)])
      (fail "Unattributed law observation or missing counterexample")
    Catalogue versions sources sets record observations credits items <$> o .: "relationships" <*> o .: "comparisons" <*> o .: "atlas"
