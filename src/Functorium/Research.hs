{-# LANGUAGE DeriveGeneric, OverloadedStrings #-}
-- These editors' codecs run once per export. Avoid specialising Aeson for every field.
{-# OPTIONS_GHC -O0 -fno-ignore-interface-pragmas #-}

-- | Authoring types. Optional columns are absent in the published table
-- when the relation makes no claim about them.
module Functorium.Research
  (Journey(..), Milestone(..), Extension(..), Corner(..), Review(..), Relation(..)
  ,Reference(..), Counterexample(..), Definition(..), Table(..), Trial(..), options) where

import Data.Aeson
import Functorium.Law (presentFields)
import Data.Char (toLower)
import Data.Map.Strict (Map)
import Data.Text (Text)
import GHC.Generics (Generic)

options :: String -> Options
options prefix = defaultOptions
  { rejectUnknownFields = True, omitNothingFields = True
  , fieldLabelModifier = lower . drop (length prefix) }
  where lower (x:xs) = toLower x : xs
        lower [] = []

data Journey = Journey { milestones :: [Milestone], corners :: Map Text Corner }
  deriving (Eq, Show, Generic)
data Milestone = Milestone
  { milestoneId :: Text, milestoneTitle :: Text, milestoneSummary :: Text
  , milestoneRequires :: [Text], milestoneUnlocks :: [Text]
  , milestoneRevision :: Maybe Text, milestoneDate :: Maybe Text
  , milestoneIntroduced :: Maybe [Text], milestoneExtensions :: Maybe [Extension]
  , milestoneReading :: Maybe Text }
  deriving (Eq, Show, Generic)
data Extension = Extension { revision :: Text, summary :: Text }
  deriving (Eq, Show, Generic)
data Corner = Corner { cornerFill :: Text, cornerKnown :: Text, cornerWhy :: Text }
  deriving (Eq, Show, Generic)

data Review = Review
  { references :: Map Text Reference, relations :: Map Text Relation
  , counterexamples :: Map Text Counterexample, repairs :: Map Text Text }
  deriving (Eq, Show, Generic)
data Relation = Relation
  { known :: Text, contribution :: Text
  , reproduces :: Maybe [Text], related :: Maybe [Text], laws :: Maybe [(Text,Text)]
  , definitions :: Maybe [Definition], equations :: Maybe [Text], sketch :: Maybe Text
  , table :: Maybe Table, trials :: Maybe [Trial], heading :: Maybe Text, lead :: Maybe Text
  , model :: Maybe Bool, modelsFor :: Maybe Text, positions :: Maybe [(Text,Text)], axes :: Maybe Bool }
  deriving (Eq, Show, Generic)
data Counterexample = Counterexample
  { counterHeading :: Text, counterKnown :: Text, counterLead :: Text }
  deriving (Eq, Show, Generic)
data Definition = Definition { term :: Text, meaning :: Text, example :: Text }
  deriving (Eq, Show, Generic)
data Table = Table { headers :: [Text], rows :: [[Text]] }
  deriving (Eq, Show, Generic)

data Reference = Reference Text Text | Symbol Text Text Text | InModule Text Text Text Text
  deriving (Eq, Show)
instance FromJSON Reference where
  parseJSON value = parseJSON value >>= \xs -> case xs of
    [a,b] -> pure (Reference a b)
    [a,b,c] -> pure (Symbol a b c)
    [a,b,c,d] -> pure (InModule a b c d)
    _ -> fail "A reference requires a title and target, optionally a symbol and its module"
instance ToJSON Reference where
  toJSON (Reference a b) = toJSON (a,b)
  toJSON (Symbol a b c) = toJSON (a,b,c)
  toJSON (InModule a b c d) = toJSON (a,b,c,d)

data Trial = Single Text Text Text | Paired Text Text Text Text deriving (Eq, Show)
instance FromJSON Trial where
  parseJSON value = parseJSON value >>= \xs -> case xs of
    [a,b,c] -> pure (Single a b c)
    [a,b,c,d] -> pure (Paired a b c d)
    _ -> fail "A trial requires a carrier, law and one or two methods"
instance ToJSON Trial where
  toJSON (Single a b c) = toJSON (a,b,c)
  toJSON (Paired a b c d) = toJSON (a,b,c,d)
instance FromJSON Journey where parseJSON = genericParseJSON (options "")
instance ToJSON Journey where toJSON = genericToJSON (options "")
instance FromJSON Milestone where parseJSON = presentFields $ genericParseJSON (options "milestone")
instance ToJSON Milestone where toJSON = genericToJSON (options "milestone")
instance FromJSON Extension where parseJSON = genericParseJSON (options "")
instance ToJSON Extension where toJSON = genericToJSON (options "")
instance FromJSON Corner where parseJSON = genericParseJSON (options "corner")
instance ToJSON Corner where toJSON = genericToJSON (options "corner")
instance FromJSON Review where parseJSON = genericParseJSON (options "")
instance ToJSON Review where toJSON = genericToJSON (options "")
instance FromJSON Relation where parseJSON = presentFields $ genericParseJSON (options "")
instance ToJSON Relation where toJSON = genericToJSON (options "")
instance FromJSON Counterexample where parseJSON = genericParseJSON (options "counter")
instance ToJSON Counterexample where toJSON = genericToJSON (options "counter")
instance FromJSON Definition where parseJSON = genericParseJSON (options "")
instance ToJSON Definition where toJSON = genericToJSON (options "")
instance FromJSON Table where parseJSON = genericParseJSON (options "")
instance ToJSON Table where toJSON = genericToJSON (options "")
