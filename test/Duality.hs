module Duality (checkDuality) where

import Control.Monad (forM_, unless)
import Functorium.Dual (Dual (..))
import Functorium.Edges
import Functorium.Operations
import Functorium.Term (Tensor (..))
import qualified Functorium.Term as T

-- Check the intended orbits too. The identity satisfies involution.
involution :: (Bounded a, Enum a, Dual a, Eq a, Show a) => [(a,a)] -> IO ()
involution orbits = forM_ [minBound .. maxBound] $ \x -> do
  let y = dual x
  unless (dual y == x && (elem (x,y) orbits || elem (y,x) orbits)) $
    fail ("unexpected dual of " ++ show x ++ " via " ++ show y)

equivariant :: (Bounded a, Enum a, Dual a, Show a, Dual b, Eq b) => String -> (a -> b) -> IO ()
equivariant label f = forM_ [minBound .. maxBound] $ \x ->
  unless (f (dual x) == dual (f x)) $
    fail (label ++ " does not commute with dual at " ++ show x)

checkDuality :: IO ()
checkDuality = do
  involution [(Product,Sum)]
  involution [(Id,Dual)]
  involution [(Lax,Oplax)]
  involution [(Covariant,Contravariant)]
  involution [(T.Covariant,T.Contravariant),(T.Invariant,T.Invariant),(T.Phantom,T.Phantom)]
  equivariant "toVariance" toVariance
  equivariant "toOrientation" toOrientation
  equivariant "toDirection" toDirection

  forM_ binaryOperations $ \op -> do
    let operational = flipAxis OperationalChart
        categorical = flipAxis CategoricalChart
        -- The chart change shears Z into Y and Z in either direction.
        transport flipAt Z = flipAt Y . flipAt Z
        transport flipAt axis = flipAt axis
    forM_ [minBound .. maxBound] $ \axis -> do
      unless (operational axis op == transport categorical axis op &&
              categorical axis op == transport operational axis op) $
        fail ("chart change lost the flip at " ++ show (axis,op))
      forM_ [minBound .. maxBound] $ \chart -> do
        let flipAt = flipAxis chart axis
            other = flipAt op
        unless (flipAt other == op && fmap (differences chart) (pair op other) == Just [axis]) $
          fail ("expected a single involutive flip at " ++ show (chart,axis,op))
