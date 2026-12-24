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
import Functorium.Dual (dual)
import Functorium.Normal
import Functorium.Term
import qualified Functorium.Variance as V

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
  Yoneda v ->
    let here = mapped v
        source = represented v a
        many t = allX (fun (hom v a) (fun (hom v t) fx))
    in Examples
      ((here source, here (f a)) :|
        [(here (many t), here (f (joinAt v a t))) | t <- [a,b]])
      (mapped (dual v) source :| [invariant source, source,
        here (mixed v), here (represented v (hom (dual v) a))])
  Empty v ->
    let here = mapped v
        source = allX fx
        target = f (unit (tensorAt v))
    in Examples
      ((here source, here target) :| [bare v, (at Phantom source, at Phantom target)])
      (mapped (dual v) source :| [invariant source, source, here (represented v a)])
  Expose v ->
    let here = mapped v
    in Examples
      ((here shared, here (separate (joinAt v))) :|
        [(here (mixed v), here (allX (fun fx (f (joinAt v a x)))))])
      (mapped (dual v) shared :| [invariant shared, here renameOnly, here (blocked (g x))])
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
    -- State the expected arrow, tensor and mapping independently of the reducer.
    mapped V.Covariant = co
    mapped V.Contravariant = contra
    tensorAt V.Covariant = Sum
    tensorAt V.Contravariant = Product
    joinAt = tensor . tensorAt
    hom V.Covariant t = fun t x
    hom V.Contravariant t = fun x t
    represented v t = allX (fun (hom v t) fx)
    mixed v = allX (fun (hom v a) (fun fx fx))
    bare V.Covariant = (allX x, zero)
    bare V.Contravariant = (allX (fun x b), b)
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
           [(SplitCases,factorise split), (Yoneda V.Covariant,factorise factored)]) $
    fail "A case split must not suppress the competing Yoneda contraction"
  -- The same target can have two different justifications.
  let constant = q (fun x b)
      target = factorise b
  unless (oneStep (factorise constant) == Set.fromList [(Yoneda V.Covariant,target),(Empty V.Contravariant,target)] &&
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
  unless (strengthenAt FZ (weaken small) == Just small &&
          strengthenAt (FS FZ) large == Just (weaken small) &&
          strengthenAt (FS (FS FZ)) large == Nothing) $
    fail "Strengthening must delete exactly one unused in-scope slot"

  let applied = atom (ALocal (FS FZ) [ref FZ]) :: Normal ('S ('S 'Z))
      argument = factorise (tensor Sum (var 'a') (var 'b'))
  unless (strengthenAt FZ applied == Nothing && strengthenAt (FS FZ) applied == Nothing &&
          substitute (FS FZ) (weaken argument) applied == Nothing &&
          substitute FZ (weaken argument) applied == Just (atom (ALocal FZ [weaken argument]))) $
    fail "Applied heads are references but cannot be replaced by a Type argument"

  unless (rename (const FZ) (weaken small) == small &&
          substitute FZ (ref FZ) (nested FZ) == Just small &&
          substitute (FS FZ) (ref FZ) (weaken small) == Just small) $
    fail "A replacement from the outer scope must cross a binder without capture"
  forM_ rules $ \rule -> do
    let Examples inputs _ = examples rule
    forM_ inputs $ \(t,_) -> forM_ (reductions t) $ \(n,_) ->
      unless (rename id n == n && strengthenAt FZ (weaken n) == Just n) $
        fail ("Reindexing changed a reachable form of " ++ show (renderTerm t))

checkSteps :: IO ()
checkSteps = do
  checkScopes
  forM_ rules checkRule
  checkAlternatives
  checkAssumptions
