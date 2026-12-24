-- | Deterministic structural laws. Build the same representation on entry
-- and after substitution, without committing to a case split or a binder.
module Functorium.Normal.Structure
  ( Normal (..), Power (..), Atom (..), factorise
  , one, atom, open, productOf, sumOf, summands, arrow, function, quantify
  , freeIndices, shift, renamePower, bind, weaken, substitute
  ) where

import qualified Data.IntSet as IntSet
import Data.List (delete, elemIndex, isSubsequenceOf, nub, partition, sort)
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

-- A quantified factor stores a single arrow under its binders.
open :: Power -> ([Kind], Power)
open (Power (Normal []) (AQuant Universal ks (Normal [p]))) = (ks,p)
open p = ([],p)

productOf :: [Power] -> Normal
productOf = Normal . sort . absorb

-- A function into Void, if it exists, is unique. Keep all other multiplicities.
absorb :: [Power] -> [Power]
absorb ps = filter (needed negatives) (nub negatives ++ others)
  where
    (negatives,others) = partition negative ps
    negative p = let (_,Power _ result) = open p in result == ASum []

-- Given u -> Void, any (u,v) -> a is determined by absurdity. This includes
-- Void × a ≅ Void. Check containment on sorted factors, omitting arguments
-- already determined by a function into Void inside the input itself.
needed :: [Power] -> Power -> Bool
needed context p = not (any determines context)
  where
    (ks,Power (Normal xs) _) = open p
    -- After distribution the two factors can use different subsets of
    -- the original binders. Compare their inputs in a common scope.
    determines q = case open q of
      (ls,Power u (ASum [])) | p /= q ->
        let outer = shift (length ls) (length ks) q
            covers local =
              let Normal ys = rename (local ++ outer) u
              in filter (needed xs) ys `isSubsequenceOf` xs
        in any covers (align ls ks)
      _ -> False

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

-- Slots in the surrounding scope referenced by a factor. An applied
-- constructor can reference a binder both at its head and in its arguments.
freeIndices :: Power -> IntSet.IntSet
freeIndices = power 0
  where
    normal d (Normal ps) = foldMap (power d) ps
    power d (Power u a) = normal d u <> case a of
      ALocal i xs -> outer i d <> foldMap (normal d) xs
      AApp _ xs -> foldMap (normal d) xs
      ASum xs -> foldMap (normal d) xs
      AQuant _ ks body -> normal (d + length ks) body
    outer i d = if i < d then mempty else IntSet.singleton (i-d)

-- Old and new de Bruijn indices for the binders that move.
type Renaming = [(Int, Int)]

-- Match each binder to a distinct slot of the same kind. With the same
-- kinds on both sides this enumerates exactly the permitted exchanges.
align :: [Kind] -> [Kind] -> [Renaming]
align source target = map changes (match (reverse source) (zip [0..] (reverse target)))
  where
    match [] _ = [[]]
    match (k:ks) slots = [i:is | s@(i,l) <- slots, k == l, is <- match ks (delete s slots)]
    changes order = [(i,j) | (i,j) <- zip [0..] order, i /= j]

shift :: Int -> Int -> Power -> Renaming
shift old new p = [(i+old,i+new) | old /= new, i <- IntSet.toList (freeIndices p)]

-- Adjacent scopes number their binders from the inside out. Drop unused
-- slots per factor, closing gaps in both local and enclosing references.
bind :: [Kind] -> Power -> Power
bind [] p = p
bind outer factor
  | null kept = body
  | otherwise = Power one (universal [] (reverse kept) (Normal [body]))
  where
    (inner,p) = open factor
    ks = outer ++ inner
    used = freeIndices p
    (slots,kept) = unzip [(i,k) | (i,k) <- zip [0..] (reverse ks), IntSet.member i used]
    local = [(i,j) | (i,j) <- zip slots [0..], i /= j]
    dropped = length ks - length kept
    enclosing = [(i,i-dropped) | dropped > 0, i <- IntSet.toList used, i >= length ks]
    body = renamePower (local ++ enclosing) p

-- Lift a result quantifier over the arrow. The input is outside its scope,
-- so shift enclosing references past the new binders to avoid capture.
addInputs :: [Power] -> Power -> Power
addInputs xs p = bind ks (Power (productOf (map liftInput xs ++ ys)) a)
  where
    (ks,Power (Normal ys) a) = open p
    liftInput x = renamePower (shift 0 (length ks) x) x

universal :: Renaming -> [Kind] -> Normal -> Atom
universal outer ks body = AQuant Universal sorted (minimum (map candidate (align ks sorted)))
  where
    sorted = sort ks
    n = length ks
    shifted = [(i+n,j+n) | (i,j) <- outer]
    candidate local = rename (local ++ shifted) body

-- Reindexing preserves the structural reductions but can change the order
-- of factors, summands and the least representative of a nested scope.
rename :: Renaming -> Normal -> Normal
rename [] x = x
rename indices (Normal ps) = Normal (sort (map (renamePower indices) ps))

renamePower :: Renaming -> Power -> Power
renamePower [] p = p
renamePower indices (Power input output) = Power (go input) (result output)
  where
    go = rename indices
    result (ALocal i xs) = ALocal (fromMaybe i (lookup i indices)) (map go xs)
    result (AApp h xs) = AApp h (map go xs)
    result (ASum xs) = ASum (sort (map go xs))
    result (AQuant Universal ks body) = universal indices ks body

-- Structural operations also rebuild a term after a Yoneda substitution.
-- A variable may turn into a product, a sum, or another arrow.
quantify :: [Kind] -> Normal -> Normal
quantify ks (Normal ps) = productOf (map (bind ks) ps)

-- Retain the whole representing object until a case split is chosen.
arrow :: Normal -> Normal -> Normal
arrow (Normal xs) (Normal ys) = productOf (map (addInputs xs) ys)

function :: Normal -> Normal -> Normal
function (Normal []) y = y
function x (Normal ys) = productOf [addInputs xs y | y <- ys, xs <- inputs]
  where inputs = cases x

rebuild :: (Int -> [Normal] -> Normal) -> ([Kind] -> Normal -> Normal) -> Normal -> Normal
rebuild local scope = go
  where
    go (Normal ps) = productOf (concatMap factor ps)
    factor (Power u a) = let Normal qs = arrow (go u) (result a) in qs
    result (ALocal i xs) = local i (map go xs)
    result (AApp h xs) = atom (AApp h (map go xs))
    result (ASum xs) = sumOf (concatMap (summands . go) xs)
    result (AQuant Universal ks body) = scope ks body

-- Leave the slot in place until bind drops it. Crossing another universal
-- shifts both the slot and all references in its replacement.
substitute :: Int -> Normal -> Normal -> Normal
substitute i x = rebuild local scope
  where
    local j [] | i == j = x
    local j xs = atom (ALocal j xs)
    scope ks = quantify ks . substitute (i + length ks) (weaken (length ks) x)

weaken :: Int -> Normal -> Normal
weaken n (Normal ps) = Normal (sort [renamePower (shift 0 n p) p | p <- ps])

-- | Apply just the structural laws, retaining factored sum inputs.
factorise :: Term -> Normal
factorise = normaliseIn []

-- Resolve bound names before sorting factors so renaming cannot affect order.
normaliseIn :: [Name] -> Term -> Normal
normaliseIn env (Quant Universal bs body) =
  -- Quantify each factor independently. The empty product stays empty.
  quantify kinds (normaliseIn (reverse names ++ env) body)
  where
    (names,kinds) = unzip [(n,k) | Binder n k <- bs]
normaliseIn env (App h args) = apply h (map (normaliseIn env) args)
  where
    apply (Var n) xs | Just i <- elemIndex n env = atom (ALocal i xs)
    apply (Former (Unit Product)) [] = one
    apply (Former (Unit Sum)) [] = sumOf []
    apply (Former (Tensor Product)) [Normal xs,Normal ys] = productOf (xs ++ ys)
    apply (Former (Tensor Sum)) [x,y] = sumOf (summands x ++ summands y)
    apply (Former Fun) [x,y] = arrow x y
    apply head' xs = atom (AApp head' xs)
