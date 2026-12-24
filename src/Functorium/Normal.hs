-- | Comparison in the total, extensional, parametric model described in
-- ARCHITECTURE.md. Keep the original 'Term' for presentation. A step
-- depends on declared mapping laws, not on the behaviour of a Haskell
-- implementation in the presence of bottoms or @seq@.
module Functorium.Normal
  ( Normal (..), Power (..), Atom (..)
  , Rule (..), factorise, oneStep
  , normalise, matches, reductions
  ) where

import Control.Monad (guard)
import Data.Either (partitionEithers)
import qualified Data.IntSet as IntSet
import Data.List (delete, nub, partition)
import Data.Maybe (maybeToList)
import Data.Set (Set)
import qualified Data.Set as Set
import Functorium.Normal.Structure
import Functorium.Term

-- | The rule at the changed occurrence, including under other constructors.
-- Exposure is atomic with the contraction that consumes the fresh maps.
data Rule
  = SplitCases           -- ^ Split an arrow's sum input, including Void.
  | Yoneda               -- ^ Combine maps into the bound variable by sum.
  | DualYoneda           -- ^ Combine maps out of it by product.
  | AtVoid               -- ^ Empty covariant family.
  | AtUnit               -- ^ Empty contravariant family.
  | ExposeCovariant      -- ^ Introduce a fresh source per covariant input.
  | ExposeContravariant  -- ^ Introduce a fresh target per contravariant input.
  | FoldPolynomial       -- ^ Substitute the Church-encoded initial algebra.
  deriving (Eq, Ord, Show, Enum, Bounded)

type Step a = (Rule, a)

-- An unbound head supplies no evidence of a mapping action.
kindAt :: [Kind] -> Int -> Maybe Kind
kindAt env i = lookup i (zip [0..] env)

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
      | otherwise = maybe False (\k -> arguments k xs) (kindAt env j)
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
      | Just (Arrow w Type Type) <- kindAt env h, w == v, not (independent p) = Just (h,t)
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

-- Only Type binders can stand for the representing object.
contract :: [Kind] -> [Kind] -> Power -> [Step Normal]
contract env ks p@(Power (Normal inputs) output) =
  concat [choices i | (i,Type) <- zip [0..] (reverse ks)]
  where
    scope = reverse ks ++ env
    choices i = concatMap (yoneda i) [Covariant,Contravariant] ++
      [(FoldPolynomial,quantify ks next) | next <- maybeToList (algebra scope i p)]

    -- A direct family and one exposed by co-Yoneda use the same variance
    -- check and capture-avoiding substitution. Never prefer one over the other.
    yoneda :: Int -> Variance -> [Step Normal]
    yoneda i v = do
      let (args,other) = collect (representative i v) inputs
          rest = Power (Normal other) output
          (direct,exposed,combine)
            | v == Covariant = (if null args then AtVoid else Yoneda, ExposeCovariant,
                                sumOf . concatMap summands)
            | otherwise = (if null args then AtUnit else DualYoneda, ExposeContravariant,
                           productOf . concatMap (\(Normal ps) -> ps))
          freshInputs = [(exposed,e) | e <- maybeToList (expose scope i v args rest)]
      (rule,(n,objects,body)) <- (direct,(0,args,rest)) : freshInputs
      let fresh = replicate n Type
          slot = i + n
      guard (maps (fresh ++ scope) slot v body)
      pure (rule, quantify (ks ++ fresh) (substitute slot (combine objects) (Normal [body])))

splitCases :: Power -> [Step Normal]
splitCases (Power u@(Normal xs) a) = [(SplitCases,function u (atom a)) | any isSum xs]
  where
    isSum (Power (Normal []) (ASum _)) = True
    isSum _ = False

-- Rebuild only the surrounding context. The label describes the inner
-- redex even when rebuilding sorts factors or removes a vacuous binder.
under :: (a -> b) -> [Step a] -> [Step b]
under f = map (fmap f)

replaceOne :: (a -> [Step a]) -> [a] -> [Step [a]]
replaceOne _ [] = []
replaceOne f (x:xs) = under (:xs) (f x) ++ under (x:) (replaceOne f xs)

-- Contract either here or at one nested occurrence. Contracting the
-- outside first can erase or copy an inner redex.
steps :: [Kind] -> Normal -> [Step Normal]
steps env (Normal ps) =
  [(rule,productOf (qs ++ delete p ps)) | p <- nub ps, (rule,Normal qs) <- factor p]
  where
    go = steps env
    factor p@(Power u a) =
      splitCases p ++ under (\u' -> arrow u' (atom a)) (go u) ++ under (arrow u) (result a)
    result (ALocal i xs) = under (atom . ALocal i) (replaceOne go xs)
    result (AApp h xs) = under (atom . AApp h) (replaceOne go xs)
    result (ASum xs) = under (sumOf . concatMap summands) (replaceOne go xs)
    result (AQuant Universal ks body@(Normal ps')) =
      concatMap (contract env ks) ps' ++ under (quantify ks) (steps (reverse ks ++ env) body)

-- | All distinct single steps from a 'factorise' or 'reductions' result.
-- Preserve different reasons for the same target. Ignore self-loops.
oneStep :: Normal -> Set (Rule, Normal)
oneStep n = Set.fromList [edge | edge@(_,target) <- steps [] n, target /= n]

-- | Each reachable form and its one-step reducts, starting with the input
-- in factored form. Visit a state once even if several orders reach it.
reductions :: Term -> [(Normal, Set Normal)]
reductions term = search Set.empty (Set.singleton (factorise term))
  where
    search seen pending = case Set.minView pending of
      Nothing -> []
      Just (n,rest) ->
        let next = Set.map snd (oneStep n)
        in (n,next) : search (Set.insert n seen) (Set.union rest (next Set.\\ seen))

-- | Only irreducible forms belong to the key.
normalise :: Term -> Set Normal
normalise t = Set.fromList [n | (n,next) <- reductions t, Set.null next]

-- | A common reduct witnesses an isomorphism. Overlap need not be transitive.
matches :: Term -> Term -> Bool
matches a b = not (Set.disjoint (normalise a) (normalise b))
