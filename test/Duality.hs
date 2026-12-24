module Duality (checkDuality) where

import Control.Monad (forM_, unless)
import Data.List (sort)
import Data.Tuple (swap)
import Functorium.Dual (Dual (..))
import Functorium.Edges
import Functorium.Normal (representingTensor, representingQuantifier, representingFixedPoint)
import Functorium.Operations
import Functorium.Term (Tensor (..))
import qualified Functorium.Term as T
import qualified Functorium.Variance as V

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

-- Reversing both arguments preserves the judgment, including rejection.
underDual :: (Dual a, Show a) => String -> [a] -> (a -> a -> Bool) -> IO ()
underDual label xs relation = forM_ xs $ \a -> forM_ xs $ \b ->
  unless (relation a b == relation (dual a) (dual b)) $
    fail (label ++ " changed under dual at " ++ show (a,b))

-- All kinds of arrow depth at most two, including higher-order input
-- and result kinds with independent actions. Check the action itself
-- against the expected child pairs before comparing the judgments.
kindPairs :: Int -> [(T.Kind,T.Kind)]
kindPairs 0 = [(T.Type,T.Type)]
kindPairs n = (T.Type,T.Type) :
  [(T.Arrow v a b,T.Arrow (dual v) da db)
  | v <- V.variances, (a,da) <- children, (b,db) <- children]
  where children = kindPairs (n-1)

checkDuality :: IO ()
checkDuality = do
  involution universe [(Product,Sum)]
  involution universe [(T.Universal,T.Existential)]
  involution universe [(T.Least,T.Greatest)]
  involution universe [(Id,Dual)]
  involution universe [(Lax,Oplax)]
  involution universe [(Positive,Negative)]
  involution V.variances [(T.Covariant,T.Contravariant),(T.Invariant,T.Invariant),(T.Phantom,T.Phantom)]
  forM_ V.variances $ \v -> do
    unless (V.tabulate (V.index v) == v) $
      fail ("variance tabulation lost a direction at " ++ show v)
    unless (dual v == V.after T.Contravariant v) $
      fail ("opposite category did not reverse " ++ show v)
    forM_ universe $ \p ->
      unless (V.index (dual v) p == V.index v (dual p)) $
        fail ("variance dual changed a capability at " ++ show (v,p))
  underDual "subsumes" V.variances V.subsumes
  let expectedKinds = kindPairs 2
      kinds = map fst expectedKinds
  involution kinds [(k,d) | (k,d) <- expectedKinds, k <= d]
  underDual "subkind" kinds T.subkind
  forM_ universe $ \rule ->
    underDual (show rule) kinds (T.subkindBy rule)
  equivariant "toVariance" toVariance
  equivariant "toOrientation" toOrientation
  equivariant "toDirection" toDirection
  equivariant "representingTensor" representingTensor
  equivariant "representingQuantifier" representingQuantifier
  equivariant "representingFixedPoint" representingFixedPoint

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
