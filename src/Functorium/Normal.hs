-- | Structural keys for types of total functions. Keep the original 'Term'
-- for presentation and for comparisons that depend on argument order.
module Functorium.Normal
  ( Normal (..), Power (..), Atom (..), normalise
  ) where

import Data.List (elemIndex, isSubsequenceOf, nub, partition, sort)
import Functorium.Term

-- | A sorted product with multiplicities. The empty product is ().
newtype Normal = Normal [Power] deriving (Eq, Ord, Show)

-- | @Power input result@ represents @input -> result@, or result ^ input.
data Power = Power Normal Atom deriving (Eq, Ord, Show)

data Atom = AApp Head [Normal] | ASum [Normal] | AQuant ScopedTerm
  deriving (Eq, Ord, Show)

-- A quantified type is opaque except for alpha-conversion. Use de Bruijn
-- indices for local heads and keep free names and formers unchanged.
data ScopedTerm
  = Local Int [ScopedTerm]
  | External Head [ScopedTerm]
  | Scope Quantifier [Kind] ScopedTerm
  deriving (Eq, Ord, Show)

scoped :: [Name] -> Term -> ScopedTerm
scoped env (Quant q bs body) = Scope q kinds (scoped (reverse names ++ env) body)
  where (names,kinds) = unzip [(n,k) | Binder n k <- bs]
scoped env (App (Bound n) args)
  | Just i <- elemIndex n env = Local i (map (scoped env) args)
scoped env (App h args) = External h (map (scoped env) args)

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

-- | Apply the structural laws only to saturated formers. Other heads
-- preserve isomorphisms in their arguments without distributing over them.
normalise :: Term -> Normal
normalise t@(Quant _ _ _) = atom (AQuant (scoped [] t))
normalise (App h args) = apply h (map normalise args)
  where
    apply (Former (Unit Product)) [] = one
    apply (Former (Unit Sum)) [] = sumOf []
    apply (Former (Tensor Product)) [Normal xs,Normal ys] = productOf (xs ++ ys)
    apply (Former (Tensor Sum)) [x,y] = sumOf (summands x ++ summands y)
    -- Uncurry each output factor and give each input case its own copy.
    apply (Former Fun) [x,Normal ys] = productOf
      [Power (productOf (xs ++ zs)) a | Power (Normal zs) a <- ys, xs <- inputs]
      where inputs = cases x
    apply head' xs = atom (AApp head' xs)
