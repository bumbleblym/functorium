-- Laws for explicit maps. A map can have a one-sided inverse or be
-- involutive without either type carrying a categorical duality.
module Laws
  ( check, checkCase, checkAll, roundTrip, involutive, equivariant
  , checkIsomorphism, checkOrbits, checkControls
  ) where

import Control.Monad (forM_, unless)
import Data.List (sort)
import Data.Tuple (swap)
import Timing (timed)
import System.IO.Error (isUserError, tryIOError)

check :: String -> Bool -> IO ()
check label ok = timed label (checkCase label ok)

-- One case of a timed law. Keep the full diagnostic lazy on success.
checkCase :: String -> Bool -> IO ()
checkCase label ok = unless ok (fail label)

checkAll :: Show a => String -> [a] -> (a -> Bool) -> IO ()
checkAll label xs holds = timed label $ do
  checkCase ("No samples for " ++ label) (not (null xs))
  forM_ xs $ \x -> checkCase (label ++ " failed at " ++ show x) (holds x)

-- Exercise the real runners. A one-sided inverse on a smaller image
-- would pass if the second domain were empty or never traversed.
checkControls :: IO ()
checkControls = do
  let rejected action = do
        result <- tryIOError action
        case result of
          Left err | isUserError err -> pure ()
          _ -> fail "A vacuous or one-sided law passed"
      bits = [False,True]
      smaller = [False]
      iso = checkIsomorphism "rejected isomorphism"
  rejected (checkAll "empty domain" [] (const True :: Bool -> Bool))
  rejected (iso [] bits id id)
  rejected (iso bits [] id id)
  rejected (iso smaller bits id (const False))
  rejected (iso bits smaller (const False) id)
  rejected (checkOrbits id bits [(False,True)])

-- Check just one composite, starting in the domain of f.
roundTrip :: Eq a => (a -> b) -> (b -> a) -> a -> Bool
roundTrip f g x = g (f x) == x

involutive :: Eq a => (a -> a) -> a -> Bool
involutive f = roundTrip f f

-- Transport the action on the source to the action on the target.
equivariant :: Eq b => (a -> a) -> (b -> b) -> (a -> b) -> a -> Bool
equivariant source target f x = f (source x) == target (f x)

-- Supply both domains independently. Sampling only the image of f
-- would miss values of b that f cannot reach.
checkIsomorphism :: (Eq a, Show a, Eq b, Show b)
                 => String -> [a] -> [b] -> (a -> b) -> (b -> a) -> IO ()
checkIsomorphism label xs ys f g = do
  checkAll (label ++ " forward then backward") xs (roundTrip f g)
  checkAll (label ++ " backward then forward") ys (roundTrip g f)

-- Give each pair once, including (x,x) for a fixed point. The identity
-- is involutive too, so check the actual pairs and domain coverage.
checkOrbits :: (Ord a, Show a) => (a -> a) -> [a] -> [(a,a)] -> IO ()
checkOrbits f xs orbits = do
  checkAll ("involution " ++ show orbits) xs (involutive f)
  let expected = orbits ++ [swap p | p@(x,y) <- orbits, x /= y]
      actual = [(x,f x) | x <- xs]
  checkCase ("expected " ++ show expected ++ ", got " ++ show actual) $
    sort actual == sort expected
