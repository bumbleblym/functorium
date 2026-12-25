{-# LANGUAGE ConstraintKinds, TemplateHaskell #-}
-- | Re-export the reading's class constraints under their unambiguous IDs.
-- Only the evidence library imports the ecosystem packages.
module Functorium.LawTypes where

import qualified Data.Functor.Contravariant.Rep as Contra
import qualified Data.Functor.Rep as Cov
import qualified Data.Key as Key
import qualified Data.These as These
import Functorium.Identifiers (classSources)
import qualified Language.Haskell.TH as TH

$(mapM (\(c,_,_,n) -> TH.tySynD (TH.mkName (show c)) [] (TH.conT n)) classSources)

type Key f = Key.Key f
type Rep f = Cov.Rep f
type ContraRep f = Contra.Rep f
type These = These.These
