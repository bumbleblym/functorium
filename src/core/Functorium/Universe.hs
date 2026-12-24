-- | Finite domains shared by the catalogue and its tests.
module Functorium.Universe (universe) where

-- | Every value of a bounded enumeration, in enumeration order.
universe :: (Bounded a, Enum a) => [a]
universe = [minBound .. maxBound]
