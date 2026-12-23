{-# LANGUAGE OverloadedStrings #-}

-- | Class operations and units, witnessed in the evidence test suite.
module Functorium.Evidence
  ( WitnessName (..), Provision (..), provisions, providers
  ) where

import Data.Text (Text)
import qualified Functorium.Identifiers as C
import Functorium.Operations
import Functorium.Term (Tensor (..), Term)

newtype WitnessName = WitnessName Text deriving (Eq, Ord, Show)
data Provision = Provision C.ClassId Term WitnessName deriving (Eq, Ord, Show)

-- | Put the conventional class first. Retain declared methods and only
-- those derivations for which no superclass supplies the same closed term.
provisions :: [Provision]
provisions = concat
  [ at Product Covariant Lax Product
      [ (C.Apply, "Data.Functor.Apply.<.>"), (C.Applicative, "Control.Applicative.<*>")
      , (C.Zip, "Data.Zip.zip"), (C.KeyZip, "Data.Key.zip"), (C.MonadZip, "Control.Monad.Zip.mzip")
      , (C.ComonadApply, "Control.Comonad.<@>")
      , (C.Representable, "zip'Representable") ]
      [ (C.Applicative, "Control.Applicative.pure"), (C.Monad, "Control.Monad.return")
      , (C.Repeat, "Data.Zip.repeat"), (C.Distributive, "one'Distributive") ]
  , at Sum Covariant Lax Product
      [ (C.Alt, "Data.Functor.Alt.<!>"), (C.Alternative, "Control.Applicative.<|>")
      , (C.MonadPlus, "Control.Monad.mplus") ]
      [ (C.Plus, "Data.Functor.Plus.zero"), (C.Alternative, "Control.Applicative.empty")
      , (C.MonadPlus, "Control.Monad.mzero"), (C.Align, "Data.Align.nil") ]
  , at Product Contravariant Lax Product
      [ (C.Divise, "Data.Functor.Contravariant.Divise.divise")
      , (C.Divisible, "Data.Functor.Contravariant.Divisible.divide") ]
      [ (C.Divisible, "Data.Functor.Contravariant.Divisible.conquer") ]
  , at Sum Contravariant Lax Product
      [ (C.Decide, "Data.Functor.Contravariant.Decide.decide")
      , (C.Decidable, "Data.Functor.Contravariant.Divisible.choose")
      , (C.ContraRepresentable, "decide'ContraRepresentable") ]
      [ (C.Conclude, "Data.Functor.Contravariant.Conclude.conclude")
      , (C.Decidable, "Data.Functor.Contravariant.Divisible.lose")
      , (C.ContraRepresentable, "zero'ContraRepresentable") ]
  , at Product Covariant Oplax Product
      [ (C.Unzip, "Data.Zip.unzip"), (C.MonadZip, "Control.Monad.Zip.munzip")
      , (C.Functor, "unzip'Functor") ] []
  , at Sum Covariant Oplax Product
      [ (C.Filterable, "unalt'Filterable"), (C.Unalign, "unalt'Unalign") ] []
  , at Sum Contravariant Oplax Product [ (C.Contravariant, "undecide'Contravariant") ] []
  , at Sum Covariant Lax Sum [ (C.Functor, "sumAlt'Functor") ] []
  , at Product Contravariant Lax Sum [ (C.Contravariant, "sumDivise'Contravariant") ] []
  , at Sum Covariant Oplax Sum [] [ (C.Comonad, "sumUnzero'Comonad") ]
  ]
  where
    at x v z w binary units =
      let op = toCategorical (Operational x v z w)
          provide term (cls, name) = Provision cls (term op) (WitnessName name)
      in map (provide operationTerm) binary ++ map (provide unitTerm) units

-- | Use the original closed term for identity. For example, all maps to
-- () share a normal form even when their sources are different.
providers :: Term -> [C.ClassId]
providers term = [cls | Provision cls provided _ <- provisions, provided == term]
