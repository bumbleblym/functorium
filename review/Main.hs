{-# LANGUAGE OverloadedStrings #-}
module Main (main) where

import Control.Monad ((>=>))
import Data.Aeson (eitherDecode, encode)
import qualified Data.ByteString.Lazy as BL
import qualified Data.Text.IO as Text
import Review.Hash (semantic, edition, archive, decodeCatalogue)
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
    ["project"] -> request (\(source,ledger,catalogue,findings) -> project source ledger catalogue findings) >>= output
    ["assess"] -> request (\(before,after,trailers) -> assess before after trailers) >>= Text.putStrLn
    ["hash"] -> BL.getContents >>= either die output . edition
    ["archive"] -> BL.getContents >>= either die output . archive
    ["semantic"] -> request (fmap semantic . decodeCatalogue) >>= Text.putStrLn
    ["controls"] -> Controls.check
    ["history"] -> History.check
    _ -> die "Usage: functorium-review (project|assess|hash|archive|semantic|controls|history)"
