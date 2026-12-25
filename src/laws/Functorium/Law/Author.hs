{-# OPTIONS_GHC -O0 #-}
{-# LANGUAGE OverloadedStrings #-}

-- | Scoped vocabulary for writing the catalogue's equations.
module Functorium.Law.Author where

import Data.List.NonEmpty (NonEmpty (..))
import qualified Data.Map.Strict as Map
import Data.Text (Text)
import qualified Data.Text as Text
import Functorium.Declarations
import qualified Functorium.Identifiers as C
import Functorium.Law (Quotation (..))
import qualified Functorium.Law as C

-- | The same expression language is used on both sides of name resolution.
data Reference = Method Text | Qualified C.ClassId Text | LocalName Text
               | Presented Text | Function Quotation

type Statement = C.LawF Reference
type Expression = C.Expr Reference

method :: Text -> Expression
method = C.Ref . Method

fn :: Quotation -> Expression
fn = C.Ref . Function

infix 1 =:=
(=:=) :: Expression -> Expression -> C.Conclusion Expression
x =:= y = C.Conclusion x y []

fnId :: Expression
fnId = fn QId

infixr 8 .:.
(.:.) :: Expression -> Expression -> Expression
f .:. g = fn QDot C.:@ f C.:@ g

lam :: C.Pattern Reference -> Expression -> Expression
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
resolveLaw cls presented statement = traverse reference statement >>= C.validateLaw
  where
    scoped = resolveIdentifier cls (ancestors cls)
    reference (Method n) = scoped n
    reference (Qualified c n) = resolveIdentifier c [] n
    reference (LocalName n) = Right (C.Local n)
    reference (Presented n)
      | n `elem` presented = Right (C.PresentationRef cls n)
      | otherwise = Left ("Unknown presentation operation " <> n)
    reference (Function n) = Right (C.builtin n)

resolveStatements :: C.ClassId -> [Text] -> [Statement] -> Either Text [C.Law]
resolveStatements cls presented xs =
  traverse (resolveLaw cls presented) xs >>= C.uniqueLaws
