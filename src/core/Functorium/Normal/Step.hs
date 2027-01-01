{-# LANGUAGE DataKinds, DeriveFunctor, GADTs #-}

-- | Local reduction premises and their closure under contexts.
module Functorium.Normal.Step
  ( representingTensor, representingQuantifier, representingFixedPoint
  , unfold, candidates
  ) where

import Control.Monad (guard)
import Data.Either (partitionEithers)
import Data.List (delete, isSubsequenceOf, nub, (\\))
import Data.Maybe (isJust, maybeToList)
import Functorium.Normal.Rule
import Functorium.Normal.Scope
import Functorium.Normal.Structure
import Functorium.Ty
import Functorium.Universe (universe)
import qualified Functorium.Variance as V

type Step a = (Rule, a)

-- An environment has exactly one kind per accessible slot.
type Env n = Fin n -> Kind

-- §2, Notation 2.1. Check the outer variable and all enclosing recursive
-- variables together. Descending under μ or ν adds a fresh positive
-- requirement, independent of the polarity at which the binder occurs.
-- A tracked slot keeps its required action and the path from its
-- binder. Extend only the path when crossing a constructor argument.
data Slot a = Parameter Kind | Required Variance a deriving Functor

-- The empty path is the identity for composition.
track :: Variance -> Slot Variance
track v = Required v Covariant

maps :: Env n -> Fin n -> Variance -> Normal n -> Bool
maps env i v = respects (\j -> if i == j then track v else Parameter (env j))

respects :: (Fin n -> Slot Variance) -> Normal n -> Bool
respects slots (Normal ps) = all factor ps
  where
    -- Steffen §5.3, Table 5.2. Checking every occurrence separately
    -- is equivalent to checking the join of all its paths.
    arg w = respects (fmap (`V.after` w) . slots)
    factor (Power u a) = arg Contravariant u && result a
    result (ALocal j xs) = case slots j of
      Required required path -> null xs && subsumes path required
      Parameter k -> arguments k xs
    result (AApp (Var _) xs) = all (arg Invariant) xs
    result (AApp (Former h) xs) = arguments (formerKind h) xs
    result (AApp ClassParameter{} xs) = null xs
    result (AApp (Con c) xs) = arguments (constructorKind c) xs &&
      and [independentOf required t | (Nominal,t) <- zip (constructorRoles c) xs]
      where
        required i = case slots i of
          Required _ _ -> True
          Parameter _ -> False
    result (ASum xs) = all (respects slots) xs
    result (AQuant _ k cs body) =
      let inner = extend (Parameter k) slots
          tracked i = case inner i of
            Required _ _ -> True
            Parameter _ -> False
      in all (all (independentOf tracked)) cs && respects inner body
    result (AFix _ body) = respects (extend (track Covariant) slots) body
    arguments _ [] = True
    arguments (Arrow w _ k) (x:xs) = arg w x && arguments k xs
    arguments Type _ = False

-- | §2, Fig. 3. Hom(A,x) factors combine by coproduct. Dually, Hom(x,A) factors
-- combine by product. An empty family represents Void or () respectively.
representingTensor :: V.Polarity -> Tensor
representingTensor V.Positive = Sum
representingTensor V.Negative = Product

-- | Pistone & Tranchini, CSL 2021, Def. 1. Each alternative binds its
-- local parameters inside the representing object, before taking μ or ν.
representingQuantifier :: V.Polarity -> Quantifier
representingQuantifier V.Positive = Existential
representingQuantifier V.Negative = Universal

representingFixedPoint :: V.Polarity -> FixedPoint
representingFixedPoint V.Positive = Least
representingFixedPoint V.Negative = Greatest

-- Defs. 9–10 and Prop. 13. Read the tree relative to its binder, so
-- reversing the surrounding polarity exchanges Fig. 5a/d and 5b/c.
-- Consecutive universals decorate a single node. A modular occurrence
-- is either the head of an input, or a bare argument of an input.
representative :: Fin n -> V.Polarity -> Power n -> Maybe (Normal n)
representative i v (Power (Normal []) (AQuant Universal k [] (Normal [p]))) =
  quantify (representingQuantifier v) k <$> representative (FS i) v p
representative i V.Positive (Power u (ALocal j [])) | i == j = Just u
representative i V.Negative (Power (Normal ps) a) = do
  let x = Power one (ALocal i [])
  guard (x `elem` ps)
  pure (Normal [Power (Normal (delete x ps)) a])
representative _ _ _ = Nothing

-- Def. 14, Fig. 5. All occurrences of the selected colour must have
-- been consumed. Only positive recursion can enter the carrier.
yoneda :: Env ('S n) -> Fin ('S n) -> V.Polarity -> [Normal ('S n)]
       -> Normal ('S n) -> Maybe (Normal n)
yoneda env i v objects body = do
  guard (all (maps env i Covariant) objects && maps env i (V.toVariance v) body)
  let family = combine (representingTensor v) objects
      abstract j = maybe FZ FS (remove i j)
      carrier = fixedPoint (representingFixedPoint v) (rename abstract family)
  substitute i carrier body

-- For covariant f use Eq. (2) backwards on f t -> r to expose f p
-- and p -> t, then contract the family by Fig. 3 (upper schema).
-- For contravariant f reverse Eq. (1) and use the lower schema.
-- Each recursive call adds one fresh p. Consume all maps before closing
-- the fresh scopes, so no intermediate renaming becomes a search step.
exposeRepresentingMaps :: Env ('S n) -> Fin ('S n) -> V.Polarity -> [Normal ('S n)]
                       -> Power ('S n) -> Maybe (Normal n)
exposeRepresentingMaps env i v args (Power (Normal ps) a) = do
  let (heads,rest) = collect input ps
  guard (not (null heads) && all independent rest)
  guard (not (null args) || map snd heads /= [local i])
  expand env i v args heads (Normal [Power (Normal rest) a])
  where
    independent p = isJust (strengthenAt i (Normal [p]))
    input p@(Power (Normal []) (ALocal h [t]))
      | Arrow w Type Type <- env h, V.index w v, not (independent p) = Just (h,t)
    input _ = Nothing

expand :: Env ('S n) -> Fin ('S n) -> V.Polarity -> [Normal ('S n)]
       -> [(Fin ('S n),Normal ('S n))] -> Normal ('S n) -> Maybe (Normal n)
expand env i v args [] body = do
  -- Exposure is only used for nonrecursive maps. The introduced
  -- parameters are inside the scope of the slot being eliminated.
  guard (all (isJust . strengthenAt i) args)
  yoneda env i v args body
expand env i v args ((h,t):heads) body = do
  let hom = case v of
        V.Positive -> arrowByCases
        V.Negative -> flip arrowByCases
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
contract env i (Normal [Power (Normal []) (AQuant Universal k [] body)]) =
  under (quantify Universal k) (contract (extend k env) (FS i) body)
contract _ _ (Normal [Power (Normal []) (AQuant Universal _ (_:_) _)]) = []
contract env i (Normal [Power (Normal inputs) output]) = do
  v <- universe
  -- CSL Defs. 1, 5 and Fig. 1 (*). Each input is a separate subtree.
  -- A bare x contributes one empty product, even when repeated.
  let (args,others) = collect (representative i v) inputs
      rest = Power (Normal others) output
      expose = exposeRepresentingMaps env i v args rest
  [(Yoneda v,t) | t <- maybeToList (yoneda env i v args (Normal [rest]))] ++
    [(ExposeRepresentingMaps v,t) | t <- maybeToList expose]
contract _ _ _ = []

-- Fig. 4b. Keep this alternative alongside contraction of the factored input.
splitSumDomain :: Normal n -> Normal n -> [Step (Normal n)]
splitSumDomain u@(Normal xs) y =
  [(law,arrowByCases u y) | any isSum xs]
  where
    law = if u == combine Sum [] then EmptyDomain else SplitSumDomain

-- Compare just two maps. Align their universal slots without opening
-- existential witnesses or collecting facts about the rest of the product.
data Open n where
  Open :: Binders n m -> Power m -> Open n

open :: Binders n m -> Power m -> Open n
open ks (Power (Normal []) (AQuant Universal k [] (Normal [p]))) = open (Push k ks) p
open ks p = Open ks p

-- (u → Void) × ((u × v) → a) ≅ u → Void. Currying has already
-- sorted the inputs, so a subsequence checks the full multiplicity of u.
absorbs :: Power n -> Power n -> Bool
absorbs witness candidate = case (open Here witness, open Here candidate) of
  (Open ls (Power u (ASum [])), Open ks p) ->
    let Normal xs = domain p
        covers f = let Normal ys = rename f u in isSubsequenceOf ys xs
    in any covers (align ls ks)
  _ -> False
  where
    -- A distributable result delays splitting the arrow into powers.
    domain (Power (Normal []) (AApp (Former Fun) [u,_])) = u
    domain (Power u _) = u

-- | Fig. 4c, row 2. Substitute the carrier for its own positive slot
-- exactly once. A constant was already removed by 'fixedPoint'.
unfold :: Closed -> Maybe Closed
unfold (Normal [Power (Normal []) (AFix fp body)]) = unfoldAt empty fp body
unfold _ = Nothing

unfoldAt :: Env n -> FixedPoint -> Normal ('S n) -> Maybe (Normal n)
unfoldAt env fp body = do
  guard (not (isJust (strengthenAt FZ body)))
  guard (maps (extend Type env) FZ Covariant body)
  let carrier = atom (AFix fp body)
  layer <- substitute FZ carrier body
  guard (layer /= carrier)
  pure layer

-- Find carriers that can be named in the scope of the proposed fold.
-- In particular, do not let a local witness escape from its binder.
carriers :: Normal n -> [Atom n]
carriers (Normal ps) = concat [carriers u ++ result a | Power u a <- ps]
  where
    result (ALocal _ xs) = concatMap carriers xs
    result (AApp _ xs) = concatMap carriers xs
    result (ASum xs) = concatMap carriers xs
    result (AQuant _ _ _ body) = outside body
    result a@(AFix _ body) = a : outside body
    outside body = [a | c <- carriers body, Just (Normal [Power _ a]) <- [strengthenAt FZ (atom c)]]

-- Fold in the decreasing direction. The same edge witnesses unfolding
-- in reverse, without generating an unbounded tower of fresh images.
folds :: Env n -> Normal n -> [Step (Normal n)]
folds env n@(Normal ps) = do
  c@(AFix fp body) <- nub (carriers n)
  layer@(Normal qs) <- maybeToList (unfoldAt env fp body)
  let replace xs ys | isSubsequenceOf ys xs = [xs \\ ys]
                    | otherwise = []
      productFold = [productOf (Power one c : rest) | rest <- replace ps qs]
      -- Currying combines any surrounding inputs with those of a
      -- function-valued layer. Keep the surrounding inputs on the fold.
      curried = case qs of
        [Power (Normal args) a] ->
          [productOf (Power (Normal extra) c : delete p ps)
          | p@(Power (Normal domain) b) <- nub ps, a == b
          , extra <- replace domain args, not (null extra)]
        _ -> []
      sumFold = case (n,layer) of
        (Normal [Power (Normal []) (ASum xs)], Normal [Power (Normal []) (ASum ys)]) ->
          [combine Sum (atom c : rest) | rest <- replace xs ys]
        _ -> []
  [(FoldFixedPoint fp,t) | t <- productFold ++ sumFold ++ curried]

-- Rebuild only the surrounding context. The label describes the inner
-- redex even when rebuilding sorts factors or removes a vacuous binder.
under :: (a -> b) -> [Step a] -> [Step b]
under f = map (fmap f)

replaceOne :: (a -> [Step a]) -> [a] -> [Step [a]]
replaceOne _ [] = []
replaceOne f (x:xs) = under (:xs) (f x) ++ under (x:) (replaceOne f xs)

-- Contract either here or at one nested occurrence. Contracting the
-- outside first can erase or copy an inner redex.
steps :: Bool -> Env n -> Normal n -> [Step (Normal n)]
steps withFolds env n@(Normal ps) = foldHere n ++ factors
  where
    foldHere t = if withFolds then folds env t else []
    factors = do
      p <- nub ps
      let rest = delete p ps
          rebuild (Normal qs) = productOf (qs ++ rest)
          -- Fig. 4b, row 6. Choose one sum factor at this product. Keep
          -- the factored input available to competing contractions.
          distribute = case p of
            Power (Normal []) (ASum xs) | not (null rest) ->
              [(Distributivity,combine Sum (map rebuild xs))]
            _ -> []
          absorb = [(Absorption,productOf rest) | any (\q -> absorbs q p) rest]
      absorb ++ distribute ++ under rebuild (factor p)
    go = steps withFolds env
    arrowSteps u y outputs =
      splitSumDomain u y ++ under (\u' -> arrow u' y) (go u) ++ under (arrow u) outputs
    factor (Power u a) = arrowSteps u (atom a) (result a ++ sumFolds)
      where
        -- A flattened sum can have extra alternatives inside one factor.
        sumFolds = case a of
          ASum _ | u /= one || length ps > 1 -> foldHere (atom a)
          _ -> []
    result (ALocal i xs) = under (atom . ALocal i) (replaceOne go xs)
    -- A saturated arrow survives factorisation only when its result
    -- can distribute before splitting. Explore both orders.
    result (AApp (Former Fun) [u,y]) =
      (SplitProductResult,splitProductResult u y) : arrowSteps u y (go y)
    result (AApp h xs) = under (atom . AApp h . map snd)
      (replaceOne stepArg (zip (rolesOf h) xs))
      where
        stepArg (Nominal,_) = []
        stepArg (r,t) = under ((,) r) (go t)
    result (ASum xs) = under (combine Sum) (replaceOne go xs)
    result (AQuant q k cs body) =
      let inner = extend k env
          here = case (q,cs,body) of
            (Universal,[],Normal (_:_:_)) -> [(UniversalProduct,universalProduct k body)]
            (Universal,[],_) | k == Type -> contract inner FZ body
            _ -> []
      in here ++ under (qualifiedBody q k cs) (steps withFolds inner body)
    result (AFix fp body) = under (fixedPoint fp) (steps withFolds (extend Type env) body)

-- A fold needs an explicit carrier somewhere in the source. Most
-- signatures have none. Test once instead of traversing every subtree
-- again at each ancestor to find a carrier that could be in scope.
hasCarrier :: Normal n -> Bool
hasCarrier (Normal ps) = any (\(Power u a) -> hasCarrier u || result a) ps
  where
    result (ALocal _ xs) = any hasCarrier xs
    result (AApp _ xs) = any hasCarrier xs
    result (ASum xs) = any hasCarrier xs
    result (AQuant _ _ _ body) = hasCarrier body
    result (AFix _ _) = True

-- | Local rule premises only. No recursive search or progress check.
candidates :: Closed -> [(Rule,Closed)]
candidates n = [edge | edge@(_,m) <- steps (hasCarrier n) empty n, m /= n]
