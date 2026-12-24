-- | Duality induced by passing to the opposite category.
module Functorium.Dual (Dual (..)) where

-- | The type determines the action of arrow reversal. Applying it twice
-- recovers the original value, so @dual . dual = id@.
--
-- A type can have several involutions. Give other involutions their own
-- names, especially when the caller must choose an axis or a convention.
class Dual a where
  dual :: a -> a
