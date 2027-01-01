{-# LANGUAGE OverloadedStrings #-}
module Main (main) where

import Control.Monad ((>=>))
import Data.Aeson (eitherDecode, encode)
import qualified Data.ByteString.Lazy as BL
import qualified Data.Text.IO as Text
import Review.Hash (semantic, edition, archiveWire, decodeCatalogue)
import Review.Policy (assess)
import Review.Interpretation (project)
import qualified Review.Controls as Controls
import qualified Review.History as History
import System.Environment (getArgs)
import System.Exit (die)

main :: IO ()
main = do
  args <- getArgs
  let request f = BL.getContents >>= either die pure . (eitherDecode >=> f)
      output a = BL.putStr (encode a)
  case args of
    ["project"] -> do
      (rev,archive) <- request Right
      catalogue <- either die pure (archiveWire archive)
      editionInput <- History.editionAt rev
      either die output (project editionInput catalogue)
    ["assess"] -> request (\(before,after,declarations) -> assess before after declarations) >>= Text.putStrLn
    ["hash"] -> BL.getContents >>= either die output . edition
    ["semantic"] -> request (fmap semantic . decodeCatalogue) >>= Text.putStrLn
    ["controls"] -> Controls.check
    ["history"] -> History.check
    _ -> die "Usage: functorium-review (project|assess|hash|semantic|controls|history)"
