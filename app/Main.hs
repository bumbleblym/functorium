{-# LANGUAGE OverloadedStrings #-}
module Main (main) where

import Data.Aeson (encode)
import qualified Data.ByteString.Lazy.Char8 as BL
import Functorium (catalogue, checkBuild)
import Functorium.Guide (guide)
import System.Environment (getArgs)
import System.Exit (die)

main :: IO ()
main = do
  args <- getArgs
  case args of
    [] -> either (die . show) (const (BL.putStrLn (encode catalogue))) (checkBuild catalogue)
    ["--guide"] -> BL.putStrLn (encode guide)
    _ -> die "Usage: functorium-catalogue [--guide]"
