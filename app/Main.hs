{-# LANGUAGE OverloadedStrings #-}
module Main (main) where

import Data.Aeson (encode, object, (.=))
import qualified Data.ByteString.Lazy.Char8 as BL
import Functorium (catalogue, operationJSON)
import Functorium.Guide (guide)
import qualified Functorium.Edges as Edges
import qualified Functorium.Interactions as I
import Functorium.Operations (binaryOperations)
import System.Environment (getArgs)
import System.Exit (die)

main :: IO ()
main = do
  args <- getArgs
  case args of
    [] -> BL.putStrLn (encode catalogue)
    ["--operations"] -> BL.putStrLn (encode (map operationJSON binaryOperations))
    ["--guide"] -> BL.putStrLn (encode guide)
    ["--comparisons"] -> BL.putStrLn (encode (object
      [ "pairs" .= Edges.comparisons, "interactions" .= I.interactions
      , "roundTripCases" .= I.roundTripCases ]))
    _ -> die "Usage: functorium-catalogue [--operations|--guide|--comparisons]"
