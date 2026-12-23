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

-- | Put the conventional class first. Include a class's own constructions
-- and the canonical maps from variance, without closing under inheritance.
provisions :: [Provision]
provisions = concat
  [ at Product Covariant Lax Product
      [ (C.Apply, "zip'Apply"), (C.Applicative, "zip'Applicative")
      , (C.Zip, "zip'Zip"), (C.KeyZip, "zip'KeyZip"), (C.MonadZip, "zip'MonadZip")
      , (C.ComonadApply, "zip'ComonadApply"), (C.Representable, "zip'Representable")
      , (C.Bind, "zip'Bind"), (C.Monad, "zip'Monad")
      , (C.ZipWithKey, "zip'ZipWithKey"), (C.ZipWithIndex, "zip'ZipWithIndex") ]
      [ (C.Applicative, "one'Applicative"), (C.Repeat, "one'Repeat")
      , (C.Representable, "one'Representable"), (C.RepeatWithIndex, "one'RepeatWithIndex")
      , (C.Distributive, "one'Distributive") ]
  , at Sum Covariant Lax Product
      [ (C.Alt, "alt'Alt"), (C.Alternative, "alt'Alternative"), (C.MonadPlus, "alt'MonadPlus") ]
      [ (C.Plus, "zero'Plus"), (C.Alternative, "zero'Alternative")
      , (C.MonadPlus, "zero'MonadPlus"), (C.Align, "zero'Align") ]
  , at Product Contravariant Lax Product
      [ (C.Divise, "divise'Divise"), (C.Divisible, "divise'Divisible") ]
      [ (C.Divisible, "one'Divisible") ]
  , at Sum Contravariant Lax Product
      [ (C.Decide, "decide'Decide"), (C.Decidable, "decide'Decidable")
      , (C.ContraRepresentable, "decide'ContraRepresentable") ]
      [ (C.Conclude, "zero'Conclude"), (C.Decidable, "zero'Decidable")
      , (C.ContraRepresentable, "zero'ContraRepresentable") ]
  , at Product Covariant Oplax Product
      [ (C.Unzip, "unzip'Unzip"), (C.MonadZip, "unzip'MonadZip"), (C.Functor, "unzip'Functor") ] []
  , at Sum Covariant Oplax Product
      [ (C.Filterable, "unalt'Filterable"), (C.Unalign, "unalt'Unalign")
      , (C.FilterableWithIndex, "unalt'FilterableWithIndex"), (C.Witherable, "unalt'Witherable")
      , (C.WitherableWithIndex, "unalt'WitherableWithIndex") ] []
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
