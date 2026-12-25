{-# OPTIONS_GHC -O0 #-}
{-# LANGUAGE DeriveGeneric, OverloadedStrings #-}

-- | Independent evidence for the law book. Only the tree is stored. Class,
-- method and publication addresses are projections of its containment edges.
module Functorium.Law.Reading
  ( LawRecord (..), PackageRecord (..), ModuleDocs (..), ClassDocs (..), ModuleName
  , Document (..), DocumentKind (..), DocumentLocation (..), Citation (..)
  , Target (..), LawName (..), Scope (..), Spelling (..)
  , Location (..), Origin (..), LawRef (..), Disposition (..), Gap (..), Omission (..)
  , Documented (..), Correction (..), LawReading (..), Status (..), Provenance (..), LawKind (..)
  , parseSetId, validateReadings, lawSections, lawReadings, location
  ) where

import Control.Monad (unless, forM_, foldM, guard)
import Data.Aeson
import Data.Aeson.Types (Parser)
import qualified Data.Aeson.KeyMap as KeyMap
import Data.Char (toLower, isSpace)
import Data.Foldable (toList)
import Data.Graph (SCC (..), stronglyConnComp)
import Data.List (nub, sort)
import Data.List.NonEmpty (NonEmpty)
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import Data.Text (Text)
import qualified Data.Text as Text
import GHC.Generics (Generic)
import Functorium.Declarations (ClassDecl (..), declarations, methodLabel, packageVersions)
import Functorium.Law.Syntax (LawSetId)
import Functorium.Identifiers (ClassId, PresentationId, Package)

data LawRecord = LawRecord { recordPackages :: [PackageRecord], documents :: [Document] }
  deriving (Eq,Show,Generic)
data PackageRecord = PackageRecord { pkgName :: Package, pkgVersion :: Text, pkgModules :: [ModuleDocs] }
  deriving (Eq,Show,Generic)
type ModuleName = Text
data ModuleDocs = ModuleDocs
  { modName :: ModuleName, modDoc :: [Documented]
  , modSeeAlso :: Maybe (NonEmpty Documented), modClasses :: [ClassDocs] }
  deriving (Eq,Show,Generic)
data ClassDocs = ClassDocs
  { clsName :: ClassId, clsDoc :: [Documented], clsMethods :: [(Text,[Documented])] }
  deriving (Eq,Show,Generic)
data Document = Document
  { citation :: Citation, kind :: DocumentKind, entries :: [(DocumentLocation,Documented)] }
  deriving (Eq,Show,Generic)
data DocumentKind = Paper | Report | Wiki | Proposal | LawLibrary | PackageDocs
  deriving (Eq,Show,Generic)
data DocumentLocation = Section Text | Page Int | Equation Text
  deriving (Eq,Ord,Show,Generic)
data Citation = Citation { title :: Text, authors :: [Text], year :: Maybe Int, url :: Text }
  deriving (Eq,Ord,Show,Generic)

-- A credit identifies a precise location. A cross-reference addresses the
-- whole class, module or document, even when it has no separate laws section.
data Location = ClassDoc ClassId | MethodDoc ClassId Text | ModuleSection ModuleName Text
              | Publication Citation DocumentLocation
  deriving (Eq,Ord,Show,Generic)
data Target = ClassTarget ClassId | ModuleTarget ModuleName | DocumentTarget Citation
  deriving (Eq,Ord,Show,Generic)
data Origin = Haddock Package Text Location | DocumentAt Citation DocumentLocation deriving (Eq,Show)
data LawReading = LawReading { readingSource :: Origin, readingEntries :: [Documented] } deriving (Eq,Show)

-- Presentations and transformations can each have their own "Associativity"
-- or "Naturality" under the same class.
data LawName = ClassLaw Text | PresentationLaw PresentationId Text | TransformationLaw LawSetId Text
  deriving (Eq,Ord,Show,Generic)
data LawRef = LawRef { lawClass :: ClassId, lawName :: LawName } deriving (Eq,Ord,Show,Generic)
data Omission = Deprecated | InstanceSpecific deriving (Eq,Show,Generic)
data Gap = Leastness | Operational | Totality | Complexity deriving (Eq,Show,Generic)
data Disposition = Written LawRef | Refers Target Text | Omitted Omission Text | Outside Gap Text
  deriving (Eq,Show,Generic)

-- Restatements add scope around the literal equation. Changes of typography
-- use closed rules. A formalisation records the phrase and its independently
-- reviewed equation. An erratum pairs the faulty equation with a repair.
data Correction
  = Restated Text Scope | Notation Text Spelling
  | Formalised Text Text Text | Erratum Text Text Text
  deriving (Eq,Show,Generic)
data Scope = UnderHypothesis Text | WithDefinitions (NonEmpty (Text,Text)) | DefaultOf Text
  deriving (Eq,Show,Generic)
data Spelling = Group (NonEmpty Text) | Ungroup (NonEmpty Text)
              | IgnoredArgument | PrefixSeq | AlignSection | ProductSymbols
  deriving (Eq,Show,Generic)
data Documented = Claim
  { docPassage :: Text
  , docEquation :: Maybe Text
  , docCorrection :: Maybe Correction
  , docDisposition :: Disposition
  } deriving (Eq,Show,Generic)

data Provenance = Derived | Corrected | Proposed deriving (Eq,Show,Generic)
data LawKind = Structural | Coherence deriving (Eq,Show,Generic)
data Status = Cited (NonEmpty Location) | Own Provenance LawKind deriving (Eq,Show)

location :: Origin -> Location
location (Haddock _ _ l) = l
location (DocumentAt c at) = Publication c at

moduleSection :: ModuleDocs -> Maybe Location
moduleSection m
  | null (modDoc m) = Nothing
  | otherwise = Just (ModuleSection (modName m) "laws")

lawSections :: LawRecord -> [(ClassId,Text)]
lawSections record =
  [(clsName c,anchor) | p <- recordPackages record, m <- pkgModules p,
    Just (ModuleSection _ anchor) <- [moduleSection m], c <- modClasses m]

lawReadings :: LawRecord -> [LawReading]
lawReadings record = concatMap packageRows (recordPackages record) ++ concatMap documentRows (documents record)
  where
    packageRows p = concatMap moduleRows (pkgModules p)
      where
        row l = LawReading (Haddock (pkgName p) (pkgVersion p) l)
        moduleRows m =
          [row l (modDoc m) | Just l <- [moduleSection m]] ++
          [row (ModuleSection (modName m) "See also") (toList es) | Just es <- [modSeeAlso m]] ++
          concatMap classRows (modClasses m)
        classRows c = row (ClassDoc (clsName c)) (clsDoc c) :
          [row (MethodDoc (clsName c) n) es | (n,es) <- clsMethods c]
    documentRows p =
      [LawReading (DocumentAt (citation p) at) es
      | (at,es) <- Map.toList (Map.fromListWith (flip (++)) [(k,[e]) | (k,e) <- entries p])]

-- | Compare inventories as sorted lists. Missing empty rows, duplicates,
-- spurious parents and moves between modules must all remain observable.
inventory :: LawRecord -> Either Text ()
inventory record = do
  let ps = recordPackages record
      ms = [(pkgName p,m) | p <- ps, m <- pkgModules p]
      owners = [(classPackage d,classModule d) | d <- declarations]
      check what actual expected = unless (sort actual == sort expected) $
        Left ("Wrong law record " <> what <> " (missing or changed " <>
          Text.pack (show (Set.difference (Set.fromList expected) (Set.fromList actual))) <> ")")
  check "package versions" [(pkgName p,pkgVersion p) | p <- ps] packageVersions
  check "modules" [(pkg,modName m) | (pkg,m) <- ms] (nub owners)
  check "declarations"
    [(pkg,modName m,clsName c,sort (map fst (clsMethods c))) | (pkg,m) <- ms, c <- modClasses m]
    [(classPackage d,classModule d,classId d,sort (map methodLabel (methods d))) | d <- declarations]
  let ds = documents record
      ids = map (url . citation) ds
      valid (Page n) = n > 0
      valid (Section s) = nonblank s
      valid (Equation s) = nonblank s
  unless (ids == nub ids) (Left "Duplicate document")
  forM_ ds $ \d -> do
    let c = citation d
    unless (nonblank (title c) && nonblank (url c) && not ("#page=" `Text.isInfixOf` url c) &&
            all nonblank (authors c) &&
            all (>0) (year c) && not (null (entries d)) && all (valid . fst) (entries d))
      (Left "Missing document citation or location")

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
  Group parts -> foldM (wrap True) q parts
  Ungroup parts -> foldM (wrap False) q parts
  IgnoredArgument -> replace " _ = " " = \\_ -> " q
  PrefixSeq -> do
    (before,after) <- split "p `seq` " q
    pure (before <> "seq p (" <> Text.replace "\\f ->" "\\_ ->" after <> ")")
  AlignSection -> case Text.stripPrefix "(`align` nil)" q of
    Just rhs -> Just ("\\x -> align x nil" <> rhs)
    Nothing -> replace "(nil `align`)" "align nil" q
  ProductSymbols -> do
    let spellings = [("f × g","f *** g"),("u ⋆ v","pair u v"),("v ⋆ w","pair v w"),
                      ("u ⋆ unit","pair u unit"),("unit ⋆ v","pair unit v"),
                      ("u ⋆ (pair v w)","pair u (pair v w)"),("(pair u v) ⋆ w","pair (pair u v) w"),
                      ("fmap f u ⋆ fmap g v","pair (fmap f u) (fmap g v)")]
        converted = foldl' (\s (a,b) -> Text.replace a b s) q spellings
    guard ("⋆" `Text.isInfixOf` q && not ("⋆" `Text.isInfixOf` converted))
    pure (if "fmap assoc" `Text.isPrefixOf` q
          then "let assoc = \\(a, (b, c)) -> ((a, b), c) in " <> converted else converted)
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
  [(ModuleTarget (modName m),refs (modDoc m ++ maybe [] toList (modSeeAlso m))) | m <- ms] ++
  [(ClassTarget (clsName c),refs (clsDoc c ++ concatMap snd (clsMethods c)))
  | m <- ms, c <- modClasses m] ++
  [(DocumentTarget (citation d),refs (map snd (entries d))) | d <- documents record]
  where
    ms = concatMap pkgModules (recordPackages record)
    refs es = [k | e <- es, Refers k _ <- [docDisposition e]]

validateReadings :: LawRecord -> [(LawRef, Status, Text)] -> Either Text ()
validateReadings record book = do
  inventory record
  let readings = lawReadings record
      rows = [(location s,es) | LawReading s es <- readings]
      refs = targets record
      nodes = [(k,k,ks) | (k,ks) <- Map.toList refs]
      printed = Map.fromList [(r,t) | (r,_,t) <- book]
      cites = [(r,l) | (r,Cited ls,_) <- book, l <- toList ls]
      claims = [(r,l) | (l,es) <- rows, e <- es, Written r <- [docDisposition e]]
      diff a b = Text.pack . show . Set.toList $ Set.difference a b
  unless (length rows == Set.size (Set.fromList (map fst rows))) (Left "Duplicate law source")
  unless (length book == Map.size printed) (Left "Duplicate law reference")
  unless (length cites == Set.size (Set.fromList cites)) (Left "Duplicate law citation")
  let forwards = Set.fromList claims
      backwards = Set.fromList cites
  unless (forwards == backwards) $
    Left ("Missing citations " <> diff forwards backwards <> ", missing readings " <> diff backwards forwards)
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
        Written r -> unless (maybe False (matches e) (Map.lookup r printed))
          (problem ("Printed equation differs for " <> Text.pack (show r)))
  forM_ [ls | CyclicSCC ls <- stronglyConnComp nodes] $ \ls ->
    Left ("Cyclic law sources " <> Text.pack (show ls))

lower :: String -> String
lower (h:t) = toLower h : t
lower [] = []

opts :: Options
opts = defaultOptions { sumEncoding = TaggedObject "kind" "contents", constructorTagModifier = lower
                      , rejectUnknownFields = True, omitNothingFields = True }

fields :: String -> Options
fields prefix = opts { fieldLabelModifier = lower . drop (length prefix) }

instance ToJSON LawRecord where
  toJSON r = object ["packages" .= recordPackages r, "documents" .= documents r]
instance FromJSON LawRecord where
  parseJSON = withObject "law record" $ \o -> do
    unless (KeyMap.size o == 2) (fail "Expected packages and documents")
    LawRecord <$> o .: "packages" <*> o .: "documents"
instance ToJSON PackageRecord where toJSON = genericToJSON (fields "pkg")
instance FromJSON PackageRecord where parseJSON = genericParseJSON (fields "pkg")
instance ToJSON ModuleDocs where toJSON = genericToJSON (fields "mod")
instance FromJSON ModuleDocs where parseJSON = genericParseJSON (fields "mod")
instance ToJSON ClassDocs where toJSON = genericToJSON (fields "cls")
instance FromJSON ClassDocs where parseJSON = genericParseJSON (fields "cls")
instance ToJSON Document where toJSON = genericToJSON opts
instance FromJSON Document where parseJSON = genericParseJSON opts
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

instance ToJSON LawName where
  toJSON l = object ["kind" .= String k, "contents" .= v]
    where (k,v) = case l of
            ClassLaw n -> ("classLaw", toJSON n)
            PresentationLaw f n -> ("presentationLaw", toJSON (f,n))
            TransformationLaw i n -> ("transformationLaw", toJSON (show i,n))
instance FromJSON LawName where
  parseJSON = withObject "law name" $ \o -> do
    unless (KeyMap.size o == 2) (fail "Expected a scoped name")
    k <- o .: "kind"
    case k :: Text of
      "classLaw" -> ClassLaw <$> o .: "contents"
      "presentationLaw" -> uncurry PresentationLaw <$> o .: "contents"
      "transformationLaw" -> do
        (key,n) <- o .: "contents"
        TransformationLaw <$> parseSetId key <*> pure n
      _ -> fail "Unknown law name"

instance ToJSON LawRef where toJSON = genericToJSON opts
instance FromJSON LawRef where parseJSON = genericParseJSON opts
instance ToJSON DocumentKind
instance FromJSON DocumentKind
instance ToJSON Documented where toJSON = genericToJSON (fields "doc")
instance FromJSON Documented where parseJSON = genericParseJSON (fields "doc")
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
instance ToJSON Status where
  toJSON (Cited refs) = object ["readings" .= refs]
  toJSON (Own origin role) = object ["source" .= origin, "kind" .= role]
instance FromJSON Status where
  parseJSON = withObject "law status" $ \o ->
    if KeyMap.member "readings" o
    then do
      unless (KeyMap.size o == 1) (fail "Only authored laws have a kind")
      Cited <$> o .: "readings"
    else do
      unless (KeyMap.size o == 2) (fail "Expected a law source and kind")
      Own <$> o .: "source" <*> o .: "kind"
