-- The audit traverses the source tree once per edition. Keep the many generic codecs cheap to build.
{-# OPTIONS_GHC -O0 #-}
{-# LANGUAGE DeriveDataTypeable, DeriveTraversable, DeriveGeneric, OverloadedStrings #-}

-- | Independent evidence for the law book. Only the tree is stored. Class,
-- method and publication addresses are projections of its containment edges.
module Functorium.Law.Reading
  ( Owner (..), Attitude(..), Polarity(..), Extent(..), Precision(..), Wording (..), NamedHead (..), ScopeRule (..), Decision (..), Finding (..), decisions, atCarrier, mappingLevel, binds, editorialClaims, Pin (..), validateEvidence
  , Subject (..), Level (..), WitnessScope (Sampled,GenericProbe), Disposition(..), coverageGaps, provedTrial, checkInputs, Derivation (..), derives, exhaustive, assessHead, Outcome (..), Expectation (..), modelId, SlotTrial(..), validMeasurement, caseOutcome, Observation (..), LawRecord (..), Reading (..), Dated (..), IntroductionBasis (..), activeEntries, assemble, documents, recordPackages, PackageRecord (..)
  , ModuleDocs, ModuleF (..), ClassDocs, ClassF (..), OtherClass (..), ModuleName
  , Document, DocumentF (..), DocumentLocation (..), Citation (..), Link(Supplied), linkText, publicationLinks
  , Passage (..), EditorialStatement (..), Site (..), Review (..), renderHaddock, Reason (..), flatten, editorial, lawLocations, Target (..)
  , opts, presentFields, closedTag, validPin, validDate, validTime, namedKey, validateReview, pinKinds
  , Location (..), Origin (..), LawRef (..), ReadingItem (..), Proposal (..), Binding (..), Gap (..), Omission (..)
  , Documented (..), LawReading (..), Provenance (..), LawKind (..)
  , checkHistory, portableAddress, parseSetId, validatePortable, validateReadings, lawSections, lawReadings, location
  ) where

import Functorium.ProposalEvidence (Trial, checkInputs, counts, contrasts, domainValues)
import Text.Read (readMaybe)
import Functorium.Law.Haddock (renderHaddock)
import Control.Monad (unless, forM_)
import Data.Aeson
import Data.Aeson.Types (Parser)
import qualified Data.Aeson.KeyMap as KeyMap
import Data.Data (Data, dataTypeOf, dataTypeConstrs, showConstr)
import Data.Char (toLower, isDigit, isSpace, isHexDigit)
import Data.Foldable (toList)
import Data.Graph (SCC (..), stronglyConnComp)
import Data.List (nub, sort)
import Data.List.NonEmpty (NonEmpty (..))
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import Data.String (IsString(..))
import Data.Text (Text)
import qualified Data.Text as Text
import GHC.Generics (Generic)
import Functorium.Declarations (portableAddress, ClassDecl (..), headKey, declarations, methodLabel, packageVersions, sourceVersions)
import Functorium.Law.Syntax (LawSetId (..), LawF (premises, terms), Premise (Assuming), Term ((:@)))
import Functorium.Identifiers (ClassId, PresentationId, Package, packageName, parseName)

-- This tree is the interpreted projection. Each stored reading and its
-- re-export pins carry the edition actually reviewed.
-- A design date is a terminus ante quem. A repository date is the
-- author date of the linked first statement, even after a rename.
data IntroductionBasis = FirstCommit Text | DesignNotes deriving (Eq,Ord,Show,Generic)
instance ToJSON IntroductionBasis where toJSON = genericToJSON opts
instance FromJSON IntroductionBasis where parseJSON = closedShape (genericParseJSON opts)
data Dated p = Dated { obsDate :: Text, obsBasis :: Maybe IntroductionBasis, obsSupersedes :: Maybe Text, obsEntry :: p }
  deriving (Eq,Ord,Show,Generic,Functor,Foldable,Traversable)
instance ToJSON p => ToJSON (Dated p) where toJSON = genericToJSON (fields "obs")
instance FromJSON p => FromJSON (Dated p) where parseJSON = presentFields $ genericParseJSON (fields "obs")

data Reading p = ModuleReading Package Text (ModuleF p) | DocumentReading (DocumentF p)
               | LocalReading [Dated p]
  deriving (Eq,Show,Generic,Functor,Foldable,Traversable)
data LawRecord = LawRecord { recordReadings :: [Reading Passage], ourStatements :: [EditorialStatement]
                           , unread :: [(Text,Pin)], slotRuns :: Map.Map Text (Map.Map Text SlotTrial) }
  deriving (Eq,Show,Generic)
data PackageRecord = PackageRecord { pkgName :: Package, pkgVersion :: Text, pkgModules :: [ModuleDocs] }
  deriving (Eq,Show,Generic)
assemble :: [PackageRecord] -> [Document] -> [EditorialStatement] -> [(Text,Pin)] -> LawRecord
assemble packages ds own waiting = LawRecord
  ([ModuleReading p v m | PackageRecord p v ms <- packages, m <- ms] ++ map DocumentReading ds) own waiting Map.empty

recordPackages :: LawRecord -> [PackageRecord]
recordPackages r =
  [PackageRecord p v [m | ModuleReading k w m <- rs, (k,w) == (p,v)] |
    (p,v) <- nub [(k,w) | ModuleReading k w _ <- rs]]
  where rs = recordReadings r

documents :: LawRecord -> [Document]
documents record = [d | DocumentReading d <- recordReadings record]

type ModuleName = Text
type ModuleDocs = ModuleF Passage
type ClassDocs = ClassF Passage
type Document = DocumentF Passage

data OtherClass p = OtherClass Text (Maybe [p]) [(Text,Maybe [p])]
  deriving (Eq,Show,Generic,Functor,Foldable,Traversable)
data ModuleF p = ModuleDocs
  { modName :: ModuleName, modHeader :: [p]
  , modSections :: [(Text,[p])], modClasses :: [ClassF p], modInstances :: [(Text,[p])]
  -- Exported classes outside the hierarchy. Nothing means pending review,
  -- distinct from a reading which records no assertions.
  , modAdditional :: [OtherClass p]
  , modFunctions :: [(Text,Maybe [p])] }
  deriving (Eq,Show,Generic,Functor,Foldable,Traversable)
data ClassF p = ClassDocs
  { clsName :: ClassId, clsDoc :: [p], clsMethods :: [(Text,[p])] }
  deriving (Eq,Show,Generic,Functor,Foldable,Traversable)
data DocumentF p = Document
  { documentId :: Text, citation :: Citation, pin :: Pin
  , entries :: [(DocumentLocation,NonEmpty p)] }
  deriving (Eq,Show,Generic,Functor,Foldable,Traversable)
-- A URL is a convenience for navigation. This key identifies the exact release.
data Pin = ModuleSource Text Text ModuleName | ReleaseFile Text Text Text | Doi Text Text | ArXiv Text Text | GitRevision Text Text Text
         | Retrieved Text Text (Maybe Text) Text | Release Text Text
  deriving (Eq,Ord,Show,Generic,Data)

-- Publish the vocabulary, including constructors not used by this edition.
pinKinds :: [Text]
pinKinds = [Text.pack (constructorTagModifier opts (showConstr c)) |
            c <- dataTypeConstrs (dataTypeOf (undefined :: Pin))]

data DocumentLocation = Section Text | Page Int | Equation Text | File Text | Issue Int | Comment Int
  deriving (Eq,Ord,Show,Generic)
-- Review preserves a missing URL even when the pin determines its value.
-- Only the published tree materialises it as an explicit link.
data Link = Supplied { linkText :: Text } | FromPin { linkText :: Text }
  deriving (Eq,Ord,Show)
instance IsString Link where fromString = Supplied . Text.pack
instance FromJSON Link where parseJSON v = Supplied <$> parseJSON v
instance ToJSON Link where
  toJSON = String . linkText
  omitField FromPin{} = True
  omitField Supplied{} = False

data Citation = Citation { title :: Text, authors :: [Text], year :: Maybe Int, url :: Link }
  deriving (Eq,Ord,Show,Generic)

publicationLinks :: Reading p -> Reading p
publicationLinks (DocumentReading d) =
  let c = citation d
  in DocumentReading d { citation = c { url = Supplied (linkText (url c)) } }
publicationLinks r = r

-- A credit identifies a precise location. A cross-reference addresses the
-- whole class, module or document, even when it has no separate laws section.
data Location = ClassDoc ClassId | MethodDoc ClassId Text | ModuleHeader ModuleName | ModuleSection ModuleName Text
              | OtherClassDoc ModuleName Text | OtherMethodDoc ModuleName Text Text
              | InstanceDoc ModuleName Text | FunctionDoc ModuleName Text | Publication Citation DocumentLocation
  deriving (Eq,Ord,Show,Generic)
data Target = ClassTarget ClassId | ModuleTarget ModuleName | DocumentTarget Text
            | Within Target DocumentLocation
  deriving (Eq,Ord,Show,Generic)
data Origin = Haddock Package Text Location | DocumentAt Citation DocumentLocation deriving (Eq,Show)
data LawReading = LawReading { readingSource :: Origin, readingEntries :: [Documented] } deriving (Eq,Show)

-- Exactly one owner. Neither a presentation nor a set repeats its context class.
data Owner = ClassOwner ClassId | PresentationOwner PresentationId | SetOwner LawSetId
  deriving (Eq,Ord,Show,Generic)
data LawRef = LawRef { lawOwner :: Owner, lawName :: Text } deriving (Eq,Ord,Show,Generic)

-- Query views over the proposition index. Reports never prescribe a law.
data NamedHead = NamedHead Text [Text] deriving (Eq,Ord,Show,Generic)
data Extent = Every | Some | Heads [[Text]] deriving (Eq,Ord,Show,Generic)
data Precision = Strictly | ModuloLaziness deriving (Eq,Ord,Show,Generic)
data Polarity = Holds | Fails deriving (Eq,Ord,Show,Generic)
data Attitude = Requires | Recommends | States deriving (Eq,Ord,Show,Generic)
data Wording = Required | Ideal | Only (NonEmpty NamedHead)
           | FailsAt (NonEmpty NamedHead) | UpToLaziness (NonEmpty NamedHead)
           | Counterexample Text | Testimony Attitude Polarity Extent Precision (Maybe (Map.Map Text Text)) deriving (Eq,Ord,Show,Generic)
data Omission = Deprecated | InstanceSpecific deriving (Eq,Ord,Show,Generic)
data Gap = Leastness | Operational | Totality | Complexity | QuantifiedHypothesis deriving (Eq,Ord,Show,Generic)
data Binding = ViaMethod ClassId Text | ViaZip Text | ViaEffect Text
  deriving (Eq,Ord,Show,Generic)
instance ToJSON Binding where toJSON = genericToJSON opts
instance FromJSON Binding where parseJSON = closedTag (genericParseJSON opts)

-- A replacement list is complete. A published prerequisite may be
-- inherited in the proposed graph, even when its source draws an arrow.
data Proposal = Introduce Text Text | ParentsOf Text [Text] | RequireParent Text Text
              | Withdraw Text Text | Retire Text [Text] | Restate Text Text
              | FillSlot Text ClassId Binding
              | PairFamily Text Text Text Text | Conjunction Text [Text]
              | OperationSlot Text Text | ProvidesSlot Text ClassId Text | Adjoints Text Text
              | WorksAs Text Text Text Text
              | DerivesOperation Text Text | UsesWitness Text Text Expectation | MapsLaw Text LawRef LawRef
  deriving (Eq,Ord,Show,Generic)
-- Only a Written assertion has a book rendering. All accounts of the
-- difference are editorial judgments. No reason is an executable rewrite.
data Disposition = RefutedInstance | LawBoundary | NotRequired deriving (Eq,Ord,Show,Generic)
instance ToJSON Disposition
instance FromJSON Disposition

data ReadingItem = Proposes Proposal | Written LawRef Wording Review | Refers Target Text
                 | Omitted Omission Text (Maybe Text) | Outside Gap Text
                 | Original LawRef Provenance LawKind | Explains ClassId
                 | Models Text Text Expectation | ExpectationFor Text Subject Outcome [Text] | Summary ClassId
                 | Judges LawRef [Text] Disposition
                 | StatedType ClassId Text | StatedInstance ClassId [Text]
  deriving (Eq,Ord,Show,Generic)
data Reason = Notation Text | Restated Text | Formalised Text | Erratum Text | Interpretation Text
  deriving (Eq,Ord,Show,Generic)
data Review = Review { reasons :: [Reason], raw :: Text, rendered :: Text, printed :: Text }
  deriving (Eq,Ord,Show,Generic)

-- The surrounding reading determines the pin. A re-export can point
-- through to the release and module containing the actual comment.
data Site = Site { firstLine :: Int, via :: Maybe Pin } deriving (Eq,Ord,Show,Generic)
data Passage = Passage { quotationText :: Text, site :: Site, assertions :: NonEmpty ReadingItem, creditedBy :: (Text, Int) }
  deriving (Eq,Ord,Show,Generic)
data EditorialStatement = EditorialStatement { rationale :: Text, conclusions :: NonEmpty ReadingItem, observed :: Dated (Text, Int) }
  deriving (Eq,Ord,Show,Generic)

-- A common projection for evidence, never a source quotation for our own laws.
data Documented = Claim { docPassage :: Text, docDisposition :: ReadingItem }
  deriving (Eq,Show,Generic)

flatten :: [Passage] -> [Documented]
flatten ps = [Claim t d | Passage t _ ds _ <- ps, d <- toList ds]

-- A correction names the address of the passage it replaces.
-- Keep the full reading in the interchange, but conclude only live claims.
-- The fact of an introduction survives correction of the other
-- conclusions originally printed alongside it, unless explicitly replaced
-- by a new introduction.
withStatus :: (a -> Dated (Text, Int)) -> [a] -> [(Bool,a)]
withStatus stamp xs =
  let old = Set.fromList [i | x <- xs, Just i <- [obsSupersedes (stamp x)]]
  in [(Set.notMember (fst (obsEntry (stamp x))) old,x) | x <- xs]

activeEntries :: (a -> Dated (Text, Int)) -> [a] -> [a]
activeEntries stamp xs = [x | (True,x) <- withStatus stamp xs]

editorial :: LawRecord -> [Documented]
editorial r = [Claim t d | (active,EditorialStatement t ds d0) <- withStatus observed logRows,
                           let i = fst (obsEntry d0),
                           d <- toList ds, active || (introduction d && Set.notMember i replaced)]
  where
    logRows = ourStatements r
    replaced = Set.fromList [i | EditorialStatement _ ds (Dated _ _ (Just i) _) <- logRows,
                                 any introduction ds]
    introduction (Proposes Introduce{}) = True
    introduction _ = False

data Provenance = Derived | Corrected | Proposed deriving (Eq,Ord,Show,Generic)
data LawKind = Structural | Coherence deriving (Eq,Ord,Show,Generic)
-- One measured comparison, independent of the wording of a requirement.
data Expectation = Witness | Contrast deriving (Eq,Ord,Show,Generic)
instance ToJSON Expectation
instance FromJSON Expectation

modelId :: Text -> Text -> Text
modelId k name = "model/" <> k <> "/" <> name

data Outcome = Agrees | Differs deriving (Eq,Ord,Show,Generic)

instance ToJSON Outcome
instance FromJSON Outcome
-- Law equations and hierarchy claims share statements, witnesses and
-- the same ordered scale. Provenance says who wrote a claim, never how
-- much support it has.
data Subject = LawSubject LawRef | ProposalSubject Text deriving (Eq,Ord,Show)
instance ToJSON Subject where
  toJSON (LawSubject r) = toJSON r
  toJSON (ProposalSubject k) = object ["proposal" .= k]
instance FromJSON Subject where
  parseJSON v@(Object o)
    | KeyMap.member "proposal" o = ProposalSubject <$> o .: "proposal"
    | otherwise = LawSubject <$> parseJSON v
  parseJSON _ = fail "Invalid observation subject"

data Level = Stated | ByType | ByLaws | Checked | Proved deriving (Eq,Ord,Show,Generic)
instance ToJSON Level
instance FromJSON Level

-- Certificates contain rule applications only. The verifier supplies both
-- goals and hypotheses from the referenced, resolved law. Each link of
-- an equality chain requires its own derivation.
data Derivation = Reflexivity | Hypothesis Int | Symmetry Derivation
                | Congruence Derivation Derivation
  deriving (Eq,Show,Generic)
instance ToJSON Derivation where toJSON = genericToJSON opts
instance FromJSON Derivation where parseJSON = genericParseJSON opts

derives :: Eq ref => LawF ref -> NonEmpty Derivation -> Bool
derives law steps = length steps == length goals && and (zipWith proves (toList steps) goals)
  where
    sides = toList (terms law)
    goals = zip sides (drop 1 sides)
    assumptions = [(x,y) | Assuming x y <- premises law]
    proves Reflexivity (x,y) = x == y
    proves (Hypothesis i) goal = i >= 0 && take 1 (drop i assumptions) == [goal]
    proves (Symmetry d) (x,y) = proves d (y,x)
    proves (Congruence f x) (a :@ b,c :@ d) = proves f (a,c) && proves x (b,d)
    proves Congruence{} _ = False

-- A certificate proves the equation. Only evaluated inputs can establish
-- non-vacuity, for proofs just as for exhaustive checks.
data WitnessScope = Sampled | GenericProbe
  | Exhaustive { axes :: [[Text]], evaluatedInputs :: [[Text]] }
  | Proof { axes :: [[Text]], evaluatedInputs :: [[Text]], proofSteps :: NonEmpty Derivation }
  deriving (Eq,Show,Generic)
instance ToJSON WitnessScope where toJSON = genericToJSON opts
instance FromJSON WitnessScope where parseJSON = genericParseJSON opts

provedTrial :: NonEmpty Derivation -> Subject -> [Text] -> Text -> Text -> Trial -> Observation
provedTrial steps = finite (\ds xs -> Proof ds xs steps)

exhaustive :: Subject -> [Text] -> Text -> Text -> Trial -> Observation
exhaustive = finite Exhaustive

finite :: ([[Text]] -> [[Text]] -> WitnessScope) -> Subject -> [Text] -> Text -> Text -> Trial -> Observation
finite mk subject headId domain support trial =
  Observation subject headId domain support (number matches) (number total)
    (mk (labels domainValues) (labels contrasts))
  where
    labels f = map (map Text.pack) (f trial)
    number = Text.pack . show
    (matches,total) = counts trial

validTrial :: Observation -> [[Text]] -> [[Text]] -> Bool
validTrial t ds xs = case readMaybe (Text.unpack (caseLeft t)) of
  Just m -> m >= 0 && m <= n && caseLeft t == number m && caseRight t == number n &&
            not (null ds) && all (all nonblank) ds && nonblank (caseInput t) &&
            xs == (if n == 0 then [] else take 2 (sequence (map (take 2 . nub) ds)))
  _ -> False
  where
    number = Text.pack . show
    n = product (map (toInteger . length) ds)

-- A split is a query over actual tests. Named model evidence is shared,
-- including when the expected outcome is a deliberate contrast.
data SlotTrial = Reuses Text | Measured Text Text Text WitnessScope deriving (Eq,Show,Generic)
validMeasurement :: SlotTrial -> Bool
validMeasurement (Measured d a b s@(Exhaustive ds es)) =
  validTrial (Observation (ProposalSubject "") [] d "" a b s) ds es
validMeasurement _ = False

instance ToJSON SlotTrial where toJSON = genericToJSON opts
instance FromJSON SlotTrial where parseJSON = genericParseJSON opts

data Observation = Observation
  { caseSubject :: Subject, caseInstance :: [Text], caseInput :: Text
  , caseSupport :: Text, caseLeft :: Text, caseRight :: Text, caseScope :: WitnessScope
  } deriving (Eq,Show,Generic)
caseOutcome :: Observation -> Outcome
caseOutcome t = if caseLeft t == caseRight t then Agrees else Differs

instance ToJSON Observation where toJSON = genericToJSON (fields "case")
instance FromJSON Observation where parseJSON = genericParseJSON (fields "case")



location :: Origin -> Location
location (Haddock _ _ l) = l
location (DocumentAt c at) = Publication c at

lawSections :: LawRecord -> [(ClassId,Text)]
lawSections record =
  nub [(c,anchor) | p <- recordPackages record, m <- pkgModules p,
    (anchor,ps) <- modSections m, e <- flatten ps, Written (LawRef (ClassOwner c) _) _ _ <- [docDisposition e],
    c `elem` map clsName (modClasses m)]

lawLocations :: LawRecord -> Map.Map LawRef (Set.Set Location)
lawLocations record = Map.fromListWith Set.union
  [(r,Set.singleton (location s)) | LawReading s es <- lawReadings record, e <- es,
    Written r _ _ <- [docDisposition e]]

exportsOf :: ModuleDocs -> [(Location,[Passage])]
exportsOf m =
  [(InstanceDoc k n,ps) | (n,ps) <- modInstances m] ++
  [(FunctionDoc k n,ps) | (n,Just ps) <- modFunctions m] ++
  [(OtherClassDoc k c,ps) | OtherClass c (Just ps) _ <- modAdditional m] ++
  [(OtherMethodDoc k c n,ps) | OtherClass c _ ms <- modAdditional m, (n,Just ps) <- ms]
  where k = modName m

lawReadings :: LawRecord -> [LawReading]
lawReadings record = concatMap packageRows (recordPackages record) ++ concatMap documentRows (documents record)
  where
    packageRows p = concatMap moduleRows (pkgModules p)
      where
        row l ps = LawReading (Haddock (pkgName p) (pkgVersion p) l) (flatten ps)
        moduleRows m =
          row (ModuleHeader (modName m)) (modHeader m) :
          [row (ModuleSection (modName m) k) es | (k,es) <- modSections m] ++
          [row l es | (l,es) <- exportsOf m] ++
          concatMap classRows (modClasses m)
        classRows c = row (ClassDoc (clsName c)) (clsDoc c) :
          [row (MethodDoc (clsName c) n) es | (n,es) <- clsMethods c]
    documentRows p =
      [LawReading (DocumentAt (citation p) at) (flatten (toList es)) | (at,es) <- entries p]

-- | Compare inventories as sorted lists. Missing empty rows, duplicates,
-- spurious parents and moves between modules must all remain observable.
inventory :: LawRecord -> Either Text ()
inventory record = do
  let packages = recordPackages record
      ms = [(pkgName p,m) | p <- packages, m <- pkgModules p]
      owners = [(classPackage d,classModule d) | d <- declarations]
      check what actual expected = unless (sort actual == sort expected) $
        Left ("Wrong law record " <> what <> " (missing or changed " <>
          Text.pack (show (Set.difference (Set.fromList expected) (Set.fromList actual))) <> ")")
  let roots = Set.fromList (map snd owners)
      absent = moduleClosure record roots `Set.difference` Set.fromList (map (modName . snd) ms)
  unless (Set.null absent) (Left ("Derived module not read: " <> Text.intercalate ", " (Set.toAscList absent)))
  portableInventory record
  check "package versions" [(pkgName p,pkgVersion p) | p <- packages] packageVersions
  let checkPin name version = unless (lookup name sourceVersions == Just version)
        (Left ("Wrong reading source version for " <> name <> "-" <> version))
      sources = map pin (documents record) ++ map snd (unread record) ++
                [key | (_,m) <- ms, p <- toList m, Just key <- [via (site p)]]
  forM_ sources $ \key -> case key of
    ModuleSource p v _ -> checkPin p v
    ReleaseFile p v _ -> checkPin p v
    Release p v -> checkPin p v
    _ -> pure ()
  check "modules" (map (modName . snd) ms) (Set.toList (moduleClosure record roots))
  -- Resolve a declaration address to its one Ty or instance dictionary.
  -- The compiler inventory owns the actual type and quantified context.
  let sourcesOf = concatMap readingEntries (lawReadings record) ++ editorial record
  forM_ sourcesOf $ \e -> case docDisposition e of
    StatedType c name -> case [m | d <- declarations, classId d == c, m <- methods d, methodLabel m == name] of
      [_] -> pure ()
      _ -> Left ("Unknown or ambiguous method type: " <> name)
    StatedInstance c h -> case [i | d <- declarations, classId d == c, i <- instanceDecls d, headKey i == Just h] of
      [_] -> pure ()
      _ -> Left ("Unknown or ambiguous instance: " <> Text.unwords h)
    _ -> pure ()
  check "declarations"
    [(pkg,modName m,clsName c,sort (map fst (clsMethods c))) | (pkg,m) <- ms, c <- modClasses m]
    [(classPackage d,classModule d,classId d,sort (map methodLabel (methods d))) | d <- declarations]

-- Class declarations seed the reading. Follow references from each
-- reached module (including its classes), and from all read documents.
moduleClosure :: LawRecord -> Set.Set ModuleName -> Set.Set ModuleName
moduleClosure record seeds = grow (seeds <> links (concatMap toList (documents record)))
  where
    ms = concatMap pkgModules (recordPackages record)
    links ps = Set.fromList [n | Claim _ (Refers dest _) <- flatten ps, ModuleTarget n <- [rootTarget dest]]
    grow names =
      let next = names <> Set.unions [links (toList m) | m <- ms, Set.member (modName m) names]
      in if names == next then names else grow next

checkHistory :: [EditorialStatement] -> Either Text ()
checkHistory entries' = do
  let byAddress = Map.fromList [(fst (obsEntry d),(i,obsDate d))
                               | (i,EditorialStatement _ _ d) <- zip [1::Int ..] entries']
      revisions = [(i,j,obsDate d) | (i,EditorialStatement _ _ d) <- zip [1::Int ..] entries',
                   Just j <- [obsSupersedes d]]
      corrected = [j | (_,j,_) <- revisions]
  unless (nub corrected == corrected) (Left "Correction forks a superseded entry")
  forM_ revisions $ \(i,j,day) -> do
    (prior,earlier) <- maybe (Left "Missing correction target") Right (Map.lookup j byAddress)
    unless (prior < i) (Left "Correction must name an earlier entry")
    unless (earlier < day)
      (Left "Correction must postdate the observation")
  let starts = Map.fromList [(n,d) | EditorialStatement _ cs (Dated d _ _ _) <- entries',
                                      Proposes (Introduce n _) <- toList cs]
      names (Proposes q) = case q of
        Introduce n _ -> [n]
        ParentsOf n ns -> n:ns
        RequireParent x y -> [x,y]
        Withdraw x y -> [x,y]
        Retire n ns -> n:ns
        Restate x y -> [x,y]
        FillSlot n _ binding -> n : case binding of
          ViaEffect e -> [e]
          ViaZip z -> [z]
          ViaMethod{} -> []
        ProvidesSlot n _ _ -> [n]
        PairFamily n c a z -> [n,c,a,z]
        Conjunction n cs -> n:cs
        OperationSlot n _ -> [n]
        Adjoints x y -> [x,y]
        WorksAs x y a b -> [x,y,a,b]
        DerivesOperation n _ -> [n]
        UsesWitness k _ _ -> Text.splitOn "/" k
        MapsLaw k a b -> Text.splitOn "/" k ++ owner a ++ owner b
      names (Models k _ _) = Text.splitOn "/" k
      names (Judges r _ _) = owner r
      names (Original r _ _) = owner r
      names (ExpectationFor _ (LawSubject r) _ _) = owner r
      names (ExpectationFor _ (ProposalSubject k) _ _) = Text.splitOn "/" k
      names _ = []
      owner (LawRef (SetOwner (ExternalSet n)) _) = [n]
      owner _ = []
  forM_ entries' $ \(EditorialStatement _ cs (Dated day basis _ _)) -> do
    let valid = case ([p | Proposes p@Introduce{} <- toList cs],basis) of
          ([_],Just (FirstCommit sha)) -> Text.length sha == 40 && Text.all isHexDigit sha
          ([_],Just DesignNotes) -> True
          ([],Nothing) -> True
          _ -> False
    unless valid (Left "An introduction needs its own date and basis")
    unless (validObservation day) (Left "Invalid observation date")
    forM_ (concatMap names cs) $ \n -> case Map.lookup n starts of
      Just d | day < d -> Left ("Statement on " <> day <> " predates " <> n <> " (" <> d <> ")")
      _ -> Right ()

-- A later release can correct a statement on its publication day.
-- UTC timestamps sort after the day and preserve strict ordering.
validObservation :: Text -> Bool
validObservation t = validDate t || validTime t

validTime :: Text -> Bool
validTime t = case Text.splitOn "T" t of
  [day,time] | Just clock <- Text.stripSuffix "Z" time,
               [h,m,s] <- Text.splitOn ":" clock ->
    validDate day && all (\x -> Text.length x == 2 && digits x) [h,m,s] &&
    h < "24" && m < "60" && s < "60"
  _ -> False

portableInventory :: LawRecord -> Either Text ()
portableInventory record = do
  checkHistory (ourStatements record)
  let ms = [(pkgName p,m) | p <- recordPackages record, m <- pkgModules p]
      unique ns = all nonblank ns && nub ns == ns
  unless (unique (map (modName . snd) ms) && all (all digits . Text.splitOn "." . pkgVersion) (recordPackages record))
    (Left "Missing release or duplicate module")
  forM_ ms $ \(_,m) -> unless (unique (map fst (modSections m)) && all (unique . map fst . clsMethods) (modClasses m))
    (Left "Duplicate or empty section or method")
  forM_ ms $ \(_,m) -> do
    let extra = modAdditional m
    unless (unique (map fst (modInstances m)) && unique (map fst (modFunctions m)) && unique [k | OtherClass k _ _ <- extra] &&
            and [unique (map fst xs) | OtherClass _ _ xs <- extra]) (Left "Invalid public export inventory")
  let lists = [ps | (_,m) <- ms, (_,ps) <- exportsOf m] ++ [modHeader m | (_,m) <- ms] ++ [ps | (_,m) <- ms, (_,ps) <- modSections m] ++
              [ps | (_,m) <- ms, c <- modClasses m, ps <- clsDoc c : map snd (clsMethods c)] ++
              [toList ps | d <- documents record, (_,ps) <- entries d]
  forM_ lists $ \ps -> do
    let sites = [(site p,quotationText p) | p <- ps]
    unless (nub sites == sites) (Left "Split passage")
  forM_ (concat lists) $ \p -> do
    let claims = toList (assertions p)
        written = [r | Written r _ _ <- claims]
    unless (nub claims == claims) (Left "Duplicate assertion")
    unless (nub written == written) (Left "Two assertions for one quotation and law")
    unless (firstLine (site p) > 0) (Left "Invalid quotation position")
  let origin ModuleSource{} = True
      origin _ = False
      roots = Set.fromList [modName m | (_,m) <- ms, not (null (modClasses m))]
  unless (Set.fromList (map (modName . snd) ms) == moduleClosure record roots) (Left "Reading outside module closure")
  forM_ ms $ \(_,m) -> forM_ (toList m) $ \p -> forM_ (via (site p)) $ \key ->
    unless (origin key && validPin key) (Left "Re-export must point to module source")
  let ds = documents record
      ids = map documentId ds
      valid (Page n) = n > 0
      valid (Section s) = nonblank s
      valid (Equation s) = nonblank s
      valid (File path) = validPath path
      valid (Issue n) = n > 0
      valid (Comment n) = n > 0
  unless (all nonblank ids && ids == nub ids && nub (map pin ds) == map pin ds) (Left "Duplicate document")
  forM_ ds $ \d -> do
    let c = citation d
        link = linkText (url c)
    unless (not (origin (pin d))) (Left "Place module passages in their module reading")
    unless (all ((== Nothing) . via . site) d) (Left "A document cannot redirect a quotation")
    unless (validPin (pin d) && nonblank (title c) && nonblank link && not ("#page=" `Text.isInfixOf` link) &&
            all nonblank (authors c) &&
            all (>0) (year c) && all (valid . fst) (entries d))
      (Left "Missing document citation or location")

validPin :: Pin -> Bool
validPin (ModuleSource p v m) = validPin (Release p v) && all nonblank (Text.splitOn "." m) && validPath m
validPin (ReleaseFile p v f) = validPin (Release p v) && validPath f
validPin (Doi n digest) = validDigest digest && case Text.splitOn "/" n of
  k:x:xs -> Text.isPrefixOf "10." k && digits (Text.drop 3 k) && all nonblank (x:xs)
  _ -> False
validPin (ArXiv n digest) = validDigest digest && case Text.splitOn "v" n of
  [key,v] -> digits v && not (Text.isPrefixOf "0" v) && case Text.splitOn "." key of
    [a,b] -> digits a && digits b && Text.length a == 4 && Text.length b `elem` [4,5]
    _ -> False
  _ -> False
validPin (GitRevision repo commit path) =
  Text.isPrefixOf "https://" repo && Text.length commit `elem` [40,64] && Text.all isHexDigit commit &&
  validPath path
validPin (Retrieved page date archive digest) =
  validDate date && https page && all https archive && validDigest digest
  where https = maybe False nonblank . Text.stripPrefix "https://"
validPin (Release pkg version) = nonblank pkg && all digits (Text.splitOn "." version)

validDate :: Text -> Bool
validDate date = case Text.splitOn "-" date of
  [y,m,d] -> map Text.length [y,m,d] == [4,2,2] && all digits [y,m,d] &&
             m >= "01" && m <= "12" && d >= "01" && d <= "31"
  _ -> False

validDigest :: Text -> Bool
validDigest h = Text.length h == 64 && Text.all isHexDigit h

-- A package description and each distributed README are independent
-- starting points. The source check discovers them from the distribution.
packageRoot :: Pin -> Bool
packageRoot Release{} = True
packageRoot (ReleaseFile _ _ f) = Text.toUpper (Text.takeWhile (/='.') f) == "README"
packageRoot _ = False

validPath :: Text -> Bool
validPath path = all (\k -> nonblank k && k `notElem` [".",".."] &&
                    Text.all (\c -> not (isSpace c) && c `notElem` ("?#\\%" :: String)) k)
                  (Text.splitOn "/" path)

digits :: Text -> Bool
digits s = not (Text.null s) && Text.all isDigit s

nonblank :: Text -> Bool
nonblank = not . Text.null . Text.strip

-- Collapse whitespace without erasing token boundaries. In particular
-- Boolean equality (==) is distinct from the book's equality (≡).
comparison :: Text -> Text
comparison = Text.unwords . Text.words . Text.replace "≡" "="

validateReview :: Location -> Text -> Text -> Review -> Either Text ()
validateReview place passage expected review = do
  let render = case place of
        Publication{} -> id
        _ -> renderHaddock
  let quote = raw review
      explanation r = case r of
        Notation t -> t
        Restated t -> t
        Formalised t -> t
        Erratum t -> t
        Interpretation t -> t
  unless (nonblank quote && quote `Text.isInfixOf` passage) (Left "Equation missing from passage")
  unless (rendered review == render quote) (Left "Stored rendering differs from source renderer")
  unless (printed review == expected) (Left "Stored law differs from printer")
  unless (all (nonblank . explanation) (reasons review) &&
          null (reasons review) == (comparison (rendered review) == comparison expected))
    (Left "Reasons disagree with comparison")

-- All method readings belong to the same class vertex. Likewise distinct
-- locations in one document must not hide a reference cycle.
targets :: LawRecord -> Map.Map Target [Target]
targets record = Map.fromListWith (++) $
  [(ModuleTarget (modName m),refs (modHeader m ++ concatMap snd (modSections m) ++ concatMap snd (exportsOf m))) | m <- ms] ++
  [(ClassTarget (clsName c),refs (clsDoc c ++ concatMap snd (clsMethods c)))
  | m <- ms, c <- modClasses m] ++
  [(DocumentTarget (documentId d),refs (concatMap (toList . snd) (entries d))) | d <- documents record]
  where
    ms = concatMap pkgModules (recordPackages record)
    refs ps = [rootTarget k | e <- flatten ps, Refers k _ <- [docDisposition e]]

rootTarget :: Target -> Target
rootTarget (Within k _) = rootTarget k
rootTarget k = k

editorialClaims :: LawRecord -> [ReadingItem]
editorialClaims record = map docDisposition (editorial record)

validateReadings :: LawRecord -> [(LawRef, Text)] -> Either Text ()
validateReadings record book = inventory record >> validateContent record book

validatePortable :: LawRecord -> [(LawRef, Text)] -> Either Text ()
validatePortable record book = portableInventory record >> validateContent record book

validateContent :: LawRecord -> [(LawRef, Text)] -> Either Text ()
validateContent record book = do
  let readings = lawReadings record
      rows = [(location s,es) | LawReading s es <- readings]
      refs = targets record
      nodes = [(k,k,ks) | (k,ks) <- Map.toList refs]
      bookIndex = Map.fromList book
      ours = [r | Original r _ _ <- editorialClaims record]
      claims = [r | (_,es) <- rows, e <- es, Written r _ _ <- [docDisposition e]]
      diff a b = Text.pack . show . Set.toList $ Set.difference a b
      unresolved = Set.fromList [k | ks <- Map.elems refs, k <- ks, Map.notMember k refs]
      waiting = unread record
      keys = map snd waiting ++ map pin (documents record)
      registered = [DocumentTarget k | (k,_) <- waiting]
      roots = Set.fromList [DocumentTarget k | (k,v) <- waiting, packageRoot v]
  unless (all (\(k,v) -> nonblank k && validPin v) waiting && keys == nub keys &&
          all (`Map.notMember` refs) registered && sort registered == Set.toAscList (unresolved <> roots))
    (Left "Missing, duplicate or unused unread target")
  forM_ (editorial record) $ \e -> do
    let valid = case docDisposition e of
          Refers k why -> nonblank why && (Map.member (rootTarget k) refs || Set.member (rootTarget k) unresolved)
          Proposes{} -> True
          Original{} -> True
          Judges r _ _ -> Map.member r bookIndex
          Explains{} -> True
          Summary{} -> True
          StatedType _ k -> nonblank k
          StatedInstance _ h -> not (null h) && all portableAddress h
          ExpectationFor k (LawSubject r) _ _ -> nonblank k && Map.member r bookIndex
          Models k j _ -> nonblank k && nonblank j
          _ -> False
    unless (valid && nonblank (docPassage e))
      (Left "Invalid editorial statement")
  unless (nub (ourStatements record) == ourStatements record) (Left "Duplicate editorial statement")
  unless (length rows == Set.size (Set.fromList (map fst rows))) (Left "Duplicate law source")
  unless (length book == Map.size bookIndex) (Left "Duplicate law reference")
  unless (nub ours == ours && null [r | r <- ours, r `elem` claims])
    (Left "Duplicate or conflicting authorship")
  let forwards = Set.fromList (claims ++ ours)
      backwards = Map.keysSet bookIndex
  unless (forwards == backwards) $
    Left ("Missing citations " <> diff forwards backwards <> ", missing readings " <> diff backwards forwards)
  let publications = Map.fromListWith Set.union
        [(f,Set.singleton loc) | (LawRef (PresentationOwner f) _,ls) <- Map.toList (lawLocations record),
                                 loc@Publication{} <- Set.toList ls]
  unless (all ((== 1) . Set.size) publications) (Left "Ambiguous presentation source")
  forM_ rows $ \(l,es) -> do
    forM_ es $ \e -> do
      let quote = docPassage e
          problem msg = Left (msg <> " at " <> Text.pack (show l) <> " in " <> quote)
          reason why = unless (nonblank why) (problem "Invalid reason")
      unless (nonblank quote) (problem "Empty passage")
      case docDisposition e of
        Proposes{} -> pure ()
        StatedType _ k -> unless (nonblank k) (problem "Missing method")
        StatedInstance _ h -> unless (not (null h) && all portableAddress h) (problem "Missing instance")
        Omitted _ why q -> do
          reason why
          unless (all (\t -> nonblank t && t `Text.isInfixOf` quote) q) (problem "Missing omitted quotation")
        Outside _ why -> reason why
        Refers k why -> do
          reason why
          let valid (Within Within{} _) = False
              valid (Within dest loc) = valid dest && case loc of
                Page n -> n > 0
                Section t -> nonblank t
                Equation t -> nonblank t
                File path -> validPath path
                Issue n -> n > 0
                Comment n -> n > 0
              valid dest = Map.member dest refs || Set.member dest unresolved
          unless (valid k) (problem "Unknown or imprecise reference")
        Written r force review -> do
          let named (NamedHead n vs) = portableAddress n && all nonblank vs && nub vs == vs
              check names = unless (all named names && distinct (map namedKey (toList names)))
                                 (problem "Missing or duplicate instance name")
              distinct xs = nub xs == xs
          case force of
            Only ns -> check ns
            FailsAt ns -> check ns
            UpToLaziness ns -> check ns
            Counterexample k -> unless (nonblank k) (problem "Invalid counterexample")
            _ -> pure ()
          case Map.lookup r bookIndex of
            Nothing -> problem ("Missing law " <> Text.pack (show r))
            Just expected -> case validateReview l quote expected review of
              Left why -> problem (why <> " for " <> Text.pack (show r) <> " " <> expected)
              Right () -> pure ()
        _ -> problem "Editorial claim outside Functorium"
  _ <- decisions (Map.empty :: Map.Map LawRef (LawF ())) record []
  forM_ [ls | CyclicSCC ls <- stronglyConnComp nodes] $ \ls ->
    Left ("Cyclic law sources " <> Text.pack (show ls))

-- The canonical argument key uses the same binder positions as GHC
-- instance heads. The display name of a variable is never an identity.
namedKey :: NamedHead -> [Text]
namedKey (NamedHead n vs) = [Text.unwords (n : take (length vs) (map Text.singleton ['a'..'z']))]

data ScopeRule = AllInstances | Desirable | Restricted | Refuted | Conjecture | Qualified
  deriving (Eq,Show,Generic)
instance ToJSON ScopeRule
instance FromJSON ScopeRule

-- The default covers every unobserved carrier. The sparse overrides
-- include named qualifications even when there is no experiment.
data Finding = Untested | GenericAgreement | SampleOnly | Vacuous | Passed | Falsified | LazyOnly
  deriving (Eq,Show,Generic)
instance ToJSON Finding
instance FromJSON Finding

data Decision = Decision
  { obligation :: ScopeRule, namedInstances :: [NamedHead], violations :: [[Text]], defaultLevel :: Level
  , documentedFailures :: [NamedHead], lazyInstances :: [NamedHead]
  , carrierLevels :: Map.Map [Text] (Level,Finding) }
  deriving (Eq,Show)

atCarrier :: Decision -> [Text] -> (Level,Finding)
atCarrier d h = Map.findWithDefault (defaultLevel d,Untested) h (carrierLevels d)

-- A general implication can use the law's justification. No experiment
-- at one head establishes a premise for a different head.
mappingLevel :: Decision -> Level
mappingLevel d | null (violations d) = defaultLevel d
               | otherwise = ByType

binds :: Decision -> [Text] -> Bool
binds d headId = (obligation d == AllInstances || headId `elem` map namedKey (namedInstances d)) &&
                 headId `notElem` map namedKey (lazyInstances d)

statements :: LawRecord -> [(LawRef,Wording,Text)]
statements record = [(r,f,docPassage e) | LawReading _ es <- lawReadings record, e <- es,
                                          Written r f _ <- [docDisposition e]]

-- Apply only to observations validated by decisions and grouped under
-- one head. A counterexample defeats all positive evidence at that head.
assessHead :: Level -> [Observation] -> (Level,Finding)
assessHead base rows
  | any ((==Differs) . caseOutcome) rows = (min ByType base,Falsified)
  | any proved scopes = (Proved,Passed)
  | any checked scopes = (Checked,Passed)
  | null rows = (base,Untested)
  | Sampled `elem` scopes = (base,SampleOnly)
  | otherwise = (base,Vacuous)
  where
    scopes = map caseScope rows
    proved (Proof _ [_,_] _) = True
    proved _ = False
    checked (Exhaustive _ [_,_]) = True
    checked _ = False

-- Wording determines scope before an experiment is considered. An
-- ideal can additionally be asserted for particular named instances.
decisions :: Eq ref => Map.Map LawRef (LawF ref) -> LawRecord -> [Observation] -> Either Text (Map.Map LawRef Decision)
decisions book record = assess book (statements record) (editorialClaims record)

assess :: Eq ref => Map.Map LawRef (LawF ref) -> [(LawRef,Wording,Text)] -> [ReadingItem]
       -> [Observation] -> Either Text (Map.Map LawRef Decision)
assess book reported local results = do
  forM_ results $ \t -> do
    case caseScope t of
      Sampled -> pure ()
      GenericProbe -> case caseSubject t of
        LawSubject _ | caseOutcome t == Differs -> pure ()
        _ -> Left "Generic observations record law differences only"
      Exhaustive ds xs -> unless (validTrial t ds xs) (Left "Invalid witness scope")
      Proof ds xs steps -> case caseSubject t of
        LawSubject ref | Just law <- Map.lookup ref book, Map.member ref inputs,
          caseOutcome t == Agrees, validTrial t ds xs, derives law steps -> pure ()
        _ -> Left ("Invalid derivation for " <> caseSupport t)
  Map.traverseWithKey decide inputs
  where
    -- One pass for the book. Preserve observation order in violations,
    -- including non-adjacent results for the same law and carrier.
    byLaw = Map.fromListWith (++) [(r,[t]) | t <- reverse results, LawSubject r <- [caseSubject t]]
    inputs = Map.fromListWith (flip (++)) $
      [(r,[Right f]) | (r,f,_) <- reported] ++
      [(r,[Left source]) | Original r source _ <- local]
    decide r rows = do
      let fs = nub [f | Right f <- rows]
          names = nub [n | Only ns <- fs, n <- toList ns]
          failures = nub [n | FailsAt ns <- fs, n <- toList ns]
          lazyHeads = nub [n | UpToLaziness ns <- fs, n <- toList ns]
          prescribing = [f | f <- fs, case f of Testimony{} -> False; _ -> True]
          denied = any (\f -> case f of Counterexample{} -> True; _ -> False) fs
          conflict = Left ("Contradictory law statements for " <> Text.pack (show r))
      -- Degree of obligation and polarity are independent. A report
      -- cannot cancel a requirement or manufacture an observation.
      rule <- case [p | Left p <- rows] of
        [p] | null prescribing -> pure (if p == Proposed then Conjecture else AllInstances)
        [] | Required `elem` fs -> pure AllInstances
           | Ideal `elem` fs -> pure Desirable
           | not (null names) -> pure Restricted
           | denied -> pure Refuted
           | otherwise -> pure Qualified
        _ -> conflict
      let base | rule `elem` [AllInstances,Desirable] = ByLaws
               | otherwise = ByType
          d = Decision rule names [] base failures lazyHeads Map.empty
          relevant = Map.findWithDefault [] r byLaw
          bad = nub $ map namedKey failures ++ [caseInstance t | t <- relevant, caseOutcome t == Differs, binds d (caseInstance t)]
          keys = map namedKey (names ++ failures ++ lazyHeads) ++ map caseInstance relevant
          judge h
            | h `elem` map namedKey failures || any ((==Differs) . caseOutcome) ts = (ByType,Falsified)
            | h `elem` map namedKey lazyHeads = (ByType,LazyOnly)
            | otherwise = assessHead (if binds d h then ByLaws else base) ts
            where ts = filter ((==h) . caseInstance) relevant
      pure d { violations = bad, carrierLevels = Map.fromList [(h,judge h) | h <- nub keys] }

-- Require an actual run at each head. A run at another instantiation of
-- the same head cannot cover an unrelated constructor.
coverageGaps :: [(LawRef,[Text],Int,Maybe Text)] -> [(LawRef,[Text],Int)] -> [(LawRef,[Text])]
coverageGaps trials runs = Set.toList (expected Set.\\ actual)
  where
    expected = Set.fromList [(r,h) | (r,h,_,_) <- trials]
    actual = Set.fromList [(r,h) | (r,h,n) <- runs, n > 0]

-- A link selects an executable witness. Only the producer can rerun it.
validateEvidence :: Eq ref => Map.Map LawRef (LawF ref) -> (LawRef -> [Text] -> Bool)
                 -> LawRecord -> [Observation] -> Either Text (Map.Map LawRef Decision)
validateEvidence book known record results = do
  let reported = statements record
      local = editorialClaims record
      docs = [(k,(LawSubject r,Just Differs)) | (r,Counterexample k,_) <- reported]
      ours = [(k,(r,Just o)) | ExpectationFor k r@LawSubject{} o _ <- local] ++
             [(modelId k name,(ProposalSubject k,Nothing)) | Models k name _ <- local]
      expectedHeads = Map.fromList [(k,h) | ExpectationFor k _ _ h <- local]
      evidence = Map.fromList (docs ++ ours)
      keys = [(caseSubject t,caseInstance t,caseInput t) | t <- results]
      linked = Set.fromList (map caseSupport results)
  -- Authenticate the observation keys before checking finite domains,
  -- proof steps or the book. The linked set must equal all evidence keys
  -- below, so this also checks the public addresses of every statement.
  forM_ results $ \t -> do
    unless (portableAddress (caseSupport t)) (Left "Invalid observation support")
    case caseSubject t of
      LawSubject _ -> pure ()
      ProposalSubject k ->
        unless (nonblank k && not (null (caseInstance t)) && all portableAddress (caseInstance t) &&
                caseSupport t == modelId k (Text.intercalate "/" (caseInstance t)))
          (Left ("Invalid model identity for " <> caseSupport t))
  unless (Set.size (Set.fromList keys) == length keys) (Left "Duplicate observation")
  unless (length (docs ++ ours) == Map.size evidence) (Left "Duplicate statement identifier")
  forM_ results $ \t -> do
    unless (maybe True (==caseInstance t) (Map.lookup (caseSupport t) expectedHeads) &&
            all nonblank [caseInput t,caseLeft t,caseRight t]) (Left "Unknown observation")
    case Map.lookup (caseSupport t) evidence of
      Just (r,o) | r == caseSubject t && all (== caseOutcome t) o -> pure ()
      _ -> Left ("No matching statement for " <> caseSupport t)
  unless (Map.keysSet evidence == linked) (Left "Unevaluated witness or unused evidence")
  rules <- assess book reported local results
  forM_ [(r,caseInstance t) | t <- results, LawSubject r <- [caseSubject t]] $ \(r,h) ->
    unless (Map.member r rules && known r h) (Left "Unknown observation")
  let failed = Set.fromList [(r,caseInstance t) | t <- results, caseScope t == GenericProbe,
                                LawSubject r <- [caseSubject t]]
      verdicts = [((r,h),v) | Judges r h v <- local]
  unless (length verdicts == Set.size failed && Map.keysSet (Map.fromList verdicts) == failed)
    (Left "Each generic failure needs one disposition at its law and head")
  forM_ verdicts $ \((r,h),v) -> case Map.lookup r rules of
    Just d | binds d h == (v == RefutedInstance) -> pure ()
    _ -> Left ("Disposition contradicts the law's scope at " <> Text.pack (show (r,h,v)))
  pure rules

lower :: String -> String
lower (h:t) = toLower h : t
lower [] = []

opts :: Options
opts = defaultOptions { sumEncoding = TaggedObject "kind" "contents", constructorTagModifier = lower
                      , rejectUnknownFields = True, omitNothingFields = True }

-- With omitNothingFields an absent optional field has just one spelling.
-- A positional null in an array still denotes a missing tuple member.
presentFields :: (Value -> Parser a) -> Value -> Parser a
presentFields parse v@(Object o)
  | field:_ <- [k | (k,Null) <- KeyMap.toList o] = fail ("Omit absent field " ++ show field)
  | otherwise = parse v
presentFields parse v = parse v

-- Aeson's rejectUnknownFields covers records only. Tagged sums with
-- positional payloads need the same check on their outer envelope.
closedTag :: (Value -> Parser a) -> Value -> Parser a
closedTag parse = withObject "tagged value" $ \o -> do
  unless (all (`elem` ["kind","contents"]) (KeyMap.keys o)) (fail "Unknown tagged field")
  parse (Object o)

-- Constructors without arguments do not have a contents field.
closedShape :: ToJSON a => (Value -> Parser a) -> Value -> Parser a
closedShape parse v = do
  x <- parse v
  case (v,toJSON x) of
    (Object o,Object allowed) | all (`KeyMap.member` allowed) (KeyMap.keys o) -> pure x
    _ -> fail "Unexpected field on constructor"

fields :: String -> Options
fields prefix = opts { fieldLabelModifier = lower . drop (length prefix) }

instance ToJSON p => ToJSON (Reading p) where
  toJSON (ModuleReading p v m) = object ["package" .= p, "version" .= v, "module" .= m]
  toJSON (LocalReading ps) = object ["functorium" .= ps]
  toJSON (DocumentReading d) = object ["document" .= d]

instance FromJSON p => FromJSON (Reading p) where
  parseJSON = presentFields $ withObject "reading" $ \o -> case KeyMap.lookup "document" o of
    Nothing | KeyMap.member "functorium" o, KeyMap.size o == 1 ->
      LocalReading <$> o .: "functorium"
    Just d | KeyMap.size o == 1 -> DocumentReading <$> parseJSON d
    _ -> do
      unless (all (`elem` ["module","package","version"]) (KeyMap.keys o)) (fail "Unknown reading field")
      pkg <- o .: "package"
      version <- maybe (built (packageName pkg)) pure =<< o .:? "version"
      ModuleReading pkg version <$> o .: "module"

built :: Text -> Parser Text
built p = maybe (fail ("Package outside build " ++ Text.unpack p)) pure (lookup p sourceVersions)

instance ToJSON PackageRecord where toJSON = genericToJSON (fields "pkg")
instance FromJSON PackageRecord where parseJSON = genericParseJSON (fields "pkg")
instance ToJSON p => ToJSON (ModuleF p) where toJSON = genericToJSON (fields "mod")
instance FromJSON p => FromJSON (ModuleF p) where parseJSON = genericParseJSON (fields "mod")
instance ToJSON p => ToJSON (OtherClass p) where toJSON = genericToJSON opts
instance FromJSON p => FromJSON (OtherClass p) where parseJSON = genericParseJSON opts
instance ToJSON p => ToJSON (ClassF p) where toJSON = genericToJSON (fields "cls")
instance FromJSON p => FromJSON (ClassF p) where parseJSON = genericParseJSON (fields "cls")
instance ToJSON p => ToJSON (DocumentF p) where toJSON = genericToJSON opts
instance FromJSON p => FromJSON (DocumentF p) where
  parseJSON = withObject "document" $ \o -> do
    key <- o .: "pin"
    let release p v = "https://hackage.haskell.org/package/" <> p <> "-" <> v
        sourceUrl = case key of
          GitRevision repo rev path -> Just (repo <> "/blob/" <> rev <> "/" <> path)
          Release p v -> Just (release p v)
          ReleaseFile p v path -> Just ("https://hackage-content.haskell.org/package/" <> p <> "-" <> v <> "/src/" <> path)
          _ -> Nothing
    case sourceUrl of
      Nothing -> genericParseJSON opts (Object o)
      Just link -> do
        c <- o .: "citation"
        case KeyMap.lookup "url" c of
          Just value -> do
            unless (value == String link) (fail "Stale source citation")
            genericParseJSON opts (Object o)
          Nothing -> do
            let filled = Object (KeyMap.insert "url" (String link) c)
            d <- genericParseJSON opts (Object (KeyMap.insert "citation" filled o))
            pure d {citation = (citation d) {url = FromPin link}}
instance ToJSON Citation where toJSON = genericToJSON opts
instance FromJSON Citation where parseJSON = presentFields $ genericParseJSON opts
instance ToJSON Target where toJSON = genericToJSON opts
instance FromJSON Target where parseJSON = closedTag (genericParseJSON opts)
instance ToJSON DocumentLocation where toJSON = genericToJSON opts
instance FromJSON DocumentLocation where parseJSON = closedTag (genericParseJSON opts)
parseSetId :: Text -> Parser LawSetId
parseSetId = parseName (Text.pack . show) ExternalSet

instance ToJSON Pin where toJSON = genericToJSON opts
instance FromJSON Pin where
  parseJSON v = withObject "pin" (\o -> do
    tag <- o .: "kind" :: Parser Text
    args <- o .: "contents"
    unless (KeyMap.size o == 2) (fail "Unknown pin field")
    case (tag,args :: [Value]) of
      ("moduleSource",[String p,String m]) -> ModuleSource p <$> built p <*> pure m
      ("release",[String p]) -> Release p <$> built p
      ("releaseFile",[String p,String path]) -> ReleaseFile p <$> built p <*> pure path
      _ -> genericParseJSON opts v) v
instance ToJSON Extent where toJSON = genericToJSON opts
instance FromJSON Extent where parseJSON = closedShape (genericParseJSON opts)
instance ToJSON Precision
instance FromJSON Precision
instance ToJSON Polarity
instance FromJSON Polarity
instance ToJSON Attitude
instance FromJSON Attitude
instance ToJSON Wording where toJSON = genericToJSON opts
instance FromJSON Wording where parseJSON = closedShape (genericParseJSON opts)
instance ToJSON NamedHead
instance FromJSON NamedHead
instance ToJSON Owner where
  toJSON who = case who of
    ClassOwner c -> object ["class" .= c]
    PresentationOwner f -> object ["presentation" .= f]
    SetOwner k -> object ["set" .= show k]
instance FromJSON Owner where
  parseJSON = withObject "law owner" $ \o -> do
    unless (KeyMap.size o == 1) (fail "Expected exactly one law owner")
    if KeyMap.member "class" o then ClassOwner <$> o .: "class"
    else if KeyMap.member "presentation" o then PresentationOwner <$> o .: "presentation"
    else SetOwner <$> (o .: "set" >>= parseSetId)

instance ToJSON LawRef where toJSON = genericToJSON opts
instance FromJSON LawRef where parseJSON = genericParseJSON opts
instance ToJSON Passage where toJSON = genericToJSON opts
instance FromJSON Passage where parseJSON = genericParseJSON opts
instance ToJSON EditorialStatement where toJSON = genericToJSON opts
instance FromJSON EditorialStatement where parseJSON = genericParseJSON opts
instance ToJSON Reason where toJSON = genericToJSON opts
instance FromJSON Reason where parseJSON = closedTag (genericParseJSON opts)
instance ToJSON Review where toJSON = genericToJSON opts
instance FromJSON Review where parseJSON = genericParseJSON opts
instance ToJSON Site where toJSON = genericToJSON opts
instance FromJSON Site where parseJSON = presentFields $ genericParseJSON opts
instance ToJSON Location where toJSON = genericToJSON opts
instance FromJSON Location where parseJSON = genericParseJSON opts
instance ToJSON Proposal where toJSON = genericToJSON opts
instance FromJSON Proposal where parseJSON = closedTag (genericParseJSON opts)
instance ToJSON ReadingItem where toJSON = genericToJSON opts
instance FromJSON ReadingItem where parseJSON = closedTag (genericParseJSON opts)
instance ToJSON Omission
instance FromJSON Omission
instance ToJSON Gap
instance FromJSON Gap
instance ToJSON Provenance
instance FromJSON Provenance
instance ToJSON LawKind
instance FromJSON LawKind
