{-# LANGUAGE OverloadedStrings #-}

-- | Class operations and units, witnessed in the evidence test suite.
module Functorium.Evidence
  ( WitnessName (..), Provision (..), provisions, providers, baseClass, isCanonical
  ) where

import Data.List (nub, partition)
import Data.Text (Text)
import qualified Functorium.Identifiers as C
import Functorium.Operations
import Functorium.Term (Tensor (..), Term)

newtype WitnessName = WitnessName Text deriving (Eq, Ord, Show)
data Provision = Provision C.ClassId Term WitnessName deriving (Eq, Ord, Show)

-- | The mapping action available at a cell is determined by its variance.
baseClass :: Variance -> C.ClassId
baseClass Covariant = C.Functor
baseClass Contravariant = C.Contravariant

-- | Check the particular closed term. Operation and unit are independent.
isCanonical :: Variance -> Term -> Bool
isCanonical v t = baseClass v `elem` providers t

-- | Retain declared methods. A derived witness must introduce no chosen
-- values and add a closed term unavailable from its class or superclasses.
provisions :: [Provision]
provisions = concat
  [ at Product Covariant Lax Product
      [ (C.Apply, "Data.Functor.Apply.<.>"), (C.Apply, "Data.Functor.Apply.liftF2")
      , (C.Applicative, "Control.Applicative.<*>"), (C.Applicative, "Control.Applicative.liftA2")
      , (C.Zip, "Data.Zip.zip"), (C.Zip, "Data.Zip.zipWith")
      , (C.KeyZip, "Data.Key.zip"), (C.KeyZip, "Data.Key.zipWith"), (C.KeyZip, "Data.Key.zap")
      , (C.MonadZip, "Control.Monad.Zip.mzip"), (C.MonadZip, "Control.Monad.Zip.mzipWith")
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
      (splits ++ [(C.Functor, "unzip'Functor")]) []
  , at Sum Covariant Oplax Product
      [ (C.Filterable, "unalt'Filterable"), (C.Unalign, "unalt'Unalign") ] []
  , at Sum Contravariant Oplax Product [ (C.Contravariant, "undecide'Contravariant") ] []
  , at Sum Covariant Lax Sum ((C.Functor, "sumAlt'Functor") : splits) []
  , at Product Contravariant Lax Sum [ (C.Contravariant, "sumDivise'Contravariant") ] []
  , at Sum Covariant Oplax Sum [] [ (C.Comonad, "sumUnzero'Comonad") ]
  ]
  where
    -- Unapply and SumAlt both amount to two natural endomorphisms of f.
    splits = [ (C.Unzip, "Data.Zip.unzip"), (C.Unzip, "Data.Zip.unzipWith")
             , (C.MonadZip, "Control.Monad.Zip.munzip") ]
    at x v z w binary units =
      let op = toCategorical (Operational x v z w)
          provide term ws =
            let (base,others) = partition ((== baseClass v) . fst) ws
            in [Provision cls (term op) (WitnessName name) | (cls,name) <- base ++ others]
      in provide operationTerm binary ++ provide unitTerm units

-- | Show each class once, even when several methods supply the same cell.
-- Use the closed term for identity since all maps to () share a key.
providers :: Term -> [C.ClassId]
providers term = nub [cls | Provision cls provided _ <- provisions, provided == term]
