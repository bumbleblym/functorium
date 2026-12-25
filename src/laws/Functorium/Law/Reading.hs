{-# OPTIONS_GHC -O0 #-}
{-# LANGUAGE DeriveGeneric, OverloadedStrings #-}

-- | Independent evidence for the law book. Only the tree is stored. Class,
-- method and publication addresses are projections of its containment edges.
module Functorium.Law.Reading
  ( LawRecord (..), PackageDocs (..), ModuleDocs (..), ClassDocs (..), PaperDocs (..), Citation (..)
  , Location (..), Origin (..), LawRef (..), Disposition (..), Gap (..), Omission (..)
  , Documented (..), Correction (..), LawReading (..), Status (..), Provenance (..), LawKind (..)
  , validateReadings, lawSections, lawReadings, location
  ) where

import Control.Monad (unless, forM_)
import Data.Aeson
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
import Functorium.Identifiers (ClassId, PresentationId, Package)

data LawRecord = LawRecord { recordPackages :: [PackageDocs], recordPapers :: [PaperDocs] }
  deriving (Eq,Show,Generic)
data PackageDocs = PackageDocs { pkgName :: Package, pkgVersion :: Text, pkgModules :: [ModuleDocs] }
  deriving (Eq,Show,Generic)
data ModuleDocs = ModuleDocs { modName :: Text, modDoc :: [Documented], modClasses :: [ClassDocs] }
  deriving (Eq,Show,Generic)
data ClassDocs = ClassDocs
  { clsName :: ClassId, clsDoc :: [Documented], clsMethods :: [(Text,[Documented])] }
  deriving (Eq,Show,Generic)
data PaperDocs = PaperDocs { paperCitation :: Citation, paperEntries :: [(Text,Documented)] }
  deriving (Eq,Show,Generic)
data Citation = Citation { citeOwner :: PresentationId, citeTitle :: Text, citeUrl :: Text }
  deriving (Eq,Ord,Show,Generic)

data Location = ClassDoc ClassId | MethodDoc ClassId Text | ModuleSection Text Text
              | Publication PresentationId Text
  deriving (Eq,Ord,Show,Generic)
data Origin = Haddock Package Text Location | ArticleAt Citation Text deriving (Eq,Show)
data LawReading = LawReading { readingSource :: Origin, readingEntries :: [Documented] } deriving (Eq,Show)

-- | Stable catalogue owner (concept or transformation set) and local law name.
data LawRef = LawRef Text Text deriving (Eq,Ord,Show,Generic)
data Omission = Deprecated | InstanceSpecific deriving (Eq,Show,Generic)
data Gap = Leastness | Operational | Totality | Complexity deriving (Eq,Show,Generic)
data Disposition = Written LawRef | Refers Location Text | Omitted Omission Text | Outside Gap Text
  deriving (Eq,Show,Generic)
-- | Distinguish actual source errors from changes of notation. A correction
-- must still predict an exact rendering. The triple bar ≡ occurs frequently
-- enough to give its change of notation a single, checked spelling.
data Correction = EquivalenceSign | Restated Text Text | Erratum Text Text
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
location (ArticleAt c at) = Publication (citeOwner c) at

moduleSection :: ModuleDocs -> Maybe Location
moduleSection m
  | null (modDoc m) = Nothing
  | otherwise = Just (ModuleSection (modName m) "laws")

lawSections :: LawRecord -> [(ClassId,Text)]
lawSections record =
  [(clsName c,anchor) | p <- recordPackages record, m <- pkgModules p,
    Just (ModuleSection _ anchor) <- [moduleSection m], c <- modClasses m]

lawReadings :: LawRecord -> [LawReading]
lawReadings record = concatMap packageRows (recordPackages record) ++ concatMap paperRows (recordPapers record)
  where
    packageRows p = concatMap moduleRows (pkgModules p)
      where
        row l = LawReading (Haddock (pkgName p) (pkgVersion p) l)
        moduleRows m =
          [row l (modDoc m) | Just l <- [moduleSection m]] ++
          concatMap classRows (modClasses m)
        classRows c = row (ClassDoc (clsName c)) (clsDoc c) :
          [row (MethodDoc (clsName c) n) es | (n,es) <- clsMethods c]
    paperRows p =
      [LawReading (ArticleAt (paperCitation p) at) es
      | (at,es) <- Map.toList (Map.fromListWith (flip (++)) [(k,[e]) | (k,e) <- paperEntries p])]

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
  let papers = recordPapers record
      ids = map (citeOwner . paperCitation) papers
  unless (ids == nub ids) (Left "Duplicate paper")
  forM_ papers $ \p -> do
    let c = paperCitation p
    unless (nonblank (citeTitle c) && nonblank (citeUrl c) && not (null (paperEntries p)) &&
            all (nonblank . fst) (paperEntries p)) (Left "Missing paper citation or location")

nonblank :: Text -> Bool
nonblank = not . Text.null . Text.strip

normal :: Text -> Text
normal = Text.filter (not . isSpace) . Text.replace "==" "=" . Text.replace "≣" "="

-- | Check the quotation itself, never an equation copied from the printer.
matches :: Documented -> Text -> Bool
matches e t = case docCorrection e of
  Nothing -> maybe False same quoted
  Just EquivalenceSign -> maybe False (\q -> "≡" `Text.isInfixOf` q && same (Text.replace "≡" "=" q)) quoted
  Just (Restated why rendering) -> explained why rendering
  Just (Erratum why rendering) -> explained why rendering
  where
    quoted = docEquation e
    same q = nonblank q && normal t == normal q
    explained why rendering = nonblank why && same rendering && not (any same quoted)

validateReadings :: LawRecord -> [(LawRef, Status, Text)] -> Either Text ()
validateReadings record book = do
  inventory record
  let readings = lawReadings record
      rows = [(location s,es) | LawReading s es <- readings]
      locations = Set.fromList (map fst rows)
      nodes = [(l,l,[k | e <- es, Refers k _ <- [docDisposition e]]) | (l,es) <- rows]
      printed = Map.fromList [(r,t) | (r,_,t) <- book]
      cites = [(r,l) | (r,Cited ls,_) <- book, l <- toList ls]
      claims = [(r,l) | (l,es) <- rows, e <- es, Written r <- [docDisposition e]]
      diff a b = Text.pack . show . Set.toList $ Set.difference a b
  unless (length rows == Set.size locations) (Left "Duplicate law source")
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
          unless (Set.member k locations) (problem "Unknown reference")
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

instance ToJSON LawRecord where toJSON = genericToJSON (fields "record")
instance FromJSON LawRecord where parseJSON = genericParseJSON (fields "record")
instance ToJSON PackageDocs where toJSON = genericToJSON (fields "pkg")
instance FromJSON PackageDocs where parseJSON = genericParseJSON (fields "pkg")
instance ToJSON ModuleDocs where toJSON = genericToJSON (fields "mod")
instance FromJSON ModuleDocs where parseJSON = genericParseJSON (fields "mod")
instance ToJSON ClassDocs where toJSON = genericToJSON (fields "cls")
instance FromJSON ClassDocs where parseJSON = genericParseJSON (fields "cls")
instance ToJSON PaperDocs where toJSON = genericToJSON (fields "paper")
instance FromJSON PaperDocs where parseJSON = genericParseJSON (fields "paper")
instance ToJSON Citation where toJSON = genericToJSON (fields "cite")
instance FromJSON Citation where parseJSON = genericParseJSON (fields "cite")
instance ToJSON Documented where toJSON = genericToJSON (fields "doc")
instance FromJSON Documented where parseJSON = genericParseJSON (fields "doc")
instance ToJSON Location where toJSON = genericToJSON opts
instance FromJSON Location where parseJSON = genericParseJSON opts
instance ToJSON Correction where toJSON = genericToJSON opts
instance FromJSON Correction where parseJSON = genericParseJSON opts
instance ToJSON Disposition where toJSON = genericToJSON opts
instance FromJSON Disposition where parseJSON = genericParseJSON opts
instance ToJSON LawRef
instance FromJSON LawRef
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
