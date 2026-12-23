-- | Normal forms for types of total functions. Keep the original 'Term'
-- for presentation and for comparisons that depend on argument order.
module Functorium.Normal
  ( Normal (..), Power (..), Atom (..), normalise, matches, reductions
  ) where

import Control.Monad (guard)
import Data.Either (partitionEithers)
import qualified Data.IntSet as IntSet
import Data.List (delete, elemIndex, isSubsequenceOf, nub, partition, sort)
import Data.Maybe (fromMaybe, maybeToList)
import Data.Set (Set)
import qualified Data.Set as Set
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

-- A function into Void, if it exists, is unique. Keep all other multiplicities.
productOf :: [Power] -> Normal
productOf ps = Normal (sort (filter (needed negatives) (nub negatives ++ others)))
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

-- Does the remainder map in the required direction in slot i? Arrow
-- inputs reverse the direction. Unknown heads promise no mapping action.
maps :: [Kind] -> Int -> Variance -> Power -> Bool
maps env i v (Power u a) = normal (reverseV v) u && result a
  where
    normal w (Normal ps) = all (maps env i w) ps
    reverseV Covariant = Contravariant
    reverseV Contravariant = Covariant
    reverseV w = w
    result (ALocal j xs)
      | i == j = v == Covariant && null xs
      | otherwise = arguments (env !! j) xs
    result (AApp (Var _) xs) = all (normal Invariant) xs
    result (AApp (Former h) xs) = arguments (formerKind h) xs
    result (ASum xs) = all (normal v) xs
    result (AQuant Universal ks (Normal ps)) =
      all (maps (reverse ks ++ env) (i + length ks) v) ps
    arguments _ [] = True
    arguments (Arrow w _ k) (x:xs) = arg w x && arguments k xs
    arguments Type _ = False
    arg Covariant = normal v
    arg Contravariant = normal (reverseV v)
    arg Invariant = normal Invariant
    arg Phantom = const True

-- Hom(A,x) factors combine by coproduct. Dually, Hom(x,A) factors
-- combine by product. An empty family represents Void or () respectively.
representative :: Int -> Variance -> Power -> Maybe Normal
representative i Covariant (Power u (ALocal j []))
  | i == j, all (IntSet.notMember i . freeIndices) ps = Just u
  where Normal ps = u
representative i Contravariant factor
  | x `elem` ps, IntSet.notMember i (freeIndices p) = Just (Normal [p])
  where
    (ks,Power (Normal ps) a) = open factor
    x = Power one (ALocal (i + length ks) [])
    p = bind ks (Power (Normal (delete x ps)) a)
representative _ _ _ = Nothing

-- A functor input can itself be presented by co-Yoneda:
--   f t -> r  ≅  forall p. f p -> (p -> t) -> r
-- Reverse the map for a contravariant f. Expose a fresh slot per input
-- only when all the resulting maps can be consumed in the same step.
expose :: [Kind] -> Int -> Variance -> [Normal] -> Power -> Maybe (Int,[Normal],Power)
expose env i v args (Power (Normal ps) a) = do
  let (heads,rest) = collect input ps
      n = length heads
  guard (n > 0 && all independent rest)
  -- Replacing a single f x by f p alone would just rename x.
  guard (n > 1 || not (null args) || map snd heads /= [atom (ALocal i [])])
  let fresh j = atom (ALocal j [])
      hom = if v == Covariant then function else flip function
      mapsIn = [hom (fresh j) (weaken n t) | (j,(_,t)) <- zip [0..] heads]
      fs = [Power one (ALocal (h+n) [fresh j]) | (j,(h,_)) <- zip [0..] heads]
      body = Power (Normal rest) a
      Power (Normal ys) result = renamePower (shift 0 n body) body
  more <- traverse (representative (i+n) v) [p | Normal xs <- mapsIn, p <- xs]
  pure (n, map (weaken n) args ++ more, Power (productOf (fs ++ ys)) result)
  where
    independent = IntSet.notMember i . freeIndices
    input p@(Power (Normal []) (ALocal h [t]))
      | Arrow w Type Type <- env !! h, w == v, not (independent p) = Just (h,t)
    input _ = Nothing

collect :: (a -> Maybe b) -> [a] -> ([b],[a])
collect f xs = partitionEithers [maybe (Right x) Left (f x) | x <- xs]

-- A recursive polynomial family (D₁ x -> x), ... represents its
-- initial algebra. Keep the Church encoding forall r. (D₁ r -> r) -> ... -> r.
-- Each field is either x itself or independent of x. Never substitute
-- the open recursive expression for its own variable.
algebra :: [Kind] -> Int -> Power -> Maybe Normal
algebra scope i (Power (Normal inputs) output) = do
  let x = ALocal i []
      (ops,rest) = partition (\(Power _ a) -> a == x) inputs
      fields = [p | Power (Normal ps) _ <- ops, p <- ps]
      recursive = Power one x
      body = Power (Normal rest) output
  guard (recursive `elem` fields &&
         all (\p -> p == recursive || IntSet.notMember i (freeIndices p)) fields)
  guard (IntSet.member i (freeIndices body) && maps scope i Covariant body)
  let abstract p = renamePower ((i,0) : shift 0 1 p) p
      carrier = quantify [Type] (Normal [Power (productOf (map abstract ops)) (ALocal 0 [])])
  pure (substitute i carrier (Normal [body]))

-- Each binder, direction and simultaneous co-Yoneda exposure is a
-- separate choice. Check the variance of the entire remaining arrow.
contract :: [Kind] -> [Kind] -> Power -> [Normal]
contract env ks factor@(Power (Normal inputs) output) =
  [next | (i,Type) <- zip [0..] (reverse ks), next <- choices i]
  where
    choices i =
      concatMap (eliminate i) [Covariant,Contravariant] ++
      [quantify ks next | next <- maybeToList (algebra scope i factor)]
    scope = reverse ks ++ env
    eliminate i v = do
      let (args,other) = collect (representative i v) inputs
          rest = Power (Normal other) output
      -- Direct contraction and co-Yoneda exposure share the same inputs.
      -- Keep both candidates even when the direct step succeeds.
      (n,objects,body) <- (0,args,rest) : maybeToList (expose scope i v args rest)
      let fresh = replicate n Type
          slot = i + n
      guard (maps (fresh ++ scope) slot v body)
      let value = if v == Covariant then sumOf (concatMap summands objects)
                  else productOf [p | Normal ps <- objects, p <- ps]
      pure (quantify (ks ++ fresh) (substitute slot value (Normal [body])))

-- Change one occurrence, keeping the others in their original positions.
replaceOne :: (a -> [a]) -> [a] -> [[a]]
replaceOne _ [] = []
replaceOne f (x:xs) = [y:xs | y <- f x] ++ map (x:) (replaceOne f xs)

-- A step is local. In particular, an outer contraction can erase or copy
-- an inner redex. Reducing all children first would lose those paths.
steps :: [Kind] -> Normal -> [Normal]
steps env (Normal ps) =
  [productOf (qs ++ delete p ps) | p <- nub ps, Normal qs <- factor p]
  where
    go = steps env
    factor (Power u a) =
      [arrow u' (atom a) | u' <- go u] ++ [arrow u b | b <- result a] ++
      [function u (atom a) | let Normal xs = u, any isSum xs]
    isSum (Power (Normal []) (ASum _)) = True
    isSum _ = False
    result (ALocal i xs) = map (atom . ALocal i) (replaceOne go xs)
    result (AApp h xs) = map (atom . AApp h) (replaceOne go xs)
    result (ASum xs) = map (sumOf . concatMap summands) (replaceOne go xs)
    result (AQuant Universal ks body@(Normal ps')) =
      concatMap (contract env ks) ps' ++ map (quantify ks) (steps (reverse ks ++ env) body)

-- | Each reachable form and its one-step reducts, starting with the input
-- in factored form. Visit a state once even if several orders reach it.
reductions :: Term -> [(Normal, Set Normal)]
reductions term = search Set.empty (Set.singleton (normaliseIn [] term))
  where
    search seen pending = case Set.minView pending of
      Nothing -> []
      Just (n,rest) ->
        let next = Set.delete n (Set.fromList (steps [] n))
        in (n,next) : search (Set.insert n seen) (Set.union rest (next Set.\\ seen))

-- | Only irreducible forms belong to the key.
normalise :: Term -> Set Normal
normalise t = Set.fromList [n | (n,next) <- reductions t, Set.null next]

-- | A common reduct witnesses an isomorphism. Overlap need not be transitive.
matches :: Term -> Term -> Bool
matches a b = not (Set.disjoint (normalise a) (normalise b))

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
