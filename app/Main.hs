module Main (main) where

import Data.Aeson (encode)
import qualified Data.ByteString.Lazy.Char8 as BL
import Functorium (catalogue)

main :: IO ()
main = BL.putStrLn (encode catalogue)
