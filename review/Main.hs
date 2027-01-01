{-# LANGUAGE OverloadedStrings #-}
module Main (main) where

import Control.Monad ((>=>))
import Data.Aeson (eitherDecode, encode)
import qualified Data.ByteString.Lazy as BL
import qualified Data.Text.IO as Text
import Review.Hash (semantic, edition, decodeCatalogue)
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
      (released,rev,catalogue) <- request Right
      editionInput <- History.editionAt released rev
      either die output (project released editionInput catalogue)
    ["assess"] -> request (\(before,after,declarations) -> assess before after declarations) >>= Text.putStrLn
    ["hash"] -> BL.getContents >>= either die output . edition
    ["semantic"] -> request (fmap semantic . decodeCatalogue) >>= Text.putStrLn
    ["controls"] -> Controls.check
    ["history"] -> History.check
    _ -> die "Usage: functorium-review (project|assess|hash|semantic|controls|history)"
