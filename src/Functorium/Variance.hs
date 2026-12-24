-- | A choice of mapping direction, shared by operations and reductions.
-- Invariant and phantom describe capabilities, not directions.
module Functorium.Variance (Variance (..), toVariance) where

import Functorium.Dual (Dual (..))
import qualified Functorium.Term as Term

data Variance = Covariant | Contravariant deriving (Eq, Ord, Show, Enum, Bounded)

instance Dual Variance where
  dual Covariant = Contravariant
  dual Contravariant = Covariant

toVariance :: Variance -> Term.Variance
toVariance Covariant = Term.Covariant
toVariance Contravariant = Term.Contravariant
