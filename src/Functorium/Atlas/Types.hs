{-# LANGUAGE DeriveFunctor, DeriveGeneric, OverloadedStrings #-}
-- These codecs run once per export. Avoid specialising Aeson for each field.
{-# OPTIONS_GHC -O0 -fno-ignore-interface-pragmas #-}

-- | Public operation identities, methods and coordinates. The same
-- layout encodes a complete slice and its projection for the edition hash.
module Functorium.Atlas.Types
  (Node(..), Provision(..), Basis(..), Slice(..), Row(..)
  , Cell(..), Links(..), Details(..), Side(..), Flip(..)
  , Interaction(..), Keys(..), RoundTrips(..), Member(..), MemberOwner(..)) where

import Control.Monad (unless)
import Data.Aeson
import Data.List.NonEmpty (NonEmpty)
import Functorium.Law (LawRef)
import Data.Char (toLower)
import Data.Map.Strict (Map)
import Data.Text (Text)
import Functorium.Identifiers (ClassId)
import Functorium.Signature (Signature)
import GHC.Generics (Generic)

data Node = Node
  { nodeId :: Text, nodeName :: Text, nodeSignature :: Text, nodeTerm :: Signature }
  deriving (Eq, Show, Generic)

data Basis = Declared | Derived deriving (Eq, Show, Generic)

data Provision = Provision
  { provisionClass :: ClassId, provisionOperation :: Text, provisionBasis :: Basis
  , provisionDisplay :: Text, provisionTerm :: Signature
  , provisionWitness :: Text, provisionSignature :: Text
  , provisionOwner :: Map Text Text, provisionEffectDisplay :: Maybe (Text, Text) }
  deriving (Eq, Show, Generic)

data Row = Row
  { rowOperation :: Text, rowName :: Text, rowDirection :: Text
  , rowStrong :: [ClassId], rowRequires :: [ClassId]
  , rowDisplay :: Text, rowSignature :: Text, rowTerm :: Signature }
  deriving (Eq, Show, Generic)

-- A cell publishes two products side by side. Coordinates determine
-- its description, while the catalogue supplies the links.
data Side = Side { orientation :: Text, tensor :: Text } deriving (Eq,Show,Generic)
data Details = Details
  { detailDomain :: Side, detailCodomain :: Side, detailVariance :: Text, detailDirection :: Text
  , detailClassName :: Text, detailOperationName :: Text, detailTerm :: Signature, detailSignature :: Text
  , detailUnitName :: Text, detailUnitTerm :: Signature, detailUnitSignature :: Text, detailUnitFree :: Bool }
  deriving (Eq,Show,Generic)
data Links = Links
  { cellId :: Text, cellOperation :: Text, cellUnit :: Text
  , cellMethods :: [Text], cellUnitMethods :: [Text], cellMirror :: Text, cellConverse :: Text }
  deriving (Eq,Show,Generic)
data Cell = Cell Links Details deriving (Eq,Show)
data Flip = Flip
  { flipId :: Text, flipA :: Text, flipB :: Text, flipOperational :: [Int]
  , flipCategorical :: [Int], flipReversed :: Bool } deriving (Eq,Show,Generic)

data RoundTrips = RoundTrips { section :: LawRef, retraction :: LawRef } deriving (Eq,Show,Generic)
data Keys = Keys { keysOperation :: Text, keysUnit :: Text } deriving (Eq,Show,Generic)
data Interaction = Interaction
  { interactionTitle :: Text, interactionInstance :: [Text], interactionMembers :: NonEmpty Text
  , interactionKeys :: Map Text Keys, interactionKinds :: [Text], interactionAssumptions :: Text
  , interactionLaws :: [LawRef], interactionImplementations :: [Text]
  , interactionBinary :: Maybe RoundTrips, interactionUnit :: Maybe RoundTrips, interactionRefs :: [Text] }
  deriving (Eq,Show,Generic)

data MemberOwner = Declaring ClassId | Proposed Text deriving (Eq,Show)
data Member = Member
  { memberClass :: MemberOwner, memberName :: Text, memberOperation :: Text, memberComposition :: Bool
  , memberBasis :: Text, memberSource :: Maybe Text, memberCount :: Maybe Text, memberObserved :: Maybe [Int] }
  deriving (Eq,Show,Generic)

-- The cube is always retained whole. Only a table can project its rows.
data Slice rows
  = Cube { sliceId :: Text, sliceName :: Text, sliceCells :: [Cell], sliceCharts :: Map Text Value }
  | Table { sliceId :: Text, sliceName :: Text, sliceShape :: Text
          , sliceBoundary :: Maybe Text, sliceRows :: rows }
  deriving (Eq, Show, Generic, Functor)

options :: String -> Options
options prefix = defaultOptions
  { rejectUnknownFields = True, omitNothingFields = True, sumEncoding = UntaggedValue
  , constructorTagModifier = lower, fieldLabelModifier = lower . drop (length prefix) }
  where lower (x:xs) = toLower x : xs
        lower [] = []

instance ToJSON Node where toJSON = genericToJSON (options "node")
instance FromJSON Node where parseJSON = genericParseJSON (options "node")
instance ToJSON Basis where toJSON = genericToJSON (options "")
instance FromJSON Basis where parseJSON = genericParseJSON (options "")
instance ToJSON Provision where toJSON = genericToJSON (options "provision")
instance FromJSON Provision where parseJSON = genericParseJSON (options "provision")
instance ToJSON Row where toJSON = genericToJSON (options "row")
instance FromJSON Row where parseJSON = genericParseJSON (options "row")
instance ToJSON rows => ToJSON (Slice rows) where toJSON = genericToJSON (options "slice")
instance FromJSON rows => FromJSON (Slice rows) where parseJSON = genericParseJSON (options "slice")

instance ToJSON Side where toJSON = genericToJSON (options "")
instance FromJSON Side where parseJSON = genericParseJSON (options "")
instance ToJSON Details where toJSON = genericToJSON (options "detail")
instance ToJSON Links where toJSON = genericToJSON (options "cell")
instance ToJSON Cell where
  toJSON (Cell links details) = case (toJSON links,toJSON details) of
    (Object l,Object d) -> Object (l <> d)
    _ -> error "Cell links and details must be records"
instance FromJSON Cell where
  parseJSON v = do
    let shared prefix = (options prefix) { rejectUnknownFields = False }
    cell <- Cell <$> genericParseJSON (shared "cell") v <*> genericParseJSON (shared "detail") v
    unless (toJSON cell == v) (fail "Unclassified cube cell field")
    pure cell
instance ToJSON Flip where toJSON = genericToJSON (options "flip")
instance FromJSON Flip where parseJSON = genericParseJSON (options "flip")
instance ToJSON RoundTrips where toJSON = genericToJSON (options "")
instance FromJSON RoundTrips where parseJSON = genericParseJSON (options "")
instance ToJSON Keys where toJSON = genericToJSON (options "keys")
instance FromJSON Keys where parseJSON = genericParseJSON (options "keys")
instance ToJSON Interaction where
  toJSON = genericToJSON (options "interaction") { omitNothingFields = False }
instance FromJSON Interaction where
  parseJSON = genericParseJSON (options "interaction") { allowOmittedFields = False }
instance ToJSON MemberOwner where
  toJSON (Declaring c) = toJSON c
  toJSON (Proposed n) = String n
instance FromJSON MemberOwner where
  parseJSON (String n) = pure (Proposed n)
  parseJSON v = Declaring <$> parseJSON v
instance ToJSON Member where toJSON = genericToJSON (options "member")
instance FromJSON Member where parseJSON = genericParseJSON (options "member")
