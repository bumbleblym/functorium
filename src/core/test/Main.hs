module Main where
import Control.Monad (unless)
import Functorium.Dual (dual)
import Functorium.Variance

main :: IO ()
main = do
  unless (dual Covariant == Contravariant && dual Positive == Negative)
    (fail "Duality did not exchange the polarities")
  unless (and [dual (dual v) == v && tabulate (index v) == v | v <- variances])
    (fail "Variance projection lost a direction")
