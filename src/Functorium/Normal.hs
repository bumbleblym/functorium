-- | Structural keys for types of total functions. Keep the original 'Term'
-- for presentation and for comparisons that depend on argument order.
module Functorium.Normal
  ( Normal (..), Power (..), Atom (..), normalise
  ) where

import Data.List (isSubsequenceOf, nub, partition, sort)
import Functorium.Term

-- | A sorted product with multiplicities. The empty product is ().
newtype Normal = Normal [Power] deriving (Eq, Ord, Show)

-- | @Power input result@ represents @input -> result@, or result ^ input.
data Power = Power Normal Atom deriving (Eq, Ord, Show)

data Atom = AVar Variable | AF Normal | ASum [Normal] | AVoid
  deriving (Eq, Ord, Show)

one :: Normal
one = Normal []

atom :: Atom -> Normal
atom a = Normal [Power one a]

-- A function into Void, if it exists, is unique. Keep all other multiplicities.
productOf :: [Power] -> Normal
productOf ps = Normal (sort (filter (needed negatives) (nub negatives ++ others)))
  where
    (negatives,others) = partition (\(Power _ a) -> a == AVoid) ps

-- Given u -> Void, any (u,v) -> a is determined by absurdity. This includes
-- Void × a ≅ Void. Check containment on sorted factors, omitting arguments
-- already determined by a function into Void inside the input itself.
needed :: [Power] -> Power -> Bool
needed context p@(Power (Normal xs) _) = not (any determines context)
  where
    determines q@(Power (Normal ys) AVoid) = p /= q && filter (needed xs) ys `isSubsequenceOf` xs
    determines _ = False

summands :: Normal -> [Normal]
summands (Normal [Power (Normal []) AVoid]) = []
summands (Normal [Power (Normal []) (ASum xs)]) = xs
summands x = [x]

sumOf :: [Normal] -> Normal
sumOf [] = atom AVoid
sumOf [x] = x
sumOf xs = atom (ASum (sort xs))

-- Split an input into cases even when a sum is one argument among many.
-- Only expand sums here, so products of choices can otherwise stay factored.
cases :: Normal -> [[Power]]
cases (Normal ps) = concat <$> traverse split ps
  where
    split (Power (Normal []) AVoid) = []
    split (Power (Normal []) (ASum xs)) = concatMap cases xs
    split p = [[p]]

-- | Uncurry each output factor and give each input case its own copy.
-- A function from Void or to () has no factors. F preserves isomorphisms
-- but need not preserve products, sums or their units.
normalise :: Term -> Normal
normalise (Var v) = atom (AVar v)
normalise (F x) = atom (AF (normalise x))
normalise (Unit Product) = one
normalise (Unit Sum) = atom AVoid
normalise (Tensor Product x y) = productOf (xs ++ ys)
  where
    Normal xs = normalise x
    Normal ys = normalise y
normalise (Tensor Sum x y) = sumOf (summands (normalise x) ++ summands (normalise y))
normalise (Fun x y) = productOf
  [Power (productOf (xs ++ zs)) a | Power (Normal zs) a <- ys, xs <- inputs]
  where
    inputs = cases (normalise x)
    Normal ys = normalise y
