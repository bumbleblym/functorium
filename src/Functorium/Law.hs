{-# OPTIONS_GHC -O0 #-}
{-# LANGUAGE FlexibleInstances, OverloadedStrings #-}

-- | Catalogue specialisation and JSON bridge for the dependency-free syntax.
module Functorium.Law
  ( module Functorium.Law.Syntax, Law, LawIdentifier, Global (..)
  , equation, identifiers, validateLaw, builtin, operator
  ) where

import Control.Monad (unless)
import Data.Aeson
import Data.Aeson.Types (Parser)
import Data.Char (toLower)
import Data.Foldable (toList)
import Data.Text (Text)
import qualified Data.Text as Text
import Functorium.Declarations (classLabel, declaration, methods, methodLabel)
import Functorium.Identifiers (ClassId)
import Functorium.Law.Syntax
import Functorium.LawNames (global, operator)

-- | Provenance of a global occurrence reified in the evidence library.
data Global = Global { definingModule :: Text, isConstructor :: Bool }
  deriving (Eq, Show)

type LawIdentifier = ReferenceTo ClassId Global
type Law = LawF LawIdentifier

identifiers :: Law -> [LawIdentifier]
identifiers = toList

equation :: Law -> Text
equation = renderLaw operator

builtin :: Text -> Either Text LawIdentifier
builtin n = maybe (Left ("Unknown builtin " <> n)) (Right . Builtin n . uncurry Global) (global n)

validateLaw :: Law -> Either Text Law
validateLaw law = do
  checkBindings isConstructor law
  mapM_ check (identifiers law)
  pure law
  where
    check (MethodRef c n) = unless (any ((== n) . methodLabel) (methods (declaration c)))
      (Left ("Unknown method " <> classLabel c <> "." <> n))
    check (ClassRef c n) = unless (classLabel c == n) (Left ("Invalid class " <> n))
    check r@(Builtin n _) = unless (builtin n == Right r) (Left ("Invalid global " <> n))
    check _ = pure ()

instance ToJSON LawIdentifier where
  toJSON (MethodRef cls n) = object ["kind" .= String "method","class" .= cls,"name" .= n]
  toJSON (PresentationRef cls n) = object ["kind" .= String "presentation","class" .= cls,"name" .= n]
  toJSON (ClassRef cls n) = object ["kind" .= String "class","class" .= cls,"name" .= n]
  toJSON (Local n) = object ["kind" .= String "local","name" .= n]
  toJSON (Builtin n g) = object ["kind" .= String "builtin","name" .= n,
                               "module" .= definingModule g, "constructor" .= isConstructor g]

instance FromJSON LawIdentifier where
  parseJSON = withObject "law identifier" $ \o -> do
    k <- o .: "kind" :: Parser Text
    n <- o .: "name"
    case k of
      "method" -> MethodRef <$> o .: "class" <*> pure n
      "presentation" -> PresentationRef <$> o .: "class" <*> pure n
      "class" -> ClassRef <$> o .: "class" <*> pure n
      "local" -> pure (Local n)
      "builtin" -> Builtin n <$> (Global <$> o .: "module" <*> o .: "constructor")
      _ -> fail "Unknown law identifier kind"

options :: Options
options = defaultOptions { constructorTagModifier = tag, sumEncoding = TaggedObject "kind" "contents" }
  where
    tag ":@" = "apply"
    tag (h:t) = toLower h : t
    tag [] = []

instance ToJSON (Pattern LawIdentifier) where toJSON = genericToJSON options
instance FromJSON (Pattern LawIdentifier) where parseJSON = genericParseJSON options
instance ToJSON (Expr LawIdentifier) where toJSON = genericToJSON options
instance FromJSON (Expr LawIdentifier) where parseJSON = genericParseJSON options
instance ToJSON (Premise LawIdentifier) where toJSON = genericToJSON options
instance FromJSON (Premise LawIdentifier) where parseJSON = genericParseJSON options

instance ToJSON Law where
  toJSON law = object $
    ["name" .= name law, "premises" .= premises law, "expressions" .= expressions law,
     "equation" .= equation law, "identifiers" .= identifiers law] ++
    ["kind" .= String "leftInverse" | Just _ <- [inversePair law]]

instance FromJSON Law where
  parseJSON = withObject "law" $ \o -> do
    declared <- Law <$> o .: "name" <*> o .: "premises" <*> o .: "expressions"
    law <- either (fail . Text.unpack) pure (validateLaw declared)
    body <- o .: "equation"
    refs <- o .: "identifiers"
    kind <- o .:? "kind" :: Parser (Maybe Text)
    unless (equation law == body && identifiers law == refs &&
            kind == ("leftInverse" <$ inversePair law)) (fail "Inconsistent law projections")
    pure law
