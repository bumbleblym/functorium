-- The audit traverses the source tree once per splice. Keep the many generic codecs cheap to build.
{-# OPTIONS_GHC -O0 #-}
{-# LANGUAGE DeriveTraversable, DeriveGeneric, OverloadedStrings #-}

-- | Independent evidence for the law book. Only the tree is stored. Class,
-- method and publication addresses are projections of its containment edges.
module Functorium.Law.Reading
  ( Owner (..), Force (..), NamedHead (..), ScopeRule (..), Decision (..), decisions, binds, editorialClaims, Pin (..), validateEvidence
  , Subject (..), Level (..), supportLevel, Outcome (..), caseOutcome, Observation (..), LawRecord (..), PackageRecord (..)
  , ModuleDocs, ModuleF (..), ClassDocs, ClassF (..), OtherClass (..), ModuleName
  , Document, DocumentF (..), DocumentKind (..), DocumentLocation (..), Citation (..)
  , Passage (..), Assertion (..), passagesOf, flatten, lawLocations, Target (..), Scope (..), Spelling (..), Rendering (..)
  , Location (..), Origin (..), LawRef (..), Disposition (..), Proposal (..), Gap (..), Omission (..)
  , Documented (..), Correction (..), LawReading (..), Provenance (..), LawKind (..)
  , publicAddress, parseSetId, validatePortable, validateReadings, lawSections, lawReadings, location
  ) where

import Control.Monad (when, unless, forM_, foldM, guard)
import Data.Aeson
import Data.Aeson.Types (Parser)
import qualified Data.Aeson.KeyMap as KeyMap
import Data.Char (isLower, isUpper, isAlphaNum, toLower, isSpace, isDigit, isHexDigit)
import Data.Foldable (toList)
import Data.Graph (SCC (..), stronglyConnComp)
import Data.List (nub, sort, (\\))
import Data.List.NonEmpty (NonEmpty (..))
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import Data.Text (Text)
import qualified Data.Text as Text
import GHC.Generics (Generic)
import Functorium.Declarations (ClassDecl (..), declarations, methodLabel, packageVersions)
import Functorium.Law.Syntax (Grouping (..), LawSetId (..))
import Functorium.Identifiers (ClassId, PresentationId, Package, parseName)

data LawRecord = LawRecord { recordPackages :: [PackageRecord], documents :: [Document], ourStatements :: [Passage]
                           , sourceImports :: [Text] }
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
         | Retrieved Text Text (Maybe Text) (Maybe Text) | Release Text Text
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
            | Within Target DocumentLocation | PackageFile Package Text | Pinned Pin
  deriving (Eq,Ord,Show,Generic)
data Origin = Haddock Package Text Location | DocumentAt Citation DocumentLocation deriving (Eq,Show)
data LawReading = LawReading { readingSource :: Origin, readingEntries :: [Documented] } deriving (Eq,Show)

-- Exactly one owner. Neither a presentation nor a set repeats its context class.
data Owner = ClassOwner ClassId | PresentationOwner PresentationId | SetOwner LawSetId
  deriving (Eq,Ord,Show,Generic)
data LawRef = LawRef { lawOwner :: Owner, lawName :: Text } deriving (Eq,Ord,Show,Generic)

-- This is a reading of the wording of a particular claim, independent
-- of any subsequent observation. Denial asserts a counterexample.
-- A named unary head records its bound variables, independent of GHC’s
-- spelling. A denial points at three exact ranges of its own quotation.
data NamedHead = NamedHead Text [Text] deriving (Eq,Ord,Show,Generic)
type Range = (Int,Int)
data Force = Required | Ideal | Only (NonEmpty NamedHead)
           | Denial Text Range Range Range deriving (Eq,Ord,Show,Generic)
data Omission = Deprecated | InstanceSpecific deriving (Eq,Ord,Show,Generic)
data Gap = Leastness | Operational | Totality | Complexity deriving (Eq,Ord,Show,Generic)
-- A replacement list is complete. A published prerequisite may be
-- inherited in the proposed graph, even when its source draws an arrow.
data Proposal = Introduce Text Text | ParentsOf Text [Text] | RequireParent Text Text
              | Withdraw Text Text | Retire Text [Text] | Restate Text Text
              | WorksAs Text Text Text Text
              | MapsLaw Text LawRef LawRef
  deriving (Eq,Ord,Show,Generic)
data Disposition = Proposes Proposal | Written LawRef Force | Refers Target Text | Omitted Omission Text | Outside Gap Text
                 | Original LawRef Provenance LawKind | Explains ClassId
                 | Supports Text Subject Outcome | Summary ClassId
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
data Spelling = TupleSections | Group (NonEmpty Text) | Ungroup (NonEmpty Text)
              | IgnoredArgument | SectionOf Text Text
              | NegatedEquality | BooleanPremise
              | InfixNotation (NonEmpty (Text,Text)) [Spelling]
              | UnusedBinder Text | LocalDefinitions (NonEmpty (Text,Text))
  deriving (Eq,Ord,Show,Generic)
-- The second printer is supplied by the checked book or decoded syntax.
-- The record cannot provide a second copy of the equation.
type PrintLaw = Grouping -> Text
data Rendering = Rendering
  { printLaw :: PrintLaw
  , reprint :: [(Text,Text)] -> Maybe PrintLaw
  , infixReadings :: Text -> [PrintLaw]
  }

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

data Level = Stated | ByType | ByLaws | Supported deriving (Eq,Ord,Show,Generic)
instance ToJSON Level
instance FromJSON Level

supportLevel :: Bool -> Bool -> [Observation] -> Level
supportLevel typed justified cases
  | any ((==Agrees) . caseOutcome) cases = Supported
  | justified = ByLaws
  | typed = ByType
  | otherwise = Stated

data Observation = Observation
  { caseSubject :: Subject, caseInstance :: [Text], caseInput :: Text
  , caseSupport :: Text, caseLeft :: Text, caseRight :: Text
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
    (anchor,ps) <- modSections m, e <- flatten ps, Written (LawRef (ClassOwner c) _) _ <- [docDisposition e],
    c `elem` map clsName (modClasses m)]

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
  portableInventory record
  let packages = recordPackages record
      ms = [(pkgName p,m) | p <- packages, m <- pkgModules p]
      owners = [(classPackage d,classModule d) | d <- declarations]
      check what actual expected = unless (sort actual == sort expected) $
        Left ("Wrong law record " <> what <> " (missing or changed " <>
          Text.pack (show (Set.difference (Set.fromList expected) (Set.fromList actual))) <> ")")
  check "package versions" [(pkgName p,pkgVersion p) | p <- packages] packageVersions
  check "modules" [(pkg,modName m) | (pkg,m) <- ms] (nub owners)
  check "declarations"
    [(pkg,modName m,clsName c,sort (map fst (clsMethods c))) | (pkg,m) <- ms, c <- modClasses m]
    [(classPackage d,classModule d,classId d,sort (map methodLabel (methods d))) | d <- declarations]
  check "unambiguous public module names" (map (modName . snd) ms) (nub (map snd owners))

portableInventory :: LawRecord -> Either Text ()
portableInventory record = do
  let ms = [(pkgName p,m) | p <- recordPackages record, m <- pkgModules p]
      unique ns = all nonblank ns && nub ns == ns
  unless (unique (map (modName . snd) ms) && all (all digits . Text.splitOn "." . pkgVersion) (recordPackages record))
    (Left "Missing release or duplicate module")
  forM_ ms $ \(_,m) -> unless (unique (map fst (modSections m)) && all (unique . map fst . clsMethods) (modClasses m))
    (Left "Duplicate or empty section or method")
  forM_ ms $ \(_,m) -> do
    let extra = modAdditional m
    unless (unique (map fst (modFunctions m)) && unique [k | OtherClass k _ _ <- extra] &&
            and [unique (map fst xs) | OtherClass _ _ xs <- extra]) (Left "Invalid public export inventory")
  let lists = [ourStatements record] ++ [ps | (_,m) <- ms, (_,ps) <- exportsOf m] ++ [modHeader m | (_,m) <- ms] ++ [ps | (_,m) <- ms, (_,ps) <- modSections m] ++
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
  validPath path
validPin (Retrieved page date archive digest) = case Text.splitOn "-" date of
  [y,m,d] -> map Text.length [y,m,d] == [4,2,2] && all digits [y,m,d] &&
             m >= "01" && m <= "12" && d >= "01" && d <= "31" &&
             https page && all https archive && all (\h -> Text.length h == 64 && Text.all isHexDigit h) digest
  _ -> False
  where https = maybe False nonblank . Text.stripPrefix "https://"
validPin (Release pkg version) = nonblank pkg && all digits (Text.splitOn "." version)

validPath :: Text -> Bool
validPath path = all (\k -> nonblank k && k `notElem` [".",".."] &&
                    Text.all (\c -> not (isSpace c) && c `notElem` ("?#\\%" :: String)) k)
                  (Text.splitOn "/" path)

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
  TupleSections -> pure (Text.replace "(,())" "(\\a -> (a,()))" (Text.replace "((),)" "(\\a -> ((),a))" q))
  Group parts -> foldM (wrap True) q parts
  Ungroup parts -> foldM (wrap False) q parts
  IgnoredArgument -> replace " _ = " " = \\_ -> " q
  SectionOf op arg -> do
    guard (all nonblank [op,arg])
    let infixName = "`" <> op <> "`"
    case Text.stripPrefix ("(" <> infixName <> " " <> arg <> ")") q of
      Just rhs -> pure ("\\x -> " <> op <> " x " <> arg <> rhs)
      Nothing -> replace ("(" <> arg <> " " <> infixName <> ")") (op <> " " <> arg) q
  BooleanPremise -> do
    (predicate,rhs) <- split " ==> " q
    guard (nonblank predicate)
    scope (UnderHypothesis (predicate <> " = True")) rhs
  InfixNotation{} -> Nothing -- requires the actual expression tree
  LocalDefinitions ds -> scope (WithDefinitions ds) q
  UnusedBinder n -> do
    (first,_) <- Text.uncons n
    let identifier c = isAlphaNum c || c == '_' || c == '\''
    guard (isLower first && Text.all identifier n &&
           length (filter (==n) (Text.split (not . identifier) q)) == 1)
    replace ("\\" <> n <> " ->") "\\_ ->" q
  NegatedEquality -> replace " ≢ " " = " q
  where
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

-- Track each pair by its boundaries in the unparenthesised text.
-- Group and Ungroup may add or remove several pairs, but may not move
-- a pair from one operand to another. Empty parentheses denote a value.
groups :: Text -> Maybe [(Int,Int,Text)]
groups t = scan 0 0 [] (Text.unpack t)
  where
    scan _ _ [] [] = Just []
    scan i k stack ('(':xs) = scan (i+1) k ((i+1,k):stack) xs
    scan i k ((start,j):stack) (')':xs) =
      ((j,k,Text.take (i-start) (Text.drop start t)) :) <$> scan (i+1) k stack xs
    scan _ _ _ (')':_) = Nothing
    scan i k stack (_:xs) = scan (i+1) (k+1) stack xs
    scan _ _ _ [] = Nothing

-- A source may omit display parentheses only where the typed printer
-- needs none. Extra source groups must delimit complete subexpressions.
-- Both bounds use the same references and fixities as this rendering.
sameGrouping :: PrintLaw -> Text -> Bool
sameGrouping emit q
  | printed == q = True
  | bare printed /= bare q || units printed /= units q = False
  | otherwise = Just True == do
      book <- bounds printed
      quoted <- bounds q
      if subset quoted book
        then (`subset` quoted) <$> bounds (normal (emit RequiredGroups))
        else do
          allowed <- bounds (normal (emit AllGroups))
          pure (subset book quoted && all (`elem` allowed) quoted)
  where
    printed = normal (emit DisplayGroups)
    bare = Text.filter (`notElem` ("()" :: String))
    units = Text.count "()"
    bounds = fmap (map (\(i,j,_) -> (i,j))) . groups
    subset xs ys = null (xs \\ ys)

-- Check the declared steps exactly, then replay without grouping to
-- verify the parentheses independently, including in infix notation.
spells :: PrintLaw -> Text -> [Spelling] -> Bool
spells emit q steps = Just True == do
  let apply = foldM (flip applySpelling) q
      grouping Group{} = True
      grouping Ungroup{} = True
      grouping _ = False
  adjusted <- apply steps
  guard (normal adjusted == normal (emit DisplayGroups))
  if any grouping steps
    then sameGrouping emit . normal <$> apply (filter (not . grouping) steps)
    else pure True

-- An erratum supplies no spelling witness. Recover the possible steps
-- from the quotation and the checked printer, never from the replacement.
notationExplains :: Rendering -> Text -> Bool
notationExplains rendered q = any explains (printLaw rendered : infixReadings rendered (normal q))
  where
    sections = [SectionOf op arg | Just spans <- [groups q], (_,_,inside) <- spans,
                 [l,op,r] <- [Text.splitOn "`" inside], let arg = Text.strip (l <> r)]
    binders = [UnusedBinder n | body <- drop 1 (Text.splitOn "\\" q),
               let n = Text.takeWhile (not . isSpace) body]
    steps = [TupleSections,IgnoredArgument,BooleanPremise,NegatedEquality] ++ sections ++ binders
    variants = normal q : [normal v | step <- steps, Just v <- [applySpelling step q]]
    -- A leading Define premise always occupies one line of the printer.
    explains emit = any (sameGrouping emit) variants || case Text.lines (emit DisplayGroups) of
      d:_ | "let " `Text.isPrefixOf` d && " in" `Text.isSuffixOf` d ->
        explains (Text.unlines . drop 1 . Text.lines . emit)
      _ -> False

-- The record declares exactly which qualified occurrences may abbreviate
-- in the source. Never erase an instance qualifier in the printed law.
sourceTokens :: Text -> [Text]
sourceTokens = Text.groupBy (\a b -> token a == token b)
  where token c = isAlphaNum c || c `elem` ("_'.!#$%&*+/<=>?@\\^|-~:" :: String)

validImport :: Text -> Bool
validImport name = case reverse (Text.splitOn "." name) of
  occ:m:ms -> nonblank occ && all component (m:ms) &&
    (Text.all (\x -> isAlphaNum x || x == '_' || x == '\'') occ ||
     Text.all (`elem` ("!#$%&*+/<=>?@\\^|-~:" :: String)) occ)
  _ -> False
  where component part = case Text.uncons part of
          Just (c,cs) -> isUpper c && Text.all (\x -> isAlphaNum x || x == '_') cs
          _ -> False

checkRendering :: Set.Set Text -> Documented -> Rendering -> Either Text ()
checkRendering imports e rendered = case (fmap sourceCode (docEquation e), docCorrection e) of
  (Just q, Nothing) -> require (same q)
  (Just q, Just (Restated why how)) ->
    require (nonblank why && normal q `Text.isInfixOf` normal t && maybe False same (scope how q))
  (Just q, Just (Notation why spelling)) -> require $ nonblank why && not (same q) &&
    case spelling of
      InfixNotation names steps -> maybe False (\emit -> spells emit q steps) (reprint rendered (toList names))
      _ -> spells (printLaw rendered) q [spelling]
  (Just q, Just (Erratum why faulty replacement)) -> do
    unless (nonblank why && normal faulty == normal q && not (same q) && same replacement)
      (Left "Invalid erratum")
    when (notationExplains rendered q) (Left "Use notation for this spelling change")
  (Nothing, Just (Formalised why phrase rendering)) ->
    require (nonblank why && nonblank phrase && phrase `Text.isInfixOf` docPassage e && same rendering)
  _ -> Left "Missing or inconsistent source equation"
  where
    require ok = unless ok (Left "Printed equation differs")
    t = printLaw rendered DisplayGroups
    same q = nonblank q && normal t == normal q
    sourceCode = Text.concat . map abbreviate . sourceTokens
    abbreviate token | Set.member token imports = snd (Text.breakOnEnd "." token)
                     | otherwise = token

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

editorialClaims :: LawRecord -> [Disposition]
editorialClaims record = map docDisposition (flatten (ourStatements record))

validateReadings :: LawRecord -> [(LawRef, Rendering)] -> Either Text ()
validateReadings record book = inventory record >> validateContent record book

validatePortable :: LawRecord -> [(LawRef, Rendering)] -> Either Text ()
validatePortable record book = portableInventory record >> validateContent record book

validateContent :: LawRecord -> [(LawRef, Rendering)] -> Either Text ()
validateContent record book = do
  let readings = lawReadings record
      rows = [(location s,es) | LawReading s es <- readings]
      refs = targets record
      nodes = [(k,k,ks) | (k,ks) <- Map.toList refs]
      printed = Map.fromList book
      ours = [r | Original r _ _ <- editorialClaims record]
      claims = [r | (_,es) <- rows, e <- es, Written r _ <- [docDisposition e]]
      diff a b = Text.pack . show . Set.toList $ Set.difference a b
      imports = Set.fromList (sourceImports record)
      occurrences = Set.fromList [token | (_,es) <- rows, e <- es, Just q <- [docEquation e], token <- sourceTokens q]
  unless (all validImport imports && Set.size imports == length (sourceImports record) && imports `Set.isSubsetOf` occurrences)
    (Left "Invalid, duplicate or unused qualified source name")
  forM_ (flatten (ourStatements record)) $ \e -> do
    let valid = case docDisposition e of
          Proposes{} -> True
          Original{} -> True
          Explains{} -> True
          Summary{} -> True
          Supports k (LawSubject r) _ -> nonblank k && Map.member r printed
          Supports k (ProposalSubject j) _ -> nonblank k && nonblank j
          _ -> False
    unless (valid && nonblank (docPassage e) && docEquation e == Nothing && docCorrection e == Nothing)
      (Left "Invalid editorial statement")
  _ <- decisions record []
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
        Proposes{} -> unless (docEquation e == Nothing && docCorrection e == Nothing) (problem "Invalid proposal")
        Omitted _ why -> reason why
        Outside _ why -> reason why
        Refers k why -> do
          reason why
          let valid (Within Within{} _) = False
              valid (Within dest loc) = valid dest && case loc of
                Page n -> n > 0
                Section t -> nonblank t
                Equation t -> nonblank t
              valid (Pinned key) = validPin key
              valid (PackageFile pkg path) = any ((==pkg) . pkgName) (recordPackages record) && validPath path
              valid dest = Map.member dest refs
          unless (valid k) (problem "Unknown or imprecise reference")
        Written r force -> do
          let negative = case docCorrection e of Just (Notation _ NegatedEquality) -> True; _ -> False
          let denied = case force of Denial{} -> True; _ -> False
          unless (negative == denied) (problem "Counterexample and quotation disagree")
          case force of
            Only names -> do
              let named (NamedHead n vs) = publicAddress n && all nonblank vs && nub vs == vs &&
                                           Text.unwords (Text.takeWhileEnd (`notElem` (".:" :: String)) n:vs) `Text.isInfixOf` quote
                  ks = map namedKey (toList names)
              unless (all named names && nub ks == ks) (problem "Missing or duplicate instance name")
            _ -> pure ()
          case Map.lookup r printed of
            Nothing -> problem ("Missing law " <> Text.pack (show r))
            Just rendered -> case checkRendering imports e rendered of
              Left why -> problem (why <> " for " <> Text.pack (show r) <> " " <> printLaw rendered DisplayGroups)
              Right () -> pure ()
        _ -> problem "Editorial claim outside Functorium"
  forM_ [ls | CyclicSCC ls <- stronglyConnComp nodes] $ \ls ->
    Left ("Cyclic law sources " <> Text.pack (show ls))

-- The canonical argument key uses the same binder positions as GHC
-- instance heads. The display name of a variable is never an identity.
namedKey :: NamedHead -> [Text]
namedKey (NamedHead n vs) = [Text.unwords (n : take (length vs) (map Text.singleton ['a'..'z']))]

data ScopeRule = AllInstances | Desirable | Restricted | Refuted | Conjecture
  deriving (Eq,Show,Generic)
instance ToJSON ScopeRule
instance FromJSON ScopeRule

data Decision = Decision
  { obligation :: ScopeRule, namedInstances :: [NamedHead], violations :: [[Text]], supportLevelOf :: Level }
  deriving (Eq,Show,Generic)
instance ToJSON Decision
instance FromJSON Decision

binds :: Decision -> [Text] -> Bool
binds d headId = obligation d == AllInstances || headId `elem` map namedKey (namedInstances d)

statements :: LawRecord -> [(LawRef,Force,Text)]
statements record = [(r,f,docPassage e) | LawReading _ es <- lawReadings record, e <- es,
                                          Written r f <- [docDisposition e]]

-- Wording determines scope before an experiment is considered. An
-- ideal can additionally be asserted for particular named instances.
decisions :: LawRecord -> [Observation] -> Either Text (Map.Map LawRef Decision)
decisions record results = Map.traverseWithKey decide inputs
  where
    inputs = Map.fromListWith (flip (++)) $
      [(r,[Right f]) | (r,f,_) <- statements record] ++
      [(r,[Left source]) | Original r source _ <- editorialClaims record]
    decide r rows = do
      let fs = nub [f | Right f <- rows]
          names = nub [n | Only ns <- fs, n <- toList ns]
          denied = any (\f -> case f of Denial{} -> True; _ -> False) fs
          conflict = Left ("Contradictory law statements for " <> Text.pack (show r))
      rule <- case [p | Left p <- rows] of
        [p] | null fs -> pure (if p == Proposed then Conjecture else AllInstances)
        [] | denied -> if all isDenial fs then pure Refuted else conflict
           | Required `elem` fs -> if fs == [Required] then pure AllInstances else conflict
           | Ideal `elem` fs -> pure Desirable
           | not (null names) -> pure Restricted
        _ -> conflict
      let d = Decision rule names [] Stated
          relevant = [t | t <- results, caseSubject t == LawSubject r,
                       rule /= Restricted || binds d (caseInstance t)]
          bad = nub [caseInstance t | t <- relevant, caseOutcome t == Differs, binds d (caseInstance t)]
          intact = null bad && rule /= Refuted
          level = supportLevel True (intact && rule /= Conjecture) [t | t <- relevant, intact]
      pure d { violations = bad, supportLevelOf = level }
    isDenial Denial{} = True
    isDenial _ = False

-- Check portable identifiers on input too, including a head embedded
-- in a generated support identifier. Display text is not an address.
publicAddress :: Text -> Bool
publicAddress t = nonblank t && not (any (`Text.isInfixOf` t)
  ["-internal:", "-internal-", ":Internal.", ".Internal."])

-- A statement link is mandatory. A documented observation addresses
-- exact, ordered source spans. No search for substrings or nearby claims.
validateEvidence :: (LawRef -> [Text] -> Bool) -> LawRecord -> [Observation] -> Either Text ()
validateEvidence known record results = do
  rules <- decisions record results
  let docs = [(k,(LawSubject r,Differs,Just (q,x,y,z))) | (r,Denial k x y z,q) <- statements record]
      ours = [(k,(r,o,Nothing)) | Supports k r o <- editorialClaims record]
      evidence = Map.fromList (docs ++ ours)
      keys = [(caseSubject t,caseInstance t,caseInput t) | t <- results]
      linked = Set.fromList (map caseSupport results)
  unless (length (docs ++ ours) == Map.size evidence && all publicAddress (Map.keys evidence))
    (Left "Missing or duplicate statement identifier")
  unless (nub keys == keys) (Left "Duplicate observation")
  forM_ results $ \t -> do
    let valid = case caseSubject t of
          LawSubject r -> Map.member r rules && known r (caseInstance t)
          ProposalSubject k -> nonblank k && not (null (caseInstance t)) && all publicAddress (caseInstance t)
    unless (valid &&
            all nonblank [caseInput t,caseLeft t,caseRight t]) (Left "Unknown observation")
    case Map.lookup (caseSupport t) evidence of
      Just (r,o,witness) | r == caseSubject t && o == caseOutcome t ->
        forM_ witness $ \(q,x,y,z) -> do
          let range (i,n) = Text.take n (Text.drop i q)
              end (i,n) = i + n
          unless (fst x >= 0 && end x <= fst y && end y <= fst z && end z <= Text.length q &&
                  map (normal . range) [x,y,z] == map normal [caseInput t,caseLeft t,caseRight t])
            (Left "Observation differs from its cited witness")
      _ -> Left ("No matching statement for " <> caseSupport t)
  unless (Map.keysSet evidence == linked) (Left "Unevaluated witness or unused evidence")

lower :: String -> String
lower (h:t) = toLower h : t
lower [] = []

opts :: Options
opts = defaultOptions { sumEncoding = TaggedObject "kind" "contents", constructorTagModifier = lower
                      , rejectUnknownFields = True, omitNothingFields = True }

fields :: String -> Options
fields prefix = opts { fieldLabelModifier = lower . drop (length prefix) }

instance ToJSON LawRecord where
  toJSON r = object ["packages" .= recordPackages r, "documents" .= documents r, "ours" .= ourStatements r, "imports" .= sourceImports r]
instance FromJSON LawRecord where
  parseJSON = withObject "law record" $ \o -> do
    unless (KeyMap.size o == 4) (fail "Expected packages, documents, editorial statements and source imports")
    LawRecord <$> o .: "packages" <*> o .: "documents" <*> o .: "ours" <*> o .: "imports"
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
parseSetId = parseName (Text.pack . show) ExternalSet

instance ToJSON Pin where toJSON = genericToJSON opts
instance FromJSON Pin where parseJSON = genericParseJSON opts
instance ToJSON Force where toJSON = genericToJSON opts
instance FromJSON Force where parseJSON = genericParseJSON opts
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
instance ToJSON Proposal where toJSON = genericToJSON opts
instance FromJSON Proposal where parseJSON = genericParseJSON opts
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
