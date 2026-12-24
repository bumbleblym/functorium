{-# LANGUAGE OverloadedStrings #-}

-- | Class operations and units, witnessed in the evidence test suite.
module Functorium.Evidence
  ( WitnessName (..), Provision (..), provisions, providers, baseClass, isCanonical
  , SignatureIndex (..), indexSignatures
  ) where

import Data.List (nub, partition)
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import Data.Text (Text)
import Functorium.Normal (SeedError, ReductionGraph, reductionGraph, componentIds, factorise)
import qualified Functorium.Identifiers as C
import Functorium.Operations
import Functorium.Term (Tensor (..), Term)

-- | The three projections of a family of signatures. Keep the original
-- terms for cell identity, even when several share a component.
data SignatureIndex method = SignatureIndex
  { signatureGraph :: ReductionGraph
  , methodMatches :: Map.Map Term (Set.Set method)
  , cellMerges :: Set.Set (Set.Set Term)
  , restatements :: Set.Set (Set.Set method)
  }

indexSignatures :: Ord method => [(Term,method)] -> [Term] -> Either SeedError (SignatureIndex method)
indexSignatures declarations cells = do
  graph <- reductionGraph (map fst declarations ++ cells)
  pure (project graph declarations cells)

project :: Ord method => ReductionGraph -> [(Term,method)] -> [Term] -> SignatureIndex method
project graph declarations cells = SignatureIndex graph hits (groups cs) (groups ms)
  where
    -- Every entry is a seed, including cells with no declared method.
    component t = componentIds graph Map.! factorise t
    bucket entries = Map.fromListWith Set.union
      [(component t,Set.singleton name) | (t,name) <- entries]
    cs = bucket [(t,t) | t <- cells]
    ms = bucket declarations
    hits = Map.fromList [(t,Map.findWithDefault Set.empty key ms)
                        | (key,ts) <- Map.toList cs, t <- Set.toList ts]
    groups entries = Set.fromList (filter ((>1) . Set.size) (Map.elems entries))

newtype WitnessName = WitnessName Text deriving (Eq, Ord, Show)
data Provision = Provision C.ClassId Term WitnessName deriving (Eq, Ord, Show)

-- | The mapping action available at a cell is determined by its variance.
baseClass :: Polarity -> C.ClassId
baseClass Positive = C.Functor
baseClass Negative = C.Contravariant

-- | Check the particular closed term. Operation and unit are independent.
isCanonical :: Polarity -> Term -> Bool
isCanonical v t = baseClass v `elem` providers t

-- | Retain declared methods. A derived witness must introduce no chosen
-- values and add a closed term unavailable from its class or superclasses.
provisions :: [Provision]
provisions = concat
  [ at Product Positive Lax Product
      [ (C.Apply, "Data.Functor.Apply.<.>"), (C.Apply, "Data.Functor.Apply.liftF2")
      , (C.Applicative, "Control.Applicative.<*>"), (C.Applicative, "Control.Applicative.liftA2")
      , (C.Zip, "Data.Zip.zip"), (C.Zip, "Data.Zip.zipWith")
      , (C.KeyZip, "Data.Key.zip"), (C.KeyZip, "Data.Key.zipWith"), (C.KeyZip, "Data.Key.zap")
      , (C.MonadZip, "Control.Monad.Zip.mzip"), (C.MonadZip, "Control.Monad.Zip.mzipWith")
      , (C.ComonadApply, "Control.Comonad.<@>")
      , (C.Representable, "zip'Representable") ]
      [ (C.Applicative, "Control.Applicative.pure"), (C.Monad, "Control.Monad.return")
      , (C.Repeat, "Data.Zip.repeat"), (C.Distributive, "one'Distributive") ]
  , at Sum Positive Lax Product
      [ (C.Alt, "Data.Functor.Alt.<!>"), (C.Alternative, "Control.Applicative.<|>")
      , (C.MonadPlus, "Control.Monad.mplus") ]
      [ (C.Plus, "Data.Functor.Plus.zero"), (C.Alternative, "Control.Applicative.empty")
      , (C.MonadPlus, "Control.Monad.mzero"), (C.Align, "Data.Align.nil") ]
  , at Product Negative Lax Product
      [ (C.Divise, "Data.Functor.Contravariant.Divise.divise")
      , (C.Divisible, "Data.Functor.Contravariant.Divisible.divide") ]
      [ (C.Divisible, "Data.Functor.Contravariant.Divisible.conquer") ]
  , at Sum Negative Lax Product
      [ (C.Decide, "Data.Functor.Contravariant.Decide.decide")
      , (C.Decidable, "Data.Functor.Contravariant.Divisible.choose")
      , (C.ContraRepresentable, "decide'ContraRepresentable") ]
      [ (C.Conclude, "Data.Functor.Contravariant.Conclude.conclude")
      , (C.Decidable, "Data.Functor.Contravariant.Divisible.lose")
      , (C.ContraRepresentable, "zero'ContraRepresentable") ]
  , at Product Positive Oplax Product
      (splits ++ [(C.Functor, "unzip'Functor")]) []
  , at Sum Positive Oplax Product
      [ (C.Filterable, "unalt'Filterable"), (C.Unalign, "unalt'Unalign") ] []
  , at Sum Negative Oplax Product [ (C.Contravariant, "undecide'Contravariant") ] []
  , at Sum Positive Lax Sum ((C.Functor, "sumAlt'Functor") : splits) []
  , at Product Negative Lax Sum [ (C.Contravariant, "sumDivise'Contravariant") ] []
  , at Sum Positive Oplax Sum [] [ (C.Comonad, "sumUnzero'Comonad") ]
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
