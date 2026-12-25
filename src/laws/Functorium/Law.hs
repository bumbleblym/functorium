{-# OPTIONS_GHC -O0 #-}
{-# LANGUAGE DeriveGeneric, FlexibleInstances, OverloadedStrings #-}

-- | Catalogue specialisation and JSON bridge for the dependency-free syntax.
module Functorium.Law
  ( module Functorium.Law.Syntax, Law, LawIdentifier, Global (..)
  , Quotation (..), equation, identifiers, validateLaw, uniqueLaws, builtin, operator
  , LawSource (..), Coverage (..), Status (..), Provenance (..), LawKind (..), methodCoverage, renderExpr, inversePair, LawSet (..), validateLawSets
  ) where

import Control.Monad (unless)
import Data.Aeson
import Data.Aeson.Types (Parser)
import Data.Char (toLower)
import Data.Foldable (toList)
import Data.List (elemIndex)
import qualified Data.Set as Set
import Data.List.NonEmpty (NonEmpty)
import Data.Maybe (isJust)
import qualified Data.Map.Strict as Map
import Data.Text (Text)
import GHC.Generics (Generic)
import qualified Data.Text as Text
import Functorium.Declarations (classLabel, declaration, methods, methodLabel)
import Functorium.Identifiers (ClassId)
import Functorium.Law.Syntax hiding (inversePair, renderExpr, renderLaw)
import qualified Functorium.Law.Syntax as Syntax
import Functorium.LawNames (Quotation (..), quotation, methodOperator, globalInfo, uniqueNames)

data Global = Global { definingModule :: Text, constructorArity :: Maybe Int }
  deriving (Eq, Show)

type LawIdentifier = ReferenceTo ClassId Global
type Law = LawF LawIdentifier

identifiers :: Law -> [LawIdentifier]
identifiers = toList

equation :: Law -> Text
equation = Syntax.renderLaw (builtin QPair) (builtin QMinus) operator

renderExpr :: (LawIdentifier -> Maybe Operator) -> Expr LawIdentifier -> Text
renderExpr = Syntax.renderExpr (builtin QPair) (builtin QMinus)

inversePair :: Law -> Maybe (LawIdentifier,LawIdentifier)
inversePair = Syntax.inversePair (builtin QDot) (builtin QId)

builtin :: Quotation -> LawIdentifier
builtin q = let (n,m,k) = quotation q in Builtin n (Global m k)

known :: Text -> Global -> Bool
known n (Global m k) = fmap fst (globalInfo m n) == Just k

operator :: LawIdentifier -> Maybe Operator
operator (Builtin n (Global m k)) = do
  (arity,op) <- globalInfo m n
  if arity == k then op else Nothing
operator (MethodRef c n) = methodOperator c n
operator _ = Nothing

uniqueLaws :: [Law] -> Either Text [Law]
uniqueLaws xs = case uniqueNames [(name l,()) | l <- xs] of
  Left _ -> Left "Duplicate law name within a declaration"
  Right _ -> Right xs

-- | All conditions quantify h, the transformation supplied by the premise.
data LawSet = LawSet { lawSetId :: LawSetId, conditions :: NonEmpty Law }
  deriving (Eq,Show)

validateLawSets :: [LawSet] -> Either Text [LawSet]
validateLawSets sets = do
  table <- either (Left . Text.pack) Right (uniqueNames [(lawSetId s,conditions s) | s <- sets])
  unless (Map.keys table == [minBound .. maxBound]) (Left "Missing transformation law set")
  mapM_ validate table
  pure sets
  where
    validate ls = do
      _ <- uniqueLaws (toList ls)
      mapM_ check ls
    check l = do
      _ <- validateLaw l
      unless (any bindsH (premises l) && not (any referencesSet (premises l)))
        (Left "Expected unconditional transformation parameter h")
    bindsH (ForAll ns) = "h" `elem` ns
    bindsH _ = False
    referencesSet Transformation{} = True
    referencesSet _ = False

validateLaw :: Law -> Either Text Law
validateLaw law = do
  checkBindings constructorArity law
  mapM_ check (identifiers law)
  pure law
  where
    check (MethodRef c n) = unless (any ((== n) . methodLabel) (methods (declaration c)))
      (Left ("Unknown method " <> classLabel c <> "." <> n))
    check (Builtin n g) = unless (known n g) (Left ("Invalid global " <> n))
    check _ = pure ()

instance ToJSON LawIdentifier where
  toJSON (MethodRef cls n) = object ["kind" .= String "method","class" .= cls,"name" .= n]
  toJSON (PresentationRef cls n) = object ["kind" .= String "presentation","class" .= cls,"name" .= n]
  toJSON (Local n) = object ["kind" .= String "local","name" .= n]
  toJSON (Builtin n g) = object ["kind" .= String "builtin","name" .= n,
                               "module" .= definingModule g, "constructor" .= isJust (constructorArity g),
                               "arity" .= constructorArity g]

instance FromJSON LawIdentifier where
  parseJSON = withObject "law identifier" $ \o -> do
    k <- o .: "kind" :: Parser Text
    n <- o .: "name"
    case k of
      "method" -> MethodRef <$> o .: "class" <*> pure n
      "presentation" -> PresentationRef <$> o .: "class" <*> pure n
      "local" -> pure (Local n)
      "builtin" -> do
        g <- Global <$> o .: "module" <*> o .: "arity"
        con <- o .: "constructor"
        unless (con == isJust (constructorArity g) && known n g) (fail "Invalid quoted name")
        pure (Builtin n g)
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

instance ToJSON (Premise LawIdentifier) where
  toJSON p = object ["kind" .= String k,"contents" .= v]
    where (k,v) = case p of
            ForAll ns -> ("forAll",toJSON ns)
            Define n x -> ("define",toJSON (n,x))
            Assuming x y -> ("assuming",toJSON (x,y))
            Strict x -> ("strict",toJSON x)
            Transformation key x -> ("transformation",toJSON (show key,x))

parseSetId :: Text -> Parser LawSetId
parseSetId key = case [i | i <- [minBound..maxBound], Text.pack (show i) == key] of
  [i] -> pure i
  _ -> fail "Unknown law set"

instance FromJSON (Premise LawIdentifier) where
  parseJSON = withObject "premise" $ \o -> do
    k <- o .: "kind" :: Parser Text
    case k of
      "forAll" -> ForAll <$> o .: "contents"
      "define" -> uncurry Define <$> o .: "contents"
      "assuming" -> uncurry Assuming <$> o .: "contents"
      "strict" -> Strict <$> o .: "contents"
      "transformation" -> do
        (key,x) <- o .: "contents"
        Transformation <$> parseSetId key <*> pure x
      _ -> fail "Unknown premise"

instance ToJSON LawSet where
  toJSON (LawSet key ls) = object ["id" .= show key,"conditions" .= ls]
instance FromJSON LawSet where
  parseJSON = withObject "law set" $ \o ->
    LawSet <$> (o .: "id" >>= parseSetId) <*> o .: "conditions"

-- Text runs alternate with [identifier index, printed token]. Use the
-- actual reference even when an operator moves between its operands or a
-- tuple constructor prints as a comma.
projection :: Law -> (Text,[Value])
projection law = (foldMap fst runs,spans runs)
  where
    runs = Syntax.lawParts (builtin QPair) (builtin QMinus) operator law
    refs = identifiers law
    spans [] = []
    spans ((t,Just r):xs) = case elemIndex r refs of
      Just i -> toJSON (i,t) : spans xs
      Nothing -> error "Printed reference absent from law"
    spans xs = let (prefix,rest) = span ((== Nothing) . snd) xs
               in String (foldMap fst prefix) : spans rest

instance ToJSON Law where
  toJSON law = object $
    ["name" .= name law, "premises" .= premises law, "expressions" .= toList (expressions law),
     "equation" .= body, "spans" .= spans, "identifiers" .= identifiers law] ++
    ["kind" .= String "leftInverse" | Just _ <- [inversePair law]]
    where (body,spans) = projection law

instance FromJSON Law where
  parseJSON = withObject "law" $ \o -> do
    conclusion <- o .: "expressions" >>= \xs -> case xs of
      x:y:rest -> pure (Conclusion x y rest)
      _ -> fail "A law needs at least two expressions"
    declared <- Law <$> o .: "name" <*> o .: "premises" <*> pure conclusion
    law <- either (fail . Text.unpack) pure (validateLaw declared)
    body <- o .: "equation"
    spans <- o .: "spans"
    refs <- o .: "identifiers"
    kind <- o .:? "kind" :: Parser (Maybe Text)
    unless (projection law == (body,spans) && identifiers law == refs &&
            kind == ("leftInverse" <$ inversePair law)) (fail "Inconsistent law projections")
    pure law

-- | What the cited Haddock supplies and where each equation comes from.
data Coverage = Documented | Descriptive | Unspecified deriving (Eq, Show, Generic)
data Provenance = Stated | Derived | Corrected | Proposed deriving (Eq, Show, Generic)
data LawKind = Structural | Coherence deriving (Eq, Show, Generic)
data Status = Status Provenance LawKind deriving (Eq, Show)
instance ToJSON Provenance
instance FromJSON Provenance
instance ToJSON LawKind
instance FromJSON LawKind
instance ToJSON Coverage
instance FromJSON Coverage
instance ToJSON Status where
  toJSON (Status origin role) = object ["source" .= origin, "kind" .= role]
instance FromJSON Status where
  parseJSON = withObject "law status" $ \o -> Status <$> o .: "source" <*> o .: "kind"

-- | A reviewed passage is tied to a version, even when a consumer builds
-- against another release. Status keys are scoped by class.
data LawSource = LawSource
  { coverage :: Coverage
  , reviewedVersion :: Text
  , passage :: Text
  , notes :: [Text]
  , section :: Maybe Text
  , lawless :: Map.Map Text Text
  , status :: Map.Map Text Status
  } deriving (Eq, Show, Generic)

instance ToJSON LawSource
instance FromJSON LawSource

-- Each declaration needs a law of its own class or an explicit reason.
-- A matching spelling in another class or the builtin namespace cannot count.
methodCoverage :: ClassId -> [LawIdentifier] -> Map.Map Text Text -> Either Text ()
methodCoverage c refs exceptions = do
  let expected = Set.fromList (map methodLabel (methods (declaration c)))
      used = Set.fromList [n | MethodRef k n <- refs, k == c]
      missing = expected `Set.difference` used
  unless (Map.keysSet exceptions == missing && all (not . Text.null . Text.strip) exceptions)
    (Left (classLabel c <> " needs exactly these lawless declarations: " <>
           Text.intercalate ", " (Set.toList missing)))
