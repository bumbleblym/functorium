module Duality (checkDuality) where

import Control.Monad (forM_, unless)
import Data.List (sort)
import Data.Tuple (swap)
import Functorium.Dual (Dual (..))
import Functorium.Edges
import Functorium.Normal (Rule (..), representingTensor, rules)
import Functorium.Operations
import Functorium.Term (Tensor (..))
import qualified Functorium.Term as T

-- Check the intended orbits too. The identity satisfies involution.
involution :: (Dual a, Ord a, Show a) => [a] -> [(a,a)] -> IO ()
involution domainValues orbits = do
  let expected = orbits ++ [swap p | p@(x,y) <- orbits, x /= y]
      actual = [(x,dual x) | x <- domainValues]
  unless (sort actual == sort expected) $
    fail ("expected dual pairs " ++ show expected ++ ", got " ++ show actual)
  forM_ domainValues $ \x -> unless (dual (dual x) == x) $
    fail ("dual is not involutive at " ++ show x)

universe :: (Bounded a, Enum a) => [a]
universe = [minBound .. maxBound]

equivariant :: (Bounded a, Enum a, Dual a, Show a, Dual b, Eq b) => String -> (a -> b) -> IO ()
equivariant label f = forM_ universe $ \x ->
  unless (f (dual x) == dual (f x)) $
    fail (label ++ " does not commute with dual at " ++ show x)

checkDuality :: IO ()
checkDuality = do
  involution universe [(Product,Sum)]
  involution universe [(Id,Dual)]
  involution universe [(Lax,Oplax)]
  involution universe [(Covariant,Contravariant)]
  involution universe [(T.Covariant,T.Contravariant),(T.Invariant,T.Invariant),(T.Phantom,T.Phantom)]
  involution rules ([(LeastFixedPoint,LeastFixedPoint),(SplitSumDomain,SplitSumDomain)] ++
                    [(r Covariant,r Contravariant) | r <- [Yoneda,EmptyFamily,ExposeRepresentingMaps]])
  equivariant "toVariance" toVariance
  equivariant "toOrientation" toOrientation
  equivariant "toDirection" toDirection
  equivariant "representingTensor" representingTensor
  equivariant "Yoneda" Yoneda
  equivariant "EmptyFamily" EmptyFamily
  equivariant "ExposeRepresentingMaps" ExposeRepresentingMaps

  forM_ binaryOperations $ \op -> do
    let operational = flipAxis OperationalChart
        categorical = flipAxis CategoricalChart
        -- The chart change shears Z into Y and Z in either direction.
        transport flipAt Z = flipAt Y . flipAt Z
        transport flipAt axis = flipAt axis
    forM_ universe $ \axis -> do
      unless (operational axis op == transport categorical axis op &&
              categorical axis op == transport operational axis op) $
        fail ("chart change lost the flip at " ++ show (axis,op))
      forM_ universe $ \chart -> do
        let flipAt = flipAxis chart axis
            other = flipAt op
        unless (flipAt other == op && fmap (differences chart) (pair op other) == Just [axis]) $
          fail ("expected a single involutive flip at " ++ show (chart,axis,op))
