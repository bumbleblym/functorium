-- These combinators construct syntax at build time. Avoid expanding them into every law.
{-# OPTIONS_GHC -O0 #-}
{-# LANGUAGE OverloadedStrings, TemplateHaskell #-}

-- | Scoped vocabulary for writing the catalogue's equations.
module Functorium.Law.Author where

import Data.List.NonEmpty (NonEmpty (..))
import qualified Data.Map.Strict as Map
import Data.Text (Text)
import Data.Foldable (toList)
import Data.String (IsString (..))
import Language.Haskell.TH (Name, nameBase)
import qualified Data.Text as Text
import Functorium.Declarations
import qualified Functorium.Identifiers as C
import Functorium.Law (Quotation (..))
import qualified Functorium.Law as C

-- | The same term language is used on both sides of name resolution.
data Reference = Method Text | Qualified C.ClassId Text | LocalName Text
               | At Argument C.ClassId Text
               | Presented Text | Function Quotation

-- A second instance in the same equation must be selected explicitly.
-- Slots are scoped type variables. Fixed types are GHC quotations.
data Argument = Slot String | Fixed Name | Argument :$ Argument
infixl 9 :$
instance IsString Argument where fromString = Slot

at :: Argument -> C.ClassId -> Text -> AuthoredTerm
at arg c n = C.Ref (At arg c n)

type Statement = C.LawF Reference
type AuthoredTerm = C.Term Reference

method :: Text -> AuthoredTerm
method = C.Ref . Method

fn :: Quotation -> AuthoredTerm
fn = C.Ref . Function

infix 1 =:=
(=:=) :: AuthoredTerm -> AuthoredTerm -> C.Conclusion AuthoredTerm
x =:= y = C.Conclusion x y []

fnId :: AuthoredTerm
fnId = fn QId

infixr 8 .:.
(.:.) :: AuthoredTerm -> AuthoredTerm -> AuthoredTerm
f .:. g = fn QDot C.:@ f C.:@ g

lam :: C.Pattern Reference -> AuthoredTerm -> AuthoredTerm
lam x = C.Lambda (x :| [])

-- | Unqualified methods must have an unambiguous declaration in scope.
-- Coherence laws can name an external method with Qualified.
resolveIdentifier :: C.ClassId -> [C.ClassId] -> Text -> Either Text C.LawIdentifier
resolveIdentifier cls scope n
  | cls `elem` owners = found cls
  | otherwise = case filter (`elem` scope) owners of
      [] -> Left ("Unknown method " <> n <> " in " <> classLabel cls)
      [c] -> found c
      cs -> Left ("Ambiguous " <> n <> " in " <> classLabel cls <> " among " <>
                  Text.intercalate ", " (map classLabel cs))
  where
    found c = Right (C.MethodRef c n)
    owners = Map.findWithDefault [] n methodNames

methodNames :: Map.Map Text [C.ClassId]
methodNames = Map.fromListWith (++)
  [(methodLabel m,[classId d]) | d <- declarations, m <- methods d]

resolveLaw :: C.ClassId -> [Text] -> Statement -> Either Text C.Law
resolveLaw cls presented statement = fmap (fmap snd) (resolveUses cls presented statement)

resolveUses :: C.ClassId -> [Text] -> Statement -> Either Text (C.LawF (Maybe Argument,C.LawIdentifier))
resolveUses cls presented statement = do
  law <- traverse use statement
  _ <- C.validateLaw (fmap snd law)
  pure law
  where
    use r = (,) (case r of At arg _ _ -> Just arg; _ -> Nothing) <$> reference r
    scoped = resolveIdentifier cls (ancestors cls)
    reference (Method n) = scoped n
    reference (Qualified c n) = resolveIdentifier c [] n
    reference (At (Fixed t) c n)
      | any (`elem` (cls : ancestors cls)) (Map.findWithDefault [] n methodNames) ||
        n `elem` [label | Method label <- toList statement] = do
          _ <- resolveIdentifier c [] n
          pure (C.Specialised c n (C.Specialisation (Text.pack (nameBase t))))
    reference (At _ c n) = resolveIdentifier c [] n
    reference (LocalName n) = Right (C.Local n)
    reference (Presented n)
      | n `elem` presented = Right (C.PresentationRef cls n)
      | otherwise = Left ("Unknown presentation operation " <> n)
    reference (Function n) = Right (C.builtin n)

resolveStatements :: C.ClassId -> [Text] -> [Statement] -> Either Text [C.Law]
resolveStatements cls presented xs =
  traverse (resolveLaw cls presented) xs >>= C.uniqueLaws
