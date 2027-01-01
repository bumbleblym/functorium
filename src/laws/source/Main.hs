module Main (main) where

import Functorium.Law.Locate
import Functorium.Law.Inventory (inventory)
import Functorium.Law.Versions (versions, controls)
import System.Environment (getArgs)
import System.Exit (die)
import GHC.IO.Encoding (setLocaleEncoding)
import System.IO (hSetEncoding,stdout,utf8)

main :: IO ()
main = do
  setLocaleEncoding utf8
  hSetEncoding stdout utf8
  getArgs >>= run

run :: [String] -> IO ()
run args = case args of
  ["--prove",input] -> prove False input
  ["--source-controls",reader] -> sourceControls reader
  ["--subjects"] -> printSubjects
  ["--observed",input] -> prove True input
  ["--external"] -> external False
  ["--external","--observed"] -> external True
  ["--locate"] -> printRecord
  ["--collect",input] -> collect input
  ["--inventory"] -> inventory
  ["--versions"] -> versions
  ["--version-controls"] -> controls
  _ -> die "Usage: functorium-sources --prove SUBJECT|--source-controls READER|--subjects|--observed SUBJECT|--external [--observed]|--locate|--collect PIN|--inventory|--versions|--version-controls"
