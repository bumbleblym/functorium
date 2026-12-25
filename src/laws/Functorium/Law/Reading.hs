{-# OPTIONS_GHC -O0 #-}
{-# LANGUAGE DeriveGeneric, OverloadedStrings #-}

-- | The audit is independent of the term language. It supplies expected
-- renderings and source identities, never expressions for GHC to check.
module Functorium.Law.Reading
  ( Location (..), Origin (..), LawRef (..), Disposition (..), Gap (..), Omission (..)
  , Documented (..), LawReading (..), Status (..), Provenance (..), LawKind (..)
  , validateReadings, lawSections, location, citation
  ) where

import Control.Monad (unless, forM_)
import Data.Aeson
import qualified Data.Aeson.KeyMap as KeyMap
import Data.Char (toLower)
import Data.Foldable (toList)
import Data.List (nub)
import Data.List.NonEmpty (NonEmpty)
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import Data.Text (Text)
import qualified Data.Text as Text
import GHC.Generics (Generic)
import Functorium.Declarations (ClassDecl (..), declarations, methodLabel, packageVersions)
import Functorium.Identifiers (ClassId (..), PresentationId (..), Package)

data Location = ClassDoc ClassId | MethodDoc ClassId Text | ModuleSection Text Text
              | Publication PresentationId
  deriving (Eq,Ord,Show,Generic)
data Origin = Haddock Package Text Location | Citation PresentationId Text Text
  deriving (Eq,Show,Generic)
-- | Stable catalogue owner (concept or transformation set) and local law name.
data LawRef = LawRef Text Text deriving (Eq,Ord,Show,Generic)
data Omission = Deprecated | InstanceSpecific deriving (Eq,Show,Generic)
data Gap = Leastness | Operational | Totality | Complexity deriving (Eq,Show,Generic)
data Disposition = Written LawRef | Omitted Omission Text | Outside Gap Text
  deriving (Eq,Show,Generic)
-- | Verbatim passage, optional original code, expected equation, editorial note.
data Documented = Entry Text (Maybe Text) (Maybe Text) (Maybe Text) Disposition
  deriving (Eq,Show)
data LawReading = LawReading Origin [Documented] deriving (Eq,Show)

data Provenance = Derived | Corrected | Proposed deriving (Eq,Show,Generic)
data LawKind = Structural | Coherence deriving (Eq,Show,Generic)
data Status = Cited (NonEmpty Location) | Own Provenance LawKind deriving (Eq,Show)

lawSections :: [(ClassId,Text)]
lawSections = [(Foldable,"laws"),(Traversable,"laws")]

citation :: Origin
citation = Citation Monoidal "Applicative programming with effects · Conor McBride & Ross Paterson (2008) · Section 7"
  "https://www.staff.city.ac.uk/~ross/papers/Applicative.pdf#page=10"

location :: Origin -> Location
location (Haddock _ _ l) = l
location (Citation f _ _) = Publication f

-- | Closed world on both sides. An empty reading means reviewed without
-- a claim. Never manufacture one by filling missing keys from GHC.
validateReadings :: [LawReading] -> [(LawRef, Status, Text)] -> Either Text ()
validateReadings readings book = do
  let versions = Map.fromList packageVersions
      origin d = Haddock (classPackage d) (versions Map.! classPackage d)
      sources = citation : concat
        [ origin d (ClassDoc c) :
          [origin d (MethodDoc c (methodLabel m)) | m <- methods d] ++
          [origin d (ModuleSection (classModule d) section) | (k,section) <- lawSections, k == c]
        | d <- declarations, let c = classId d]
      expected = Map.fromList [(location s,s) | s <- sources]
      actual = Map.fromList [(location s,s) | LawReading s _ <- readings]
      printed = Map.fromList [(r,t) | (r,_,t) <- book]
      cites = [(r,l) | (r,Cited ls,_) <- book, l <- toList ls]
      claims = [(r,location s) | LawReading s es <- readings, Entry _ _ _ _ (Written r) <- es]
      diff a b = Text.pack . show . Set.toList $ Set.difference a b
      nonblank = not . Text.null . Text.strip
  unless (length readings == Map.size actual) (Left "Duplicate law source")
  unless (actual == expected) $
    Left ("Missing or stale law readings " <> Text.pack (show (Map.keys (Map.differenceWith changed expected actual))) <>
      ", unexpected " <> diff (Map.keysSet actual) (Map.keysSet expected))
  unless (length book == Map.size printed) (Left "Duplicate law reference")
  unless (length cites == Set.size (Set.fromList cites)) (Left "Duplicate law citation")
  let forwards = Set.fromList claims
      backwards = Set.fromList cites
  unless (forwards == backwards) $
    Left ("Missing citations " <> diff forwards backwards <> ", missing readings " <> diff backwards forwards)
  forM_ readings $ \(LawReading s es) -> do
    unless (nub es == es) (Left ("Duplicate passage at " <> Text.pack (show (location s))))
    forM_ es $ \(Entry quote code expectedText repair decision) -> do
      let problem msg = Left (msg <> " at " <> Text.pack (show (location s)) <> " in " <> quote)
          reason t = unless (nonblank t && expectedText == Nothing && repair == Nothing) (problem "Invalid exclusion")
      unless (nonblank quote && all (\t -> nonblank t && t `Text.isInfixOf` quote) code &&
              all nonblank repair) (problem "Invalid passage or code")
      case decision of
        Omitted _ why -> reason why
        Outside _ why -> reason why
        Written r -> case (Map.lookup r printed,expectedText) of
          (Just t,Just e) | nonblank e && t == e -> pure ()
          _ -> problem ("Printed equation differs for " <> Text.pack (show r))
  where
    changed x y = if x == y then Nothing else Just x

opts :: Options
opts = defaultOptions { sumEncoding = TaggedObject "kind" "contents", constructorTagModifier = lower }
  where lower (h:t) = toLower h : t
        lower [] = []

instance ToJSON Location where toJSON = genericToJSON opts
instance FromJSON Location where parseJSON = genericParseJSON opts
instance ToJSON Origin where toJSON = genericToJSON opts
instance FromJSON Origin where parseJSON = genericParseJSON opts
instance ToJSON LawRef
instance FromJSON LawRef
instance ToJSON Omission
instance FromJSON Omission
instance ToJSON Gap
instance FromJSON Gap
instance ToJSON Disposition where toJSON = genericToJSON opts
instance FromJSON Disposition where parseJSON = genericParseJSON opts
instance ToJSON LawReading where
  toJSON (LawReading s es) = object ["source" .= s,"entries" .= es]
instance FromJSON LawReading where
  parseJSON = withObject "law reading" $ \o -> LawReading <$> o .: "source" <*> o .: "entries"
instance ToJSON Documented where
  toJSON (Entry q c e r d) = object $
    ["passage" .= q, "disposition" .= d] ++ ["code" .= x | Just x <- [c]] ++
    ["equation" .= x | Just x <- [e]] ++ ["correction" .= x | Just x <- [r]]
instance FromJSON Documented where
  parseJSON = withObject "law passage" $ \o -> Entry <$> o .: "passage" <*> o .:? "code"
    <*> o .:? "equation" <*> o .:? "correction" <*> o .: "disposition"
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
