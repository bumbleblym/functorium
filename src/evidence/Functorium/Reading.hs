{-# LANGUAGE PackageImports, TemplateHaskell #-}
-- The large literal is already encoded by the splice. Skip simplification on its decoding wrapper.
{-# OPTIONS_GHC -F -pgmF src/evidence/import-modules #-}
{-# OPTIONS_GHC -Wno-unused-imports -Wno-deprecations -O0 #-}

-- | The preprocessor loads exposed modules in the evidence roots and their dependency closure.
-- Explicit imports below select public spellings and visible representations.
-- Build the reduction graph downstream, outside this import environment.
module Functorium.Reading (reading) where

import Functorium.Inventory
import Functorium.Identifiers
import Functorium.Reify (readCatalogue)
import Language.Haskell.TH.Syntax (addDependentFile)
-- Import exposed modules here.
import Data.Key (Key)
import Data.Functor.Contravariant (Predicate (..), Op (..), Comparison (..), Equivalence (..))
import Data.List.NonEmpty (NonEmpty (..))
import Data.Functor.Const (Const (..))
import Data.Functor.Identity (Identity (..))
import Data.Monoid (Endo (..), Sum (..), Product (..))
import Data.Proxy (Proxy (..))
import Data.These (These (..))

reading :: Reading
reading = $(do
  addDependentFile "src/evidence/import-modules"
  addDependentFile "src/evidence/packages"
  readCatalogue (words PUBLIC_MODULES) (words CLOSURE_UNITS) classSources)
