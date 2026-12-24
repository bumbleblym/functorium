{-# LANGUAGE DataKinds #-}
{-# OPTIONS_GHC -Werror=incomplete-patterns #-}

-- Test each judgment where it acts. Later reductions cannot rescue
-- an incorrect factorisation, distribution or labelled step.
module Reduction (checkSteps) where

import Control.Exception (ErrorCall, evaluate, try)
import Control.Monad (forM_, unless, when)
import Data.Either (isLeft)
import Data.List.NonEmpty (NonEmpty (..))
import qualified Data.Set as Set
import Functorium.Dual (dual)
import Functorium.Normal
import Functorium.Term
import qualified Functorium.Variance as V

-- Each constructor must provide both kinds of example.
data Examples
  = Canonical (Term,Term) (Term,Term)
  | Branch (NonEmpty (Term,Term)) (NonEmpty Term)

var :: Char -> Term
var n = App (Var (singletonName n)) []

bind :: String -> Term -> Term
bind ns = Quant Universal [Binder (singletonName n) Type | n <- ns]

at :: Variance -> Term -> Term
at v = Quant Universal [Binder (singletonName 'f') (Arrow v Type Type)]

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
        fixed V.Covariant = Least
        fixed V.Contravariant = Greatest
        carrier = Fix (fixed v) (singletonName 'x')
        recursive t = single t (carrier t)
        field V.Covariant = fx
        field V.Contravariant = f (fun x a)
        -- Fig. 5a/b at the root and 5d/c under an arrow input. Keep
        -- the local parameter opaque so it has no step of its own.
        close V.Covariant = Quant Existential [Binder (singletonName 'b') Type]
        close V.Contravariant = bind "b"
        closed t = close v (g (pair b t))
        local t = here (allX (fun (bind "b" (hom v t)) fx))
        positive = fun (fun x a) (g b)
        negative = fun (fun a x) (g b)
        witness = here (f (carrier (close v positive)))
        input t = fun t c
        -- CSL Fig. 1. Two nullary alternatives give Church Bool.
        -- Two maps out of x contribute independent product factors.
        repeated V.Covariant = (allX (fun x (fun x x)), choice one one)
        repeated V.Contravariant =
          (allX (fun (fun x a) (fun (fun x a) (fun x b))), fun (pair a a) b)
        -- Keep the other occurrences fixed and vary one field. For
        -- contravariance a second x in the same input is left negative.
        member V.Covariant t = allX (fun x (fun (fun t x) x))
        member V.Contravariant t = allX (fun (fun x (fun t a)) (fun x b))
        valid V.Covariant = (member V.Covariant a, choice one a)
        valid V.Contravariant = (member V.Contravariant a, fun (fun a a) b)
        invalid V.Covariant = member V.Covariant (fun x a)
        invalid V.Contravariant = member V.Contravariant x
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
        under (bind "a"), under (Quant Existential [Binder (singletonName 'a') Type]),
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
  -- Bruce, Di Cosmo & Longo, Theorem 2.6, axioms 4 and 6.
  SplitProductResult ->
    let split op = (fun a (op b c), pair (fun a b) (fun a c))
    in Canonical (split pair) (split choice)
  TerminalResult ->
    let terminal t = (fun a (unit t), one)
    in Canonical (terminal Product) (terminal Sum)
  -- Fiore, Di Cosmo & Balat (2006), Lemma 2.5. The second premise
  -- need not be a simple swap. Here (x × u) × w ≅ u × (x × w).
  WilkieGurevic ->
    let z = var 'z'
        y = var 'y'
        u = var 'u'
        w = var 'w'
        block s t i j = fun j (choice (fun i s) (fun i t))
        exchange s t p r i j k l =
          (pair (block s t i j) (block p r k l),pair (block s t k l) (block p r i j))
        general r l = exchange x (pair x z) y (pair y r) u (pair l w) (pair x u) w
        martin = exchange x x y y u w w u
        pending = pair x (choice x y)
        deferred = exchange pending pending y y u w w u
        inside h (s,t) = (h s,h t)
        hidden = Quant Existential [Binder (singletonName 'x') Type]
        power t n = foldr pair one (replicate n t)
        series n t r = foldr1 choice [pair (power t (n-1-i)) (power r i) | i <- [0..n-1]]
        -- Eqs. (6), (8) and (9). The premise is polynomial equality
        -- after distribution, so syntactic identity would be insufficient.
        family n t i j = exchange (choice t x) (series n t x)
          (choice (power t n) (power x n)) (series n (pair t t) (pair x x)) i j j i
        wilkie = family 3 one x y
        bothSides (s,t) = [s,t]
    in Branch (general z x :| [martin,inside f martin,inside hidden martin,
                               deferred,wilkie,family 3 one x (fun x (choice one one)),
                               family 3 y u w,family 5 y u w])
         (snd martin :| concatMap bothSides [general u x,general z y])
  -- Fiore, Di Cosmo & Balat (2006), Prop. 2.7 and Cor. 2.8.
  -- Boolean equivalence applies to negations, not arbitrary types.
  NegatedType ->
    let neg t = fun t zero
    in Branch ((neg (neg (neg a)),neg a) :|
         [(neg (fun a b),pair (neg (neg a)) (neg b)),
          (neg (choice a b),pair (neg a) (neg b))])
       (neg (neg a) :| [pair a a,choice (neg a) (neg a)])
  EmptyType ->
    let contradiction t = pair a (fun t zero)
        indirect t = pair a (pair (fun a b) (fun t zero))
    in Branch ((contradiction a,zero) :| [(indirect b,zero),(fun (fun a a) zero,zero)])
       (contradiction b :| [indirect c, fun (fun a b) zero])
  -- A map is determined when its input cannot coexist with
  -- these hypotheses. The second case needs both hypotheses together.
  Absorption ->
    let direct t = pair (fun a zero) (fun (pair t b) c)
        context t = pair (fun a b) (fun t zero)
        indirect t = pair (context t) (fun a c)
    in Branch ((direct a,fun a zero) :| [(indirect b,context b)])
       (direct x :| [indirect x])
  -- Reverse Eq. (2) then use the upper schema of Fig. 3 for covariance.
  -- Reverse Eq. (1) then use the lower schema for contravariance.
  ExposeRepresentingMaps v ->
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

checkRule :: Rule -> IO ()
checkRule rule = case examples rule of
  Canonical yes no -> do
    let same (a,b) = factorise a == factorise b
    checkPair same yes no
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
      expandedInput = tensor Sum (pair a a) (pair a b)
      distributed = q (fun (fun expandedInput x) x)
      split = q (fun (fun (pair a a) x) (fun (fun (pair a b) x) x))
  -- All three choices survive at the root and converge in this example.
  unless (oneStep (factorise source) == Set.fromList
           [(Yoneda V.Covariant,factorise factored), (Distributivity,factorise distributed),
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
  let alternatives rule wrap =
        let separate = pair (wrap a) (wrap (plus a b))
        in oneStep (factorise (wrap factored)) == Set.fromList
             [(Distributivity,factorise (wrap expandedInput)),(rule,factorise separate)]
  unless (alternatives SplitProductResult (fun x) &&
          alternatives UniversalProduct (bind "a")) $
    fail "Splitting the result must preserve the alternative of distributing first"
  let fromSum = fun left
      fromCases = pair (fun a factored) (fun b factored)
      toComponents = pair (fromSum a) (fromSum left)
  unless (oneStep (factorise (fromSum factored)) == Set.fromList
           [(SplitSumDomain,factorise fromCases), (SplitProductResult,factorise toComponents),
            (Distributivity,factorise (fromSum expandedInput))]) $
    fail "A pending product result must still allow its input to split"
  -- The same target can have two different justifications.
  let constant = q (fun x b)
      target = factorise b
  unless (oneStep (factorise constant) == Set.fromList [(Yoneda V.Covariant,target),(Yoneda V.Contravariant,target)] &&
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
  unless (Set.member (Yoneda V.Covariant,carrier family) (oneStep (factorise recursive)) &&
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
      hide ns = Quant Existential [Binder (singletonName n) Type | n <- ns]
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
      reaches v t u = Set.member (Yoneda v,factorise u) (oneStep (factorise t))
  unless (reaches V.Covariant single group &&
          reaches V.Contravariant dualSource dualTarget &&
          factorise group == factorise (hide "ax" body)) $
    fail "The order of local witnesses changed the Yoneda target"
  check group single
  check (bind "r" (hide "ax" (pair r body)))
        (bind "r" (witnesses 's' "ax" (pair r body)))
  -- A witness may disappear only when its slot is unused.
  unless (factorise (hideX a) == factorise a && factorise (hideX body) /= factorise body &&
          matches (witnesses 'r' "x" a) (hideX a)) $
    fail "Only unused local witnesses may disappear"
  forM_ [minBound .. maxBound] $ \fp -> do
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
    -- Fig. 4c, row 1. Recheck vacuity when substitution or an inner
    -- contraction erases the last recursive reference.
    let zero = factorise (unit Sum)
        slot i = Normal [Power (Normal []) (ALocal i [])]
        family = Normal [Power (Normal []) (AFix fp
                   (Normal [Power (Normal []) (ALocal FZ []),
                            Power (Normal []) (ALocal (FS FZ) [])]))]
        useY = fixY (bind "x" (fun (fun y x) a))
    unless (factorise (bind "x" (fixY x)) == factorise (bind "x" x) &&
            step V.Covariant useY == Set.singleton (factorise a) &&
            substitute FZ zero family == Just zero &&
            substitute FZ (factorise (unit Product)) family ==
              Just (Normal [Power (Normal []) (AFix fp (slot FZ))])) $
      fail ("Incorrect fixed-point scope after rebuilding " ++ show fp)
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
