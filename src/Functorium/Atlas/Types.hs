{-# LANGUAGE DeriveFunctor, DeriveGeneric #-}
-- These codecs run once per export. Avoid specialising Aeson for each field.
{-# OPTIONS_GHC -O0 #-}

-- | Public operation identities, methods and coordinates. The same
-- layout encodes a complete slice and its projection for the edition hash.
module Functorium.Atlas.Types
  (Node(..), Provision(..), Basis(..), Slice(..), Row(..)) where

import Data.Aeson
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

-- The cube is always retained whole. Only a table can project its rows.
data Slice rows
  = Cube { sliceId :: Text, sliceName :: Text, sliceCells :: [Value], sliceCharts :: Map Text Value }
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
