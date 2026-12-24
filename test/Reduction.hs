{-# LANGUAGE DataKinds #-}
{-# OPTIONS_GHC -Werror=incomplete-patterns #-}

-- Test each judgment where it acts. Later reductions cannot rescue
-- an incorrect factorisation, distribution or labelled step.
module Reduction (checkSteps) where

import Control.Exception (ErrorCall, evaluate, try)
import Control.Monad (forM_, unless, when)
import Data.Either (isLeft)
import Data.List (sort)
import Data.List.NonEmpty (NonEmpty (..))
import qualified Data.Set as Set
import Functorium.Dual (dual)
import Functorium.Normal
import Functorium.Term
import qualified Functorium.Variance as V

-- Each constructor must provide both kinds of example.
data Examples
  = Canonical (Term,Term) (Term,Term)
  | Cases (Term,[Term]) Term
  | Branch (NonEmpty (Term,Term)) (NonEmpty Term)

var :: Char -> Term
var n = App (Var (singletonName n)) []

bind :: String -> Term -> Term
bind ns = Quant Universal [Binder (singletonName n) Type | n <- ns]

at :: Variance -> Term -> Term
at v = Quant Universal [Binder (singletonName 'f') (Arrow v Type Type)]

examples :: Rule -> Examples
examples rule = case rule of
  -- Pistone & Tranchini, extended §2, Eqs. (1)–(2) and Fig. 3.
  Yoneda v ->
    let here = mapped v
        source = represented v a
        many t = allX (fun (hom v a) (fun (hom v t) fx))
        single t = (here (represented v t), here (f t))
    in Branch
      (single a :| [single (closedOverB v a)] ++
        [(here (many t), here (f (joinAt v a t))) | t <- [a,b]])
      (mapped (dual v) source :| [invariant source, source,
        here (mixed v), here (represented v (hom (dual v) a)),
        here (represented v (closedOverB v x))])
  -- Eq. (3) and Fig. 3. The field restriction belongs to this recogniser.
  LeastFixedPoint -> Branch
    ((co (algebraInput x), co (f (least x))) :|
      [(co (algebraInput (pair a x)), co (f (least (pair a x)))),
       (allX (fun (fun x x) x), least x)])
    (contra (algebraInput x) :|
      [co (algebraInput a), co (algebraInput (pair x fx)),
       co (algebraInput (pair x (fun x a))), allX (fun (fun x x) a)])
  -- Fig. 3 at zero inputs, using the tensor units of Fig. 4b.
  EmptyFamily v ->
    let here = mapped v
        source = allX fx
        target = f (unit (tensorAt v))
    in Branch
      ((here source, here target) :| [bare v, (at Phantom source, at Phantom target)])
      (mapped (dual v) source :| [invariant source, source, here (represented v a)])
  -- Fig. 4a. Exchange only inputs or adjacent universal binders.
  Structural ArgumentExchange ->
    let permute u w = (fun a (fun b c), fun u (fun a w))
    in Canonical (permute b c) (permute c b)
  Structural QuantifierExchange ->
    let exchange between = (allX (between (bind "a" (fun x a))),
                            bind "a" (between (allX (fun x a))))
    in Canonical (exchange id) (exchange f)
  Structural VacuousQuantification ->
    let dropX t = (allX t, t)
    in Canonical (dropX (f a)) (dropX fx)
  Structural QuantifierMovement ->
    let move t = (fun t (allX x), allX (fun t x))
    in Canonical (move a) (move x)
  -- Fig. 4b, rows 1–2 and 4–5. Check both tensors with multiplicity.
  Structural (TensorUnit t) ->
    let withUnit u = (tensor t a (unit u), a)
    in Canonical (withUnit t) (withUnit (dual t))
  Structural TerminalDomain ->
    let remove t = (fun (unit t) a, a)
    in Canonical (remove Product) (remove Sum)
  Structural (Associativity t) ->
    let group u = (tensor t a (tensor u b c), tensor u (tensor t a b) c)
    in Canonical (group t) (group (dual t))
  Structural (Commutativity t) ->
    let swap u = (tensor t a b, tensor t b u)
    in Canonical (swap a) (swap b)
  -- Fig. 4b, row 3. Both laws require a product.
  Structural Currying ->
    let curryInputs op = (fun (op a b) c, fun a (fun b c))
    in Canonical (curryInputs pair) (curryInputs fun)
  Structural UniversalProduct ->
    let distribute op = (allX (op fx (g x)), op (allX fx) (allX (g x)))
    in Canonical (distribute pair) (distribute choice)
  -- Fig. 4b, row 4. Distinguish a zero factor from an empty domain.
  Structural ProductAnnihilation ->
    let annihilate op = (op a zero, zero)
    in Canonical (annihilate pair) (annihilate choice)
  Structural EmptyDomain -> Branch
    ((fun zero a, one) :| [(fun (pair b zero) a, one)])
    (fun one a :| [fun (choice a b) c, fun (f zero) a])
  -- Fig. 4b, row 6. Inspect the distributed domain before splitting arrows.
  Structural Distributivity ->
    Cases (pair a (choice b c), [pair a b,pair a c]) (pair a (pair b c))
  Structural SplitSumDomain -> Branch
    ((fun (choice a b) c, pair (fun a c) (fun b c)) :|
      [(fun (pair a (choice b c)) x, pair (fun (pair a b) x) (fun (pair a c) x))])
    (fun (pair a b) c :| [fun a (choice b c), fun (f (choice a b)) c, fun zero a])
  -- Bruce, Di Cosmo & Longo, Theorem 2.6, axioms 4 and 6.
  Structural SplitProductResult ->
    let split op = (fun a (op b c), pair (fun a b) (fun a c))
    in Canonical (split pair) (split choice)
  Structural TerminalResult ->
    let terminal t = (fun a (unit t), one)
    in Canonical (terminal Product) (terminal Sum)
  -- Curry, use SplitProductResult backwards, then product annihilation.
  -- The extra map needs the entire input.
  Derived Absorption ->
    let absorb t = (pair (fun a zero) (fun (pair t b) c), fun a zero)
    in Canonical (absorb a) (absorb x)
  -- Reverse Eq. (2) then use the upper schema of Fig. 3 for covariance.
  -- Reverse Eq. (1) then use the lower schema for contravariance.
  Derived (ExposeRepresentingMaps v) ->
    let here = mapped v
    in Branch
      ((here shared, here (separate (joinAt v))) :|
        [(here (mixed v), here (allX (fun fx (f (joinAt v a x))))),
         (here (application v x), here (allX (binary x a (argument (dual v) x))))])
      (mapped (dual v) shared :|
        [invariant shared, here renameOnly, here (blocked (g x)), here (application v (g x))])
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
    -- Fig. 3 with the local parameter already closed. Only the second
    -- case moves its binder across the hom during factorisation.
    closedOverB V.Covariant t =
      Quant Existential [Binder (singletonName 'b') Type] (g (pair b t))
    closedOverB V.Contravariant t = bind "b" (g (pair b t))
    represented v t = allX (fun (hom v t) fx)
    mixed v = allX (fun (hom v a) (fun fx fx))
    bare V.Covariant = (allX x, zero)
    bare V.Contravariant = (allX (fun x b), b)
    binary p q r = fun (f p) (fun (f q) (f r))
    shared = allX (binary x x x)
    separate op = bind "ab" (binary a b (op a b))
    -- Hold a fixed in (<*>) and its contravariant counterpart. An opaque
    -- g around x prevents recovery of the representing map.
    argument V.Covariant = fun a
    argument V.Contravariant = pair a
    application v t = allX (binary (argument v t) a x)
    renameOnly = allX (fun fx fx)
    blocked t = allX (fun t (binary x x x))
    algebraInput t = allX (fun (fun t x) fx)
    least = Fix Least (singletonName 'x')

checkRule :: Rule -> IO ()
checkRule rule = case examples rule of
  Canonical yes no -> do
    let same (a,b) = factorise a == factorise b
    checkPair same yes no
  Cases (t,expected) unchanged -> do
    unless (sort (domainCases (factorise t)) == sort (map factorise expected)) $
      fail (show rule ++ " failed to distribute " ++ show t)
    unless (domainCases (factorise unchanged) == [factorise unchanged]) $
      fail (show rule ++ " distributed " ++ show unchanged)
  Branch admitted rejected -> do
    let expect source wanted = do
          let actual = Set.map snd (Set.filter ((== rule) . fst) (oneStep (factorise source)))
          unless (actual == wanted) $
            fail (show rule ++ " on " ++ show (renderTerm source) ++
                  " expected " ++ show wanted ++ " but got " ++ show actual)
    forM_ admitted $ \(source,target) -> expect source (Set.singleton (factorise target))
    forM_ rejected $ \source -> expect source Set.empty
  where
    checkPair judge yes no = do
      unless (judge yes) (fail (show rule ++ " rejected " ++ show yes))
      when (judge no) (fail (show rule ++ " admitted " ++ show no))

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
           [(Yoneda V.Covariant,factorise factored), (Structural SplitSumDomain,factorise split)]) $
    fail "A case split must not suppress the competing Yoneda contraction"
  -- The same target can have two different justifications.
  let constant = q (fun x b)
      target = factorise b
  unless (oneStep (factorise constant) == Set.fromList [(Yoneda V.Covariant,target),(EmptyFamily V.Contravariant,target)] &&
          reductions constant == [(factorise constant,Set.singleton target),(target,Set.empty)]) $
    fail "Keep both rule labels but visit the target once"
  -- Contracting before splitting preserves the factored family under μ.
  -- Splitting first builds the sum of the two recursive domains instead.
  let least = Fix Least (singletonName 'x')
      f t = App (Var (singletonName 'f')) [t]
      family = pair x (tensor Sum a b)
      expanded = tensor Sum (pair x a) (pair x b)
      recursive = at Covariant (q (fun (fun family x) (f x)))
      carrier t = factorise (at Covariant (f (least t)))
  unless (normalise recursive == Set.fromList (map carrier [family,expanded])) $
    fail "Both factored and distributed initial algebras should be reachable"

-- Definition 2.1 and Fig. 13a. Write the target independently in named
-- syntax, with free parameters and a result binder outside the witness.
checkEncodings :: IO ()
checkEncodings = do
  let x = var 'x'
      r = var 'r'
      a = var 'a'
      allX = bind "x"
      allR = bind "r"
      hideX = Quant Existential [Binder (singletonName 'x') Type]
      fixX fp = Fix fp (singletonName 'x')
      pair = tensor Product
      family = tensor Sum x a
      expected Least t = allX (fun (fun t x) x)
      expected Greatest t = allR (fun (allX (fun x (fun (fun x t) r))) r)
      hidden = hideX (pair x a)
      consumer = allR (fun (allX (fun (pair x a) r)) r)
      encode = churchEncode . factorise
      check source target =
        unless (encode source == factorise target && encode target == factorise target) $
          fail ("Unexpected binder translation for " ++ show (renderTerm source))
  check hidden consumer
  check (bind "a" hidden) (bind "a" consumer)
  forM_ [minBound .. maxBound] $ \fp -> do
    let source = fixX fp family
    check source (expected fp family)
    check (bind "a" source) (bind "a" (expected fp family))
    check (fixX fp hidden) (expected fp consumer)
    when (encode source == factorise (expected (dual fp) family)) $
      fail ("Confused the two fixed points at " ++ show fp)
  -- Existential witnesses must be shared and stay on their side of ∀.
  let same t u = factorise t == factorise u
  when (same (hideX (pair x x)) (pair (hideX x) (hideX x)) ||
        same (bind "a" hidden) (hideX (bind "a" (pair x a))) ||
        same (fun a (hideX x)) (hideX (fun a x))) $
    fail "A universal structural law crossed an existential binder"

-- A binder introduces a fresh slot. Outer contractions may substitute
-- through it, and a redex in its body remains independently accessible.
checkNested :: IO ()
checkNested = do
  let x = var 'x'
      a = var 'a'
      y = var 'y'
      represented V.Covariant t = bind "x" (fun (fun a x) t)
      represented V.Contravariant t = bind "x" (fun (fun x a) t)
      use V.Covariant t = t
      use V.Contravariant t = fun t a
      step v t = Set.map snd (Set.filter ((== Yoneda v) . fst) (oneStep (factorise t)))
      check close = do
        let nested = close . tensor Sum y
        unless (Set.null (oneStep (factorise (close y)))) $
          fail ("Unexpected contraction of " ++ show (renderTerm (close y)))
        forM_ [minBound .. maxBound] $ \v -> do
          let target = Set.singleton (factorise (nested (use v a)))
          unless (step v (represented v (nested (use v x))) == target &&
                  step v (nested (represented v (use v x))) == target &&
                  Set.null (step v (represented v (nested (use (dual v) x))))) $
            fail ("Incorrect " ++ show v ++ " reduction under " ++ show (renderTerm (close y)))
  check (Quant Existential [Binder (singletonName 'y') Type])
  forM_ [minBound .. maxBound] $ \fp -> do
    let fixY = Fix fp (singletonName 'y')
    check fixY
    forM_ [minBound .. maxBound] $ \v ->
      unless (Set.null (step v (represented v (fixY (fun y (use v x)))))) $
        fail ("Assumed covariance through a negative recursive body at " ++ show fp)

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

-- De Bruijn §§4–6. Indices are relative to the nearest binder. Keep these expectations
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
  -- Under a fixed point and an existential the outer slot is two steps
  -- past the witness. A replacement must cross both untouched.
  forM_ [minBound .. maxBound] $ \fp -> do
    let nestedPair t = atom (AFix fp (atom (AQuant Existential Type
                         (atom (ASum [ref FZ,ref (FS FZ),t])))))
        sourcePair = nestedPair (ref (FS (FS FZ))) :: Normal ('S 'Z)
        outer = atom (AApp (Var (singletonName 'a')) [])
    unless (strengthenAt FZ sourcePair == Nothing &&
            strengthenAt FZ (weaken sourcePair) == Just sourcePair &&
            substitute FZ (ref FZ) (nestedPair (ref (FS (FS FZ)))) == Just sourcePair &&
            substitute FZ outer sourcePair == Just (nestedPair (weaken (weaken outer)))) $
      fail ("Reindexing captured an outer slot under " ++ show fp)
  forM_ rules $ \rule -> do
    let inputs = case examples rule of
          Canonical (t,_) _ -> t :| []
          Cases (t,_) _ -> t :| []
          Branch admitted _ -> fmap fst admitted
    forM_ inputs $ \t -> forM_ (reductions t) $ \(n,_) ->
      unless (rename id n == n && strengthenAt FZ (weaken n) == Just n) $
        fail ("Reindexing changed a reachable form of " ++ show (renderTerm t))

checkSteps :: IO ()
checkSteps = do
  checkScopes
  checkEncodings
  checkNested
  forM_ rules checkRule
  checkAlternatives
  checkAssumptions
