-- | Wall time for a named check, including all cases of a generated law.
module Timing (timed, elapsed, report) where

import Control.Monad.IO.Class (MonadIO, liftIO)
import GHC.Clock (getMonotonicTimeNSec)
import System.IO (hFlush, stdout)
import Text.Printf (printf)

elapsed :: MonadIO m => m a -> m (a,Double)
elapsed action = do
  start <- liftIO getMonotonicTimeNSec
  result <- action
  end <- liftIO getMonotonicTimeNSec
  pure (result,fromIntegral (end - start) / 1e6)

report :: String -> Double -> IO ()
report label ms = do
  printf "%10.3f ms  %s\n" ms label
  hFlush stdout

timed :: String -> IO a -> IO a
timed label action = do
  (result,ms) <- elapsed action
  report label ms
  pure result
