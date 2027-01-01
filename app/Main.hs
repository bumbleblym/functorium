{-# LANGUAGE OverloadedStrings #-}
module Main (main) where

import Data.Aeson (encode)
import qualified Data.ByteString.Lazy.Char8 as BL
import Functorium (load, catalogue, checkedExport)
import Functorium.Guide (guide)
import System.Environment (getArgs)
import System.Exit (die)

main :: IO ()
main = do
  args <- getArgs
  case args of
    [] -> do
      inputs <- load
      either (die . show) BL.putStrLn (checkedExport inputs (catalogue inputs))
    ["--guide"] -> BL.putStrLn (encode guide)
    _ -> die "Usage: functorium-catalogue [--guide]"
