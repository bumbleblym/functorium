{-# LANGUAGE ConstraintKinds, TemplateHaskell #-}
-- | Re-export the reading's class constraints under their unambiguous IDs.
-- Only the evidence library imports the ecosystem packages.
module Functorium.LawTypes where

import qualified Control.Comonad.Store as S
import qualified Data.Functor.Contravariant.Rep as Contra
import qualified Data.Functor.Rep as Cov
import qualified Data.Tagged as Tagged
import qualified Data.Key as Key
import qualified Control.Monad.Trans.Except as Except
import qualified Data.These as These
import Functorium.Identifiers (classSources)
import qualified Language.Haskell.TH as TH

$(mapM (\(c,_,_,n) -> TH.tySynD (TH.mkName (show c)) [] (TH.conT n)) classSources)

tagged :: a -> Tagged.Tagged () a
tagged = Tagged.Tagged

type Key f = Key.Key f
type Rep f = Cov.Rep f
type ContraRep f = Contra.Rep f
type These = These.These

-- A concrete input for the exception-transformer convention.
type Exceptions = Except.ExceptT String Maybe
runExceptions :: Exceptions a -> Maybe (Either String a)
runExceptions = Except.runExceptT
raise :: String -> Exceptions a
raise = Except.throwE

-- Different foci make the declared Store application observable.
storeFunction :: S.Store [Int] ([Int] -> [Int])
storeFunction = S.store (++) [1]

storeArgument :: S.Store [Int] [Int]
storeArgument = S.store id [2]
