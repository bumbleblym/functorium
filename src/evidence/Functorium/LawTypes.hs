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

-- | Expand a closed signature for the equation checker. Type quotations
-- compiled as ordinary code would allocate a TH action for every type node.
signature :: TH.Name -> TH.TypeQ
signature n = TH.reify n >>= \info -> case info of
  TH.TyConI (TH.TySynD _ [] ty) -> pure ty
  _ -> fail ("Expected a closed law signature, got " ++ TH.pprint info)
