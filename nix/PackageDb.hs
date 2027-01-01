-- ghc-pkg recache follows directory enumeration order. Keep both readers
-- of each private cache in the same order before compiling Setup or a target.
module Main (main) where

import Control.Monad (unless)
import qualified Data.ByteString.Char8 as BS
import Data.List (sortOn)
import qualified Distribution.InstalledPackageInfo as Cabal
import Distribution.Types.UnitId (unUnitId)
import GHC.Unit.Database
import System.Environment (getArgs)

main :: IO ()
main = getArgs >>= mapM_ canonicalise

canonicalise :: FilePath -> IO ()
canonicalise path = do
  units <- readPackageDbForGhc path
  (packages, _) <- readPackageDbForGhcPkg path DbOpenReadOnly
  let key = BS.pack . unUnitId . Cabal.installedUnitId
      compiler = sortOn unitId units
      registry = sortOn key packages
      ids = map unitId compiler
  unless (ids == map key registry && and (zipWith (<) ids (drop 1 ids))) $
    fail ("Inconsistent or duplicate unit IDs in " ++ path)
  writePackageDb path compiler registry
