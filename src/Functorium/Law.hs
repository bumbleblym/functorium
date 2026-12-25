{-# OPTIONS_GHC -O0 #-}
{-# LANGUAGE FlexibleInstances #-}
{-# LANGUAGE DeriveFoldable, DeriveFunctor, DeriveGeneric, DeriveTraversable #-}
{-# LANGUAGE OverloadedStrings #-}

-- | Value-level laws. Type signatures and their reductions use Functorium.Term.
module Functorium.Law
  ( Law, LawF (..), Claim (..), Expr (..), Pattern (..), LawIdentifier (..)
  , equation, identifiers, spelling, inversePair, validateLaw
  ) where

import Control.Monad (unless)
import Data.Aeson
import Data.Aeson.Types (Parser)
import Data.Char (isAlpha, isAlphaNum, toLower)
import Data.Foldable (toList)
import Data.List.NonEmpty (NonEmpty)
import Data.String (IsString (..))
import Data.Text (Text)
import qualified Data.Text as Text
import Functorium.Identifiers (ClassId)
import GHC.Generics (Generic)

-- | Resolution changes only the references, preserving the expression tree.
data LawF ref = Law { name :: Text, expression :: Claim ref }
  deriving (Eq, Show, Functor, Foldable, Traversable)

type Law = LawF LawIdentifier

-- | The two implication forms retain the guide's distinct layouts.
data Claim ref
  = Expr ref :=: Expr ref
  | Chain (Expr ref) (Expr ref) (Expr ref)
  | Both (Claim ref) (Claim ref)
  | Given (Claim ref) (Claim ref)
  | Implies (Claim ref) (Claim ref)
  | ForApplicative Text (Claim ref)
  deriving (Eq, Show, Functor, Foldable, Traversable, Generic)

infix 1 :=:
infixl 9 :@

-- | Variables, external symbols and resolved operations have separate roles.
-- Infix operands and operator occur in display order for Foldable.
data Expr ref
  = Variable Text
  | Symbol Text
  | Ref ref
  | Expr ref :@ Expr ref
  | Infix (Expr ref) (Expr ref) (Expr ref)
  | LeftSection (Expr ref) (Expr ref)
  | RightSection (Expr ref) (Expr ref)
  | Lambda (NonEmpty Pattern) (Expr ref)
  | Group (Expr ref)
  | Pair (Expr ref) (Expr ref)
  deriving (Eq, Show, Functor, Foldable, Traversable, Generic)

data Pattern = Parameter Text | Wildcard | Lazy Pattern | PairPattern Pattern Pattern
  deriving (Eq, Show, Generic)

instance IsString (Expr ref) where fromString = Variable . Text.pack
instance IsString Pattern where fromString = Parameter . Text.pack

spelling :: LawIdentifier -> Text
spelling (MethodRef _ n) = n
spelling (MethodAlias alias _ _) = alias
spelling (PresentationRef _ n) = n
spelling (Builtin n) = n

data LawIdentifier = MethodRef ClassId Text | MethodAlias Text ClassId Text
                   | PresentationRef ClassId Text | Builtin Text
  deriving (Eq, Show)

instance ToJSON LawIdentifier where
  toJSON (MethodRef cls n) = object ["kind" .= String "method","class" .= cls,"name" .= n]
  toJSON (MethodAlias alias cls n) =
    object ["kind" .= String "method","class" .= cls,"name" .= n,"alias" .= alias]
  toJSON (PresentationRef cls n) = object ["kind" .= String "presentation","class" .= cls,"name" .= n]
  toJSON (Builtin n) = object ["kind" .= String "builtin","name" .= n]

instance FromJSON LawIdentifier where
  parseJSON = withObject "law identifier" $ \o -> do
    k <- o .: "kind" :: Parser Text
    case k of
      "method" -> do
        alias <- o .:? "alias"
        maybe MethodRef MethodAlias alias <$> o .: "class" <*> o .: "name"
      "presentation" -> PresentationRef <$> o .: "class" <*> o .: "name"
      "builtin" -> Builtin <$> o .: "name"
      _ -> fail "Unknown law identifier kind"

identifiers :: Law -> [LawIdentifier]
identifiers = toList

-- | Only an unconditional composition of two references equal to function
-- identity counts. Category composition and applications of methods differ.
inversePair :: Law -> Maybe (LawIdentifier,LawIdentifier)
inversePair (Law _ (Infix (Ref f) (Ref (Builtin ".")) (Ref g) :=: Ref (Builtin "id"))) = Just (f,g)
inversePair _ = Nothing

equation :: Law -> Text
equation = claim . expression
  where
    claim (x :=: y) = render x <> " = " <> render y
    claim (Chain x y z) = claim (x :=: y) <> " = " <> render z
    claim (Both x y) = claim x <> "\n" <> claim y
    claim (Given (x :=: y) z) = "If " <> argument x <> " = " <> argument y <> ", then\n" <> claim z
    claim (Given x y) = "If " <> claim x <> ", then\n" <> claim y
    claim (Implies x y) = claim x <> "  ⇒  " <> claim y
    claim (ForApplicative v x) = claim x <> "\n-- for applicative transformations " <> v

parens :: Text -> Text
parens t = "(" <> t <> ")"

argument :: Expr LawIdentifier -> Text
argument t@(_ :@ _) = parens (render t)
argument t@Infix{} = parens (render t)
argument t@Lambda{} = parens (render t)
argument t = render t

operatorName :: Expr LawIdentifier -> Text
operatorName (Ref r) = spelling r
operatorName t = render t

render :: Expr LawIdentifier -> Text
render (Variable n) = n
render (Symbol s) = s
render (Ref r)
  | Text.any isAlpha (spelling r) = spelling r
  | otherwise = parens (spelling r)
render (f :@ x) = function f <> " " <> argument x
  where
    function t@Infix{} = argument t
    function t@Lambda{} = argument t
    function t = render t
render (Infix x op y) = operand True x <> " " <> operatorName op <> " " <> operand False y
  where
    -- Keep grouping explicit except for the guide's application chains,
    -- function composition, sequencing and a trailing lambda after bind.
    operand lhs t@(Infix _ inner _)
      | lhs, operatorName op `elem` ["<.>","<*>"], operatorName inner `elem` ["<$>",operatorName op] = render t
      | not lhs, op == inner, op == Ref (Builtin ".") || operatorName op == ">>>" = render t
      | otherwise = argument t
    operand True t@Lambda{} = argument t
    operand _ t = render t
render (LeftSection x op) = parens (render x <> " " <> operatorName op)
render (RightSection op x) = parens (operatorName op <> " " <> render x)
render (Lambda ps body) = "\\" <> Text.unwords (map binder (toList ps)) <> " -> " <> render body
  where
    binder (Parameter n) = n
    binder Wildcard = "_"
    binder (Lazy p) = " ~" <> binder p
    binder (PairPattern p q) = parens (binder p <> "," <> binder q)
render (Group x) = parens (render x)
render (Pair x y) = parens (render x <> comma <> render y)
  where
    comma = case y of
      _ :@ _ -> ", "
      Symbol "()" -> ", "
      _ -> ","

-- | No unchecked formula can be embedded as a variable, symbol or binder.
validateLaw :: Law -> Either Text Law
validateLaw law = claim (expression law) >> pure law
  where
    atom n = case Text.uncons n of
      Just (h,rest) | isAlpha h && Text.all (\c -> isAlphaNum c || c `elem` ['_','\'']) rest -> Right ()
      _ -> Left ("Expected one law name, got " <> n)
    binder (Parameter n) = atom n
    binder Wildcard = Right ()
    binder (Lazy p) = binder p
    binder (PairPattern x y) = binder x >> binder y
    claim (x :=: y) = term x >> term y
    claim (Chain x y z) = term x >> term y >> term z
    claim (Both x y) = claim x >> claim y
    claim (Given x y) = claim x >> claim y
    claim (Implies x y) = claim x >> claim y
    claim (ForApplicative n x) = atom n >> claim x
    term (Variable n) = atom n
    term (Symbol n) | n `elem` ["()", "(,)", "(:)", "[]"] = Right ()
                    | otherwise = atom n
    term (Ref r) = reference r
    term (f :@ x) = term f >> term x
    term (Infix x op y) = term x >> operator op >> term y
    term (LeftSection x op) = term x >> operator op
    term (RightSection op x) = operator op >> term x
    term (Lambda ps x) = mapM_ binder ps >> term x
    term (Group x) = term x
    term (Pair x y) = term x >> term y
    operator (Ref r) | symbolic (spelling r) = reference r
    operator (Symbol s) | s == ">>>" || s == "$" = Right ()
    operator _ = Left "Expected an operator"
    symbolic n = not (Text.null n) && Text.all (`elem` ("!#$%&*+./<=>?@\\^|-~:" :: String)) n
    reference (Builtin n) | n `notElem` ["id",".","<$>"] = Left ("Unknown builtin " <> n)
    reference r | symbolic (spelling r) = Right ()
                | otherwise = atom (spelling r)

options :: Options
options = defaultOptions { constructorTagModifier = tag, sumEncoding = TaggedObject "kind" "contents" }
  where
    tag ":@" = "apply"
    tag ":=:" = "equal"
    tag (h:t) = toLower h : t
    tag [] = []

instance ToJSON Pattern where toJSON = genericToJSON options
instance FromJSON Pattern where parseJSON = genericParseJSON options
instance ToJSON ref => ToJSON (Expr ref) where toJSON = genericToJSON options
instance FromJSON ref => FromJSON (Expr ref) where parseJSON = genericParseJSON options
instance ToJSON ref => ToJSON (Claim ref) where toJSON = genericToJSON options
instance FromJSON ref => FromJSON (Claim ref) where parseJSON = genericParseJSON options

instance ToJSON (LawF LawIdentifier) where
  toJSON law = object $
    ["name" .= name law, "expression" .= expression law, "equation" .= equation law,
     "identifiers" .= identifiers law] ++
    ["kind" .= String "leftInverse" | Just _ <- [inversePair law]]

instance FromJSON (LawF LawIdentifier) where
  parseJSON = withObject "law" $ \o -> do
    declared <- Law <$> o .: "name" <*> o .: "expression"
    law <- either (fail . Text.unpack) pure (validateLaw declared)
    body <- o .: "equation"
    refs <- o .: "identifiers"
    kind <- o .:? "kind" :: Parser (Maybe Text)
    unless (equation law == body && identifiers law == refs &&
            kind == ("leftInverse" <$ inversePair law)) (fail "Inconsistent law projections")
    pure law
