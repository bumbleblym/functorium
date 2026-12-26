{-# LANGUAGE ScopedTypeVariables #-}
-- | Finite domains shared by the catalogue and its tests.
module Functorium.Universe (universe, localIds) where

import Data.Data (Data, dataTypeConstrs, dataTypeOf, fromConstrM)
import Data.List (sort)
import Data.Maybe (mapMaybe)

-- | Every value of a bounded enumeration, in enumeration order.
universe :: (Bounded a, Enum a) => [a]
universe = [minBound .. maxBound]

-- | Local declarations have nullary constructors. The open alternative
-- carries its wire name and cannot be constructed without a field.
localIds :: forall a. (Ord a, Data a) => [a]
localIds = sort values
  where values = mapMaybe (fromConstrM Nothing) (dataTypeConstrs (dataTypeOf (undefined :: a)))
