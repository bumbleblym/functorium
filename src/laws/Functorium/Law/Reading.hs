{-# OPTIONS_GHC -O0 #-}
{-# LANGUAGE DeriveTraversable, DeriveGeneric, OverloadedStrings #-}

-- | Independent evidence for the law book. Only the tree is stored. Class,
-- method and publication addresses are projections of its containment edges.
module Functorium.Law.Reading
  ( Owner (..), Force (..), OurStatement (..), Support (..), Pin (..), validateEvidence
  , Outcome (..), caseOutcome, LawCase (..), LawRecord (..), PackageRecord (..)
  , ModuleDocs, ModuleF (..), ClassDocs, ClassF (..), OtherClass (..), ModuleName
  , Document, DocumentF (..), DocumentKind (..), DocumentLocation (..), Citation (..)
  , Passage (..), Assertion (..), passagesOf, flatten, lawLocations, Target (..), Scope (..), Spelling (..)
  , Location (..), Origin (..), LawRef (..), Disposition (..), Gap (..), Omission (..)
  , Documented (..), Correction (..), LawReading (..), Provenance (..), LawKind (..)
  , parseSetId, validateReadings, lawSections, lawReadings, location
  ) where

import Control.Monad (unless, forM_, foldM, guard)
import Data.Aeson
import Data.Aeson.Types (Parser)
import qualified Data.Aeson.KeyMap as KeyMap
import Data.Char (toLower, isSpace, isDigit, isHexDigit)
import Data.Foldable (toList)
import Data.Graph (SCC (..), stronglyConnComp)
import Data.List (nub, sort)
import Data.List.NonEmpty (NonEmpty (..))
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import Data.Text (Text)
import qualified Data.Text as Text
import GHC.Generics (Generic)
import Functorium.Declarations (ClassDecl (..), declarations, methodLabel, packageVersions)
import Functorium.Law.Syntax (LawSetId)
import Functorium.Identifiers (ClassId, PresentationId, Package)

data LawRecord = LawRecord { recordPackages :: [PackageRecord], documents :: [Document], ourStatements :: [OurStatement] }
  deriving (Eq,Show,Generic)
data PackageRecord = PackageRecord { pkgName :: Package, pkgVersion :: Text, pkgModules :: [ModuleDocs] }
  deriving (Eq,Show,Generic)
type ModuleName = Text
type ModuleDocs = ModuleF Passage
type ClassDocs = ClassF Passage
type Document = DocumentF Passage

data OtherClass p = OtherClass Text (Maybe [p]) [(Text,Maybe [p])]
  deriving (Eq,Show,Generic,Functor,Foldable,Traversable)
data ModuleF p = ModuleDocs
  { modName :: ModuleName, modHeader :: [p]
  , modSections :: [(Text,[p])], modClasses :: [ClassF p]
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
  , kind :: DocumentKind, entries :: [(DocumentLocation,NonEmpty p)] }
  deriving (Eq,Show,Generic,Functor,Foldable,Traversable)
-- A URL is a convenience for navigation. This key identifies the exact release.
data Pin = Doi Text | ArXiv Text | GitRevision Text Text Text
         | Archived Text Text | Release Text Text
  deriving (Eq,Ord,Show,Generic)
data DocumentKind = Paper | Report | Wiki | Proposal | LawLibrary | PackageDocs | Readme
  deriving (Eq,Show,Generic)
data DocumentLocation = Section Text | Page Int | Equation Text
  deriving (Eq,Ord,Show,Generic)
data Citation = Citation { title :: Text, authors :: [Text], year :: Maybe Int, url :: Text }
  deriving (Eq,Ord,Show,Generic)

-- A credit identifies a precise location. A cross-reference addresses the
-- whole class, module or document, even when it has no separate laws section.
data Location = ClassDoc ClassId | MethodDoc ClassId Text | ModuleHeader ModuleName | ModuleSection ModuleName Text
              | OtherClassDoc ModuleName Text | OtherMethodDoc ModuleName Text Text
              | FunctionDoc ModuleName Text | Publication Citation DocumentLocation
  deriving (Eq,Ord,Show,Generic)
data Target = ClassTarget ClassId | ModuleTarget ModuleName | DocumentTarget Text
  deriving (Eq,Ord,Show,Generic)
data Origin = Haddock Package Text Location | DocumentAt Citation DocumentLocation deriving (Eq,Show)
data LawReading = LawReading { readingSource :: Origin, readingEntries :: [Documented] } deriving (Eq,Show)

-- Exactly one owner. Neither a presentation nor a set repeats its context class.
data Owner = ClassOwner ClassId | PresentationOwner PresentationId | SetOwner LawSetId
  deriving (Eq,Ord,Show,Generic)
data LawRef = LawRef { lawOwner :: Owner, lawName :: Text } deriving (Eq,Ord,Show,Generic)

-- This is a reading of the wording of a particular claim, independent
-- of any subsequent observation. Denial asserts a counterexample.
data Force = Required | Ideal | Only (NonEmpty Text) | Denial deriving (Eq,Ord,Show,Generic)
data OurStatement = OurStatement LawRef Provenance LawKind deriving (Eq,Ord,Show,Generic)
data Omission = Deprecated | InstanceSpecific deriving (Eq,Ord,Show,Generic)
data Gap = Leastness | Operational | Totality | Complexity deriving (Eq,Ord,Show,Generic)
data Disposition = Written LawRef Force | Refers Target Text | Omitted Omission Text | Outside Gap Text
  deriving (Eq,Ord,Show,Generic)

-- Restatements add scope around the literal equation. Changes of typography
-- use closed rules. A formalisation records the phrase and its independently
-- reviewed equation. An erratum pairs the faulty equation with a repair.
data Correction
  = Restated Text Scope | Notation Text Spelling
  | Formalised Text Text Text | Erratum Text Text Text
  deriving (Eq,Ord,Show,Generic)
data Scope = UnderHypothesis Text | WithDefinitions (NonEmpty (Text,Text)) | DefaultOf Text
  deriving (Eq,Ord,Show,Generic)
data Spelling = QualifyFunction (NonEmpty (Text,Text)) | Group (NonEmpty Text) | Ungroup (NonEmpty Text)
              | IgnoredArgument | PrefixSeq Text (Maybe Text) | SectionOf Text Text
              | InfixApplications Text Text (NonEmpty (Text,Text)) [(Text,Text)] [(Text,Text)]
              | QualifyFold Text Text | NegatedEquality | BooleanPremise [(Text,Text)] | DropQualifier Text
  deriving (Eq,Ord,Show,Generic)
-- The source owns the quotation. An assertion links it to one law or
-- disposition. In particular a single paragraph can state several laws.
data Passage = Passage { quotationText :: Text, assertions :: NonEmpty Assertion }
  deriving (Eq,Ord,Show,Generic)
data Assertion = Assertion
  { assertionEquation :: Maybe Text
  , assertionCorrection :: Maybe Correction
  , assertionDisposition :: Disposition
  } deriving (Eq,Ord,Show,Generic)

-- Flat projection for the checker and consumers. Never stored in the record.
data Documented = Claim
  { docPassage :: Text
  , docEquation :: Maybe Text
  , docCorrection :: Maybe Correction
  , docDisposition :: Disposition
  } deriving (Eq,Show,Generic)

flatten :: [Passage] -> [Documented]
flatten ps = [Claim t q fix d | Passage t as <- ps, Assertion q fix d <- toList as]

passagesOf :: [Documented] -> [Passage]
passagesOf es =
  [Passage t as | t <- nub (map docPassage es),
   a:rest <- [[Assertion q fix d | Claim u q fix d <- es, t == u]], let as = a :| rest]

data Provenance = Derived | Corrected | Proposed deriving (Eq,Ord,Show,Generic)
data LawKind = Structural | Coherence deriving (Eq,Ord,Show,Generic)
-- One measured comparison, independent of the wording of a requirement.
data Outcome = Agrees | Differs deriving (Eq,Show,Generic)

data Support = ByQuotation | ByReason Text deriving (Eq,Show,Generic)
data LawCase = LawCase
  { caseLaw :: LawRef, caseInstance :: Text, caseInput :: Text
  , caseSupport :: Support, caseLeft :: Text, caseRight :: Text
  } deriving (Eq,Show,Generic)
caseOutcome :: LawCase -> Outcome
caseOutcome t = if caseLeft t == caseRight t then Agrees else Differs

instance ToJSON LawCase where toJSON = genericToJSON (fields "case")
instance FromJSON LawCase where parseJSON = genericParseJSON (fields "case")



location :: Origin -> Location
location (Haddock _ _ l) = l
location (DocumentAt c at) = Publication c at

lawSections :: LawRecord -> [(ClassId,Text)]
lawSections record =
  [(clsName c,anchor) | p <- recordPackages record, m <- pkgModules p,
    (anchor,_) <- modSections m, anchor == "laws", c <- modClasses m]

lawLocations :: LawRecord -> Map.Map LawRef (Set.Set Location)
lawLocations record = Map.fromListWith Set.union
  [(r,Set.singleton (location s)) | LawReading s es <- lawReadings record, e <- es,
    Written r _ <- [docDisposition e]]

exportsOf :: ModuleDocs -> [(Location,[Passage])]
exportsOf m =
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
  check "package versions" [(pkgName p,pkgVersion p) | p <- packages] packageVersions
  check "modules" [(pkg,modName m) | (pkg,m) <- ms] (nub owners)
  forM_ ms $ \(_,m) -> unless (all (nonblank . fst) (modSections m)) (Left "Empty module section")
  check "unambiguous public module names" (map (modName . snd) ms) (nub (map snd owners))
  forM_ ms $ \(_,m) -> do
    let unique ns = all nonblank ns && nub ns == ns
        extra = modAdditional m
    unless (unique (map fst (modFunctions m)) && unique [k | OtherClass k _ _ <- extra] &&
            and [unique (map fst xs) | OtherClass _ _ xs <- extra]) (Left "Invalid public export inventory")
  check "declarations"
    [(pkg,modName m,clsName c,sort (map fst (clsMethods c))) | (pkg,m) <- ms, c <- modClasses m]
    [(classPackage d,classModule d,classId d,sort (map methodLabel (methods d))) | d <- declarations]
  let lists = [ps | (_,m) <- ms, (_,ps) <- exportsOf m] ++ [modHeader m | (_,m) <- ms] ++ [ps | (_,m) <- ms, (_,ps) <- modSections m] ++
              [ps | (_,m) <- ms, c <- modClasses m, ps <- clsDoc c : map snd (clsMethods c)] ++
              [toList ps | d <- documents record, (_,ps) <- entries d]
  forM_ lists $ \ps -> unless (passagesOf (flatten ps) == ps) (Left "Split passage")
  let ds = documents record
      ids = map documentId ds
      valid (Page n) = n > 0
      valid (Section s) = nonblank s
      valid (Equation s) = nonblank s
  unless (all nonblank ids && ids == nub ids && nub (map pin ds) == map pin ds) (Left "Duplicate document")
  forM_ ds $ \d -> do
    let c = citation d
    unless (validPin (pin d) && nonblank (title c) && nonblank (url c) && not ("#page=" `Text.isInfixOf` url c) &&
            all nonblank (authors c) &&
            all (>0) (year c) && all (valid . fst) (entries d))
      (Left "Missing document citation or location")

validPin :: Pin -> Bool
validPin (Doi n) = case Text.splitOn "/" n of
  k:x:xs -> Text.isPrefixOf "10." k && digits (Text.drop 3 k) && all nonblank (x:xs)
  _ -> False
validPin (ArXiv n) = case Text.splitOn "v" n of
  [key,v] -> digits v && not (Text.isPrefixOf "0" v) && case Text.splitOn "." key of
    [a,b] -> digits a && digits b && Text.length a == 4 && Text.length b `elem` [4,5]
    _ -> False
  _ -> False
validPin (GitRevision repo commit path) =
  Text.isPrefixOf "https://" repo && Text.length commit `elem` [40,64] && Text.all isHexDigit commit &&
  all (\k -> nonblank k && k `notElem` [".",".."]) (Text.splitOn "/" path)
validPin (Archived date link) = case Text.splitOn "-" date of
  [y,m,d] -> map Text.length [y,m,d] == [4,2,2] && all digits [y,m,d] &&
             m >= "01" && m <= "12" && d >= "01" && d <= "31" && "https://" `Text.isPrefixOf` link
  _ -> False
validPin (Release pkg version) = nonblank pkg && all digits (Text.splitOn "." version)

digits :: Text -> Bool
digits s = not (Text.null s) && Text.all isDigit s

nonblank :: Text -> Bool
nonblank = not . Text.null . Text.strip

normal :: Text -> Text
normal = Text.filter (not . isSpace) . Text.replace "==" "=" . Text.replace "≡" "="

-- Never take a second, hand-copied conclusion from a restatement.
scope :: Scope -> Text -> Maybe Text
scope (UnderHypothesis h) q | nonblank h = Just (h <> " ⇒ " <> q)
scope (DefaultOf lhs) q | nonblank lhs = Just (lhs <> " = " <> q)
scope (WithDefinitions ds) q
  | all (\(n,t) -> nonblank n && nonblank t) ds =
      Just (foldr (\(n,t) body -> "let " <> n <> " = " <> t <> " in " <> body) q ds)
scope _ _ = Nothing

-- These are changes of concrete syntax, not general substitutions. Apply
-- each rule to the source, preserving all untouched operands and operators.
applySpelling :: Spelling -> Text -> Maybe Text
applySpelling spell q = case spell of
  QualifyFunction edits -> foldM qualifyFunction q edits
  Group parts -> foldM (wrap True) q parts
  Ungroup parts -> foldM (wrap False) q parts
  IgnoredArgument -> replace " _ = " " = \\_ -> " q
  PrefixSeq arg ignored -> do
    guard (nonblank arg)
    (before,after) <- split (arg <> " `seq` ") q
    rhs <- case ignored of
      Nothing -> pure after
      Just binder -> do
        guard (nonblank binder)
        body <- Text.stripPrefix ("\\" <> binder <> " -> ") after
        guard (binder `notElem` Text.words body)
        pure ("\\_ -> " <> body)
    pure (before <> "seq " <> arg <> " (" <> rhs <> ")")
  SectionOf op arg -> do
    guard (all nonblank [op,arg])
    let infixName = "`" <> op <> "`"
    case Text.stripPrefix ("(" <> infixName <> " " <> arg <> ")") q of
      Just rhs -> pure ("\\x -> " <> op <> " x " <> arg <> rhs)
      Nothing -> replace ("(" <> arg <> " " <> infixName <> ")") (op <> " " <> arg) q
  QualifyFold prefix conversion -> qualify prefix conversion
  DropQualifier n -> do
    let (prefix,base) = Text.breakOnEnd "." n
    guard (nonblank prefix && nonblank base)
    replace n base q
  BooleanPremise defs -> do
    (predicate,rhs) <- split " ==> " q
    guard (nonblank predicate)
    body <- case defs of
      [] -> pure rhs
      d:ds -> scope (WithDefinitions (d :| ds)) rhs
    scope (UnderHypothesis (predicate <> " = True")) body
  NegatedEquality -> replace " ≢ " " = " q
  InfixApplications op fn operands operators defs -> do
    guard (all nonblank [op,fn])
    let rename text (lhs,rhs) = do
          guard (nonblank lhs && nonblank rhs)
          replace (" " <> lhs <> " ") (" " <> rhs <> " ") text
        prefix text (a,b) = do
          guard (all nonblank [a,b])
          let term x = if " " `Text.isInfixOf` x && not ("(" `Text.isPrefixOf` x && ")" `Text.isSuffixOf` x)
                       then "(" <> x <> ")" else x
          replace (a <> " " <> op <> " " <> b) (fn <> " " <> term a <> " " <> term b) text
    renamed <- foldM rename q operators
    converted <- foldM prefix renamed operands
    guard (not (op `Text.isInfixOf` converted))
    case defs of
      [] -> pure converted
      d:ds -> scope (WithDefinitions (d :| ds)) converted
  where
    qualifyFunction text (before,after) = do
      guard (nonblank before && before /= after && Text.replace "Function." "" after == before &&
             before `Text.isInfixOf` text)
      pure (Text.replace before after text)
    qualify prefix conversion = do
      (lhs,rhs) <- split " = " q
      guard (nonblank conversion && prefix `elem` ["List.","NonEmpty."] && rhs == lhs <> " . " <> conversion)
      pure (lhs <> " = " <> prefix <> rhs)
    split needle text = case Text.splitOn needle text of
      [l,r] -> Just (l,r)
      _ -> Nothing
    replace old new text = do
      (l,r) <- split old text
      pure (l <> new <> r)
    wrap add text part = do
      guard (nonblank part)
      let wrapped = "(" <> part <> ")"
      if add then replace part wrapped text else replace wrapped part text

matches :: Documented -> Text -> Bool
matches e t = case (docEquation e, docCorrection e) of
  (Just q, Nothing) -> same q
  (Just q, Just (Restated why how)) ->
    nonblank why && normal q `Text.isInfixOf` normal t && maybe False same (scope how q)
  (Just q, Just (Notation why spelling)) ->
    nonblank why && not (same q) && maybe False same (applySpelling spelling q)
  (Just q, Just (Erratum why faulty replacement)) ->
    nonblank why && normal faulty == normal q && not (same q) && same replacement
  (Nothing, Just (Formalised why phrase rendering)) ->
    nonblank why && nonblank phrase && phrase `Text.isInfixOf` docPassage e && same rendering
  _ -> False
  where same q = nonblank q && normal t == normal q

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
    refs ps = [k | e <- flatten ps, Refers k _ <- [docDisposition e]]

validateReadings :: LawRecord -> [(LawRef, Text)] -> Either Text ()
validateReadings record book = do
  inventory record
  let readings = lawReadings record
      rows = [(location s,es) | LawReading s es <- readings]
      refs = targets record
      nodes = [(k,k,ks) | (k,ks) <- Map.toList refs]
      printed = Map.fromList book
      ours = [r | OurStatement r _ _ <- ourStatements record]
      claims = [r | (_,es) <- rows, e <- es, Written r _ <- [docDisposition e]]
      diff a b = Text.pack . show . Set.toList $ Set.difference a b
  unless (length rows == Set.size (Set.fromList (map fst rows))) (Left "Duplicate law source")
  unless (length book == Map.size printed) (Left "Duplicate law reference")
  unless (nub ours == ours && null [r | r <- ours, r `elem` claims])
    (Left "Duplicate or conflicting authorship")
  let forwards = Set.fromList (claims ++ ours)
      backwards = Map.keysSet printed
  unless (forwards == backwards) $
    Left ("Missing citations " <> diff forwards backwards <> ", missing readings " <> diff backwards forwards)
  let publications = Map.fromListWith Set.union
        [(f,Set.singleton loc) | (LawRef (PresentationOwner f) _,ls) <- Map.toList (lawLocations record),
                                 loc@Publication{} <- Set.toList ls]
  unless (all ((== 1) . Set.size) publications) (Left "Ambiguous presentation source")
  forM_ rows $ \(l,es) -> do
    unless (nub es == es) (Left ("Duplicate passage at " <> Text.pack (show l)))
    forM_ es $ \e -> do
      let quote = docPassage e
          problem msg = Left (msg <> " at " <> Text.pack (show l) <> " in " <> quote)
          reason why = unless (nonblank why && docCorrection e == Nothing) (problem "Invalid reason")
      unless (nonblank quote && all (\t -> nonblank t && t `Text.isInfixOf` quote) (docEquation e))
        (problem "Invalid passage or equation")
      case docDisposition e of
        Omitted _ why -> reason why
        Outside _ why -> reason why
        Refers k why -> do
          reason why
          unless (Map.member k refs) (problem "Unknown reference")
        Written r force -> do
          let negative = case docCorrection e of Just (Notation _ NegatedEquality) -> True; _ -> False
          unless (negative == (force == Denial)) (problem "Counterexample and quotation disagree")
          case force of
            Only names -> unless (all nonblank names && all (`Text.isInfixOf` quote) names &&
                                  nub (toList names) == toList names) (problem "Missing instance name")
            _ -> pure ()
          unless (maybe False (matches e) (Map.lookup r printed))
            (problem ("Printed equation differs for " <> Text.pack (show r)))
  forM_ [ls | CyclicSCC ls <- stronglyConnComp nodes] $ \ls ->
    Left ("Cyclic law sources " <> Text.pack (show ls))

-- Relate observations to the assertions independently of how GHC ran them.
-- The caller supplies instance heads from its declaration inventory.
validateEvidence :: (LawRef -> Text -> Bool) -> LawRecord -> [LawCase] -> Either Text ()
validateEvidence known record results = do
  let writes = [(r,f,docPassage e) | LawReading _ es <- lawReadings record, e <- es,
                                    Written r f <- [docDisposition e]]
      stated = Set.fromList ([r | (r,_,_) <- writes] ++ [r | OurStatement r _ _ <- ourStatements record])
      denials = [(r,normal q) | (r,Denial,q) <- writes]
      matchesWitness t (r,q) = caseLaw t == r && caseOutcome t == Differs && caseSupport t == ByQuotation &&
        case dropThrough (normal (caseInput t)) q >>= dropThrough (normal (caseLeft t)) of
          Just rest -> normal (caseRight t) `Text.isInfixOf` rest
          Nothing -> False
      dropThrough needle q = let (_,after) = Text.breakOn needle q
                             in if Text.null after then Nothing else Just (Text.drop (Text.length needle) after)
      keys = [(caseLaw t,caseInstance t,caseInput t) | t <- results]
  unless (nub keys == keys) (Left "Duplicate observation")
  forM_ results $ \t -> do
    unless (caseLaw t `Set.member` stated && known (caseLaw t) (caseInstance t) &&
            all nonblank [caseInput t,caseLeft t,caseRight t]) (Left "Unknown observation")
    case caseSupport t of
      ByReason why -> unless (nonblank why) (Left "Unbacked observation")
      ByQuotation -> unless (any (matchesWitness t) denials) (Left "Observation has no matching quotation")
  forM_ denials $ \d -> unless (any (`matchesWitness` d) results) (Left "Unevaluated documented counterexample")

lower :: String -> String
lower (h:t) = toLower h : t
lower [] = []

opts :: Options
opts = defaultOptions { sumEncoding = TaggedObject "kind" "contents", constructorTagModifier = lower
                      , rejectUnknownFields = True, omitNothingFields = True }

fields :: String -> Options
fields prefix = opts { fieldLabelModifier = lower . drop (length prefix) }

instance ToJSON LawRecord where
  toJSON r = object ["packages" .= recordPackages r, "documents" .= documents r, "ours" .= ourStatements r]
instance FromJSON LawRecord where
  parseJSON = withObject "law record" $ \o -> do
    unless (KeyMap.size o == 3) (fail "Expected packages, documents and editorial statements")
    LawRecord <$> o .: "packages" <*> o .: "documents" <*> o .: "ours"
instance ToJSON PackageRecord where toJSON = genericToJSON (fields "pkg")
instance FromJSON PackageRecord where parseJSON = genericParseJSON (fields "pkg")
instance ToJSON p => ToJSON (ModuleF p) where toJSON = genericToJSON (fields "mod")
instance FromJSON p => FromJSON (ModuleF p) where parseJSON = genericParseJSON (fields "mod")
instance ToJSON p => ToJSON (OtherClass p) where toJSON = genericToJSON opts
instance FromJSON p => FromJSON (OtherClass p) where parseJSON = genericParseJSON opts
instance ToJSON p => ToJSON (ClassF p) where toJSON = genericToJSON (fields "cls")
instance FromJSON p => FromJSON (ClassF p) where parseJSON = genericParseJSON (fields "cls")
instance ToJSON p => ToJSON (DocumentF p) where toJSON = genericToJSON opts
instance FromJSON p => FromJSON (DocumentF p) where parseJSON = genericParseJSON opts
instance ToJSON Citation where toJSON = genericToJSON opts
instance FromJSON Citation where parseJSON = genericParseJSON opts
instance ToJSON Target where toJSON = genericToJSON opts
instance FromJSON Target where parseJSON = genericParseJSON opts
instance ToJSON DocumentLocation where toJSON = genericToJSON opts
instance FromJSON DocumentLocation where parseJSON = genericParseJSON opts
instance ToJSON Scope where toJSON = genericToJSON opts
instance FromJSON Scope where parseJSON = genericParseJSON opts
instance ToJSON Spelling where toJSON = genericToJSON opts
instance FromJSON Spelling where parseJSON = genericParseJSON opts
parseSetId :: Text -> Parser LawSetId
parseSetId key = case [i | i <- [minBound..maxBound], Text.pack (show i) == key] of
  [i] -> pure i
  _ -> fail "Unknown law set"

instance ToJSON Pin where toJSON = genericToJSON opts
instance FromJSON Pin where parseJSON = genericParseJSON opts
instance ToJSON Force where toJSON = genericToJSON opts
instance FromJSON Force where parseJSON = genericParseJSON opts
instance ToJSON Support where toJSON = genericToJSON opts
instance FromJSON Support where parseJSON = genericParseJSON opts
instance ToJSON OurStatement where toJSON = genericToJSON opts
instance FromJSON OurStatement where parseJSON = genericParseJSON opts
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
instance ToJSON DocumentKind
instance FromJSON DocumentKind
instance ToJSON Passage where toJSON = genericToJSON opts
instance FromJSON Passage where parseJSON = genericParseJSON opts
instance ToJSON Assertion where toJSON = genericToJSON (fields "assertion")
instance FromJSON Assertion where parseJSON = genericParseJSON (fields "assertion")
instance ToJSON Location where toJSON = genericToJSON opts
instance FromJSON Location where parseJSON = genericParseJSON opts
instance ToJSON Correction where toJSON = genericToJSON opts
instance FromJSON Correction where parseJSON = genericParseJSON opts
instance ToJSON Disposition where toJSON = genericToJSON opts
instance FromJSON Disposition where parseJSON = genericParseJSON opts
instance ToJSON Omission
instance FromJSON Omission
instance ToJSON Gap
instance FromJSON Gap
instance ToJSON Provenance
instance FromJSON Provenance
instance ToJSON LawKind
instance FromJSON LawKind
