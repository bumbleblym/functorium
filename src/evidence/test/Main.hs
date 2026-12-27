module Main where
import Control.Monad (unless, forM_)
import Data.List (nub)
import Functorium.Declarations

main :: IO ()
main = do
  let ids = map classId declarations
  unless (not (null ids) && ids == nub ids) (fail "Empty or ambiguous declarations")
  forM_ declarations $ \d -> do
    either (fail . show) pure (checkDeclaration d)
    unless (all (\(Super _ c _) -> c `elem` ids) (parents d)) (fail "Missing superclass")
