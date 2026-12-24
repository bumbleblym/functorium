module Duality (checkDuality) where

import Control.Monad (forM_)
import Data.Bifunctor (bimap)
import Functorium.Dual (Dual (..))
import Functorium.Edges
import Functorium.Normal (representingTensor, representingQuantifier, representingFixedPoint)
import Functorium.Operations
import Functorium.Term (Tensor (..))
import qualified Functorium.Term as T
import Functorium.Universe (universe)
import qualified Functorium.Variance as V
import Laws

preservesDual :: (Bounded a, Enum a, Dual a, Show a, Dual b, Eq b)
              => String -> (a -> b) -> IO ()
preservesDual label f = checkAll label universe (equivariant dual dual f)

checkDuality :: IO ()
checkDuality = do
  checkOrbits dual universe [(Product,Sum)]
  checkOrbits dual universe [(T.Universal,T.Existential)]
  checkOrbits dual universe [(T.Least,T.Greatest)]
  checkOrbits dual universe [(Id,Dual)]
  checkOrbits dual universe [(Lax,Oplax)]
  checkOrbits dual universe [(Positive,Negative)]
  checkOrbits dual V.variances
    [(T.Covariant,T.Contravariant),(T.Invariant,T.Invariant),(T.Phantom,T.Phantom)]
  checkAll "opposite category" V.variances $ \v -> dual v == V.after T.Contravariant v
  checkAll "index under dual" ((,) <$> V.variances <*> universe) $
    equivariant (bimap dual dual) id (uncurry V.index)
  checkAll "subsumes under dual" ((,) <$> V.variances <*> V.variances) $
    equivariant (bimap dual dual) id (uncurry V.subsumes)
  preservesDual "toVariance" toVariance
  preservesDual "toOrientation" toOrientation
  preservesDual "toDirection" toDirection
  preservesDual "representingTensor" representingTensor
  preservesDual "representingQuantifier" representingQuantifier
  preservesDual "representingFixedPoint" representingFixedPoint
  checkIsomorphism "orientation and direction" universe universe toDirection toOrientation
  checkCharts

-- The chart and axis select an involution on operations.
checkCharts :: IO ()
checkCharts = do
  let coordinates = Operational <$> universe <*> universe <*> universe <*> universe
  checkIsomorphism "charts" binaryOperations coordinates toOperational toCategorical
  forM_ universe $ \chart -> forM_ universe $ \axis -> do
    let flipAt = flipAxis chart axis
        label = show (chart,axis)
        other = case chart of
          OperationalChart -> flipAxis CategoricalChart
          CategoricalChart -> flipAxis OperationalChart
        -- Changing charts sends Z to Y and Z in either direction.
        transported = if axis == Z then other Y . other Z else other axis
    checkAll ("involution " ++ label) binaryOperations (involutive flipAt)
    checkAll ("single coordinate " ++ label) binaryOperations $ \op ->
      fmap (differences chart) (pair op (flipAt op)) == Just [axis]
    checkAll ("chart change " ++ label) binaryOperations $ \op ->
      flipAt op == transported op
