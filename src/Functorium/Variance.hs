{-# LANGUAGE DeriveFunctor, FlexibleInstances, PatternSynonyms #-}

-- | A polarity chooses a direction. A variance records which directions
-- a constructor supports. See Steffen, Polarized Higher-Order Subtyping, §4.4.
module Functorium.Variance
  ( Polarity (..), VarianceF (..), index, tabulate
  , Variance, pattern Invariant, pattern Covariant, pattern Contravariant, pattern Phantom
  , toVariance, subsumes
  ) where

import Functorium.Dual (Dual (..))

data Polarity = Positive | Negative deriving (Eq, Ord, Show, Enum, Bounded)

instance Dual Polarity where
  dual Positive = Negative
  dual Negative = Positive

-- | Entries in positive, negative order.
data VarianceF a = VarianceF a a deriving (Eq, Bounded, Functor)

index :: VarianceF a -> Polarity -> a
index (VarianceF p _) Positive = p
index (VarianceF _ n) Negative = n

tabulate :: (Polarity -> a) -> VarianceF a
tabulate f = VarianceF (f Positive) (f Negative)

-- Steffen, Table 5.1. Negation exchanges the two directions.
instance Dual (VarianceF a) where
  dual v = tabulate (index v . dual)

type Variance = VarianceF Bool

pattern Invariant, Covariant, Contravariant, Phantom :: Variance
pattern Invariant     = VarianceF False False
pattern Covariant     = VarianceF True  False
pattern Contravariant = VarianceF False True
pattern Phantom       = VarianceF True  True
{-# COMPLETE Invariant, Covariant, Contravariant, Phantom #-}

toVariance :: Polarity -> Variance
toVariance p = tabulate (== p)

-- | Steffen §4.4 orders stronger capabilities first. Each required
-- direction must be available independently.
subsumes :: Variance -> Variance -> Bool
subsumes available required = all supplies [minBound .. maxBound]
  where supplies p = not (index required p) || index available p

-- Preserve the syntax order used to sort normal forms. It is distinct
-- from the partial order of capabilities.
instance Ord a => Ord (VarianceF a) where
  compare (VarianceF p n) (VarianceF q m) = compare (n,p) (m,q)

instance Enum Variance where
  fromEnum (VarianceF p n) = fromEnum p + 2 * fromEnum n
  toEnum 0 = Invariant
  toEnum 1 = Covariant
  toEnum 2 = Contravariant
  toEnum 3 = Phantom
  toEnum i = error ("Variance.toEnum out of range: " ++ show i)
  enumFrom v = enumFromTo v maxBound
  enumFromThen v w = enumFromThenTo v w (if v <= w then maxBound else minBound)

instance Show Variance where
  show Invariant = "Invariant"
  show Covariant = "Covariant"
  show Contravariant = "Contravariant"
  show Phantom = "Phantom"
