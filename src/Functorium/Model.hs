-- These codecs run once per export. Specialising the generic Aeson
-- machinery costs several seconds in each clean build.
{-# OPTIONS_GHC -O0 -fno-ignore-interface-pragmas #-}
{-# LANGUAGE DeriveGeneric #-}
{-# LANGUAGE OverloadedStrings #-}

-- | Domain vocabulary and version 13 of the JSON interchange format.
module Functorium.Model
  ( Archive (..), Catalogue (..), checkBuild, checkedExport, headComparisons, lawAssessment, hierarchy
  , ClassId (..), PresentationId (..), ConceptId (..), conceptName, conceptKey, packageName
  , publication, catalogueJSON, Atlas, AtlasFor (..), Superclass (..), contextReport, lawBook, verdicts, Verdict
  , Package (..), Concept (..), Source (..), Documentation, DocumentationFor (..)
  , module Functorium.Law
  , Instance (..), Example (..), Relationship (..), Basis (..), Comparison (..)
  ) where

import qualified Functorium.Atlas.Types as A
import Functorium.Inputs (Inputs(..))
import Functorium.Universe (localIds)
import Control.Monad (unless, forM_)
import Data.Aeson
import qualified Data.ByteString.Lazy as BL
import qualified Functorium.Findings as Research
import qualified Functorium.Hierarchy as H
import Data.Foldable (toList)
import Data.List (nub)
import qualified Data.Set as Set
import Data.Char (toLower, isHexDigit)
import Data.Map.Strict (Map)
import qualified Data.Map.Strict as Map
import Data.Text (Text)
import qualified Data.Text as Text
import Functorium.Declarations (packageVersions)
import qualified Functorium.ProposalEvidence as P
import qualified Functorium.Contexts as Contexts
import qualified Functorium.InstanceAudit as Audit
import Functorium.Identifiers
import Functorium.Law
import Functorium.LawExchange (Exchange, Language, genericHeads, pairParametersOf, setContext, localLanguage, encodeBook, readBook)
import qualified Functorium.Laws as Book
import qualified Functorium.Parallel as Parallel
import GHC.Generics (Generic)

data Concept
  = Typeclass { package :: Package, moduleName :: Text, occurrence :: Text, classAnchor :: Text
              , inferredBinders :: [Text], documentation :: Documentation }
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
data Instance = Instance { instanceType :: Text, instanceDescription :: Text }
              | DeclaredInstance { instanceKey :: [Text], instanceType :: Text, instanceDescription :: Text }
  deriving (Eq, Show)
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
type Atlas = AtlasFor Superclass [A.Row]

data AtlasFor edge rows = Atlas
  { atlasSuperclasses :: [edge]
  , atlasNamedHeads :: Map Text Value
  , atlasCounterexampleHeads :: [([Text],[Text])]
  , atlasOperations :: [A.Node]
  , atlasProvisions :: [A.Provision]
  , atlasDerivedCoverage :: Text
  , atlasSlices :: [A.Slice rows]
  , atlasPairs :: [A.Flip]
  , atlasInteractions :: [A.Interaction]
  , atlasRoundTripCases :: Value
  , atlasContextGaps :: [Value]
  , atlasParallel :: Parallel.Report
  } deriving (Eq, Show, Generic)

contextReport :: [Observation] -> [Superclass] -> [Relationship] -> [Value]
contextReport cases supers links =
  [object (["head" .= k, "from" .= a, "to" .= b, "fromIndex" .= i, "toIndex" .= j] ++
           either (\r -> ["notCompared" .= r]) (\xs -> ["missing" .= xs]) result ++
           ["evidence" .= map (support a b) models | not (null models)])
  | Contexts.Gap k (a,i) (b,j) result models <- Contexts.contextGaps trials edges]
  where
    trials = [c | (c,_,_) <- P.contextModels]
    edges = [(superclass s,subclass s) | s <- supers] ++
            [(a,b) | Conceptual _ (Class a) (Class b) _ <- links]
    support a b m =
      let key = H.requirement (conceptName (Class a)) (conceptName (Class b))
          ident = modelId key m
      in case [t | t <- cases, caseSupport t == ident, caseSubject t == ProposalSubject key] of
           [t] | caseOutcome t == Differs -> ident
           _ -> error ("Missing separator counterexample: " ++ show ident)

atlasOptions :: Options
atlasOptions = defaultOptions { fieldLabelModifier = lowerFirst . drop (length ("atlas" :: String)) }
  where
    lowerFirst (x:xs) = toLower x : xs
    lowerFirst [] = []

instance (ToJSON edge, ToJSON rows) => ToJSON (AtlasFor edge rows) where toJSON = genericToJSON atlasOptions
instance (FromJSON edge, FromJSON rows) => FromJSON (AtlasFor edge rows) where parseJSON = genericParseJSON atlasOptions

-- | The four files shipped together by the publisher. The digest covers
-- the original bytes, including the exact spelling of each file.
data Archive = Archive
  { archiveCatalogue :: Text, archiveOperations :: Text
  , archiveGuide :: Text, archiveComparisons :: Text }
  deriving (Eq, Show, Generic)

archiveOptions :: Options
archiveOptions = defaultOptions { rejectUnknownFields = True, fieldLabelModifier = filename }
  where
    filename field = case drop (length ("archive" :: String)) field of
      h:t -> toLower h : t ++ ".json"
      [] -> error "Missing archive field name"

instance ToJSON Archive where toJSON = genericToJSON archiveOptions
instance FromJSON Archive where parseJSON = genericParseJSON archiveOptions

-- | A complete catalogue. The maps are indexed by stable IDs.
data Catalogue = Catalogue
  { nixpkgs :: Text
  , packages :: Map Package Text
  , language :: Language
  , lawSources :: Map ConceptId LawSource
  , lawSets :: [LawSet]
  , lawRecord :: LawRecord
  , lawCases :: [Observation]
  , trialCoverage :: Map LawRef [([Text],Int,Maybe Text)]
  , concepts :: Map ConceptId Concept
  , relationships :: [Relationship]
  , comparisons :: [Comparison]
  , proposalEvidence :: H.Evidence
  , findings :: Research.Publication
  , atlas :: Atlas
  } deriving (Eq, Show)

instance ToJSON Example
instance FromJSON Example
instance ToJSON a => ToJSON (DocumentationFor a)
instance FromJSON a => FromJSON (DocumentationFor a)
instance ToJSON Comparison
instance FromJSON Comparison

instance ToJSON Instance where
  toJSON (DeclaredInstance k typ desc) = object ["key" .= k,"type" .= typ,"description" .= desc]
  toJSON (Instance typ desc) = object ["type" .= typ, "description" .= desc]
instance FromJSON Instance where
  parseJSON = withObject "instance" $ \o -> do
    key <- o .:? "key"
    maybe Instance DeclaredInstance key <$> o .: "type" <*> o .: "description"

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
publication record f = creditFor record (Book.formOwner f) f

creditFor :: LawRecord -> ClassId -> PresentationId -> Source
creditFor record owner f = case nub
  [PaperSource c at | (LawRef (PresentationOwner g) _,ls) <- Map.toList (lawLocations record), g == f,
                      Publication c at <- Set.toList ls] of
    [] -> BasedOn owner
    [src] -> src
    _ -> error ("Ambiguous presentation source for " ++ show f)

-- Only teaching material belongs to the concept. Class provenance,
-- presentation references and the laws themselves have other owners.
-- A public anchor can keep its historic spelling through a change to
-- the identifier convention. Neither is the occurrence under the module.
type ClassMaterial = Documentation -> (Value,Value)

complete :: ClassMaterial
complete d = (toJSON (definition d),toJSON (instances d))

teaching :: ClassMaterial -> ConceptId -> Concept -> (Text,Value)
teaching material ident c = (conceptKey ident,object $
  [ "anchor" .= anchor, "kind" .= String (case c of Typeclass{} -> "class"; Presentation{} -> "presentation")
  , "operations" .= operations d, "description" .= description d
  , "definition" .= declaration, "alternative" .= alternative d
  , "instances" .= examples, "example" .= example d, "detail" .= detail d ] ++ metadata)
  where
    d = documentation c
    (declaration,examples) = case c of
      Typeclass{} -> material d
      Presentation{} -> complete d
    (anchor,metadata) = case c of
      Typeclass {occurrence=occ,classAnchor=k,inferredBinders=bs} ->
        (k,["occurrence" .= occ,"inferredBinders" .= bs])
      Presentation{} -> (conceptName ident,[])

-- Check against the running compiler only when producing this release.
-- A reader may have different package versions, declarations and laws.
-- The absence of a separating declaration is weaker than entailment.
-- Retain only nonempty comparisons of the same head, including arguments.
headComparisons :: Catalogue -> Map Text Int
headComparisons c = Map.fromList
  [("heads/" <> conceptName (Class a) <> "/" <> conceptName (Class b), Set.size xs)
  | e <- atlasSuperclasses (atlas c), classParent e, let a = superclass e; b = subclass e,
    Just xs <- [Map.lookup (Class a) keys], Just ys <- [Map.lookup (Class b) keys],
    not (Set.null xs), xs `Set.isSubsetOf` ys]
  where keys = Map.map (\x -> Set.fromList [k | DeclaredInstance k _ _ <- instances (documentation x)]) (concepts c)

checkBuild :: Inputs -> Catalogue -> Either Text ()
checkBuild inputs = fmap (const ()) . checkedExport inputs

-- | Return the exact bytes accepted by the public reader. Comparing its
-- reconstruction also checks attributes projected out of the wire format.
checkedExport :: Inputs -> Catalogue -> Either Text BL.ByteString
checkedExport inputs c = do
  let (record,cases) = inputBook inputs
  -- Check the edges against the terms themselves, independently of
  -- grouping, adapters and the per-method reverse index.
  let parallel = atlasParallel (atlas c)
      published = Parallel.reportSlots parallel
      bookTerms = catalogueTerms c
      uses r = [conceptName (Class cls) <> "." <> n | Just t <- [Map.lookup r bookTerms], MethodRef cls n <- toList t]
  unless (published == Parallel.slots record && not (Map.null published)) (Left "Changed operation slots")
  forM_ (Parallel.reportMixed parallel) $ \(Parallel.Mixed a b refs) ->
    unless (a /= b && not (null refs) && all (\r -> all (`elem` uses r) [a,b]) refs)
      (Left ("Unsupported method link " <> a <> " / " <> b))

  unless (atlasContextGaps (atlas c) == contextReport cases (atlasSuperclasses (atlas c)) (relationships c)) (Left "Changed context comparisons")
  unless (proposalEvidence c == inputHierarchy inputs) (Left "Changed hierarchy evidence")
  unless (nixpkgs c == inputRevision inputs) (Left "Unexpected nixpkgs revision")
  unless (packages c == Map.fromList packageVersions) (Left "Unexpected package versions")
  let instanceId (DeclaredInstance key _ _) = Just key
      instanceId _ = Nothing
  Audit.checkInventory Audit.exclusions $ \cls -> do
    entry <- Map.lookup (Class cls) (concepts c)
    traverse instanceId (instances (documentation entry))
  unless (language c == localLanguage Book.book) (Left "Unexpected vocabulary")
  unless (trialCoverage c == Map.fromListWith (flip (++)) [(r,[(h,n,failure)]) | (r,h,n,failure) <- Book.probeCoverage])
    (Left "Changed generated coverage")
  unless (lawCases c == cases && lawRecord c == record) (Left "Changed evidence")
  unless (lawSources c == Map.fromList [(Class k,Book.articleSource record k) | k <- localIds])
    (Left "Changed article")
  let declared (ClassOwner k) = laws . documentation <$> Map.lookup (Class k) (concepts c)
      declared (PresentationOwner k) = laws . documentation <$> Map.lookup (Form k) (concepts c)
      declared (SetOwner k) = lookup k [(lawSetId s,toList (conditions s)) | s <- lawSets c]
  unless (all (\(owner,_,ls) -> declared owner == Just ls) Book.book) (Left "Changed typed laws")
  validateReadings (lawRecord c) [(LawRef owner (name l),equation l) | (owner,_,ls) <- Book.book, l <- ls]
  graph <- hierarchy c
  let roles = Map.keysSet (H.assessments graph)
      names = Set.fromList ([conceptName (Class k) | Class k <- Map.keys (concepts c)] ++
               [n | k <- Set.toList roles,prefix <- ["class/","slot/"], Just n <- [Text.stripPrefix prefix k]])
      owner (ClassOwner k) = conceptName (Class k)
      owner (PresentationOwner k) = conceptName (Form k)
      owner (SetOwner k) = Text.pack (show k)
      claims = Set.unions [roles, Map.keysSet (headComparisons c),
               Set.fromList ["class/" <> conceptName (Class k) | Class k <- Map.keys (concepts c)],
               Set.fromList ["edge/" <> conceptName (Class (superclass e)) <> "/" <> conceptName (Class (subclass e))
                            | e <- atlasSuperclasses (atlas c), classParent e],
               Set.fromList ["law/" <> owner o <> "/" <> n | LawRef o n <- Map.keys bookTerms],
               Set.fromList ["explains/" <> conceptName k | (k,article) <- Map.toList (lawSources c),
                             not (null (notes article))],
               Set.fromList ["method/" <> conceptName (Class cls) <> "." <> n
                            | (Class cls,x) <- Map.toList (concepts c), n <- operations (documentation x)]]
  Research.audit (inputResearch inputs) (headComparisons c) names claims (findings c)
  let bytes = encode c
  -- The decoder also checks the hierarchy against its stored projection.
  decoded <- either (Left . Text.pack) Right (eitherDecode bytes)
  unless (decoded == c) (Left "Catalogue changed during the JSON round trip")
  unless (encode decoded == bytes) (Left "Catalogue encoding changed during the JSON round trip")
  pure bytes

lawAssessment :: Catalogue -> Either Text (Map LawRef Decision)
lawAssessment c = decisions (catalogueTerms c) (lawRecord c) (lawCases c)

lawGroups :: Catalogue -> Map Owner [Law]
lawGroups c = Map.fromList $
  [(who k,laws (documentation entry)) | (k,entry) <- Map.toList (concepts c)] ++
  [(SetOwner (lawSetId set),toList (conditions set)) | set <- lawSets c]
  where
    who (Class k) = ClassOwner k
    who (Form f) = PresentationOwner f

catalogueTerms :: Catalogue -> Map LawRef Law
catalogueTerms = termIndex . Map.toList . lawGroups

-- A compact UI projection outside the normalised law index. No
-- consumer needs to reconstruct an instance head from display text.
type Verdict = (LawRef,ScopeRule,[[Text]],Level,[([Text],Level,Finding)])

verdicts :: Language -> Map LawRef Decision -> [Verdict]
verdicts lang ds =
  [(r,obligation d,violations d,defaultLevel d,[(h,l,grade r h f) | (h,(l,f)) <- Map.toAscList (carrierLevels d)])
  | (r,d) <- Map.toAscList ds]
  where
    covered = genericHeads lang
    grade r h SampleOnly | (r,h) `Set.member` covered = GenericAgreement
    grade _ _ f = f

hierarchy :: Catalogue -> Either Text H.Projection
hierarchy c = do
  let index = atlas c
      -- A newer publication knows its own anchors. The local display
      -- vocabulary cannot select a prefix for an unknown dictionary.
      anchors = Map.fromList [(k,a) | (Class k,Typeclass {classAnchor=a}) <- Map.toList (concepts c)]
      label k = Map.findWithDefault (conceptKey (Class k)) k anchors
      parents = [(label (superclass e),label (subclass e),arguments e)
                | e <- atlasSuperclasses index, classParent e]
      methods = atlasProvisions index
      method p = (A.provisionClass p,A.provisionWitness p)
      evidence = proposalEvidence c
  unless (Map.keysSet (H.parameters evidence) ==
          Set.fromList (Map.elems anchors)) (Left "Incomplete hierarchy")
  H.project (pairParametersOf (language c)) evidence (lawCases c) (lawRecord c) (catalogueTerms c)
    (Map.fromList [(method p,A.provisionOperation p) | p <- methods])
    (Map.fromList [(method p,A.provisionTerm p) | p <- methods, A.provisionBasis p == A.Declared])
    (map A.nodeId (atlasOperations index)) parents

lawBook :: Catalogue -> Exchange
lawBook c = encodeBook (language c) (lawSources c) (lawRecord c) (lawCases c) (trialCoverage c) (lawGroups c)

instance ToJSON Catalogue where
  toJSON = catalogueJSON complete toJSON

-- | One encoder for the complete publication and its semantic fingerprint.
-- Only the compiler-dependent parts have alternate representations.
catalogueJSON :: ClassMaterial -> (Atlas -> Value) -> Catalogue -> Value
catalogueJSON material renderAtlas c = object
    [ "nixpkgs" .= nixpkgs c, "packages" .= packages c
    , "hierarchy" .= object ["evidence" .= proposalEvidence c, "projection" .= either (const Null) toJSON (hierarchy c)]
    , "lawAssessment" .= either (const Null) (toJSON . verdicts (language c)) (lawAssessment c)
    , "lawBook" .= lawBook c
    , "concepts" .= Map.fromList (map (uncurry (teaching material)) (Map.toList (concepts c))), "relationships" .= relationships c
    , "comparisons" .= comparisons c, "findings" .= findings c, "atlas" .= renderAtlas (atlas c) ]

instance FromJSON Catalogue where
  parseJSON = withObject "catalogue" $ \o -> do
    unless (length o == 10) (fail "Unexpected catalogue fields")
    rev <- o .: "nixpkgs"
    unless (Text.length rev == 40 && Text.all isHexDigit rev) (fail "Invalid package set revision")
    versions <- o .: "packages"
    (lang,sources,record,cases,checked,groups,sets) <- o .: "lawBook" >>= readBook versions
    let ids = [Class k | ClassOwner k <- Map.keys groups] ++ [Form f | PresentationOwner f <- Map.keys groups]
        names = Map.fromList [(conceptKey k,k) | k <- ids]
        resolve n = maybe (fail "Unknown concept link") pure (Map.lookup n names)
        target = resolve . conceptKey
        edge e@(Equivalence c f _)
          | Class c `elem` ids && Form f `elem` ids = pure e
          | otherwise = fail "Dangling equivalence"
        edge (Conceptual basis' x y why) = Conceptual basis' <$> target x <*> target y <*> pure why
        comparison (Comparison x y t) = Comparison <$> target x <*> target y <*> pure t
    unless (Map.size names == length ids) (fail "Ambiguous concept identity")
    edges <- o .: "relationships" >>= traverse edge
    let declared = Map.fromList [(clsName c,(pkgName p,modName m)) | p <- recordPackages record,
                                  m <- pkgModules p, c <- modClasses m]
        get who = maybe (fail "Missing law owner") pure (Map.lookup who groups)
        project key = withObject "teaching material" $ \item -> do
          let fill ls = Documentation <$> item .: "operations" <*> item .: "description"
                         <*> item .: "definition" <*> item .: "alternative" <*> pure ls
                         <*> item .: "instances" <*> item .: "example" <*> item .: "detail"
          tag <- item .: "kind"
          unless (length item == (if tag == ("class" :: Text) then 11 else 9)) (fail "Unexpected concept metadata")
          case (key,tag :: Text) of
            (Class k,"class") -> case Map.lookup k declared of
              Just (pkg,m) -> Typeclass pkg m <$> item .: "occurrence" <*> item .: "anchor" <*> item .: "inferredBinders" <*> (get (ClassOwner k) >>= fill)
              Nothing -> fail "Missing declaration"
            (Form f,"presentation") -> case [k | Equivalence k g _ <- edges, g == f] of
              [k] -> Presentation (creditFor record k f) <$> (get (PresentationOwner f) >>= fill)
              _ -> fail "Ambiguous presentation owner"
            _ -> fail "Concept ID and kind disagree"
    conceptRows <- o .: "concepts"
    items <- Map.fromList <$> traverse (\(key,v) -> do
      k <- resolve key
      entry <- project k v
      pure (k,entry)) (Map.toList conceptRows)
    unless (Map.size conceptRows == Map.size items && Map.keys items == ids && Map.keys versions == Map.keys (Map.fromList [(pkgName p,()) | p <- recordPackages record]))
      (fail "Incomplete hierarchy")
    let rows k = maybe [] (instances . documentation) (Map.lookup (Class k) items)
        context (ClassOwner k) = Just k
        context (PresentationOwner f) = lookup f [(g,k) | Equivalence k g _ <- edges]
        context (SetOwner s) = setContext lang s
        known r h = case context (lawOwner r) of
          Just k -> length [() | DeclaredInstance key _ _ <- rows k, key == h] == 1
          Nothing -> False
    let wellFormed k = let ks = [key | DeclaredInstance key _ _ <- rows k]
                       in all (portableAddress . instanceType) (rows k) &&
                          length ks == length (rows k) &&
                          all (\key -> not (null key) && all portableAddress key) ks
    unless (all wellFormed (Map.keys declared)) (fail "Missing instance head")
    unless (Map.keys sources == map Class (Map.keys declared)) (fail "Invalid law source")
    either (fail . Text.unpack) pure (validateArticles record [(c,s) | (Class c,s) <- Map.toList sources])
    let lawIndex = termIndex (Map.toList groups)
    assessed <- either (fail . Text.unpack) pure (validateEvidence lawIndex known record cases)
    let differences = Set.fromList [(r,caseInstance t,caseSupport t) | t <- cases,
                        LawSubject r <- [caseSubject t],caseOutcome t == Differs]
        probed (r,heads) = not (null heads) && length heads == Set.size (Set.fromList [h | (h,_,_) <- heads]) &&
                           all (\(h,n,failure) -> n > 0 && known r h &&
                              all (\w -> Set.member (r,h,w) differences) failure) heads &&
                           maybe False (any ((==lawName r) . name)) (Map.lookup (lawOwner r) groups)
    unless (all probed (Map.toList checked)) (fail "Invalid observation coverage")
    status <- o .: "lawAssessment"
    unless (status == toJSON (verdicts lang assessed)) (fail "Inconsistent law projection")
    h <- o .: "hierarchy"
    evidence <- h .: "evidence"
    c <- Catalogue rev versions lang sources sets record cases checked items edges <$> (o .: "comparisons" >>= traverse comparison) <*> pure evidence <*> o .: "findings" <*> o .: "atlas"
    unless (all (\e -> all (`Map.member` declared) [superclass e,subclass e]) (atlasSuperclasses (atlas c)))
      (fail "Missing superclass endpoint")
    let checkLink inst ref = unless (known ref inst && maybe False (any ((==lawName ref) . name))
                                     (Map.lookup (lawOwner ref) groups)) (fail "Unknown law or carrier in interaction")
    forM_ (atlasInteractions (atlas c)) $ \i -> do
      let inst = A.interactionInstance i
          links pair = [ref | A.RoundTrips s r <- toList pair, ref <- [s,r]]
          refs = A.interactionLaws i ++ links (A.interactionBinary i) ++ links (A.interactionUnit i)
      unless (refs == nub refs) (fail "Duplicate law in interaction")
      mapM_ (checkLink inst) refs
    expected <- either (fail . Text.unpack) pure (hierarchy c)
    actual <- h .: "projection"
    unless (actual == toJSON expected) (fail "Inconsistent hierarchy")
    pure c
