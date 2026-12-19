module Main (main) where

import Data.Aeson (encode)
import qualified Data.ByteString.Lazy.Char8 as BL
import Functorium (catalogue)
import Functorium.Guide (guide)
import qualified Functorium.Edges as Edges
import Functorium.Operations (binaryOperations)
import System.Environment (getArgs)
import System.Exit (die)

main :: IO ()
main = do
  args <- getArgs
  case args of
    [] -> BL.putStrLn (encode catalogue)
    ["--operations"] -> BL.putStrLn (encode binaryOperations)
    ["--guide"] -> BL.putStrLn (encode guide)
    ["--comparisons"] -> BL.putStrLn (encode Edges.comparisons)
    _ -> die "Usage: functorium-catalogue [--operations|--guide|--comparisons]"
