{-# LANGUAGE DataKinds #-}
-- Keep each fixture small. The reduction engine under test is optimised in core.
{-# OPTIONS_GHC -O0 -Werror=incomplete-patterns #-}

-- Test each judgment where it acts. Later reductions cannot rescue
-- an incorrect factorisation, distribution or labelled step.
module Reduction (checkSteps) where

import Control.Exception (ErrorCall, evaluate, try)
import Control.Monad (forM_, unless, when)
import Data.Either (isLeft)
import qualified Data.Map.Strict as Map
import Data.List.NonEmpty (NonEmpty (..))
import qualified Data.Set as Set
import Functorium.Dual (dual)
import Checked
import qualified Functorium.Normal as Search
import Timing (timed)
import Functorium.Term
import Functorium.Universe (universe)
import qualified Functorium.Variance as V

-- Each constructor must provide both kinds of example.
data Examples
  = Canonical (Term,Term) (Term,Term)
  | Branch (NonEmpty (Term,Term)) (NonEmpty Term)

var :: Char -> Term
var n = App (Var (singletonName n)) []

bind :: String -> Term -> Term
bind ns = quantifyTerm Universal [Binder (singletonName n) Type | n <- ns]

at :: Variance -> Term -> Term
at v = quantifyTerm Universal [Binder (singletonName 'f') (Arrow v Type Type)]

examples :: Rule -> Examples
examples rule = case rule of
  -- CSL 2021, Definition 1 and Fig. 5. Empty, constant and recursive
  -- families all use the same step. Reverse only the remainder's action.
  Yoneda v ->
    let here = mapped v
        source = represented v a
        many t = allX (fun (hom v a) (fun (hom v t) fx))
        single t u = (here (represented v t), here (f u))
        constant t = single t t
        fixed V.Positive = Least
        fixed V.Negative = Greatest
        carrier = Fix (fixed v) (singletonName 'x')
        recursive t = single t (carrier t)
        field V.Positive = fx
        field V.Negative = f (fun x a)
        -- Fig. 5a/b at the root and 5d/c under an arrow input. Keep
        -- the local parameter opaque so it has no step of its own.
        close V.Positive = quantifyTerm Existential [Binder (singletonName 'b') Type]
        close V.Negative = bind "b"
        closed t = close v (g (pair b t))
        local t = here (allX (fun (bind "b" (hom v t)) fx))
        positive = fun (fun x a) (g b)
        negative = fun (fun a x) (g b)
        witness = here (f (carrier (close v positive)))
        input t = fun t c
        -- CSL Fig. 1. Two nullary alternatives give Church Bool.
        -- Two maps out of x contribute independent product factors.
        repeated V.Positive = (allX (fun x (fun x x)), choice one one)
        repeated V.Negative =
          (allX (fun (fun x a) (fun (fun x a) (fun x b))), fun (pair a a) b)
        -- Keep the other occurrences fixed and vary one field. For
        -- contravariance a second x in the same input is left negative.
        member V.Positive t = allX (fun x (fun (fun t x) x))
        member V.Negative t = allX (fun (fun x (fun t a)) (fun x b))
        valid V.Positive = (member V.Positive a, choice one a)
        valid V.Negative = (member V.Negative a, fun (fun a a) b)
        invalid V.Positive = member V.Positive (fun x a)
        invalid V.Negative = member V.Negative x
        empty = allX fx
        target = f (unit (tensorAt v))
    in Branch
      (constant a :| [constant (closed a), recursive x, recursive (pair a x),
        recursive (pair x (field v)), (local (g b), here (f (close v (g b)))),
        recursive (fun (fun x a) b), (here empty, here target), bare v,
        (local positive, witness), (input (local positive), input witness),
        repeated v, valid v, (allX (fun (fun x x) b), b),
        (at Phantom empty, at Phantom target)] ++
        [(here (many t), here (f (joinAt v a t))) | t <- [a,b]])
      (mapped (dual v) source :| [invariant source, source,
        here (mixed v), here (represented v (fun x a)),
        here (represented v (pair x (field (dual v)))),
        here (represented v (closed x)), invalid v,
        local negative, input (local negative),
        mapped (dual v) empty, invariant empty, empty])
  -- Fig. 4a. Exchange only inputs or adjacent universal binders.
  ArgumentExchange ->
    let permute u w = (fun a (fun b c), fun u (fun a w))
    in Canonical (permute b c) (permute c b)
  QuantifierExchange ->
    let exchange between = (allX (between (bind "a" (fun x a))),
                            bind "a" (between (allX (fun x a))))
    in Canonical (exchange id) (exchange f)
  VacuousQuantification ->
    let dropX t = (allX t, t)
    in Canonical (dropX (f a)) (dropX fx)
  QuantifierMovement ->
    let move t = (fun t (allX x), allX (fun t x))
    in Canonical (move a) (move x)
  -- Bruce, Di Cosmo & Longo, Theorem 2.6, axioms 5, 7, 2 and 1 for
  -- products and terminal domains. Sums use Pistone & Tranchini, Fig. 4b, rows 4–5.
  TensorUnit t ->
    let withUnit u = (tensor t a (unit u), a)
    in Canonical (withUnit t) (withUnit (dual t))
  TerminalDomain ->
    let remove t = (fun (unit t) a, a)
    in Canonical (remove Product) (remove Sum)
  Associativity t ->
    let group u = (tensor t a (tensor u b c), tensor u (tensor t a b) c)
    in Canonical (group t) (group (dual t))
  Commutativity t ->
    let swap u = (tensor t a b, tensor t b u)
    in Canonical (swap a) (swap b)
  -- Bruce, Di Cosmo & Longo, axiom 3.
  Currying ->
    let curryInputs op = (fun (op a b) c, fun a (fun b c))
    in Canonical (curryInputs pair) (curryInputs fun)
  -- Pistone & Tranchini, Fig. 4b, row 3.
  UniversalProduct ->
    let distribute op = (allX (op fx (g x)), op (allX fx) (allX (g x)))
    in Canonical (distribute pair) (distribute choice)
  -- Fig. 4b, row 4. Distinguish a zero factor from an empty domain.
  ProductAnnihilation ->
    let annihilate op = (op a zero, zero)
    in Canonical (annihilate pair) (annihilate choice)
  EmptyDomain -> Branch
    ((fun zero a, one) :| [(fun (pair b zero) a, one)])
    (fun one a :| [fun (choice a b) c, fun (f zero) a])
  -- Fig. 4b, row 6. Distribute at the product, wherever it occurs.
  Distributivity ->
    let source = pair a (choice b c)
        target = choice (pair a b) (pair a c)
        under h = (h source,h target)
    in Branch
      (under id :| [under f, under (fun x), under (\t -> fun t x),
        under (bind "a"), under (quantifyTerm Existential [Binder (singletonName 'a') Type]),
        (pair a (choice b b),choice (pair a b) (pair a b))])
      (pair a (pair b c) :| [choice b c, target, pair a (f (choice b c)),
        pair a (fun x (choice b c)), fun x (choice (pair a b) (pair x c))])
  SplitSumDomain -> Branch
    ((fun (choice a b) c, pair (fun a c) (fun b c)) :|
      [(fun (pair a (choice b c)) x, pair (fun (pair a b) x) (fun (pair a c) x))])
    (fun (pair a b) c :| [fun a (choice b c), fun (f (choice a b)) c, fun zero a])
  -- Fig. 4c, row 1. Only a reference to the recursive slot prevents removal.
  VacuousFixedPoint fp ->
    let dropX t = (Fix fp (singletonName 'x') (choice t b), choice t b)
    in Canonical (dropX a) (dropX x)
  -- Fig. 4c, row 2. Require the actual carrier at every recursive
  -- occurrence. The two binders have the same equation independently.
  FoldFixedPoint fp ->
    let fixX = Fix fp (singletonName 'x')
        layer t = choice a (pair b t)
        mu = fixX (layer x)
        twice = fixX (pair x x)
        function = fixX (fun a x)
        negative = fixX (fun x a)
        opaque = fixX (g x)
        other = Fix (dual fp) (singletonName 'x') (layer x)
    in Branch ((layer mu,mu) :|
       [(layer (layer mu),layer mu), (pair twice twice,twice),
        (f (layer mu),f mu), (bind "a" (layer mu),bind "a" mu),
        (choice c (fixX (choice c x)),fixX (choice c x)),
        (fun c (layer mu),fun c mu),
        (pair b (choice c (layer mu)),pair b (choice c mu)),
        (fun c (fun a function),fun c function)])
       (choice c (pair b mu) :|
         [layer other, pair twice a, fun negative a, g opaque, fixX x, mu])
  -- Bruce, Di Cosmo & Longo, Theorem 2.6, axioms 4 and 6.
  SplitProductResult ->
    let split op = (fun a (op b c), pair (fun a b) (fun a c))
    in Canonical (split pair) (split choice)
  TerminalResult ->
    let terminal t = (fun a (unit t), one)
    in Canonical (terminal Product) (terminal Sum)
  -- Curry, reverse SplitProductResult, then annihilate the result.
  -- One explicit map must witness every input, including duplicates.
  Absorption ->
    let neg t = fun t zero
        direct t = pair (neg a) (fun (pair t b) c)
        repeated t = pair (neg (pair a a)) (fun (pair a t) c)
        pending = pair b (choice a c)
        indirect = pair (fun a b) (pair (neg b) (fun a c))
        quantified t = pair (bind "a" (neg (f a))) (bind "ab" (fun t b))
    in Branch ((direct a,neg a) :|
         [(pair (neg a) (fun a b),neg a), (pair (neg a) (neg a),neg a),
          (repeated a,neg (pair a a)), (pair (neg a) (fun a pending),neg a),
          (quantified (f a),bind "a" (neg (f a))), (f (direct a),f (neg a))])
       (direct x :| [repeated b,indirect,quantified a,
         pair (fun a b) (fun a c),pair (neg a) a,choice (neg a) (fun a b)])
  -- Reverse Eq. (2) then use the upper schema of Fig. 3 for covariance.
  -- Reverse Eq. (1) then use the lower schema for contravariance.
  ExposeRepresentingMaps v ->
    let here = mapped v
    in Branch
      ((here shared, here (separate (joinAt v))) :|
        [(at Phantom shared, at Phantom (separate (joinAt v))),
         (here (mixed v), here (allX (fun fx (f (joinAt v a x))))),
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
    mapped V.Positive = co
    mapped V.Negative = contra
    tensorAt V.Positive = Sum
    tensorAt V.Negative = Product
    joinAt = tensor . tensorAt
    hom V.Positive t = fun t x
    hom V.Negative t = fun x t
    represented v t = allX (fun (hom v t) fx)
    mixed v = allX (fun (hom v a) (fun fx fx))
    bare V.Positive = (allX x, zero)
    bare V.Negative = (allX (fun x b), b)
    binary p q r = fun (f p) (fun (f q) (f r))
    shared = allX (binary x x x)
    separate op = bind "ab" (binary a b (op a b))
    -- Hold a fixed in (<*>) and its contravariant counterpart. An opaque
    -- g around x prevents recovery of the representing map.
    argument V.Positive = fun a
    argument V.Negative = pair a
    application v t = allX (binary (argument v t) a x)
    renameOnly = allX (fun fx fx)
    blocked t = allX (fun t (binary x x x))

targets :: Rule -> Term -> Set.Set Closed
targets rule = Set.map snd . Set.filter ((== rule) . fst) . oneStep . factorise

-- Polymorphic inputs and the universal-result movement example are
-- local judgments. Any other rejection here is a test failure.
localOnly :: Rule -> Term -> Bool
localOnly rule t = case (rule,checkSeed t) of
  (Yoneda _, Left (OutsideGrammar _ _ ArrowInput)) -> True
  (QuantifierMovement, Left (OutsideGrammar _ _ ArrowResult)) -> True
  (_, Left err) -> error ("Unexpected seed rejection: " ++ show err)
  (_, Right _) -> False

checkRule :: Rule -> IO ()
checkRule rule = case examples rule of
  Canonical yes no -> do
    -- Two of these equations can instead be a deferred choice. Their
    -- nontrivial search cases below must strictly decrease the measure.
    let status = case rule of
          UniversalProduct -> Contraction
          SplitProductResult -> Contraction
          _ -> Level
    unless (progress rule == status && uncurry sameLevel yes) $
      fail ("incorrect classification of " ++ show rule)
    let same (a,b) = factorise a == factorise b
    checkPair same yes no
  Branch admitted rejected -> do
    unless (progress rule == Contraction) (fail ("expected a contraction for " ++ show rule))
    let expect source wanted = do
          let actual
                | localOnly rule source = Set.map snd (Set.filter ((== rule) . fst) (localSteps source))
                | otherwise = targets rule source
          unless (actual == wanted) $
            fail (show rule ++ " on " ++ show (renderTerm source) ++
                  " expected " ++ show wanted ++ " but got " ++ show actual)
    forM_ admitted $ \(source,target) -> do
      expect source (Set.singleton (factorise target))
      if localOnly rule source
        then unless (isLeft (Search.reductions source)) (fail "searched a higher-rank fixture")
        else unless (measure (factorise target) < measure (factorise source) &&
                     not (Set.member (factorise source) (targets rule target))) $
          fail ("expected a one-way decrease by " ++ show rule ++ " at " ++ show (renderTerm source))
    forM_ rejected $ \source -> expect source Set.empty
  where
    sameLevel a b = factorise a == factorise b
    checkPair judge yes no = do
      unless (judge yes) (fail (show rule ++ " rejected " ++ show yes))
      when (judge no) (fail (show rule ++ " admitted " ++ show no))

-- Substitution and distribution can grow the tree. In the first case,
-- each exposed argument becomes a parameter, despite the extra binder.
checkProgress :: IO ()
checkProgress = do
  let f t = App (Var (singletonName 'f')) [t]
      x = var 'x'
      a = var 'a'
      b = var 'b'
      tied = bind "x" (fun (f x) (fun (f x) (f x)))
      free t = bind "ab" (fun (f a) (fun (f b) (f (tensor t a b))))
      costs = measure . factorise
  forM_ universe $ \v -> do
    let close = at (V.toVariance v)
        tensorFor V.Positive = Sum
        tensorFor V.Negative = Product
        Measure before _ = costs (close tied)
        Measure after _ = costs (close (free (tensorFor v)))
    unless (before == 1 && after == 0) $
      fail ("exposure failed to separate inputs for " ++ show v)
  -- The outer quantifier splits across the three surviving factors.
  let three = tensor Product a (tensor Product a a)
      copies = bind "ax" (tensor Sum three (tensor Product a x))
      result = bind "a" three
  unless (Set.member (factorise result) (targets (Yoneda V.Positive) copies) &&
          costs copies > costs result) $
    fail "a substitution can reveal more quantifiers than it removes"

-- Fig. 4c, row 2. Compute a finite image even when it contains
-- several copies of the carrier. A reversed fold witnesses unfolding.
checkFixedPoints :: IO ()
checkFixedPoints = forM_ universe $ \fp -> do
  let x = var 'x'
      a = var 'a'
      close = Fix fp (singletonName 'x')
      image t = tensor Product a (tensor Product t t)
      carrier = close (image x)
      layer = image carrier
      twice = image layer
      other = Fix (dual fp) (singletonName 'x') (image x)
      graph = reductionGraph [twice,other]
      intermediate = tensor Product a (tensor Product carrier layer)
      reached = Set.fromList (map factorise [twice,intermediate,layer,carrier,other])
      foldAt = targets (FoldFixedPoint fp)
      opaque t = App (Var (singletonName 'f')) [t]
      outer v = at v (opaque (close (opaque x)))
      inner v = at v (close (opaque x))
      under t = quantifyTerm Existential [Binder (singletonName 'a') Type] (tensor Product a t)
      scoped = close (under x)
  unless (unfold (factorise carrier) == Just (factorise layer) &&
          unfold (factorise scoped) == Just (factorise (under scoped)) &&
          all ((== Nothing) . unfold . factorise) [close x, close a, close (fun x a), close (opaque x)] &&
          foldAt (under scoped) == Set.singleton (factorise scoped) &&
          foldAt (outer Covariant) == Set.singleton (factorise (inner Covariant)) &&
          Set.null (foldAt (outer Contravariant))) $
    fail ("incorrect scope or positivity in " ++ show fp)
  unless (connected graph carrier twice && connected graph twice carrier &&
          not (connected graph carrier other) && Map.keysSet (graphEdges graph) == reached &&
          normalise twice == Set.singleton (factorise carrier) &&
          Set.null (oneStep (factorise carrier))) $
    fail ("expected finite repeated folding at " ++ show fp)

checkAlternatives :: IO ()
checkAlternatives = do
  let a = var 'a'
      b = var 'b'
      x = var 'x'
      q = bind "x"
      pair = tensor Product
      factored = pair a (tensor Sum a b)
      source = q (fun (fun factored x) x)
      expandedInput = tensor Sum (pair a a) (pair a b)
      distributed = q (fun (fun expandedInput x) x)
      split = q (fun (fun (pair a a) x) (fun (fun (pair a b) x) x))
  -- All three choices survive at the root and converge in this example.
  unless (oneStep (factorise source) == Set.fromList
           [(Yoneda V.Positive,factorise factored), (Distributivity,factorise distributed),
            (SplitSumDomain,factorise split)] &&
          normalise source == Set.singleton (factorise expandedInput)) $
    fail "Distribution, case splitting and Yoneda must all be available"
  -- Either sum can be chosen first. Distribute one occurrence at a time.
  let plus = tensor Sum
      left = plus a b
      right = plus x b
      first = plus (pair a right) (pair b right)
      second = plus (pair left x) (pair left b)
      final = plus (plus (pair a x) (pair a b)) (plus (pair b x) (pair b b))
      both = pair left right
  unless (oneStep (factorise both) == Set.fromList
           [(Distributivity,factorise t) | t <- [first,second]] &&
          normalise both == Set.singleton (factorise final)) $
    fail "Both orders must reach the same four summands"
  -- Retain both alternatives before the surrounding operation splits
  -- the product. The two results need not reduce to each other.
  let components wrap = pair (wrap a) (wrap left)
      alternatives rule wrap = oneStep (factorise (wrap factored)) == Set.fromList
        [(Distributivity,factorise (wrap expandedInput)),(rule,factorise (components wrap))]
  unless (alternatives SplitProductResult (fun x) &&
          alternatives UniversalProduct (bind "a")) $
    fail "Splitting the result must preserve the alternative of distributing first"
  let fromSum = fun left
      fromCases = pair (fun a factored) (fun b factored)
  unless (oneStep (factorise (fromSum factored)) == Set.fromList
           [(SplitSumDomain,factorise fromCases), (SplitProductResult,factorise (components fromSum)),
            (Distributivity,factorise (fromSum expandedInput))]) $
    fail "A pending product result must still allow its input to split"
  -- Removing the extra map is one choice. It must leave both
  -- reductions inside the map available at the same starting node.
  let witness = fun x (unit Sum)
      alongside t = pair witness (fun x t)
  unless (oneStep (factorise (alongside factored)) == Set.fromList
           [(Absorption,factorise witness),
            (Distributivity,factorise (alongside expandedInput)),
            (SplitProductResult,factorise (pair witness (components (fun x))))]) $
    fail "Absorption must compete with splitting and distribution"
  -- The same target can have two different justifications.
  let constant = q (fun x b)
      target = factorise b
  unless (oneStep (factorise constant) == Set.fromList [(Yoneda V.Positive,target),(Yoneda V.Negative,target)] &&
          reductions constant == [(factorise constant,Set.singleton target),(target,Set.empty)]) $
    fail "Keep both rule labels but visit the target once"
  -- Contracting first preserves the factored family under μ until the
  -- next step. Distributing there reaches the same carrier as splitting first.
  let least = Fix Least (singletonName 'x')
      f t = App (Var (singletonName 'f')) [t]
      family = pair x (tensor Sum a b)
      expanded = tensor Sum (pair x a) (pair x b)
      recursive = at Covariant (q (fun (fun family x) (f x)))
      carrier t = factorise (at Covariant (f (least t)))
  unless (Set.member (Yoneda V.Positive,carrier family) (oneStep (factorise recursive)) &&
          oneStep (carrier family) == Set.singleton (Distributivity,carrier expanded) &&
          normalise recursive == Set.singleton (carrier expanded)) $
    fail "Distribution must also reach the family inside a fixed point"

-- Definition 2.1 and Fig. 13a. Write the target independently in named
-- syntax, with free parameters and a result binder outside the witness.
checkEncodings :: IO ()
checkEncodings = do
  let x = var 'x'
      r = var 'r'
      a = var 'a'
      allX = bind "x"
      allR = bind "r"
      hide ns = quantifyTerm Existential [Binder (singletonName n) Type | n <- ns]
      hideX = hide "x"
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
  -- CSL Def. 1 binds the whole local family under a single result.
  -- Its order is immaterial even when the body's two slots differ.
  let witnesses result ns t =
        let out = var result
        in bind [result] (fun (bind ns (fun t out)) out)
      body = fun x a
      group = hide "xa" body
      single = witnesses 'r' "xa" body
      dualSource = allR (fun (bind "xa" (fun r body)) (fun r (var 'b')))
      dualTarget = fun (bind "ax" body) (var 'b')
      reaches v t u = Set.member (Yoneda v,factorise u) (localSteps t)
  unless (reaches V.Positive single group &&
          reaches V.Negative dualSource dualTarget &&
          factorise group == factorise (hide "ax" body)) $
    fail "The order of local witnesses changed the Yoneda target"
  check group single
  check (bind "r" (hide "ax" (pair r body)))
        (bind "r" (witnesses 's' "ax" (pair r body)))
  -- A witness may disappear only when its slot is unused.
  unless (factorise (hideX a) == factorise a && factorise (hideX body) /= factorise body &&
          reaches V.Positive (witnesses 'r' "x" a) (hideX a)) $
    fail "Only unused local witnesses may disappear"
  forM_ universe $ \fp -> do
    let source = fixX fp family
    check source (expected fp family)
    check (bind "a" source) (bind "a" (expected fp family))
    -- The existential here binds a different slot from the recursive x.
    let hideA = hide "a"
        field = pair x a
    check (fixX fp (hideA field)) (expected fp (allR (fun (bind "a" (fun field r)) r)))
    unless (factorise (fixX fp hidden) == factorise hidden) $
      fail "The existential shadows x, leaving the fixed point vacuous"
    when (encode source == factorise (expected (dual fp) family)) $
      fail ("Confused the two fixed points at " ++ show fp)
  -- Existential witnesses must be shared and stay on their side of ∀.
  let same t u = factorise t == factorise u
  when (same (hideX (pair x x)) (pair (hideX x) (hideX x)) ||
        same (bind "a" hidden) (hideX (bind "a" (pair x a))) ||
        same (hideX (bind "a" body)) (bind "a" (hideX body)) ||
        same (fun a (hideX x)) (hideX (fun a x))) $
    fail "A universal structural law crossed an existential binder"

-- Steffen, Table 5.2, applied to the two Yoneda premises. Change
-- only the declared actions of f and g in the remainder f (g x).
checkComposition :: IO ()
checkComposition = do
  let unary n w = Binder (singletonName n) (Arrow w Type Type)
      apply n t = App (Var (singletonName n)) [t]
      body = apply 'f' . apply 'g'
      x = var 'x'
      a = var 'a'
      hom V.Positive = fun a x
      hom V.Negative = fun x a
  forM_ V.variances $ \f -> forM_ V.variances $ \g ->
    forM_ universe $ \v -> do
      let close = quantifyTerm Universal [unary 'f' f,unary 'g' g]
          source = close (bind "x" (fun (hom v) (body x)))
          actual = targets (Yoneda v) source
          expected | V.index (V.after f g) v = Set.singleton (factorise (close (body a)))
                   | otherwise = Set.empty
      unless (actual == expected) $
        fail ("Incorrect Yoneda step for f (g x) at " ++ show (f,g,v))

-- A binder introduces a fresh slot. Outer contractions may substitute
-- through it, and a redex in its body remains independently accessible.
checkNested :: IO ()
checkNested = do
  let x = var 'x'
      a = var 'a'
      y = var 'y'
      represented V.Positive t = bind "x" (fun (fun a x) t)
      represented V.Negative t = bind "x" (fun (fun x a) t)
      use V.Positive t = t
      use V.Negative t = fun t a
      step v t = Set.map snd (Set.filter ((== Yoneda v) . fst) (localSteps t))
      check close = do
        let nested = close . tensor Sum y
        unless (Set.null (oneStep (factorise (close y)))) $
          fail ("Unexpected contraction of " ++ show (renderTerm (close y)))
        forM_ universe $ \v -> do
          let target = Set.singleton (factorise (nested (use v a)))
          unless (step v (represented v (nested (use v x))) == target &&
                  step v (nested (represented v (use v x))) == target &&
                  Set.null (step v (represented v (nested (use (dual v) x))))) $
            fail ("Incorrect " ++ show v ++ " reduction under " ++ show (renderTerm (close y)))
  check (quantifyTerm Existential [Binder (singletonName 'y') Type])
  forM_ universe $ \fp -> do
    let fixY = Fix fp (singletonName 'y')
    check fixY
    -- Fig. 4c, row 1. Recheck vacuity when substitution or an inner
    -- contraction erases the last recursive reference.
    let zero = factorise (unit Sum)
        slot i = Normal [Power (Normal []) (ALocal i [])]
        family = Normal [Power (Normal []) (AFix fp
                   (Normal [Power (Normal []) (ALocal FZ []),
                            Power (Normal []) (ALocal (FS FZ) [])]))]
        useY = fixY (bind "x" (fun (fun y x) a))
    unless (factorise (bind "x" (fixY x)) == factorise (bind "x" x) &&
            step V.Positive useY == Set.singleton (factorise a) &&
            substitute FZ zero family == Just zero &&
            substitute FZ (factorise (unit Product)) family ==
              Just (Normal [Power (Normal []) (AFix fp (slot FZ))])) $
      fail ("Incorrect fixed-point scope after rebuilding " ++ show fp)
    -- A phantom outer argument supplies either action on x. The
    -- recursive variable y still needs its own positive path.
    let f body = App (Var (singletonName 'f')) [fixY body]
    forM_ universe $ \v -> do
      unless (Set.null (step v (represented v (fixY (fun y (use v x)))))) $
        fail ("Assumed covariance through a negative recursive body at " ++ show fp)
      let underF t = at Phantom (represented v (f (fun t x)))
          expected = at Phantom (f (fun (fun y a) a))
      unless (step v (underF (fun y a)) == Set.singleton (factorise expected) &&
              Set.null (step v (underF y))) $
        fail ("Lost recursive polarity under a phantom at " ++ show (fp,v))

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
      quant = atom . AQuant Universal Type []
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
  forM_ universe $ \fp -> do
    let nestedPair t = atom (AFix fp (atom (AQuant Existential Type []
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
          Branch admitted _ -> fmap fst admitted
    let forms t
          | localOnly rule t = factorise t : map snd (Set.toList (localSteps t))
          | otherwise = map fst (reductions t)
    forM_ inputs $ \t -> forM_ (forms t) $ \n ->
      unless (rename id n == n && strengthenAt FZ (weaken n) == Just n) $
        fail ("Reindexing changed a reachable form of " ++ show (renderTerm t))

checkSteps :: IO ()
checkSteps = do
  timed "Reduction.checkScopes" checkScopes
  timed "Reduction.checkProgress" checkProgress
  timed "Reduction.checkFixedPoints" checkFixedPoints
  timed "Reduction.checkEncodings" checkEncodings
  timed "Reduction.checkNested" checkNested
  timed "Reduction.checkComposition" checkComposition
  forM_ rules $ \rule -> timed (show rule) (checkRule rule)
  timed "Reduction.checkAlternatives" checkAlternatives
  timed "Reduction.checkAssumptions" checkAssumptions
