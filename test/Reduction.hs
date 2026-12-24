{-# LANGUAGE DataKinds #-}
{-# OPTIONS_GHC -Werror=incomplete-patterns #-}

-- Test the labelled relation itself. A different path to the expected
-- normal form must not count as evidence that a rule fired.
module Reduction (checkSteps) where

import Control.Exception (ErrorCall, evaluate, try)
import Control.Monad (forM_, unless)
import Data.Either (isLeft)
import Data.List.NonEmpty (NonEmpty (..))
import qualified Data.Set as Set
import Functorium.Normal
import Functorium.Term

-- Each constructor must provide both kinds of example.
data Examples = Examples (NonEmpty (Term,Term)) (NonEmpty Term)

var :: Char -> Term
var n = App (Var (singletonName n)) []

bind :: String -> Term -> Term
bind ns = Quant Universal [Binder (singletonName n) Type | n <- ns]

at :: Variance -> Term -> Term
at v = Quant Universal [Binder (singletonName 'f') (Arrow v Type Type)]

examples :: Rule -> Examples
examples rule = case rule of
  SplitCases -> Examples
    ((fun (choice a b) c, pair (fun a c) (fun b c)) :|
      [(fun zero a, one), (fun (pair a (choice b c)) x,
        pair (fun (pair a b) x) (fun (pair a c) x))])
    (fun a (choice b c) :| [fun (pair a b) c, fun (f (choice a b)) c])
  Yoneda -> Examples
    ((co (represented a), co (f a)) :|
      [(co (allX (fun (fun a x) (fun (fun b x) fx))), co (f (choice a b)))])
    (contra (represented a) :| [invariant (represented a), represented a,
      co (allX (fun (fun a x) (fun fx fx))), co (represented (fun x a))])
  DualYoneda -> Examples
    ((contra (dual a), contra (f a)) :|
      [(contra (allX (fun (fun x a) (fun (fun x b) fx))), contra (f (pair a b)))])
    (co (dual a) :| [invariant (dual a), dual a, contra (dual (fun a x))])
  AtVoid -> Examples
    ((co (allX fx), co (f zero)) :| [(allX x, zero), (at Phantom (allX fx), at Phantom (f zero))])
    (contra (allX fx) :| [invariant (allX fx), co (represented a)])
  AtUnit -> Examples
    ((contra (allX fx), contra (f one)) :| [(allX (fun x b), b), (at Phantom (allX fx), at Phantom (f one))])
    (co (allX fx) :| [invariant (allX fx), contra (dual a)])
  ExposeCovariant -> Examples
    ((co shared, co (separate choice)) :|
      [(co (allX (fun (fun a x) (fun fx fx))), co (allX (fun fx (f (choice a x)))))])
    (contra shared :| [invariant shared, co renameOnly, co (blocked (g x))])
  ExposeContravariant -> Examples
    ((contra shared, contra (separate pair)) :|
      [(contra (allX (fun (fun x a) (fun fx fx))), contra (allX (fun fx (f (pair a x)))))])
    (co shared :| [invariant shared, contra renameOnly, contra (blocked (g x))])
  FoldPolynomial -> Examples
    ((co (foldWith x), co (f (carrier x))) :|
      [(co (foldWith (pair a x)), co (f (carrier (pair a x))))])
    (contra (foldWith x) :| [co (foldWith a), co (foldWith (pair x fx)),
                            co (foldWith (pair x (fun x a))), carrier x])
  where
    a = var 'a'
    b = var 'b'
    c = var 'c'
    x = var 'x'
    f t = App (Var (singletonName 'f')) [t]
    g t = App (Var (singletonName 'g')) [t]
    fx = f x
    pair = tensor Product
    choice = tensor Sum
    zero = unit Sum
    one = unit Product
    co = at Covariant
    contra = at Contravariant
    invariant = at Invariant
    allX = bind "x"
    represented t = allX (fun (fun t x) fx)
    dual t = allX (fun (fun x t) fx)
    binary p q r = fun (f p) (fun (f q) (f r))
    shared = allX (binary x x x)
    separate op = bind "ab" (binary a b (op a b))
    renameOnly = allX (fun fx fx)
    blocked t = allX (fun t (binary x x x))
    foldWith t = allX (fun (fun t x) fx)
    carrier t = allX (fun (fun t x) x)

checkRule :: Rule -> IO ()
checkRule rule = do
  let Examples admitted rejected = examples rule
      expect source wanted = do
        let actual = Set.map snd (Set.filter ((== rule) . fst) (oneStep (factorise source)))
        unless (actual == wanted) $
          fail (show rule ++ " on " ++ show (renderTerm source) ++
                " expected " ++ show wanted ++ " but got " ++ show actual)
  forM_ admitted $ \(source,target) -> expect source (Set.singleton (factorise target))
  forM_ rejected $ \source -> expect source Set.empty

checkAlternatives :: IO ()
checkAlternatives = do
  let a = var 'a'
      b = var 'b'
      x = var 'x'
      q = bind "x"
      pair = tensor Product
      factored = pair a (tensor Sum a b)
      source = q (fun (fun factored x) x)
      split = q (fun (fun (pair a a) x) (fun (fun (pair a b) x) x))
  -- The first step may be inside the argument or at the outer binder.
  unless (oneStep (factorise source) == Set.fromList
           [(SplitCases,factorise split), (Yoneda,factorise factored)]) $
    fail "A case split must not suppress the competing Yoneda contraction"
  -- The same target can have two different justifications.
  let constant = q (fun x b)
      target = factorise b
  unless (oneStep (factorise constant) == Set.fromList [(Yoneda,target),(AtUnit,target)] &&
          reductions constant == [(factorise constant,Set.singleton target),(target,Set.empty)]) $
    fail "Keep both rule labels but visit the target once"

-- A type alone cannot discharge the model assumptions. The two inhabitants
-- agree at id and on total maps, but a partial map exposes the extra force.
checkAssumptions :: IO ()
checkAssumptions = do
  let ordinary k = k True
      strict k = k False `seq` k True
      probe True = ()
      probe False = error "forced the unused branch"
  unless (ordinary id == strict id && ordinary not == strict not) $
    fail "Total observations should agree"
  _ <- evaluate (ordinary probe)
  forced <- try (evaluate (strict probe)) :: IO (Either ErrorCall ())
  unless (isLeft forced) (fail "seq should distinguish these inhabitants on a partial argument")
  -- Reconstructing a Yoneda value and evaluating at id needs fmap id = id.
  let restore mapping = mapping id
      flipFlag h (flag,t) = (not flag,h t)
      value = (False,())
  unless (restore fmap value == value && restore flipFlag value /= value) $
    fail "A mapping of the right type alone does not give a round trip"

-- Indices are relative to the nearest binder. Keep these expectations
-- independent of the traversal that reindexes both heads and arguments.
checkScopes :: IO ()
checkScopes = do
  let atom a = Normal [Power (Normal []) a]
      ref i = atom (ALocal i [])
      quant = atom . AQuant Universal Type
      nested i = quant (Normal [Power (ref FZ) (ALocal (FS i) [])])
      chain = quant (quant (Normal [Power (ref FZ) (ALocal (FS FZ) [])]))
      source = fun (var 'a') (var 'b')
  unless (factorise (bind "ab" source) == chain &&
          factorise (bind "a" (bind "b" source)) == chain) $
    fail "Two binders must produce two nested one-slot quantifiers"

  let small = nested FZ :: Normal ('S 'Z)
      large = nested (FS (FS FZ)) :: Normal ('S ('S ('S 'Z)))
  unless (strengthen 0 (weaken small) == Just small &&
          strengthen 1 large == Just (weaken small) &&
          strengthen 2 large == Nothing &&
          strengthen (-1) large == Nothing && strengthen 3 large == Nothing) $
    fail "Strengthening must delete exactly one unused in-scope slot"

  let applied = atom (ALocal (FS FZ) [ref FZ]) :: Normal ('S ('S 'Z))
      argument = factorise (tensor Sum (var 'a') (var 'b'))
  unless (strengthen 0 applied == Nothing && strengthen 1 applied == Nothing &&
          substitute (FS FZ) (weaken argument) applied == Nothing &&
          substitute FZ (weaken argument) applied == Just (atom (ALocal FZ [weaken argument]))) $
    fail "Applied heads are references but cannot be replaced by a Type argument"

  unless (rename (const FZ) (weaken small) == small &&
          substitute FZ (ref FZ) (nested FZ) == Just small &&
          substitute (FS FZ) (ref FZ) (weaken small) == Just small) $
    fail "A replacement from the outer scope must cross a binder without capture"
  forM_ [minBound .. maxBound] $ \rule -> do
    let Examples inputs _ = examples rule
    forM_ inputs $ \(t,_) -> forM_ (reductions t) $ \(n,_) ->
      unless (rename id n == n && strengthen 0 (weaken n) == Just n) $
        fail ("Reindexing changed a reachable form of " ++ show (renderTerm t))

checkSteps :: IO ()
checkSteps = do
  checkScopes
  forM_ [minBound .. maxBound] checkRule
  checkAlternatives
  checkAssumptions
