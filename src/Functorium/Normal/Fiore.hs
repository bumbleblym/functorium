{-# LANGUAGE GADTs #-}

-- | Fiore, Di Cosmo & Balat, /Remarks on isomorphisms in typed lambda
-- calculi with empty and sum types/ (2006), §§2.2–2.3.
module Functorium.Normal.Fiore (emptySteps, wilkieGurevic) where

import Control.Monad (guard)
import Data.List (delete, group, inits, nub, partition, tails, (\\))
import Functorium.Normal.Rule
import Functorium.Normal.Scope
import Functorium.Normal.Structure
import Functorium.Term (Former (Fun), Head (Former), Quantifier (Universal), Tensor (..))

-- A reduced ordered decision tree for non-emptiness. Each test names
-- a whole opaque atom in the current scope. Follow the empty branch
-- first, then the inhabited branch. Independent atoms may vary freely.
data Support n = Never | Always | Test (Atom n) (Support n) (Support n)
  deriving Eq

test :: Atom n -> Support n -> Support n -> Support n
test a l r | l == r = l
           | otherwise = Test a l r

complement :: Support n -> Support n
complement Never = Always
complement Always = Never
complement (Test a l r) = Test a (complement l) (complement r)

meet :: Support n -> Support n -> Support n
meet Never _ = Never
meet _ Never = Never
meet Always p = p
meet p Always = p
meet p@(Test a l r) q@(Test b s t) = case compare a b of
  LT -> test a (meet l q) (meet r q)
  EQ -> test a (meet l s) (meet r t)
  GT -> test b (meet p s) (meet p t)

support :: Normal n -> Support n
support (Normal ps) = foldr (meet . factor) Always ps
  where
    -- A function space is empty exactly for nonempty input and empty output.
    implies u y = complement (meet (support u) (complement y))
    factor (Power u a) = implies u (result a)
    result (ASum xs) = complement (foldr (meet . complement . support) Always xs)
    result (AApp (Former Fun) [u,y]) = implies u (support y)
    result a = Test a Never Always

-- Proposition 2.7. Forbid each way the product of negations can fail.
-- A path denotes a product of literals. Its negation is one map to Void.
-- Only introduce a literal if its absence could admit a successful
-- assignment. In particular a monotone variable keeps its polarity.
forbidden :: Support n -> [[Power n]]
forbidden Always = []
forbidden Never = [[]]
forbidden (Test a l r) = left ++ right
  where
    left  = guardWith r (Power (atom a) (ASum [])) (forbidden l)
    right = guardWith l (Power one a) (forbidden r)
    guardWith other p = map guardPath
      where
        guardPath path
          | meet other (support (Normal path)) == Never = path
          | otherwise = p:path

-- With no occurrence of the initial object, setting all atoms nonempty
-- satisfies the expression. Look under universals for contextual uses.
hasZero :: Normal n -> Bool
hasZero (Normal ps) = any (\(Power u a) -> hasZero u || result a) ps
  where
    result (ASum xs) = null xs || any hasZero xs
    result (AApp (Former Fun) [u,y]) = hasZero u || hasZero y
    result (AQuant Universal _ body) = hasZero body
    result _ = False

emptySteps :: Normal n -> [(Rule, Normal n)]
emptySteps t@(Normal ps)
  | not (hasZero t) = []
  | support t == Never = [(EmptyType,atom (ASum []))]
  | otherwise = negated ++ absorbed
  where
    (ns,others) = partition (\(Power _ a) -> a == ASum []) ps
    negated = [(NegatedType,productOf (others ++ canonical)) | not (null ns)]
    -- Two paths may lose different guards and overlap. Keep a fixed
    -- irredundant cover so absorption cannot undo this normalisation.
    canonical = minimal [] [Power (productOf xs) (ASum []) | xs <- forbidden (support (Normal ns))]
    minimal kept [] = kept
    minimal kept (p@(Power (Normal xs) _):more)
      | support (Normal (xs ++ kept ++ more)) == Never = minimal kept more
      | otherwise = minimal (p:kept) more
    absorbed = [(Absorption,productOf rest) | p <- nub ps, let rest = delete p ps,
                not (null rest), determined rest p]

-- Absorption compares individual maps under universal binders only.
data Open n where
  Open :: Binders n m -> Power m -> Open n

open :: Binders n m -> Power m -> Open n
open ks (Power (Normal []) (AQuant Universal k (Normal [p]))) = open (Push k ks) p
open ks p = Open ks p

-- Given the remaining factors Γ, there is a unique map A → B whenever
-- Γ × A ≅ 0 (Corollary 2.8). Instantiate universal hypotheses only at
-- available slots of the same kind. Never separate existential witnesses.
determined :: [Power n] -> Power n -> Bool
determined rest p = case open Here p of
  Open ks (Power u@(Normal xs) _) ->
    let context = concatMap (instances ks) rest
    in not (null xs) && support u /= Never &&
       support (Normal (xs ++ context)) == Never

instances :: Binders n m -> Power n -> [Power m]
instances ks q = case open Here q of
  Open ls r -> [p | f <- align ls ks, Normal ps <- [rename f (Normal [r])], p <- ps]

-- Lemma 2.5. In a product choose two factors (A^U + B^U)^V and
-- (C^X + D^X)^Y. Either pairing of the unordered summands may witness
-- A × D ≅ C × B. Exchange the exponent pairs only if U × V ≅ X × Y.
-- Orient the exchange by the order of the resulting sorted product.
wilkieGurevic :: (Normal n -> Normal n -> Bool) -> Normal n -> [(Rule, Normal n)]
wilkieGurevic commonForm source@(Normal ps) = do
  p:qs <- tails [r | r@(Power _ (ASum [_,_])) <- ps]
  q <- qs
  (a,b,u,v) <- block p
  (c,d,x,y) <- block q
  guard ((u,v) /= (x,y))
  let pair s t = combine Product [s,t]
      target = combine Product [build a b x y,build c d u v,Normal (delete q (delete p ps))]
  guard (target < source)
  guard (equivalent (pair u v) (pair x y))
  guard (equivalent (pair a d) (pair c b) || equivalent (pair a c) (pair d b))
  pure (WilkieGurevic,target)
  where
    equivalent a b = a == b || commonForm a b
    build a b u v = arrow v (combine Sum [arrow u a,arrow u b])

-- Currying and splitting results can spread an exponent across several
-- powers. Recover the common inputs with multiplicity. Check the round
-- trip so the proposed factorisation cannot change either summand.
block :: Power n -> [(Normal n, Normal n, Normal n, Normal n)]
block (Power v (ASum [s,t])) = do
  let ps = powers s
      qs = powers t
      domains = [xs | Power (Normal xs) _ <- ps ++ qs]
      common = case domains of
        [] -> []
        xs:more -> foldl intersection xs more
      -- Multiset intersection, keeping the smaller multiplicity.
      intersection us vs = us \\ (us \\ vs)
  inputs <- map concat (traverse inits (group common))
  let u = productOf inputs
      strip rs = productOf [Power (productOf (xs \\ inputs)) h | Power (Normal xs) h <- rs]
      a = strip ps
      b = strip qs
  guard (arrow u a == s && arrow u b == t)
  pure (a,b,u,v)
  where
    -- Read a delayed split without committing the surrounding search
    -- to it. Rebuilding a distributable result delays it again.
    powers (Normal [Power (Normal []) (AApp (Former Fun) [u,y])]) =
      let Normal rs = splitProductResult u y in rs
    powers (Normal rs) = rs
block _ = []
