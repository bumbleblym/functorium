-- | Structural keys for types of total functions. Keep the original 'Term'
-- for presentation and for comparisons that depend on argument order.
module Functorium.Normal
  ( Normal (..), Power (..), Atom (..), normalise
  ) where

import Data.List (elemIndex, isSubsequenceOf, nub, partition, permutations, sort)
import qualified Data.Map.Strict as Map
import Data.Maybe (fromMaybe)
import Functorium.Term

-- | A sorted product with multiplicities. The empty product is ().
newtype Normal = Normal [Power] deriving (Eq, Ord, Show)

-- | @Power input result@ represents @input -> result@, or result ^ input.
data Power = Power Normal Atom deriving (Eq, Ord, Show)

data Atom
  = ALocal Int [Normal]  -- ^ De Bruijn index of a locally bound head.
  | AApp Head [Normal]
  | ASum [Normal]
  | AQuant Quantifier [Kind] Normal
  deriving (Eq, Ord, Show)

one :: Normal
one = Normal []

atom :: Atom -> Normal
atom a = Normal [Power one a]

-- A function into Void, if it exists, is unique. Keep all other multiplicities.
productOf :: [Power] -> Normal
productOf ps = Normal (sort (filter (needed negatives) (nub negatives ++ others)))
  where
    (negatives,others) = partition (\(Power _ a) -> a == ASum []) ps

-- Given u -> Void, any (u,v) -> a is determined by absurdity. This includes
-- Void × a ≅ Void. Check containment on sorted factors, omitting arguments
-- already determined by a function into Void inside the input itself.
needed :: [Power] -> Power -> Bool
needed context p@(Power (Normal xs) _) = not (any determines context)
  where
    determines q@(Power (Normal ys) (ASum [])) = p /= q && filter (needed xs) ys `isSubsequenceOf` xs
    determines _ = False

summands :: Normal -> [Normal]
summands (Normal [Power (Normal []) (ASum xs)]) = xs
summands x = [x]

sumOf :: [Normal] -> Normal
sumOf [x] = x
sumOf xs = atom (ASum (sort xs))

-- Split an input into cases even when a sum is one argument among many.
-- Only expand sums here, so products of choices can otherwise stay factored.
cases :: Normal -> [[Power]]
cases (Normal ps) = concat <$> traverse split ps
  where
    split (Power (Normal []) (ASum xs)) = concatMap cases xs
    split p = [[p]]

-- Old and new de Bruijn indices for the binders that move.
type Renaming = [(Int, Int)]

-- Adjacent scopes already number their binders from the inside out, so
-- concatenating the kinds preserves every reference, including shadowing.
universal :: Renaming -> [Kind] -> Normal -> Atom
universal outer ks (Normal [Power (Normal []) (AQuant Universal ls body)]) =
  universal outer (ks ++ ls) body
universal outer ks body = AQuant Universal (sort ks) (minimum (map candidate orders))
  where
    -- Kinds compare before bodies. Only ties need permutations. Index zero
    -- refers to the last binder, so visit kinds in descending order.
    groups = Map.fromListWith (++) [(k,[i]) | (k,i) <- zip (reverse ks) [0..]]
    orders = concat <$> traverse permutations (reverse (Map.elems groups))
    n = length ks
    shifted = [(i+n,j+n) | (i,j) <- outer]
    candidate order = rename (local ++ shifted) body
      where local = [(i,j) | (i,j) <- zip order [0..], i /= j]

-- A bijection preserves the structural reductions but can change the order
-- of factors, summands and the least representative of a nested scope.
rename :: Renaming -> Normal -> Normal
rename [] x = x
rename indices (Normal ps) = Normal (sort [Power (go u) (result a) | Power u a <- ps])
  where
    go = rename indices
    result (ALocal i xs) = ALocal (fromMaybe i (lookup i indices)) (map go xs)
    result (AApp h xs) = AApp h (map go xs)
    result (ASum xs) = ASum (sort (map go xs))
    result (AQuant Universal ks body) = universal indices ks body

-- | Apply the structural laws only to saturated formers. Other heads
-- preserve isomorphisms in their arguments without distributing over them.
normalise :: Term -> Normal
normalise = normaliseIn []

-- Resolve bound names before sorting factors so renaming cannot affect order.
normaliseIn :: [Name] -> Term -> Normal
normaliseIn env (Quant Universal bs body) =
  atom (universal [] kinds (normaliseIn (reverse names ++ env) body))
  where (names,kinds) = unzip [(n,k) | Binder n k <- bs]
normaliseIn env (App h args) = apply h (map (normaliseIn env) args)
  where
    apply (Var n) xs | Just i <- elemIndex n env = atom (ALocal i xs)
    apply (Former (Unit Product)) [] = one
    apply (Former (Unit Sum)) [] = sumOf []
    apply (Former (Tensor Product)) [Normal xs,Normal ys] = productOf (xs ++ ys)
    apply (Former (Tensor Sum)) [x,y] = sumOf (summands x ++ summands y)
    -- Uncurry each output factor and give each input case its own copy.
    apply (Former Fun) [x,Normal ys] = productOf
      [Power (productOf (xs ++ zs)) a | Power (Normal zs) a <- ys, xs <- inputs]
      where inputs = cases x
    apply head' xs = atom (AApp head' xs)
