{-# LANGUAGE DeriveDataTypeable #-}
{-# LANGUAGE DeriveTraversable, FlexibleInstances, PatternSynonyms #-}

-- | A polarity chooses a direction. A variance records which directions
-- a constructor supports. See Steffen, Polarized Higher-Order Subtyping, §4.4.
module Functorium.Variance
  ( Polarity (..), VarianceF (..), index, tabulate
  , Variance, pattern Invariant, pattern Covariant, pattern Contravariant, pattern Phantom
  , toVariance, variances, subsumes, (\/), (/\), after
  ) where

import Data.Data (Data)
import Prelude hiding (Applicative (..))
import Control.Applicative (Applicative (..))
import Functorium.Dual (Dual (..))
import Functorium.Universe (universe)

data Polarity = Positive | Negative deriving (Data, Eq, Ord, Show, Enum, Bounded)

instance Dual Polarity where
  dual Positive = Negative
  dual Negative = Positive

-- | Entries in positive, negative order.
data VarianceF a = VarianceF a a
  deriving (Data, Eq, Bounded, Functor, Foldable, Traversable)

index :: VarianceF a -> Polarity -> a
index (VarianceF p _) Positive = p
index (VarianceF _ n) Negative = n

tabulate :: (Polarity -> a) -> VarianceF a
tabulate f = VarianceF (f Positive) (f Negative)

instance Applicative VarianceF where
  pure = tabulate . const
  liftA2 f l r = tabulate (\p -> f (index l p) (index r p))

-- Steffen, Table 5.1. Passing to the opposite category swaps polarities.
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

variances :: [Variance]
variances = sequenceA (pure universe)

-- | Steffen §4.4 puts stronger guarantees lower. Join keeps only shared
-- actions, while meet supplies every action available on either side.
subsumes :: Variance -> Variance -> Bool
subsumes l r = and (liftA2 (>=) l r)

infixr 5 \/
infixr 6 /\
(\/), (/\) :: Variance -> Variance -> Variance
(\/) = liftA2 (&&)
(/\) = liftA2 (||)

-- | Steffen §5.3, Table 5.2, operator ×. In F (G x), an invariant F
-- needs both directions from G. A phantom F ignores G altogether.
after :: Variance -> Variance -> Variance
after Covariant     g = g
after Contravariant g = dual g
after Invariant     g = g \/ dual g
after Phantom       _ = Phantom

-- Preserve the syntax order used to sort normal forms. It is distinct
-- from the partial order of capabilities.
instance Ord a => Ord (VarianceF a) where
  compare (VarianceF p n) (VarianceF q m) = compare (n,p) (m,q)

instance Show Variance where
  show Invariant = "Invariant"
  show Covariant = "Covariant"
  show Contravariant = "Contravariant"
  show Phantom = "Phantom"
