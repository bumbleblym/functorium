-- | An involution may have fixed points. A choice of axis belongs to
-- the caller when a value has several independent coordinates.
module Functorium.Dual (Dual (..)) where

-- | Law: @dual . dual = id@.
class Dual a where
  dual :: a -> a
