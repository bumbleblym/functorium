{-# LANGUAGE DataKinds, GADTs #-}

-- | Comparison in the total, extensional, parametric model described in
-- REDUCTION.md. Tests exercise the implementation. Soundness relies
-- on the stated assumptions, including the laws of declared mappings.
module Functorium.Normal
  ( Nat (..), Fin (..), index
  , Normal (..), Power (..), Atom (..), Closed
  , rename, weaken, strengthenAt, substitute, churchEncode
  , module Functorium.Normal.Rule
  , representingTensor, representingQuantifier, representingFixedPoint
  , Boundary (..), SeedError (..), checkSeed, checkForm
  , factorise, domainCases, candidates, oneStep
  , unfold, Measure (..), measure, normalise, matches, reductions
  , ReductionGraph (..), reductionGraph, connected
  ) where

import qualified Data.Graph as Graph
import qualified Data.Map.Strict as Map
import Data.Maybe (isJust)
import Data.Set (Set)
import qualified Data.Set as Set
import Data.Tree (flatten)
import Numeric.Natural (Natural)
import Functorium.Normal.Grammar
import Functorium.Normal.Rule
import Functorium.Normal.Scope
import Functorium.Normal.Step
import Functorium.Normal.Structure
import Functorium.Term

-- | First compare the number of universal Type slots still to be
-- resolved, then the size of the syntax and pending work. Independent
-- parameters introduced by exposure do not increase the first coordinate.
data Measure = Measure !Natural !Natural deriving (Eq, Ord, Show)

parameter :: Fin ('S n) -> Normal ('S n) -> Bool
parameter i (Normal [Power (Normal []) (AQuant Universal _ [] body)]) = parameter (FS i) body
parameter i (Normal [Power (Normal inputs) _]) =
  case [p | p <- inputs, not (isJust (strengthenAt i (Normal [p])))] of
    [Power (Normal []) (ALocal _ [t])] -> t == local i
    _ -> False
parameter _ _ = False

weight :: Normal n -> Measure
weight (Normal ps) = add (Measure 0 1) (foldr (add . factor) (Measure 0 0) ps)
  where
    add (Measure x m) (Measure y n) = Measure (x+y) (m+n)
    children = foldr (add . weight) (Measure 0 0)
    factor (Power u a) = add (weight u) (result a)
    result (ALocal _ xs) = children xs
    result (AApp _ xs) = children xs
    result (ASum xs) = children xs
    result (AQuant q k cs body) = add slot (add (weight body) (foldr (add . predicate) (Measure 0 0) cs))
      where slot | q == Universal && k == Type && not (parameter FZ body) = Measure 1 0
                 | otherwise = Measure 0 0
    result (AFix _ body) = weight body
    predicate = foldr (add . weight) (Measure 0 0)

-- Splits and substitution can duplicate an arbitrary subtree. Include
-- their largest possible expansion, charging one for every step in it.
-- Never rely on exposure or fixed-point expansion to compute this bound.
canCopy :: Rule -> Bool
canCopy (Yoneda _) = True
canCopy Distributivity = True
canCopy SplitProductResult = True
canCopy SplitSumDomain = True
canCopy UniversalProduct = True
canCopy _ = False

type Edges = Set (Rule,Closed)
type Cache = Map.Map Closed (Measure,Edges)

prepare :: Closed -> Cache -> ((Measure,Edges),Cache)
prepare n cache = case Map.lookup n cache of
  Just entry -> (entry,cache)
  Nothing ->
    let choices = Set.fromList (candidates n)
        targets = Set.map snd (Set.filter (canCopy . fst) choices)
        charge (w,acc) m =
          let ((Measure slots size,_),acc') = prepare m acc
          in (max w (Measure slots (size+1)),acc')
        (cost,cache') = Set.foldl' charge (weight n,cache) targets
        entry = (cost,choices)
    in (entry,Map.insert n entry cache')

-- | Lexicographic maximum of the syntax weights along copying paths,
-- adding the path length to the second coordinate. REDUCTION.md proves
-- termination of these paths for catalogue signatures. Higher-rank inputs
-- outside that fragment require a separate termination argument.
measure :: Closed -> Either SeedError Measure
measure n = checkForm n >> pure (fst (fst (prepare n Map.empty)))

-- Canonical equalities have already been taken by factorise. Enforce
-- strict descent on the rebuilt form, including the surrounding context.
outgoing :: Closed -> Cache -> ((Measure,Edges),Cache)
outgoing n cache =
  let ((source,choices),cache') = prepare n cache
      admit (accepted,acc) edge@(rule,m) =
        let ((target,_),acc') = prepare m acc
            allowed = case progress rule of
              Level -> target == source
              Contraction -> target < source
        in (if allowed then Set.insert edge accepted else accepted,acc')
      (next,cache'') = Set.foldl' admit (Set.empty,cache') choices
  in ((source,next),cache'')

-- | Distinct immediate steps, keeping different reasons for one target.
oneStep :: Closed -> Either SeedError Edges
oneStep n = checkForm n >> pure (snd (fst (outgoing n Map.empty)))

-- | Each reachable form and its one-step reducts. The cache shares
-- structural descendants even when different roots have the same form.
search :: Set Closed -> [(Closed,(Measure,Edges))]
search = go Map.empty Set.empty
  where
    go cache seen pending = case Set.minView pending of
      Nothing -> []
      Just (n,rest) ->
        let (entry@(_,next),cache') = outgoing n cache
            fresh = Set.map snd next Set.\\ seen
        in (n,entry) : go cache' (Set.insert n seen) (Set.union rest fresh)

-- | A single-root traversal for inspecting reduction orders.
reductions :: Term -> Either SeedError [(Closed, Set Closed)]
reductions term = do
  root <- checkSeed term
  pure [(n,Set.map snd next) | (n,(_,next)) <- search (Set.singleton root)]

-- | Terminal forms are diagnostic. Component membership decides matches.
normalise :: Term -> Either SeedError (Set Closed)
normalise t = do
  graph <- reductions t
  pure (Set.fromList [n | (n,next) <- graph, Set.null next])

-- | Keep the directed and labelled evidence. Component membership
-- forgets direction only after search, since each step witnesses an iso.
data ReductionGraph = ReductionGraph
  { graphEdges :: Map.Map Closed (Set (Rule,Closed))
  , graphMeasures :: Map.Map Closed Measure
  , componentIds :: Map.Map Closed Closed
  } deriving (Eq)

-- | Seed every signature together. Even an isolated vertex belongs to
-- one component. The least form is just a deterministic component ID.
reductionGraph :: [Term] -> Either SeedError ReductionGraph
reductionGraph ts = build <$> checkSeeds ts

build :: [Closed] -> ReductionGraph
build roots = ReductionGraph graph (Map.map fst states) labels
  where
    graph = Map.map snd states
    states = Map.fromList (search (Set.fromList roots))
    (g,vertex,_) = Graph.graphFromEdges
      [(source,source,map snd (Set.toList next)) | (source,next) <- Map.toList graph]
    form v = let (n,_,_) = vertex v in n
    labels = Map.fromList
      [(n,key) | tree <- Graph.components g, let ns = map form (flatten tree),
                 let key = minimum ns, n <- ns]

-- | An unvisited signature has no component. Two missing lookups
-- must never count as evidence.
connected :: ReductionGraph -> Term -> Term -> Bool
connected graph a b = case Map.lookup (factorise a) (componentIds graph) of
  Nothing -> False
  Just key -> Map.lookup (factorise b) (componentIds graph) == Just key

-- | With exactly two roots their components meet iff their forward
-- closures intersect. An immediate copying edge always passes progress
-- (REDUCTION.md, Progress). Stop at such a witness before constructing
-- the graph. Indirect matches still use all admitted alternatives.
matches :: Term -> Term -> Either SeedError Bool
matches a b = uncurry pair <$> checkPair a b
  where
    pair x y = x == y || y `elem` xs || x `elem` ys || any (`Set.member` first) ys ||
      split x leftSteps == split y rightSteps ||
      let left = Set.fromList (map fst (search (Set.singleton x)))
      in any (flip Set.member left . fst) (search (Set.singleton y))
      where
        leftSteps = candidates x
        rightSteps = candidates y
        xs = copies leftSteps
        ys = copies rightSteps
        first = Set.fromList xs
    copies steps = [t | (r,t) <- steps, canCopy r]
    -- A nested sum or product can require several splits on both
    -- sides. Try one deterministic path of strictly descending copying
    -- steps before paying for all the competing progress measures.
    split n steps = case [t | (r,t) <- steps, r == SplitSumDomain || r == SplitProductResult] of
      t:_ -> split t (candidates t)
      [] -> n
