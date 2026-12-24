{-# LANGUAGE DataKinds #-}

-- | Comparison in the total, extensional, parametric model described in
-- ARCHITECTURE.md. Tests exercise the implementation. Soundness relies
-- on the stated assumptions, including the laws of declared mappings.
module Functorium.Normal
  ( Nat (..), Fin (..), index
  , Normal (..), Power (..), Atom (..), Closed
  , rename, weaken, strengthenAt, substitute, churchEncode
  , module Functorium.Normal.Rule
  , representingTensor, factorise, domainCases, oneStep
  , normalise, matches, reductions
  ) where

import Control.Monad (guard)
import Data.Either (partitionEithers)
import Data.List (delete, nub, partition)
import Data.Maybe (isJust, isNothing, maybeToList)
import Data.Set (Set)
import qualified Data.Set as Set
import Functorium.Dual (dual)
import Functorium.Normal.Rule
import Functorium.Normal.Scope
import Functorium.Normal.Structure
import Functorium.Term
import qualified Functorium.Variance as V

type Step a = (Rule, a)

-- An environment has exactly one kind per accessible slot.
type Env n = Fin n -> Kind

-- §2, Notation 2.1. Check the outer variable and all enclosing recursive
-- variables together. Descending under μ or ν adds a fresh positive
-- requirement, independent of the polarity at which the binder occurs.
data Slot = Parameter Kind | Required Variance

maps :: Env n -> Fin n -> Variance -> Normal n -> Bool
maps env i v = respects (\j -> if i == j then Required v else Parameter (env j))

respects :: (Fin n -> Slot) -> Normal n -> Bool
respects slots (Normal ps) = all factor ps
  where
    through f = respects (adjust . slots)
      where
        adjust (Required v) = Required (f v)
        adjust p = p
    factor (Power u a) = through dual u && result a
    result (ALocal j xs) = case slots j of
      Required v -> v == Covariant && null xs
      Parameter k -> arguments k xs
    result (AApp (Var _) xs) = all (arg Invariant) xs
    result (AApp (Former h) xs) = arguments (formerKind h) xs
    result (ASum xs) = all (respects slots) xs
    result (AQuant _ k body) = respects (extend (Parameter k) slots) body
    result (AFix _ body) = respects (extend (Required Covariant) slots) body
    arguments _ [] = True
    arguments (Arrow w _ k) (x:xs) = arg w x && arguments k xs
    arguments Type _ = False
    arg Covariant = respects slots
    arg Contravariant = through dual
    arg Invariant = through (const Invariant)
    arg Phantom = const True

-- | §2, Fig. 3. Hom(A,x) factors combine by coproduct. Dually, Hom(x,A) factors
-- combine by product. An empty family represents Void or () respectively.
representingTensor :: V.Variance -> Tensor
representingTensor V.Covariant = Sum
representingTensor V.Contravariant = Product

representative :: Fin ('S n) -> V.Variance -> Power ('S n) -> Maybe (Normal n)
representative i V.Covariant (Power u (ALocal j [])) | i == j = strengthenAt i u
representative i V.Contravariant p = removeInput i p >>= strengthenAt i
representative _ _ _ = Nothing

-- Remove one argument of the hom, keeping its surrounding binders.
removeInput :: Fin n -> Power n -> Maybe (Normal n)
removeInput i (Power (Normal []) (AQuant Universal k (Normal [p]))) =
  quantify Universal k <$> removeInput (FS i) p
removeInput i (Power (Normal ps) a) = do
  let x = Power one (ALocal i [])
  guard (x `elem` ps)
  pure (Normal [Power (Normal (delete x ps)) a])

-- §2, Eqs. (1) and (2), Fig. 3. Empty and nonempty families use the
-- same substitution. Their objects already live outside the removed scope.
eliminate :: Env ('S n) -> Fin ('S n) -> V.Variance -> [Normal n] -> Normal ('S n) -> Maybe (Normal n)
eliminate env i v objects body = do
  guard (maps env i (V.toVariance v) body)
  substitute i (combine (representingTensor v) objects) body

-- §2, Eq. (3) and Fig. 3. Only bare recursive fields are admitted here.
-- The carrier rebinds the recursive slot as its own nearest variable.
-- Every other field must be independent of that slot.
leastFixedPoint :: Env ('S n) -> Fin ('S n) -> Power ('S n) -> Maybe (Normal n)
leastFixedPoint env i (Power (Normal inputs) output) = do
  let x = ALocal i []
      (ops,rest) = partition (\(Power _ a) -> a == x) inputs
      fields = [p | Power (Normal ps) _ <- ops, p <- ps]
      recursive = Power one x
      body = Normal [Power (Normal rest) output]
      allowed p = p == recursive || isJust (strengthenAt i (Normal [p]))
  guard (recursive `elem` fields && all allowed fields)
  guard (isNothing (strengthenAt i body) && maps env i Covariant body)
  let abstract j = maybe FZ FS (remove i j)
      family = combine Sum [u | Power u _ <- ops]
      carrier = atom (AFix Least (rename abstract family))
  substitute i carrier body

-- For covariant f use Eq. (2) backwards on f t -> r to expose f p
-- and p -> t, then contract the family by Fig. 3 (upper schema).
-- For contravariant f reverse Eq. (1) and use the lower schema.
-- Each recursive call adds one fresh p. Consume all maps before closing
-- the fresh scopes, so no intermediate renaming becomes a search step.
exposeRepresentingMaps :: Env ('S n) -> Fin ('S n) -> V.Variance -> [Normal n]
                       -> Power ('S n) -> Maybe (Normal n)
exposeRepresentingMaps env i v args (Power (Normal ps) a) = do
  let (heads,rest) = collect input ps
  guard (not (null heads) && all independent rest)
  guard (not (null args) || map snd heads /= [local i])
  expand env i v args heads (Normal [Power (Normal rest) a])
  where
    independent p = isJust (strengthenAt i (Normal [p]))
    input p@(Power (Normal []) (ALocal h [t]))
      | Arrow w Type Type <- env h, w == V.toVariance v, not (independent p) = Just (h,t)
    input _ = Nothing

expand :: Env ('S n) -> Fin ('S n) -> V.Variance -> [Normal n]
       -> [(Fin ('S n),Normal ('S n))] -> Normal ('S n) -> Maybe (Normal n)
expand env i v args [] body = eliminate env i v args body
expand env i v args ((h,t):heads) body = do
  let hom = case v of
        V.Covariant -> arrowByCases
        V.Contravariant -> flip arrowByCases
      Normal mapsIn = hom (local FZ) (weaken t)
      input = atom (ALocal (FS h) [local FZ])
      rest = [(FS j,weaken u) | (j,u) <- heads]
  more <- traverse (representative (FS i) v) mapsIn
  quantify Universal Type <$>
    expand (extend Type env) (FS i) v (map weaken args ++ more) rest (arrow input (weaken body))

collect :: (a -> Maybe b) -> [a] -> ([b],[a])
collect f xs = partitionEithers [maybe (Right x) Left (f x) | x <- xs]

-- A universal can contract through adjacent universals. Reclose the
-- intervening scopes, leaving their own independent choices to steps.
contract :: Env ('S n) -> Fin ('S n) -> Normal ('S n) -> [Step (Normal n)]
contract env i (Normal [Power (Normal []) (AQuant Universal k body)]) =
  under (quantify Universal k) (contract (extend k env) (FS i) body)
contract env i (Normal [p@(Power (Normal inputs) output)]) =
  concatMap yoneda [minBound .. maxBound] ++
    [(LeastFixedPoint,next) | next <- maybeToList (leastFixedPoint env i p)]
  where
    yoneda v =
      let (args,other) = collect (representative i v) inputs
          rest = Power (Normal other) output
          direct = if null args then EmptyFamily v else Yoneda v
      in [(direct,t) | t <- maybeToList (eliminate env i v args (Normal [rest]))] ++
         [(Derived (ExposeRepresentingMaps v),t) | t <- maybeToList (exposeRepresentingMaps env i v args rest)]
contract _ _ _ = []

-- Fig. 4b. Keep this alternative alongside contraction of the factored input.
splitSumDomain :: Power n -> [Step (Normal n)]
splitSumDomain (Power u@(Normal xs) a) =
  [(Structural law,arrowByCases u (atom a)) | any isSum xs]
  where
    law = if u == combine Sum [] then EmptyDomain else SplitSumDomain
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
steps :: Env n -> Normal n -> [Step (Normal n)]
steps env (Normal ps) =
  [(rule,productOf (qs ++ delete p ps)) | p <- nub ps, (rule,Normal qs) <- factor p]
  where
    go = steps env
    factor p@(Power u a) =
      splitSumDomain p ++ under (\u' -> arrow u' (atom a)) (go u) ++ under (arrow u) (result a)
    result (ALocal i xs) = under (atom . ALocal i) (replaceOne go xs)
    result (AApp h xs) = under (atom . AApp h) (replaceOne go xs)
    result (ASum xs) = under (combine Sum) (replaceOne go xs)
    result (AQuant q k body) =
      let inner = extend k env
          here = if q == Universal && k == Type then contract inner FZ body else []
      in here ++ under (quantify q k) (steps inner body)
    result (AFix fp body) = under (atom . AFix fp) (steps (extend Type env) body)

-- | All distinct single steps from a 'factorise' or 'reductions' result.
-- Preserve different reasons for the same target. Ignore self-loops.
oneStep :: Closed -> Set (Rule, Closed)
oneStep n = Set.fromList [edge | edge@(_,target) <- steps empty n, target /= n]

-- | Each reachable form and its one-step reducts, starting with the input
-- in factored form. Visit a state once even if several orders reach it.
reductions :: Term -> [(Closed, Set Closed)]
reductions term = search Set.empty (Set.singleton (factorise term))
  where
    search seen pending = case Set.minView pending of
      Nothing -> []
      Just (n,rest) ->
        let next = Set.map snd (oneStep n)
        in (n,next) : search (Set.insert n seen) (Set.union rest (next Set.\\ seen))

-- | Only irreducible forms belong to the key.
normalise :: Term -> Set Closed
normalise t = Set.fromList [n | (n,next) <- reductions t, Set.null next]

-- | A common reduct witnesses an isomorphism. Overlap need not be transitive.
matches :: Term -> Term -> Bool
matches a b = not (Set.disjoint (normalise a) (normalise b))
