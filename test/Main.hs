{-# LANGUAGE OverloadedStrings #-}
-- Run the assertions once per suite. Avoid specialising the many independent fixtures.
{-# OPTIONS_GHC -O0 -fno-ignore-interface-pragmas #-}

module Main (main) where

import Control.Monad (forM_)
import Data.Aeson (eitherDecode, encode, fromJSON, toJSON, Result (..))
import qualified Data.Aeson as JSON
import qualified Data.Aeson.Key as Key
import qualified Data.Aeson.KeyMap as KeyMap
import Data.Either (isLeft)
import Data.Function (on)
import qualified Data.Text as Text
import Data.List (nub, permutations, sort, sortOn)
import qualified Data.List.NonEmpty as NE
import Data.List.NonEmpty (NonEmpty (..))
import qualified Data.Map.Strict as Map
import qualified Duality
import qualified Finite
import qualified Kinds
import qualified Reduction
import qualified Printer
import qualified Signatures
import qualified Functorium as F
import Functorium hiding (catalogue, Operational, Contravariant, left, right)
import qualified Data.Set as Set
import Functorium.Evidence (Provision (..), provisions)
import qualified Functorium.Atlas as Atlas
import qualified Functorium.Atlas.Types as AT
import qualified Functorium.Model as M
import qualified Functorium.Findings as Research
import qualified Functorium.Research as R
import qualified Functorium.Parallel as P
import qualified Functorium.Hierarchy as H
import Checked hiding (Witness)
import qualified Functorium.Normal as Search
import Timing (timed)
import Functorium.Operations
import Functorium.Ty hiding (Invariant, Contravariant, Class, ClassId)
import qualified Functorium.Ty as T
import Functorium.Universe (universe,localIds)
import qualified Functorium.Edges as E
import qualified Functorium.Guide as Guide
import qualified Functorium.Constructions as C
import Data.Functor.Contravariant (Predicate (..))
import Control.Applicative ((<|>))
import Data.Void (absurd)
import Laws (check, checkCase, checkAll, checkControls, roundTrip)

checkBinders :: IO ()
checkBinders = forM_ binaryOperations $ \op -> do
  let Operation (Side c _) (Side d _) = op
      Operational _ v _ _ = toOperational op
      f = Binder (singletonName 'f') (T.Arrow (toVariance v) Type Type)
      a = Binder (singletonName 'a') Type
      b = Binder (singletonName 'b') Type
  checkCase ("variance follows both orientations for " ++ show op) $
    toVariance v == (if c == d then T.Covariant else T.Contravariant)
  checkCase ("both signatures bind f at the coordinate variance for " ++ show op) $
    fst (splitUniversal (unitTy op)) == [f] && fst (splitUniversal (operationTy op)) == [f,a,b]
  checkCase ("closed binary signature for " ++ show op) $
    kindOf [] (operationTy op) == Right Type &&
    renderTy (operationTy op) == "forall f a b. " <> signature op
  checkCase ("closed unit signature for " ++ show op) $
    kindOf [] (unitTy op) == Right Type

var :: Char -> Head
var = Var . singletonName

aTy, bTy :: Ty
aTy = App (var 'a') []
bTy = App (var 'b') []

fTy :: Ty -> Ty
fTy x = App (var 'f') [x]

checkBindingSyntax :: IO ()
checkBindingSyntax = do
  let boundName = singletonName 'a'
      a = Binder boundName Type
      scope tag close =
        check "binder scope extends right and groups in an application or arrow input" $
          renderTy (fun (close aTy) (close aTy)) == "(" <> tag <> ") -> " <> tag &&
          renderTy (fTy (close aTy)) == "f (" <> tag <> ")"
  forM_ [(Universal,"forall a. a"),(Existential,"exists a. a")] $ \(q,tag) ->
    scope tag (quantifyTy q [a])
  forM_ [(Least,"μ a. a"),(Greatest,"ν a. a")] $ \(fp,tag) ->
    scope tag (Fix fp boundName)
  let hidden = quantifyTy Existential [a] aTy
  check "only outer universals are implicit in a signature" $
    splitUniversal hidden == ([],hidden) &&
    splitUniversal (quantifyTy Universal [a] hidden) == ([a],hidden)

checkQuantifiers :: IO ()
checkQuantifiers = do
  let a = Binder (singletonName 'a') Type
      b = Binder (singletonName 'b') Type
      c = Binder (singletonName 'c') Type
      unary v = T.Arrow v Type Type
      f = Binder (singletonName 'f') (unary T.Covariant)
      g = Binder (singletonName 'g') (unary T.Covariant)
      q = quantifyTy Universal
      identity = q [a] (fun aTy aTy)
      same = (==) `on` factorise
  check "forall scopes over its body and groups under application and on the left of an arrow" $
    renderTy identity == "forall a. a -> a" &&
    renderTy (fun identity identity) == "(forall a. a -> a) -> forall a. a -> a" &&
    renderTy (fTy (q [a,b] (fun aTy bTy))) == "f (forall a b. a -> b)"
  check "opening one quantifier leaves inner scopes intact" $
    splitUniversal (q [b] identity) == ([b],identity) && splitUniversal aTy == ([],aTy)
  -- De Bruijn §§4–5. Bound references use positions, free names survive.
  check "alpha-conversion covers applied heads and references to outer binders" $
    same (q [f] (q [a] (fTy aTy))) (q [g] (q [b] (App (var 'g') [bTy]))) &&
    same (q [a] (q [a] aTy)) (q [a] (q [b] bTy))
  check "renaming preserves free names and the nearest binding" $
    same (q [a] bTy) (q [c] bTy) &&
    not (same (q [a] bTy) (q [a] (App (var 'c') []))) &&
    not (same (q [a] bTy) (q [b] bTy)) &&
    not (same (q [a] (fun aTy (q [a] aTy))) (q [a] (fun aTy (q [b] aTy))))
  -- Pistone & Tranchini, Fig. 4a and §4.1, Lemma 4.1.
  check "universal binders exchange without identifying distinct variables" $
    let arrow = fun aTy bTy
    in same (q [a,b] arrow) (q [b,a] arrow) &&
       same (q [a,b] aTy) (q [a,b] bTy) &&
       not (same (q [a,b] arrow) (q [a,b] (fun aTy aTy)))
  check "merge adjacent universals even when the product unit exposes them" $
    let arrow = fun aTy bTy
        nested = q [b] arrow
    in same (q [a] nested) (q [b,a] arrow) &&
       same (q [a] (tensor Product (unit Product) nested)) (q [b,a] arrow) &&
       same (q [a] (fun aTy (q [b] bTy))) (q [a,b] arrow)
  check "exchange moves kinds with their binders after resolving shadowing" $
    let outer = Binder (singletonName 'a') (unary T.Covariant)
        contra = Binder (singletonName 'g') (unary T.Contravariant)
    in same (q [outer] (q [a] aTy)) (q [a,f] aTy) &&
       same (q [f] (q [a] (fTy aTy))) (q [a,f] (fTy aTy)) &&
       not (same (q [f,contra] (fTy aTy)) (q [f,contra] (App (var 'g') [aTy])))
  check "an outer exchange can change the least order of an inner scope" $
    let d = Binder (singletonName 'd') Type
        inner = q [c,d] (tensor Sum (fun aTy (App (var 'c') []))
                                    (fun bTy (App (var 'd') [])))
        body = fun aTy (fTy inner)
    in same (q [a,b] body) (q [b,a] body)
  check "normalisation under a quantifier respects renaming and nested applications" $
    same (q [a] (tensor Product aTy (unit Product))) (q [b] bTy) &&
    same (q [f] (q [a] (fTy (tensor Sum aTy (unit Sum)))))
         (q [g] (q [b] (App (var 'g') [bTy])))
  check "renaming binders cannot change the order of curried input factors" $
    same (q [a,b] (fun (tensor Product aTy bTy) aTy))
         (q [b,a] (fun bTy (fun aTy bTy)))
  check "local variables sort before free variables inside a constructor argument" $
    let one = Normal []
        arg = Normal [Power one (ALocal FZ []), Power one (AApp (var 'b') [])]
        body = Normal [Power one (AApp (var 'f') [arg])]
    in uniqueForm (q [a] (fTy (tensor Product bTy aTy))) ==
       Normal [Power one (AQuant Universal Type [] body)]
  check "quantified factors retain their binder kinds" $
    not (same (q [f] (fTy (unit Product)))
              (q [Binder (singletonName 'f') (unary T.Contravariant)] (fTy (unit Product)))) &&
    same (tensor Product identity (unit Product)) identity
  check "remove only vacuous binders, including shadowed names and unused constructors" $
    same (q [a] bTy) bTy && same (q [f,a,b] aTy) (q [a] aTy) &&
    same (q [a] identity) identity && same (q [] aTy) aTy &&
    same (q [a] (tensor Product aTy (unit Sum))) (unit Sum) &&
    not (same (q [f] (fTy bTy)) (fTy bTy))
  check "outer occurrences survive vacuous binders and nested constructor arguments" $
    let inner = q [b] (fun bTy aTy)
    in same (q [a] (fTy (q [c] inner))) (q [a] (fTy inner)) &&
       not (same (q [a] (fTy inner)) (fTy inner))
  check "moving a universal out of the result avoids capturing the input" $
    same (fun aTy identity) (q [b] (fun aTy (fun bTy bTy))) &&
    not (same (fun aTy identity) (q [a] (fun aTy (fun aTy aTy)))) &&
    not (same (q [a] (fun (fTy aTy) aTy)) (fun (fTy aTy) (q [a] aTy))) &&
    not (same (fun identity bTy) (q [a] (fun (fun aTy aTy) bTy)))
  check "result quantifiers cross curried inputs and preserve nested scopes" $
    let x = fTy (q [b] (fun bTy aTy))
        y = App (var 'c') []
    in same (q [a,f] (fun x (fun aTy (q [c] y))))
            (q [a,f,c] (fun (tensor Product x aTy) y))
  let independent = tysUpTo 1 bTy (App (var 'c') [])
  timed "quantifier movement and vacuity" $ forM_ independent $ \x -> do
    checkCase ("unused universal over " ++ show x) $ same (q [a] x) x
    forM_ (tysUpTo 1 aTy bTy) $ \y ->
      checkCase ("universal in arrow result for " ++ show (x,y)) $
        same (q [b] (fun x (q [a] y))) (q [b,a] (fun x y))

checkYoneda :: IO ()
checkYoneda = do
  let x = App (var 'x') []
      ty n = Binder (singletonName n) Type
      unary n v = Binder (singletonName n) (T.Arrow v Type Type)
      q = quantifyTy Universal
      at v = q [unary 'f' v]
      co = at T.Covariant
      contra = at T.Contravariant
      allX = q [ty 'x']
      fx = fTy x
      g t = App (var 'g') [t]
      pair = tensor Product
      choice = tensor Sum
      one = unit Product
      zero = unit Sum
      same = matches
      represented t = allX (fun (fun t x) fx)
      corepresented t = allX (fun (fun x t) fx)
  -- Pistone & Tranchini, extended §2, Eqs. (1)–(2) and Fig. 3.
  check "Yoneda and its dual use the declared variance, including outer scopes" $
    same (co (represented aTy)) (co (fTy aTy)) &&
    same (contra (corepresented aTy)) (contra (fTy aTy)) &&
    not (same (contra (represented aTy)) (contra (fTy aTy))) &&
    not (same (co (corepresented aTy)) (co (fTy aTy)))
  check "invariant and unknown heads do not promise a mapping direction" $
    not (same (at T.Invariant (represented aTy)) (at T.Invariant (fTy aTy))) &&
    not (same (represented aTy) (fTy aTy)) &&
    not (same (corepresented aTy) (fTy aTy))
  check "empty hom families give the initial and terminal arguments" $
    same (co (allX fx)) (co (fTy zero)) &&
    same (contra (allX fx)) (contra (fTy one)) &&
    same (allX x) zero && same (allX (fun x x)) one
  check "pure and conclude are represented by their respective units" $
    same (co (allX (fun x fx))) (co (fTy one)) &&
    same (contra (corepresented zero)) (contra (fTy zero)) &&
    not (same (co (allX (fun fx x))) (co (fun (fTy zero) zero)))
  check "hom families combine before substitution, including repeated factors" $
    same (co (allX (fun (fun aTy x) (fun (fun bTy x) fx))))
         (co (fTy (choice aTy bTy))) &&
    same (contra (allX (fun (fun x aTy) (fun (fun x aTy) fx))))
         (contra (fTy (pair aTy aTy))) &&
    same (allX (fun (fun aTy (fun bTy x)) x)) (pair aTy bTy)
  check "co-Yoneda under an arrow, with independent arguments on both sides" $
    same (co (allX (fun fx (fun (fun x aTy) bTy)))) (co (fun (fTy aTy) bTy)) &&
    same (contra (allX (fun (fun aTy x) (fun fx bTy)))) (contra (fun (fTy aTy) bTy))
  -- Include factored products of sums. Splitting (a, Either b c) -> x
  -- into cases too early loses the original representing object.
  timed "generated Yoneda and co-Yoneda" $ forM_ (tysUpTo 2 aTy bTy) $ \t -> do
    let consume u = fun (fTy u) bTy
    checkCase ("Yoneda and co-Yoneda at " ++ show t) $
      same (co (represented t)) (co (fTy t)) &&
      same (contra (corepresented t)) (contra (fTy t)) &&
      same (co (allX (fun (fun x t) (consume x)))) (co (consume t)) &&
      same (contra (allX (fun (fun t x) (consume x)))) (contra (consume t))
  let binary u v w = fun (fTy u) (fun (fTy v) (fTy w))
      both = q [ty 'a',ty 'b']
      cell op = both (binary aTy bTy (op aTy bTy))
      choiceAtX = allX (binary x x x)
  check "application, binary lifting and pairing share a key" $
    same (co (both (binary (fun aTy bTy) aTy bTy))) (co (cell pair)) &&
    same (co (both (allX (fun (fun aTy (fun bTy x)) (binary aTy bTy x)))))
         (co (cell pair))
  -- ExposeRepresentingMaps introduces fresh maps before family elimination.
  check "a shared parameter separates into independent inputs according to variance" $
    same (co choiceAtX) (co (cell choice)) &&
    same (contra choiceAtX) (contra (cell pair)) &&
    not (same (co choiceAtX) (co (cell pair))) &&
    not (same (contra choiceAtX) (contra (cell choice)))
  forM_ [pair,choice] $ \op ->
    check "a consumer's routing map is represented by its target" $
      same (contra (both (allX (fun (fun x (op aTy bTy)) (binary aTy bTy x)))))
           (contra (cell op))
  check "variance composes under nested constructors and function inputs" $
    let bind = q [unary 'f' T.Contravariant,unary 'g' T.Contravariant]
    in same (bind (allX (fun (fun aTy x) (g fx)))) (bind (g (fTy aTy))) &&
       same (co (allX (fun (fun aTy x) (fun (fun fx bTy) bTy))))
            (co (fun (fun (fTy aTy) bTy) bTy))
  check "mixed variance and open recursive objects forbid direct substitution" $
    not (same (co (allX (fun (fun aTy x) (fun fx fx)))) (co (fun (fTy aTy) (fTy aTy)))) &&
    not (same (co (allX (fun (fun x x) fx))) (co (fTy zero)))
  check "substitution respects shadowing and re-normalises exposed sums and products" $
    let y = App (var 'y') []
        inner t = q [ty 'y'] (fun (g y) (fTy (pair t y)))
        nested t = q [unary 'f' T.Covariant,ty 'a'] (fTy (pair aTy t))
    in Set.member (Yoneda Positive,factorise (nested (inner aTy)))
         (localSteps (nested (allX (fun (fun aTy x) (inner x))))) &&
       same (allX (fun (fun (choice aTy bTy) x) x)) (choice aTy bTy) &&
       same (allX (fun (fun x (pair aTy bTy)) (fun x zero))) (fun (pair aTy bTy) zero)
  check "Yoneda commutes with exchange and semantic equality under the head" $
    let a = ty 'a'
        f = unary 'f' T.Covariant
        t = fun (fun (pair aTy one) x) fx
    in same (q [a,f,ty 'x'] t) (q [ty 'x',f,a] t) &&
       same (q [a,f,ty 'x'] t) (q [f,a] (fTy aTy))

-- Both eliminations are available at the root. The first can prevent
-- the second, so each reduct must meet the source independently.
checkReductionOrders :: IO ()
checkReductionOrders = do
  let v n = App (var n) []
      q ns = quantifyTy Universal [Binder (singletonName n) Type | n <- ns]
      x = v 'x'
      y = v 'y'
      context t = fun (fun t (v 'w')) (v 'z')
      fork t = q "xy" (fun (fun t (fun y x)) (context (fun y x)))
      firstX t = q "y" (context (fun y (tensor Product t y)))
      firstY t = q "x" (context (fun (fun t x) x))
      branches t = [firstX t, firstY t]
      forms = Set.unions . map normalise
      step rule t u = Set.member (rule,factorise u) (localSteps t)
      original = fork aTy
  -- CSL Fig. 2. Eliminate X, W, Z, Y. Follow the published path
  -- independently of the other orders available at each step.
  let z = v 'z'
      w = v 'w'
      two = tensor Sum (unit Product) (unit Product)
      four = tensor Product two two
      six = foldr1 (tensor Sum) (replicate 6 (unit Product))
      inner t = q "w" (fun (fun w z) (fun w t))
      outer t p = q "y" (fun (q "z" (fun (fun z t) (fun p (fun z y)))) (fun (fun t y) y))
      start = q "x" (fun x (fun x (outer x (inner x))))
      fig2 = [start, outer two (inner two), outer two (fun z two),
              q "y" (fun (fun four y) (fun (fun two y) y)), tensor Sum four two]
  check "Figure 2 preserves both nullary inputs and reaches six inhabitants" $
    and (zipWith3 step (map Yoneda [Positive,Positive,Negative,Positive]) fig2 (drop 1 fig2)) &&
    isLeft (Search.normalise start) && matches (tensor Sum four two) six
  -- Pistone & Tranchini, extended version §5.2, pp. 13–14.
  -- Eliminating X needs the initial algebra of X ↦ X × Y. Eliminating
  -- Y first instead uses Y -> (X -> X), leaving X in mixed positions.
  let leastFixedPointY = Fix Least (singletonName 'x') (tensor Product x y)
      afterX = q "y" (context (fun y leastFixedPointY))
      afterY = firstY x
  check "the two incompatible reductions in section 5.2" $
    step (Yoneda Positive) (fork x) afterX && step (Yoneda Negative) (fork x) afterY &&
    Set.size (normalise (fork x)) == 2 &&
    normalise (fork x) == forms [afterX, afterY] &&
    all (matches (fork x)) [afterX, afterY] && not (matches afterX afterY)
  -- CSL Examples 12 and 15, Figs. 4–6. In E1 the head blocks the
  -- second direction. E2 admits both eliminations of X.
  let e1 = q "x" (fun (fun x x) (fun (q "y" (fun x y)) x))
      e2 = q "xy" (fun (fun x x) (fun (q "z" (fun x z)) (fun (fun y x) y)))
      carrier t = Fix Least (singletonName 'x') (tensor Sum x t)
      initial = Fix Least (singletonName 'x') x
      final = Fix Greatest (singletonName 'x') (tensor Product x (q "z" z))
      at t u = fun (fun (carrier t) u) t
      zero = unit Sum
      path = [q "y" (fun (q "z" (fun (carrier y) z)) y), q "y" (at y zero), at zero zero]
      branch = q "y" (fun (fun y final) y)
      after = fun (fun zero final) zero
  check "the head of E1 cannot be a modular occurrence" $
    step (Yoneda Positive) e1 (fun (q "y" (fun initial y)) initial) &&
    all ((/= Yoneda Negative) . fst) (localSteps e1)
  check "the second elimination of X in E2 uses the final coalgebra" $
    step (Yoneda Negative) e2 (q "y" (fun (fun y final) y))
  check "Example 5.2 reaches the least fixed point through X, Z, Y and keeps the other branch" $
    and (zipWith3 step (repeat (Yoneda Positive)) (e2:path) path) &&
    isLeft (Search.normalise e2) &&
    step (Yoneda Positive) branch after && step EmptyDomain after zero &&
    normalise (path !! 1) == forms [last path]
  check "overlap with both branches does not imply overlap between them" $
    Set.size (normalise original) == 2 &&
    normalise original == forms (branches aTy) &&
    not (matches (firstX aTy) (firstY aTy))
  timed "generated reduction forks" $ forM_ (tysUpTo 1 aTy bTy) $ \t ->
    checkCase ("each first reduction reaches a form of " ++ show (fork t)) $
      all (matches (fork t)) (branches t)
  let nested u v' = tensor Sum u (tensor Product v' bTy)
      alternatives = [nested u v' | u <- branches aTy, v' <- branches aTy]
  check "independent nested occurrences can follow different paths" $
    Set.size (normalise (nested original original)) == 4 &&
    normalise (nested original original) == forms alternatives

-- Fig. 4b. A universal distributes over a product, including the empty product.
checkUniversalProducts :: IO ()
checkUniversalProducts = do
  let a = Binder (singletonName 'a') Type
      b = Binder (singletonName 'b') Type
      q = quantifyTy Universal [a]
      both = quantifyTy Universal [a,b]
      pair = tensor Product
      choice = tensor Sum
      one = unit Product
      same = (==) `on` factorise
  check "universal quantification preserves the empty product" $
    same (q one) one && same (both (fun aTy one)) one &&
    matches (q (fun (unit Sum) aTy)) one
  check "product factors exchange their binders independently and retain multiplicity" $
    let x = fTy aTy
        y = fTy bTy
    in same (both (pair x y)) (pair (both x) (both x)) &&
       not (same (both (pair x y)) (both x))
  check "each factor keeps only its own binders, even after shadowing" $
    same (q (pair aTy (q aTy))) (pair (q aTy) (q aTy)) &&
    same (q (pair aTy bTy)) (pair (q aTy) bTy)
  check "quantification splits products exposed by arrows" $
    let x = fun aTy aTy
        y = fun bTy aTy
    in matches (q (fun (choice aTy bTy) aTy)) (pair (q x) (q y)) &&
       same (q (fun aTy (pair aTy bTy))) (pair (q x) (q (fun aTy bTy)))
  check "quantification stays outside sums and opaque applications" $
    not (same (q (choice (fTy aTy) bTy)) (choice (q (fTy aTy)) (q bTy))) &&
    not (same (q (fTy (pair aTy bTy))) (pair (q (fTy aTy)) (q (fTy bTy)))) &&
    not (same (q (fTy aTy)) (fTy (q aTy)))
  -- Absorption under aligned universal binders. Only a hypothesis
  -- at the same argument establishes the contextual contradiction.
  check "absurdity matches quantified inputs after removing unused binders" $
    let negative = fun (fTy aTy) (unit Sum)
        result = fun (fTy aTy) bTy
        unrelated = fun aTy bTy
    in matches (pair (q negative) (both result)) (q negative) &&
       not (matches (pair (q negative) (both unrelated)) (q negative))
  let tys = tysUpTo 1 aTy bTy
  timed "generated universal products" $ forM_ tys $ \x -> forM_ tys $ \y ->
    checkCase ("universal product law for " ++ show (x,y)) $
      matches (both (pair x y)) (pair (both x) (both y))

-- Leaves have depth zero. Each composite occurs once, at its outer constructor.
tysUpTo :: Int -> Ty -> Ty -> [Ty]
tysUpTo depth a b
  | depth <= 0 = leaves
  | otherwise = leaves ++ map fTy ts ++
      [op x y | op <- [tensor Product, tensor Sum, fun], x <- ts, y <- ts]
  where
    leaves = [a, b, unit Product, unit Sum]
    ts = tysUpTo (depth - 1) a b

checkNormalSoundness :: IO ()
checkNormalSoundness = do
  let tys = tysUpTo 2 aTy bTy
      swapped = tysUpTo 2 bTy aTy
      keys = map uniqueForm tys
      groupByKeys ks = Map.fromListWith (<>) (zip ks (map (:| []) tys))
      classes = Set.fromList . Map.elems . groupByKeys
      close = quantifyTy Universal [Binder (singletonName 'f') (T.Arrow T.Invariant Type Type),
                               Binder (singletonName 'a') Type, Binder (singletonName 'b') Type]
  -- An invariant head isolates binder exchange from Yoneda and product splitting.
  check "closing f t identifies exactly the open classes related by swapping a and b" $
    classes (map (uniqueForm . close . fTy) tys) == classes (zipWith min keys (map uniqueForm swapped))
  timed "finite interpretations" (Finite.checkReductions tys)

-- These syntax checks expect exactly one form, including multiplicities.
uniqueForm :: Ty -> Closed
uniqueForm t = case Set.toList (normalise t) of
  [n] -> n
  ns -> error ("Expected a single normal form for " ++ show t ++ ", got " ++ show ns)

checkApplications :: IO ()
checkApplications = do
  check "empty names are rejected" (mkName "" == Nothing)
  Just mapping <- pure (mkName "mapping")
  Just eitherName <- pure (mkName "Either")
  let h = Var mapping
      apply x y = App h [x,y]
      key head' args = Normal [Power (Normal []) (AApp head' (map factorise args))]
  check "names retain their spelling" $
    nameText mapping == "mapping" && mkName "a" == Just (singletonName 'a')
  check "application groups each argument independently" $
    renderTy (apply (fun aTy bTy) (fTy aTy)) == "mapping (a -> b) (f a)" &&
    renderTy (fTy (apply aTy bTy)) == "f (mapping a b)"
  check "applications of variables normalise each argument in order" $
    factorise (apply (tensor Product aTy (unit Product)) (fun (unit Product) bTy)) ==
      key h [aTy,bTy] &&
    factorise (apply aTy bTy) /= factorise (apply bTy aTy) &&
    factorise (App (Var eitherName) [aTy,bTy]) /= factorise (tensor Sum aTy bTy)
  check "only saturated formers use structural rules" $
    renderTy (App (Former Fun) [aTy]) == "(->) a" &&
    factorise (App (Former Fun) [aTy]) == key (Former Fun) [aTy] &&
    factorise (App (Former (Unit Sum)) [aTy]) == key (Former (Unit Sum)) [aTy]

-- Pistone & Tranchini, Fig. 4a–b. The numbered axioms below are from
-- Bruce, Di Cosmo & Longo, Theorem 2.6.
checkStructuralLaws :: IO ()
checkStructuralLaws = do
  let a = aTy
      b = bTy
      one = unit Product
      zero = unit Sum
      pair = tensor Product
      choice = tensor Sum
      same = (==) `on` factorise
      tys = [one,zero,a,b,fTy a,fun a b,fun a zero,fun (fun a zero) b,
               pair a b,choice a b,choice one a,pair b (choice one a)]
      triples label law = timed label $ sequence_
        [checkCase (label ++ " for " ++ show (x,y,z)) (law x y z) | x <- tys, y <- tys, z <- tys]
  check "powers store their input first, including the empty product" $
    factorise a == Normal [Power (Normal []) (AApp (var 'a') [])] &&
    factorise (fun a (fTy b)) == Normal [Power (factorise a) (AApp (var 'f') [factorise b])] &&
    factorise zero == Normal [Power (Normal []) (ASum [])] &&
    factorise (fun a zero) == Normal [Power (factorise a) (ASum [])]
  -- Axioms 1, 2 and 5 for products. Fig. 4b, rows 4–5 for sums and annihilation.
  check "products and sums retain multiplicities and eliminate their units" $
    factorise (pair b (pair a a)) == Normal [Power (Normal []) (AApp (var v) []) | v <- ['a','a','b']] &&
    factorise (choice b (choice a a)) == Normal [Power (Normal []) (ASum (map factorise [a,a,b]))] &&
    and [same (pair x one) x && same (choice x zero) x && same (pair x zero) zero | x <- tys]
  -- Axioms 6–7 for terminal arrows. Fig. 4b, row 4 for the initial domain.
  check "terminal and initial arrows" $
    and [same (fun one x) x && same (fun x one) one && matches (fun zero x) one | x <- tys]
  -- Axiom 3 for currying and Fig. 4a for argument exchange.
  triples "currying and argument permutation" $ \x y z ->
    same (fun (pair x y) z) (fun y (fun x z))
  -- Axiom 4 can compete with distribution, so compare reachable forms.
  triples "product results split even when one component is Void" $ \x y z ->
    matches (fun x (pair y z)) (pair (fun x y) (fun x z))
  -- Fig. 4b, row 6. In particular, splitting a result or body first
  -- can lose the shared factor, as can absorption inside one summand.
  let bindA k = quantifyTy k [Binder (singletonName 'a') Type]
      recursive fp t = Fix fp (singletonName 'x') (choice (App (var 'x') []) t)
      contexts = [id,fTy,flip fun b,fun b,bindA Universal,bindA Existential,
                  recursive Least,recursive Greatest]
  triples "product distribution in each context" $ \x y z ->
    all (\wrap -> matches (wrap (pair x (choice y z)))
                          (wrap (choice (pair x y) (pair x z)))) contexts
  -- Absorption follows from uniqueness of maps from the initial object.
  check "repeated functions into Void collapse only in a product" $
    matches (pair (fun a zero) (fun a zero)) (fun a zero) &&
    not (matches (pair (fun a b) (fun a b)) (fun a b)) &&
    not (matches (choice (fun a zero) (fun a zero)) (fun a zero))
  -- Fig. 4b splits sums in the domain.
  triples "sum inputs split into cases" $ \x y z ->
    matches (fun (choice x y) z) (pair (fun x z) (fun y z))
  check "a choice of functions is different from a function returning a choice" $
    not (same (choice (fun a a) (fun a b)) (fun a (choice a b)))
  check "F preserves isomorphisms without distributing over tensors" $
    and [same (fTy (tensor t a b)) (fTy (tensor t b a)) &&
         not (same (fTy (tensor t a b)) (tensor t (fTy a) (fTy b))) &&
         not (same (fTy (unit t)) (unit t)) | t <- universe]

main :: IO ()
main = do
  inputs <- load
  let catalogue = F.catalogue inputs
  checkControls
  timed "Duality.checkDuality" Duality.checkDuality
  timed "Kinds.checkKinds" Kinds.checkKinds
  timed "checkBinders" checkBinders
  timed "checkBindingSyntax" checkBindingSyntax
  timed "Signatures.checkSignatures" (Signatures.checkSignatures catalogue)
  timed "Reduction.checkSteps" Reduction.checkSteps
  timed "checkYoneda" checkYoneda
  timed "checkQuantifiers" checkQuantifiers
  timed "checkUniversalProducts" checkUniversalProducts
  timed "checkStructuralLaws" checkStructuralLaws
  timed "checkApplications" checkApplications
  timed "checkReductionOrders" checkReductionOrders
  timed "checkNormalSoundness" checkNormalSoundness
  timed "law printer and scope" (Printer.checkPrinter catalogue)
  timed "catalogue and codecs" (checkCatalogue inputs catalogue)
  timed "operation coordinates" (checkOperations catalogue)

exampleEdition :: Catalogue -> Dated (Text.Text, Int)
exampleEdition catalogue = case ourStatements (lawRecord catalogue) of
  s:_ -> ("new-test-observation",1) <$ observed s
  [] -> error "Missing dated editorial reading"

checkHierarchy :: Catalogue -> IO ()
checkHierarchy catalogue = do
  let ev = proposalEvidence catalogue
      record = lawRecord catalogue
      own = ourStatements record
      extra q a = own ++ [EditorialStatement q (Proposes a :| []) (exampleEdition catalogue)]
      reject xs = isLeft (hierarchy catalogue { lawRecord = record { ourStatements = xs } })
      -- Replacing a claim preserves the address used by later corrections.
      replacing a d = [p { conclusions = fmap (\x -> if x == Proposes a then d else x) (conclusions p) } | p <- own]
      key = "edge/Strong/Arrow"
      old = H.previous ev
      prior = old { H.levels = Map.singleton key "Stated" }
      bad change = isLeft (hierarchy catalogue { proposalEvidence = change })
  graph <- either (fail . Text.unpack) pure (hierarchy catalogue)
  check "only changes to covering arrows cross the wire" $
    ("Strong","Arrow",["a"]) `elem` H.added graph &&
    ("Decide","Decidable",["f"]) `notElem` H.added graph &&
    ("Functor","Applicative",["f"]) `elem` H.suppressed graph
  check "checks and failures belong to a model, including reused law witnesses" $
    let rows = H.assessments graph
        at k = case rows Map.! k of (_,_,_,xs) -> xs
        reverseRows = hierarchy catalogue { lawCases = reverse (lawCases catalogue) }
        general (base,_,_,_) = base <= ByLaws
        -- Invert a failing contrast in isolation. Both direct trials
        -- and references to a law observation must reject it.
        invert False (Models k m Contrast) = Models k m Witness
        invert True (Proposes (UsesWitness k w Contrast)) = Proposes (UsesWitness k w Witness)
        invert _ d = d
        inverted reused = case hierarchy catalogue { lawRecord = record { ourStatements =
          [p { conclusions = fmap (invert reused) (conclusions p) } | p <- own] } } of
          Left message -> "Failed proposal witness" `Text.isPrefixOf` message
          Right _ -> False
    in all general rows &&
       (H.assessments <$> reverseRows) == Right rows &&
       all (\(k,t,e) -> any (\(h,_,f,role) -> h == caseInstance t && role == e &&
          (f == Falsified) == ((caseOutcome t == Differs) == (e == Witness))) (at k))
           [(k,t,e) | Proposes (UsesWitness k w e) <- editorialClaims record, t <- lawCases catalogue, caseSupport t == w] &&
       reject (extra "Conflicting" (UsesWitness "class/Fallback" "maybe-catch" Contrast)) &&
       inverted True && inverted False
  check "nonempty alignment needs no nil and rejects jointly reversed operations by agreement" $
    let (_,_,_,ts) = H.assessments graph Map.! "class/Crosswalk1"
    in (["NonEmpty"],Checked,Passed,Witness) `elem` ts &&
       (["Compose NonEmpty NonEmpty"],Checked,Passed,Witness) `elem` ts &&
       (["Reversed sequence"],Checked,Passed,Contrast) `elem` ts &&
       all (\(a,b) -> any (\(p,q,_) -> (p,q)==(a,b)) (H.added graph))
         [("Crosswalk","Crosswalk1"),("Foldable1","Crosswalk1"),
          ("Crosswalk","AffineShape"),("Crosswalk1","SingletonShape")]
  check "join commutes for optional values, list order and truncation separate the two laws" $
    all (\k -> case H.assessments graph Map.! k of
      (_,_,_,ts) -> (["Lists"],Checked,Passed,Contrast) `elem` ts &&
                    (["Maybe"],Checked,Passed,Witness) `elem` ts)
      ["class/Bind × Apply","class/Bind × Zip"]
  check "join preservation allows a pairing that discards both values" $
    let (_,_,_,ts) = H.assessments graph Map.! "class/BindPair"
    in (["Discard both"],Checked,Passed,Witness) `elem` ts
  let observedRole k m = [role | ([label],Checked,Passed,role) <- ts, label == m]
        where (_,_,_,ts) = H.assessments graph Map.! k
  check "choice witnesses separate the bands in both directions" $
    let profile m = concatMap (\n -> observedRole ("class/" <> n) m)
          ["Band","Regular","RegularBand","LeftSidedBand"]
    in profile "Tagged" == [Witness,Contrast,Contrast,Contrast] &&
       profile "Capped" == [Contrast,Witness,Contrast,Contrast] &&
       all ((== [Witness,Witness,Witness,Contrast]) . profile) ["Span","Either e"] &&
       all ((== replicate 4 Witness) . profile) ["Annihilating Maybe","Map k","IntMap","ZipList"]
  check "every combination of associativity, idempotence and a unit has a checked example" $
    let keys = ["edge/Sum/Alt","class/IdempotentSum","class/UnitalSum"]
        (_,_,_,ts) = H.assessments graph Map.! "slot/Sum"
        profiles = [map (== Witness) roles | ([m],Checked,Passed,Witness) <- ts,
                    Just roles <- [traverse (\k -> case observedRole k m of [r] -> Just r; _ -> Nothing) keys]]
    in all (\p -> p `elem` profiles) (sequence (replicate 3 [False,True]))
  check "right-biased union satisfies both band laws but separates left absorption" $
    let at k = case H.assessments graph Map.! k of (_,_,_,xs) -> xs
        roles n = [role | (["Last success"],Checked,Passed,role) <- at ("class/" <> n)]
    in all ((== [Witness]) . roles) ["Band","Regular","RegularBand","Union"] &&
       observedRole "class/Union" "Annihilating Maybe" == [Contrast] &&
       roles "LeftSidedBand" == [Contrast] &&
       any (\(a,b,_) -> a == "RegularBand" && b == "Union") (H.added graph) &&
       not (any (\(a,b,_) -> a == "LeftSidedBand" && b == "Union") (H.added graph))
  check "singleton duplication checks both fields and rejects a second position" $
    let ts = [t | t <- lawCases catalogue, LawSubject (LawRef (SetOwner (ExternalSet "SingletonShape")) "Singleton shape") <- [caseSubject t]]
    in all (\w -> any (\t -> caseSupport t == w && assessHead ByType [t] == (Checked,Passed)) ts)
         ["singleton-pair","singleton-tagged","singleton-arg"] &&
       any (\t -> caseSupport t == "singleton-many" && caseOutcome t == Differs) ts
  check "slot incidence is disjoint from class inheritance" $
    let bases = H.operationSlots graph
        incident (a,b,_) = Map.member a bases || Map.member b bases
    in not (Map.null bases) && Map.keys bases == sortOn id [n | Proposes (OperationSlot n _) <- editorialClaims (lawRecord catalogue)] &&
       all (\k -> Map.member ("slot/"<>k) (H.assessments graph) && Map.notMember ("class/"<>k) (H.assessments graph)) (Map.keys bases) && not (any incident (H.added graph)) &&
       all incident (H.slotEdges graph) &&
       all (\b -> any (\(a,x,_) -> a=="Product" && x==b) (H.slotEdges graph)) ["Apply","ZipPair"] &&
       reject (extra "No type" (OperationSlot "Band" "Bogus"))
  check "a zip refinement cannot assume the carrier's application" $
    let leak n ps = case hierarchy catalogue { lawRecord = record { ourStatements =
          replacing (ParentsOf n ps) (Proposes (ParentsOf n ("Apply":ps))) } } of
          Left message -> "Zip refinement requires the carrier's Apply" `Text.isPrefixOf` message
          Right _ -> False
        parents = Map.fromList [(n,ps) | Proposes (ParentsOf n ps) <- editorialClaims record,
                                       Map.notMember n (H.slotParents graph)]
        refines n = n == "ZipPair" || any refines (Map.findWithDefault [] n parents)
        refinements = Map.filterWithKey (\n _ -> refines n) parents
    in not (Map.null refinements) && all (uncurry leak) (Map.toList refinements)
  check "slots resolve methods and shared laws and derive parents or conjunctions" $
    let slots = H.slotParents graph
        change a b = [p { conclusions = fmap (\d -> if d == Proposes a then Proposes b else d) (conclusions p) } | p <- own]
        binding = FillSlot "ComonadApply" ComonadApply (ViaMethod Apply "<.>")
    in all (\(n,(_,a,z,refs)) -> not (null refs) && all (\t-> n `elem` (slots Map.! t)) [a,z]) (Map.toList (H.pairFamilies graph)) &&
       H.conjunctions graph Map.! "Plus" == ["Alt","UnitalSum"] &&
       all (\n -> "ZipPair" `elem` (slots Map.! n) && "Product" `notElem` (slots Map.! n)) ["ComonadZip","Bind × Zip"] &&
       reject (change (ParentsOf "Bind × Zip" ["BindPair","ZipPair"]) (ParentsOf "Bind × Zip" ["Bind","ZipRetract"])) &&
       reject (change (ParentsOf "Bind × Zip" ["BindPair","ZipPair"]) (ParentsOf "Bind × Zip" ["Bind","Functor"])) &&
       Map.member "Bind × Zip" slots &&
       slots Map.! "MonadZip" == ["Monad","ZipRetract"] &&
       slots Map.! "AffineShape" == ["Traversable"] &&
       slots Map.! "SingletonShape" == ["AffineShape","Traversable1"] &&
       slots Map.! "Traversable1" == ["Traversable"] &&
       reject (extra "Duplicate" binding) &&
       reject (extra "Missing" (FillSlot "Other" Apply (ViaZip "ZipRetract"))) &&
       reject (change binding (FillSlot "ComonadApply" ComonadApply (ViaMethod Functor "fmap"))) &&
       reject (change binding (FillSlot "ComonadApply" ComonadApply (ViaEffect "Functor"))) &&
       reject (change (FillSlot "ComonadZip" ComonadApply (ViaZip "ZipPair"))
                      (FillSlot "ComonadZip" ComonadApply (ViaZip "ZipRetract"))) &&
       reject (change (FillSlot "ComonadZip" ComonadApply (ViaZip "ZipPair"))
                      (FillSlot "ComonadZip" ComonadApply (ViaZip "Functor"))) &&
       reject (change binding (FillSlot "ComonadApply" ComonadApply (ViaMethod Apply "liftF2"))) &&
       reject (change (FillSlot "SingletonShape" Traversable (ViaEffect "Functor"))
                      (FillSlot "SingletonShape" Traversable (ViaEffect "Foldable"))) &&
       reject (change (ProvidesSlot "Product" Zip "zip") (ProvidesSlot "Product" Zip "zipWith")) &&
       reject (extra "No endpoint" (Adjoints "SingletonShape" "missing"))
  check "compatibility is per slot, Store separates both, no failed instance is a proposal model" $
    let modelRows k expected =
          let (_,_,_,ts) = H.assessments graph Map.! k
          in all (\(_,l,f,_) -> l == Checked && f == Passed) ts &&
             Map.fromList [(m,r) | ([m],_,_,r) <- ts] == Map.fromList expected
        shared = [("Identity",Witness),("Traced",Witness)]
    in modelRows "class/ComonadZip" (shared ++ [("NonEmpty",Witness),("Tree",Witness),("Store · retracting zip",Contrast)]) &&
       modelRows "edge/Apply/ComonadApply" (shared ++ [("Env",Witness),("Store · Applicative",Contrast),("Store · left focus",Contrast)])
  check "declared application failures are law violations on the installed heads" $
    let results = lawAssessment catalogue
        violation (name',support) = case [t | t <- lawCases catalogue,caseSupport t == support] of
          [t] | LawSubject r <- caseSubject t, lawName r == name', lawOwner r == ClassOwner ComonadApply,
                Right ds <- results, Just d <- Map.lookup r ds ->
            caseInstance t `elem` violations d && atCarrier d (caseInstance t) == (ByType,Falsified)
          _ -> False
    in all violation [("Duplication","nonempty-45"),("Duplication","tree-45"),("Extraction","store-45")]
  check "a rule change requires the prior evidence to survive" $
    let alt = "edge/Plus/Alternative"
        policy = old { H.levels = Map.insert key "Supported" (Map.insert alt "ByLaws" (H.levels old)) }
        priorRules o = H.ruleChanges <$> hierarchy catalogue { proposalEvidence = ev { H.previous = o } }
        missing = policy { H.mappedFailures = [] }
        replaced = policy { H.passedModels = [(key,["another model"])] }
        changed k o = Map.lookup k <$> priorRules o
    in changed key policy == Right (Just "ModelScope") &&
       changed alt policy == Right (Just "BindingViolation") &&
       changed key replaced == Right Nothing && changed alt missing == Right Nothing &&
       changed "class/Phantom" policy == Right Nothing
  check "a name change keeps the introduction date from the previous publication" $
    case H.renames ev of
      (former,now):_ -> bad ev { H.previous = old { H.introducedOn = Map.singleton former "1900-01-01" } } &&
                         bad ev { H.previous = old { H.introducedOn = Map.singleton now "1900-01-01" } }
      [] -> False
  check "a previous level is distinct from a new claim" $
    H.transition ev { H.previous = prior } key H.Checked == (H.Checked,Just "Stated") &&
    H.transition ev key H.Checked == (H.Checked,Map.lookup key (H.levels old)) &&
    bad ev { H.previous = old { H.catalogueHash = "unversioned" } }
  check "renames translate class and edge endpoints without substring replacement" $
    let release = old { H.levels = Map.fromList [("class/A","Stated"),("edge/A/AA","ByLaws")] }
        change = H.transition ev { H.previous = release, H.renames = [("A","B")] }
    in change "class/B" H.Checked == (H.Checked,Just "Stated") &&
       change "edge/B/AA" H.Stated == (H.Stated,Just "ByLaws") &&
       change "edge/A/AA" H.Stated == (H.Stated,Nothing)
  check "ambiguous, shadowing and dangling migrations are rejected" $
    case H.renames ev of
      (a,b):rest -> all (\rs -> bad ev { H.renames = rs })
        [[(a,b),(a,b)], [(a,b),(a,"Other")], [("absent",b)], [(a,"absent")], [(a,a)], (a,"Functor"):rest]
      [] -> False
  check "release comparison accounts for dropped names, renames and new facts independently" $
    let verify migration@(before,_) =
          let past = old { H.levels = Map.insert original "Stated" (Map.delete current (H.levels old)) }
              history = ev { H.previous = past }
              missing = history { H.renames = filter (/=migration) (H.renames ev) }
              retirement = record { ourStatements = extra "Replaced by an existing class" (Retire before ["Functor"]) }
              retire e = hierarchy catalogue { proposalEvidence = e, lawRecord = retirement }
              dropped = H.changes <$> hierarchy catalogue { proposalEvidence = missing }
              current = "class/" <> snd migration
              original = "class/" <> before
          in (Map.lookup current . H.changes <$> hierarchy catalogue { proposalEvidence = history }) == Right (Just (H.Renamed original)) &&
             fmap (Map.lookup original) dropped == Right (Just H.Dropped) &&
             fmap (Map.lookup current) dropped == Right (Just H.New) &&
             either (const False) (const True) (retire missing) && isLeft (retire history)
    in not (null (H.renames ev)) && all verify (H.renames ev)
  check "unbacked, duplicate, conflicting and cyclic proposals fail" $
    reject (extra "Unknown" (Retire "NeverExisted" ["Functor"])) &&
    reject (extra "Unknown" (UsesWitness "class/Branch" "not-an-observation" Witness)) &&
    reject (extra "Unknown" (DerivesOperation "Phantom" "nonexistent")) &&
    reject (extra "" (Restate "Arrow" "Choice")) &&
    reject (extra "Duplicate" (Introduce "Branch" "Branch")) &&
    reject (extra "Conflict" (Withdraw "Apply" "Bind")) &&
    reject (extra "Cycle" (RequireParent "Monad" "Bind")) &&
    reject (extra "Stale withdrawal" (Withdraw "Semialign" "Align")) &&
    reject (replacing (ParentsOf "Union" ["Branch","Lookup","Semialign","RegularBand"])
      (Proposes (ParentsOf "Union" ["Branch","Lookup","RegularBand"]))) &&
    reject (replacing (Introduce "Branch" "Branch") (Explains Functor))
  check "type coincidence does not establish agreement or a law mapping" $
    reject (extra "Invalid correspondence" (MapsLaw key
      (LawRef (ClassOwner Strong) "first' · unit") (LawRef (ClassOwner M.Arrow) "Identity"))) &&
    let results = lawCases catalogue
        invalid t = isLeft (hierarchy catalogue { lawCases = t : results })
        change t = isLeft (hierarchy catalogue { lawCases = t : filter ((/=caseSupport t) . caseSupport) results })
        models = [t | t <- results, ProposalSubject _ <- [caseSubject t]]
    in not (null models) && all (\t -> invalid t && change t { caseRight = "tampered" <> caseLeft t, caseLeft = caseRight t } &&
         change t { caseInstance = ["another model"] } && change t { caseSubject = ProposalSubject "edge/Invariant/Functor" })
         (filter ((==Agrees) . caseOutcome) models)
  let params = Map.fromList [("Adj",["f","u"]),("Rep",["r"]),("F",["t"])]
      arcs = [("Rep","Adj",["u"]), ("F","Rep",["r"]), ("F","Adj",["u"]), ("F","Adj",["f"])]
  check "covering respects the argument supplied along a path" $ case H.covering params arcs of
    Right (covers,_) -> ("F","Adj",["f"]) `elem` covers && ("F","Adj",["u"]) `notElem` covers
    _ -> False

checkCatalogue :: Inputs -> Catalogue -> IO ()
checkCatalogue inputs catalogue = do
  checkHierarchy catalogue
  check "proofs must derive the actual quantified sequent under exactly the given hypotheses" $
    not (null Research.certificates) && all (\ps -> case traverse Research.infer ps of
      Just cs@(c:rest) -> Research.verifies cs ps && not (Research.verifies cs (drop 1 ps)) &&
        all (\changed -> not (Research.verifies (changed:rest) ps))
          [c { Research.right = Research.right c ++ "z" }, c { Research.variables = "z" },
           c { Research.hypotheses = [] }]
      _ -> False) Research.certificates
  check "an identity substitution or round trip cannot prove a finding" $
    let unitStep = Research.Use Research.RightUnit ["x"]
        trivial = [Research.Pointwise (Research.Position 'x') (Research.Position 'x'),
                   Research.Use Research.Swap ["xy","xy"], Research.Then unitStep (Research.Reverse unitStep)]
        rejected p = case traverse Research.infer [unitStep,p] of
          Just cs@[_,c] -> Research.left c == Research.right c &&
            not (Research.verifies [c] [p]) && not (Research.verifies cs [unitStep,p])
          _ -> False
    in all rejected trivial
  check "position proofs distinguish the selectors even at the same count" $
    let x = Research.Position 'x'; y = Research.Position 'y'
    in Research.infer (Research.Pointwise (Research.Prefer x y) (Research.Prefer y x)) == Nothing
  check "cancellation requires the common factor on both sides of a derivation" $
    let step = Research.Use Research.Contract ["x"]
    in Research.infer (Research.Cancel "x" step) == Nothing &&
       Research.infer (Research.Cancel "y" step) == Nothing &&
       Research.infer (Research.Then step step) == Nothing
  let strict :: (JSON.ToJSON a, JSON.FromJSON a, Eq a) => a -> Bool
      strict row = case toJSON row of
        JSON.Object fields -> fromJSON (toJSON row) == Success row &&
          case fromJSON (JSON.Object (KeyMap.insert "unseen" JSON.Null fields)) `asTypeOf` Success row of
            Error _ -> True
            Success _ -> False
        _ -> False
      rejectsRename :: (JSON.ToJSON a, JSON.FromJSON a, Eq a) => JSON.Key -> a -> Bool
      rejectsRename key original = case toJSON original of
        JSON.Object fields | Just v <- KeyMap.lookup key fields ->
          let changed = JSON.Object (KeyMap.insert "renamed" v (KeyMap.delete key fields))
          in fromJSON (toJSON original) == Success original &&
             case fromJSON changed `asTypeOf` Success original of
               Error _ -> True
               Success _ -> False
        _ -> False
      each key xs = not (null xs) && all (rejectsRename key) xs
  check "the atlas decoder rejects renamed cell, pair, interaction and member fields" $
    let index = atlas catalogue
        cells = concat [cs | AT.Cube _ _ cs _ <- atlasSlices index]
        members = Map.elems (P.reportMembers (atlasParallel index))
    in each "unitFree" cells && each "converse" cells && each "categorical" (atlasPairs index) &&
       each "implementations" (atlasInteractions index) && each "name" members
  check "the projection decoder rejects a renamed field even when the old value was optional" $
    let Research.Publication review _ _ notes _ _ = findings catalogue
        relations = Map.elems (R.relations review)
    in each "subject" notes && each "laws" [r | r <- relations, Just _ <- [R.laws r]]
  check "unclassified fields in a parallel report or its research evidence cannot reach review" $
    strict (atlasParallel (atlas catalogue)) && strict (findings catalogue)
  check "a new field in the journey or a review relation must be declared" $
    let Research.Publication r j _ _ _ _ = findings catalogue
    in strict j && strict r && not (null (R.milestones j)) && not (Map.null (R.relations r)) &&
       all strict (R.milestones j) && all strict (R.corners j) &&
       all strict (R.relations r) && all strict (R.counterexamples r)
  check "slot trials, carriers and experiments have strict published shapes" $
    let slots = P.reportSlots (atlasParallel (atlas catalogue))
        trials = concatMap P.slotTrials (Map.elems slots)
        experiments = Research.publishedExperiments (findings catalogue)
    in not (null trials) && not (null experiments) && all strict experiments && all strict slots &&
       all (\t -> strict t && strict (P.trialDomain t)) trials
  check "a substituted release lock is rejected by the exporter" $
    checkBuild inputs catalogue { nixpkgs = Text.replicate 40 "0" } == Left "Unexpected nixpkgs revision"
  check "a finding must cite an existing claim" $
    let evidence = findings catalogue
        broken = case Research.publishedNotes evidence of
          x:xs -> evidence { Research.publishedNotes = x { Research.cites = ["class/Absent"] } : xs }
          [] -> evidence
    in case checkBuild inputs catalogue { findings=broken } of
         Left err -> "Missing claim" `Text.isInfixOf` err
         _ -> False
  check "a slot without its published filler trials is rejected" $
    let a = atlas catalogue
        wire = (atlasParallel a) { P.reportSlots = Map.empty }
    in isLeft (checkBuild inputs catalogue { atlas = a { atlasParallel = wire } })
  check "an unrelated law cannot link extract and bind across slots" $
    let bad = P.Mixed "Comonad.extract" "Monad.>>=" [LawRef (ClassOwner Alt) "Associativity"]
        a = atlas catalogue
        wire = (atlasParallel a) { P.reportMixed = [bad] }
    in isLeft (checkBuild inputs catalogue { atlas = a { atlasParallel = wire } })
  bytes <- either (fail . Text.unpack) pure (checkedExport inputs catalogue)
  let encoded = toJSON catalogue
      sources = lawSources catalogue
      invalid key value = case encoded of
        JSON.Object o -> case fromJSON (JSON.Object (KeyMap.insert key value o)) :: Result Catalogue of
          Error _ -> True
          Success _ -> False
        _ -> False
      broken other = case fromJSON (toJSON other) :: Result Catalogue of
        Error _ -> True
        Success _ -> False
      rejects src = isLeft (checkBuild inputs catalogue { lawSources = src })
      rejectReading record = broken catalogue { lawRecord = record }
      classRefs c = concatMap identifiers (laws (documentation (concepts catalogue Map.! Class c)))
      erase (MethodRef Category "id") = builtin QId
      erase ref = ref
  check "the exported separators come from the GHC reading" $
    isLeft (checkBuild inputs catalogue { atlas = (atlas catalogue) { atlasContextGaps = [] } })
  check "an interaction references a book law on the named carrier" $
    case atlasInteractions (atlas catalogue) of
      i:rest ->
        let orphan = i { AT.interactionLaws = [LawRef (ClassOwner Alt) "not in the book"] }
            altered = (atlas catalogue) { atlasInteractions = orphan:rest }
        in case fromJSON (toJSON catalogue { atlas = altered }) :: Result Catalogue of
             Error msg -> "Unknown law or carrier" `Text.isInfixOf` Text.pack msg
             _ -> False
      _ -> False
  check "a round trip cannot double as a second obligation in the same interaction" $
    case atlasInteractions (atlas catalogue) of
      i:rest | Just (AT.RoundTrips side _) <- AT.interactionBinary i ->
        let changed = i { AT.interactionLaws = [side] }
            altered = (atlas catalogue) { atlasInteractions = changed:rest }
        in case fromJSON (toJSON catalogue { atlas = altered }) :: Result Catalogue of
             Error msg -> "Duplicate law in interaction" `Text.isInfixOf` Text.pack msg
             _ -> False
      _ -> False
  check "only resolved exports determine public homes in keys and supporting statements" $
    all (not . portableAddress) ["ghc-internal:Max", "search/Alt/x/ghc-internal:Par1",
      "containers:Data.Sequence.Internal.Seq", "search/Alt/x/containers:Data.Sequence.Internal.Seq"] &&
    all portableAddress ["GHC.Types.:", "base:GHC.Generics.Par1", "containers:Data.Sequence.Internal.Digit",
      "search/Alt/x/containers:Data.Sequence.Internal.Digit", "future-internal:Internal.T"]
  check "compiler-private prerequisite and builtin paths fail decoding" $
    let hidden = Builtin "id" (Global "GHC.Internal.Base" Nothing) :: LawIdentifier
        alter entry = entry { documentation = doc { instances = map rewrite (instances doc) } }
          where doc = documentation entry
        rewrite i = i { instanceType = "GHC.Internal.Ix.Ix i => " <> instanceType i }
    in case fromJSON (toJSON hidden) :: Result LawIdentifier of
      Error _ ->
        let private = catalogue { concepts = Map.adjust alter (Class Functor) (concepts catalogue) }
        in broken private && isLeft (checkBuild inputs private)
      Success _ -> False
  check "publication rejects a model that decodes to a different declaration" $
    let change entry@Typeclass{} = entry { moduleName = "Another.Module" }
        change entry = entry
        altered = catalogue { concepts = Map.adjust change (Class Functor) (concepts catalogue) }
    in encode altered == bytes && checkBuild inputs altered == Left "Catalogue changed during the JSON round trip"
  check "a builtin cannot cover a method of the same name" $
    methodCoverage Category (classRefs Category) Map.empty == Right () &&
    isLeft (methodCoverage Category (map erase (classRefs Category)) Map.empty)
  check "other instances neither cover the owner nor require a local qualifier enumeration" $
    let other :: LawIdentifier
        other = Specialised Functor "fmap" (Specialisation "NewCarrier")
    in isLeft (checkMethodUses Functor ["fmap"] [other] Map.empty) &&
       fromJSON (toJSON other) == Success other && spelling other == "NewCarrier.fmap"
  check "every printer role occurs exactly once and rejects unknown tags" $
    let get k (JSON.Object o) = KeyMap.lookup k o
        get _ _ = Nothing
        reject book symbols = invalid "lawBook" (JSON.Object (KeyMap.insert "symbols" (toJSON symbols) book))
    in case get "lawBook" encoded of
      Just obj@(JSON.Object book) -> case fmap fromJSON (get "symbols" obj) of
        Just (Success rows) ->
          let eraseRole (sym,op,_) = (sym,op,Nothing :: Maybe Text.Text)
              testRole row other =
                let replace r = reject book (map (\x -> if x == row then r else x) rows)
                    (sym,op,_) = row
                in replace (eraseRole row) && replace (sym,op,Just "unknown") &&
                   reject book (map (\x -> if x == other then let (s,o,_) = x; (_,_,tag) = row in (s,o,tag) else x) rows)
              tagged = [t | t@(_,_,Just _) <- rows :: [(JSON.Value,JSON.Value,Maybe Text.Text)]]
          in case tagged of a:b:rest -> testRole a b && all (`testRole` a) (b:rest); _ -> False
        _ -> False
      _ -> False
  check "lawless exceptions must be exact, named and justified" $
    let ls = filter (`notElem` [MethodRef Profunctor "#.",MethodRef Profunctor ".#"]) (classRefs Profunctor)
        missing = Map.fromList [("#.","first cast"),(".#","second cast")]
    in Map.null (lawless (sources Map.! Class Profunctor)) &&
       methodCoverage Profunctor ls missing == Right () &&
       all (isLeft . methodCoverage Profunctor ls)
        [Map.empty, Map.insert "#." " " missing, Map.insert "dimap" "extra" missing] &&
       broken catalogue { lawSources = Map.adjust (\s -> s { lawless = missing }) (Class Profunctor) sources }
  let audit = lawRecord catalogue
      mapClasses f p = p { pkgModules =
        [m { modClasses = map f (modClasses m) } | m <- pkgModules p] }
      clear c = c { clsDoc = [], clsMethods = [(n,[]) | (n,_) <- clsMethods c] }
      clearModule m = m { modInstances = [], modHeader = [], modSections = [], modFunctions = [], modAdditional = [] }
      empty = assemble
        [mapClasses clear p { pkgModules = map clearModule (pkgModules p) }
        | p <- recordPackages audit] [] [] []
      regroup tree ps =
        let r = assemble ps (documents tree) (ourStatements tree) (unread tree)
        in r { slotRuns = slotRuns tree, recordReadings = recordReadings r ++ [e | e@LocalReading{} <- recordReadings tree] }
      edit f tree = regroup tree (map f (recordPackages tree))
      withDocs tree ds = assemble (recordPackages tree) ds (ourStatements tree) (unread tree)
      digest = Text.replicate 64 "a"
      functorDocs f = edit (mapClasses (\c -> if clsName c == Functor then f c else c))
      wrongVersion p = p { pkgVersion = "0" }
      -- Keep every declaration and every valid module name. Only the
      -- association of classes with their modules is wrong.
      wrongModule p = case pkgModules p of
        m:n:ms -> p { pkgModules = m { modName = modName n } : n { modName = modName m } : ms }
        _ -> p
      withoutMethod c = c { clsMethods = filter ((/= "fmap") . fst) (clsMethods c) }
      withoutSections p = p { pkgModules = [m { modSections = [] } | m <- pkgModules p] }
      lawIndex = Map.fromList [(LawRef (ClassOwner c) (M.name l),l)
                           | (Class c,t) <- Map.toList (concepts catalogue), l <- laws (documentation t)]
      ref = LawRef (ClassOwner Functor) "Identity"
      statement d = EditorialStatement "An independent argument." (d :| []) (exampleEdition catalogue)
      expected = equation (Law "Identity" [] (Conclusion (Ref (MethodRef Functor "fmap") :@ Ref (builtin QId)) (Ref (builtin QId)) []))
      review q = Review [] q q expected
      claim q = Claim q (Written ref Required (review q))
      passagesOf es = [Passage t (Site 3 Nothing) (d :| []) ("source",1) | Claim t d <- es]
      sample es = functorDocs (\c -> c { clsDoc = passagesOf es }) empty
      one = [(ref,expected)]
      readOne es = validateReadings (sample es) one
      rejectsTree tree = isLeft (validateReadings tree [])
  check "empty readings are mandatory, unique, versioned and attached to declarations" $
    validateReadings empty [] == Right () &&
    null (lawSections empty) && not (null (lawSections audit)) &&
    all rejectsTree
      [edit wrongVersion empty, edit wrongModule empty, functorDocs withoutMethod empty,
       functorDocs (\c -> c { clsMethods = clsMethods c ++ clsMethods c }) empty,
       edit (\p -> p { pkgModules = [] }) empty, regroup empty (recordPackages empty ++ recordPackages empty)] &&
    rejectReading (functorDocs withoutMethod audit) &&
    rejectReading (edit withoutSections audit) &&
    rejectReading ((withDocs audit []))
  check "precise references can address a part of a read source or an unread pinned file" $
    let link l = Claim ("see " <> Text.pack (show l)) (Refers l "also required")
        target = ClassTarget Functor
        cited = Citation "Title" ["Author"] (Just 2025) "https://example.org/"
        viaReport = sample [link (DocumentTarget "report")]
        terminal = (link target) { docDisposition = Outside Leastness "Order required" }
        at l e = (l,NE.fromList (passagesOf [e]))
        doc = Document "report" cited (Doi "10.1234/article" digest) [at (Page 2) terminal,at (Section "Proof") (link (ClassTarget Applicative))]
        tree = (withDocs viaReport [doc])
        revisit = doc { entries = at (Equation "2a") (link target) : entries doc }
        referFromMethod c = c { clsMethods = [(n,passagesOf [link target | n == "fmap"]) | (n,_) <- clsMethods c] }
        aModule = "Data.Traversable"
        seeAlso p = p { pkgModules =
          [if modName m == aModule then m { modSections = [("also",passagesOf [link (DocumentTarget "report")])] }
           else m | m <- pkgModules p] }
        viaModule = edit seeAlso empty
        back = doc { entries = [at (Page 2) (link (ModuleTarget aModule))] }
        retrieved = Retrieved "https://example.org" "2025-01-01"
        pending dest key = (sample [link dest]) { unread = [("pending",key)] }
        file = DocumentTarget "pending"
        archived = Just "https://archive.example.org/page"
    in validateReadings tree [] == Right () &&
       rejectsTree (withDocs tree [doc { pin = ModuleSource "base" (packages catalogue Map.! Base) aModule }]) &&
       and [validateReadings (pending file (retrieved a digest)) [] == Right ()
           | a <- [Nothing,archived]] &&
       validateReadings (sample [link (ModuleTarget aModule)]) [] == Right () &&
       validateReadings (pending (Within file (Section "Naturality")) (ReleaseFile "base" (packages catalogue Map.! Base) "doc/Laws.md")) [] == Right () &&
       validateReadings (pending (Within file (Equation "3")) (ArXiv "1202.2919v1" digest)) [] == Right () &&
       all rejectsTree [pending file (ReleaseFile "base" "1" "doc/Laws.md"),
         pending file (ArXiv "1202.2919v1" ""),
         pending file (Doi "10.1234/article" "bad"),
         pending file (ReleaseFile "base" (packages catalogue Map.! Base) "../notes"),
         pending file (GitRevision "https://example.org/r" "main" "Laws.md"),
         pending (Within file (Page 0)) (ReleaseFile "base" (packages catalogue Map.! Base) "Laws.md"),sample [link (Within target (Section "Loop"))]] &&
       validateReadings ((withDocs viaModule [doc])) [] == Right () &&
       null (lawSections viaModule) &&
       lawSections (edit (\p -> p { pkgModules = [if Functor `elem` map clsName (modClasses m)
         then m { modSections = [("equations",passagesOf [claim "fmap id = id"])] } else m | m <- pkgModules p] }) empty)
           == [(Functor,"equations")] &&
       all rejectsTree [viaModule, (withDocs viaModule [back]),
         sample [link target], sample [link (ModuleTarget "missing")], viaReport,
         functorDocs referFromMethod empty, (withDocs tree [revisit]),
         (withDocs tree [doc,doc]), (withDocs tree [doc { entries = [at (Page 0) terminal] }]),
         (withDocs tree [doc { documentId = "different" }]),
         (withDocs tree [doc { pin = ArXiv "1202.2919" digest }]),
         (withDocs tree [doc { pin = GitRevision "https://example.org/repo" "main" "README.md" }]),
         (withDocs tree [doc { pin = retrieved (Just "") digest }]),
         (withDocs tree [doc { pin = retrieved Nothing "deadbeef" }]),
         (withDocs tree [doc { pin = Release "pkg" "" }])]
  check "the presentation cites the reviewed work and the exact location" $
    case concepts catalogue Map.! Form Monoidal of
      Presentation (PaperSource c (Section "7")) body ->
        let changeCitation d = if citation d == c then d { citation = c { authors = reverse (authors c) } } else d
            changeSection d = if citation d == c then d { entries = [(Page 7,ps) | (_,ps) <- entries d] } else d
            changed f = withDocs audit (map f (documents audit))
        in url c == "https://www.staff.city.ac.uk/~ross/papers/Applicative.pdf" &&
           publication audit Monoidal == PaperSource c (Section "7") &&
           publication (changed changeCitation) Monoidal /= PaperSource c (Section "7") &&
           publication (changed changeSection) Monoidal /= PaperSource c (Section "7") &&
           not (null (laws body))
      _ -> False
  let good = claim "fmap id = id"
      correct q = review q
      explain q rs = Claim q (Written ref Required ((review q) { reasons = rs }))
      why = Interpretation "The Boolean test motivates a term equation."
      invalidReview change = isLeft (readOne [Claim "fmap id = id" (Written ref Required (change (correct "fmap id = id")))])
  check "a quoted equation is a literal part of the passage" $
    readOne [good { docPassage = "Identity: fmap id = id" }] == Right () &&
    isLeft (readOne [good { docPassage = "Identity: fmap id  = id" }]) &&
    invalidReview (\a -> a { raw = "" })
  check "Haddock markup alone needs no reason, the rendering is pinned independently" $
    let q = "@'fmap' 'id'@ = 'id'"
        mark v = readOne [Claim q (Written ref Required v)]
        plain = Review [] q "fmap id = id" expected
    in mark plain == Right () &&
       isLeft (mark plain { reasons = [Notation "Quotes"] }) &&
       isLeft (mark plain { rendered = "fmap  id = id" }) &&
       isLeft (mark plain { rendered = q, reasons = [Notation "Quotes"] }) &&
       renderHaddock "'x' \\<$> /f/ __x__" == "x <$> f x"
  check "the stored printout must exactly match the sole typed printer, including for errata" $
    expected == "fmap id ≡ id" && invalidReview (\a -> a { printed = "fmap id = id" }) &&
    invalidReview (\a -> a { printed = "fmap id ≡  id" }) &&
    readOne [explain "fmap id = bad" [Erratum "Wrong right side"]] == Right () &&
    isLeft (readOne [Claim "wrong" (Written ref Required (Review [Erratum "Wrong side"] "wrong" "wrong" "fmap id ≡ bad"))])
  check "only whitespace runs and the equivalence sign compare equal, and judgments are never replayed" $
    all ((== Right ()) . readOne . pure)
      [good,claim "fmap  id ≡\n id",explain "fmap id == id" [why],
       explain "(fmap id) = id" [Erratum "The reviewer records a correction"],
       Claim "Identity in prose" (Written ref Required (Review [Formalised "Use the identity function."] "Identity in prose" "Identity in prose" expected))] &&
    all (isLeft . readOne . pure)
      [claim "fmapid = id",claim "fmap id == id",claim "fmap id ≣ id",claim "(fmap id) = id",
       explain "fmap id ≡ id" [why], explain "fmap id == id" [Notation " "],
       Claim "Explanation" (Written ref Required (Review [] "Explanation" "Explanation" expected))]
  check "follow module references transitively, including instance docs, and record all unread targets" $
    let link k = Passage "See here" (Site 1 Nothing) (Refers k "Dependency" :| []) ("link",1)
        named n = ModuleTarget ("Data." <> n)
        add p | pkgName p == Base = p { pkgModules = pkgModules p ++
                    [ModuleDocs "Data.Linked" [] [] [] [("C []",[link (named "Last")])] [] [],
                     ModuleDocs "Data.Last" [] [] [] [] [] []] }
              | otherwise = p
        start = functorDocs (\c -> c { clsDoc = [link (named "Linked")] }) empty
        reached = edit add start
        target = ("article",ArXiv "1202.2919v1" digest)
        roots v = empty { unread = [("base",Release "base" v),("manual",ReleaseFile "base" v "README.md")] }
        todo = functorDocs (\c -> c { clsDoc = [link (DocumentTarget "article")] }) empty
    in validateReadings reached [] == Right () && validateReadings start [] == Left "Derived module not read: Data.Linked" && rejectsTree (edit add empty) &&
       rejectsTree (edit (\p -> if pkgName p == Base then p {pkgModules = init (pkgModules p)} else p) reached) &&
       rejectsTree todo && validateReadings todo { unread = [target] } [] == Right () &&
       validateReadings (roots (packages catalogue Map.! Base)) [] == Right () && rejectsTree (roots "0") &&
       rejectsTree empty { unread = [target] } && rejectsTree todo { unread = [target,target] }
  check "only a written assertion has a printed form" $
    let obj = toJSON (Outside Leastness "Order required")
        extra (JSON.Object o) = JSON.Object (KeyMap.insert "printed" (toJSON expected) o)
        extra v = v
        decode v = eitherDecode (encode v) :: Either String ReadingItem
    in not (isLeft (decode obj)) && isLeft (decode (extra obj))
  check "one assertion per source and law, independent of the owner" $
    let other = functorDocs (\c -> c { clsMethods = [(n,passagesOf [good | n == "fmap"]) | (n,_) <- clsMethods c] }) (sample [good])
        split = Passage (docPassage good) (Site 3 Nothing)
          (docDisposition good :| [Written ref Ideal (review (docPassage good))]) ("split",1)
        again = functorDocs (\c -> c { clsDoc = [p { site = Site n Nothing } | n <- [3,7], p <- clsDoc c] }) (sample [good])
    in validateReadings other one == Right () && validateReadings again one == Right () &&
       isLeft (readOne [good,good]) &&
       isLeft (validateReadings (functorDocs (\c -> c {clsDoc = [split]}) empty) one) &&
       isLeft (validateReadings ((sample [good]) { ourStatements = [statement (Original ref Derived Structural)] }) one) &&
       lawLocations other == Map.singleton ref (Set.fromList [ClassDoc Functor,MethodDoc Functor "fmap"]) &&
       broken catalogue { lawCases = drop 1 (lawCases catalogue) } &&
       rejectReading audit { ourStatements = drop 1 (ourStatements audit) }
  check "invalid locked package set" (invalid "nixpkgs" (toJSON ("missing" :: String)))
  check "a different release round-trips, but cannot be published as this build" $
    let note = "An observation from a later edition."
        release = (edit wrongVersion audit) { ourStatements = ourStatements audit ++
          [EditorialStatement note (Explains Functor :| []) (exampleEdition catalogue)] }
        future = catalogue { packages = Map.map (const "0") (packages catalogue), lawRecord = release,
          lawSources = Map.adjust (\s -> s { notes = notes s ++ [note] }) (Class Functor) sources }
    in checkBuild inputs future == Left "Unexpected package versions" &&
       eitherDecode (encode future) == Right future &&
       invalid "lawAssessment" (toJSON ([] :: [Int]))
  check "every class has an article and a valid selection" $
    Map.keys sources == map Class localIds &&
    rejects (Map.delete (Class Functor) sources) &&
    rejects (Map.adjust (\s -> s { selection = ForLaw "unknown" }) (Class Category) sources) &&
    rejects (Map.adjust (\s -> s { selection = Excerpt " " }) (Class Monad) sources) &&
    rejects (Map.adjust (\s -> s { notes = [] }) (Class KeyZip) sources)
  check "every law needs a statement, including a law of our own" $
    let own = statement (Original ref Derived Structural)
        ours = empty { ourStatements = [own] }
    in validateReadings ours one == Right () &&
       isLeft (validateReadings empty one) && isLeft (validateReadings ours []) &&
       isLeft (validateReadings (ours { ourStatements = [own,own] }) one)
  check "the module universe is independent of the readings" $
    let missing p = p { pkgModules = drop 1 (pkgModules p) }
        missingOne = case recordPackages empty of
          p:ps -> regroup empty (missing p:ps)
          [] -> empty
    in rejectsTree missingOne
  check "scope is independent of outcomes, rejects conflicts and checks statement identity" $
    let sampleFor fs = (sample [good { docDisposition = Written ref f (review "fmap id = id") } | f <- fs])
          { ourStatements = [statement (ExpectationFor "proof" (LawSubject ref) Differs ["Example"])] }
        observation = Observation (LawSubject ref) ["Example"] "x = 0" "proof" "0" "error" Sampled
        verify record t = () <$ validateEvidence lawIndex (\r h -> r == ref && h == ["Example"]) record [t]
        reading = sampleFor [Required]
        named = Only (NamedHead "Example" [] :| [])
        decision fs = (Map.! ref) <$> decisions lawIndex (sampleFor fs) [observation]
        fails fs = (violations <$> decision fs) == Right [["Example"]]
    in verify reading observation == Right () && fails [Required] && fails [Ideal,named] &&
       (violations <$> decision [Ideal]) == Right [] &&
       let heads = NamedHead "Example" [] :| []
           scoped = sampleFor [Required,UpToLaziness heads]
           result xs = (Map.! ref) <$> decisions lawIndex scoped xs
           level xs = fmap (fst . (`atCarrier` ["Other"])) (result xs)
           match headId = observation { caseInstance = [headId], caseRight = "0" }
       in level [match "Example"] == Right ByLaws &&
          level [observation, match "Other"] == Right ByLaws &&
          let witness xs = exhaustive (LawSubject ref) ["Other"] "Bool" "test" (checkInputs xs (const True))
              booleans = witness [False,True]
          in level [booleans] == Right Checked &&
             fmap ((\d -> atCarrier d ["Example"])) (result [booleans]) == Right (ByType,LazyOnly) &&
             fmap mappingLevel (result [booleans]) == Right ByLaws &&
             all (\xs -> level [witness xs] == Right ByLaws) [[],[True],[False,False]] &&
             isLeft (result [booleans { caseInput = "" }]) &&
             isLeft (result [booleans { caseLeft = "1", caseRight = "1" }]) &&
          level [match "Example", observation { caseInstance = ["Other"] }] == Right ByType &&
          fails [Ideal,FailsAt heads] && fails [named,FailsAt heads] &&
          fails [UpToLaziness heads,FailsAt heads] &&
          (fmap (\d -> not (binds d ["Example"]) && null (violations d) && lazyInstances d == NE.toList heads)
             (decision [Required,UpToLaziness heads]) == Right True) &&
       all fails [[Required,Ideal],[named,Required]] &&
       all (isLeft . verify reading) [observation { caseSupport = "unknown" },
         observation { caseRight = "0" }, observation { caseInstance = ["Other"] }] &&
       isLeft (verify reading { ourStatements = [] } observation)
  check "finite observations count the actual inputs even when all outputs are equal" $
    let trial xs = exhaustive (LawSubject ref) ["Test"] "Bool" "test" (checkInputs xs (const True))
        scope xs = toJSON (caseScope (trial xs))
        expectedInputs ds xs = JSON.object ["kind" JSON..= ("exhaustive" :: Text.Text),
                                         "axes" JSON..= [ds :: [Text.Text]],
                                         "evaluatedInputs" JSON..= map (:[]) (xs :: [Text.Text])]
        forged = "{\"kind\":\"exhaustive\",\"contents\":[\"Bool\",[\"x\",\"y\"]]}"
    in scope [False,False] == expectedInputs ["False","False"] ["False"] &&
       scope [False,False,True] == expectedInputs ["False","False","True"] ["False","True"] &&
       caseLeft (trial [False,False,True]) == "3" &&
       isLeft (eitherDecode forged :: Either String WitnessScope)
  check "a certificate must derive each equality of the referenced term" $
    let pair = [False,True]
        chain :: Law
        chain = Law "Identity" [ForAll ("f" :| ["x","y"]),Assuming "x" "y"]
          (Conclusion ("f" :@ "x") ("f" :@ "y") ["f" :@ "x"])
        step = Congruence Reflexivity (Hypothesis 0)
        derivation = step :| [Symmetry step]
        record = empty { ourStatements = [statement (Original ref Proposed Structural),
                          statement (ExpectationFor "example" (LawSubject ref) Agrees ["Test"])] }
        proof steps xs = provedTrial steps (LawSubject ref) ["Test"] "x = y" "example" (checkInputs xs (const True))
        prove row table = fmap ((`atCarrier` ["Test"]) . (Map.! ref)) $
          validateEvidence table (\_ _ -> True) record [row]
        -- Mutate the wire, keeping the derivation and both counts intact.
        rejectsScope row field value = case toJSON (caseScope row) of
          JSON.Object obj -> case fromJSON (JSON.Object (KeyMap.insert field value obj)) of
            Success scope -> isLeft (prove row { caseScope = scope } positive)
            _ -> False
          _ -> False
        tamperedDomain row = rejectsScope row "evaluatedInputs" (toJSON [["False" :: Text.Text],["outside"]]) &&
                      rejectsScope row "axes" (toJSON [["False" :: Text.Text,"True","extra"]])
        finite = exhaustive (LawSubject ref) ["Test"] "x = y" "example" (checkInputs pair (const True))
        positive = Map.singleton ref chain
        bogus = proof (Reflexivity :| []) pair
        prose = "{\"kind\":\"proof\",\"contents\":[\"Both sides reduce to x\",[\"0\",\"1\"]]}"
    in tamperedDomain finite && tamperedDomain (proof derivation pair) &&
       prove (proof derivation pair) positive == Right (Proved,Passed) &&
       prove (proof derivation [False]) positive == Right (ByType,Vacuous) &&
       prove (bogus { caseScope = Sampled }) lawIndex == Right (ByType,SampleOnly) &&
       isLeft (prove bogus lawIndex) && isLeft (prove (proof derivation pair) lawIndex) &&
       isLeft (eitherDecode prose :: Either String WitnessScope) &&
       let certificate = caseScope (proof derivation pair)
       in eitherDecode (encode certificate) == Right certificate &&
       all (not . derives chain) [step :| [],step :| [step],step :| [Symmetry step,step],
         Congruence Reflexivity (Hypothesis 1) :| [Symmetry step],
         Congruence (Hypothesis 0) Reflexivity :| [Symmetry step]]
  check "a proved presentation term survives export with its class dictionary" $
    let form = Form Join
        owner = PresentationOwner Join
        target = LawRef owner "Naturality"
        -- An implication whose conclusion is exactly its hypothesis.
        assume l@(Law n ps (Conclusion x y [])) | n == lawName target = l { premises = ps ++ [Assuming x y] }
        assume l = l
        revise entry = let doc = documentation entry in entry { documentation = doc { laws = map assume (laws doc) } }
        record = lawRecord catalogue
        s h = statement (ExpectationFor "presentation" (LawSubject target) Agrees h)
        fixture headId step = catalogue
          { concepts = Map.adjust revise form (concepts catalogue)
          , lawRecord = record { ourStatements = ourStatements record ++ [s headId] }
          , lawCases = sortOn (\t -> (caseSubject t, caseInstance t)) $ provedTrial (step :| []) (LawSubject target) headId "Bool" "presentation"
                         (checkInputs [False,True] (const True)) : lawCases catalogue }
        decode = eitherDecode . encode :: Catalogue -> Either String Catalogue
    in case instances (documentation (concepts catalogue Map.! Class Bind)) of
      DeclaredInstance h _ _ : _ ->
        let c = fixture h (Hypothesis 0)
        in fmap ((\d -> atCarrier d h) . (Map.! target)) (lawAssessment c) == Right (Proved,Passed) &&
           decode c == Right c && isLeft (decode (fixture ["unknown"] (Hypothesis 0))) &&
           isLeft (lawAssessment (fixture h Reflexivity))
      _ -> False
  check "relabelling a passing book sample as proved fails on input" $
    let rows = lawCases catalogue
        forge t = provedTrial (Reflexivity :| []) (caseSubject t) (caseInstance t) (caseInput t)
                    (caseSupport t) (checkInputs [False,True] (const True))
    in case [t | t <- rows, caseScope t == Sampled, caseOutcome t == Agrees] of
         t:_ -> case fromJSON (toJSON catalogue {lawCases = [if r == t then forge r else r | r <- rows]}) :: Result Catalogue of
           Error msg -> "Invalid derivation" `Text.isInfixOf` Text.pack msg
           _ -> False
         _ -> False
  check "a counterexample outranks checks on its own carrier alone, including conjectures" $
    let record = empty { ourStatements = [statement (Original ref Proposed Structural)] }
        trial h = exhaustive (LawSubject ref) [h] "Bool" "test" (checkInputs [False,True] idempotent)
        idempotent b = not (not b) == b
        failed = (trial "A") { caseInput = "False",caseRight = "1",caseScope = Sampled }
        rows = [trial "A", trial "B", failed]
        right ts = (Map.! ref) <$> decisions lawIndex record ts
        valid d = atCarrier d ["A"] == (ByType,Falsified) && atCarrier d ["B"] == (Checked,Passed) &&
                  atCarrier d ["C"] == (ByType,Untested) && mappingLevel d == ByType && null (violations d)
    in all (\ts -> (valid <$> right ts) == Right True) (permutations rows)
  check "a failed search cannot lose both its observation and its projection" $
    let failed = [w | (r,heads) <- Map.toList (trialCoverage catalogue), (h,_,Just w) <- heads,
                      [w] == [caseSupport t | t <- lawCases catalogue,
                              caseSubject t == LawSubject r, caseInstance t == h]]
        dropLink w s = do
          ds <- NE.nonEmpty [d | d <- NE.toList (conclusions s), case d of
                              ExpectationFor k _ _ _ -> w /= k
                              _ -> True]
          pure s { conclusions = ds }
    in case failed of
      w:_ ->
        let record = lawRecord catalogue
            changed = catalogue { lawCases = filter ((/= w) . caseSupport) (lawCases catalogue)
                                , lawRecord = record { ourStatements =
                                    [x | s <- ourStatements record, Just x <- [dropLink w s]] } }
        in case eitherDecode (encode changed) :: Either String Catalogue of
             Left problem -> "Invalid observation coverage" `Text.isInfixOf` Text.pack problem
             Right _ -> False
      [] -> False
  check "generated tests find failures independently of the curated examples" $
    let probed t = (caseSubject t,caseInstance t) `elem`
          [(LawSubject r,h) | (r,heads) <- Map.toList (trialCoverage catalogue), (h,n,_) <- heads, n > 0]
        found t = probed t && caseOutcome t == Differs && "search/" `Text.isPrefixOf` caseSupport t
        verdict t = case caseSubject t of
          LawSubject r -> (Map.! r) <$> lawAssessment catalogue
          ProposalSubject _ -> Left "not a law"
    in any (\t -> found t && (obligation <$> verdict t) == Right Desirable) (lawCases catalogue) &&
       any (\t -> found t && (elem (caseInstance t) . violations <$> verdict t) == Right True) (lawCases catalogue) &&
       isLeft (checkBuild inputs catalogue { trialCoverage = Map.empty })
  check "a generic counterexample needs a unique disposition consistent with its scope" $
    let changeVerdicts f = audit { ourStatements = [s { conclusions = ds } | s <- ourStatements audit,
                        Just ds <- [NE.nonEmpty (concatMap f (NE.toList (conclusions s)))]] }
        badVerdicts f = isLeft (validateEvidence lawIndex (\_ _ -> True) (changeVerdicts f) (lawCases catalogue))
        change f j@Judges{} = f j
        change _ j = [j]
        invert (Judges r h RefutedInstance) = [Judges r h NotRequired]
        invert j = [j]
    in badVerdicts (change (const [])) && badVerdicts (change (\j -> [j,j])) && badVerdicts invert
  let results = lawCases catalogue
      verifyCases ts = () <$ validateEvidence lawIndex (\_ _ -> True) audit ts
      -- Keep every other row and its position intact. Moving the changed
      -- observation to the front would also change the order of evidence.
      replaceCase t changed = [if row == t then changed else row | row <- results]
  check "removing the backing of any actual observation is rejected" $
    not (null results) && verifyCases results == Right () &&
    all (\t -> verifyCases (replaceCase t t { caseSupport = "" }) == Left "Invalid observation support") results
  check "a documented counterexample needs this input, both outputs, and a mismatch" $
    let witnesses = [t | t <- results, LawReading _ es <- lawReadings audit, e <- es,
                         Written _ (Counterexample k) _ <- [docDisposition e], caseSupport t == k]
        rejectsChange t changed =
          checkBuild inputs catalogue { lawCases = replaceCase t changed } == Left "Changed evidence"
        guarded t =
          verifyCases (filter (/=t) results) == Left "Unevaluated witness or unused evidence" &&
          all (rejectsChange t)
            [t { caseInput = "wrong witness" }, t { caseLeft = "other result" },
             t { caseRight = caseLeft t }, t { caseRight = "wrong right side" },
             t { caseSupport = "Only an explanation" }, t { caseInput = Text.take 1 (caseInput t) }]
    in not (null witnesses) && all guarded witnesses
  check "a builtin cannot silently stand for a method in the owner's scope" $
    let render = equationIn M.Arrow
        builtinIdentity = Law "Identity" []
          (Conclusion (Ref (MethodRef M.Arrow "arr") :@ Ref (builtin QId)) (Ref (MethodRef Category "id")) [])
    in render builtinIdentity == "arr id ≡ id" &&
       identifiers builtinIdentity == [MethodRef M.Arrow "arr", builtin QId, MethodRef Category "id"]
  let docs = documentation (concepts catalogue Map.! Class Representable)
      inverses = [l | l <- laws docs, Just _ <- [inversePair l]]
      indexRef = MethodRef Representable "index"
      tabulate = MethodRef Representable "tabulate"
  check "Representable proves each inverse direction once" $
    sort (map inversePair inverses) == sort [Just (indexRef,tabulate),Just (tabulate,indexRef)]
  forM_ inverses $ \target -> do
    let replace alt = Map.adjust (\c -> c { documentation = docs
          { laws = [if l == target then alt else l | l <- laws docs] } }) (Class Representable) (concepts catalogue)
        losesPair alt = atlasSlices (Atlas.atlas (lawRecord catalogue) (lawCases catalogue) (relationships catalogue) (replace alt)) /= atlasSlices (atlas catalogue)
        sameText = target { terms = case terms target of
          Conclusion lhs _ [] -> Conclusion lhs (Variable "id") []
          _ -> error "expected equality" }
        conditional = target { premises = [ForAll ("x" :| ["y"]), Assuming "x" "y"] }
    check "an identically spelled variable cannot prove a strong pair" $
      equation sameText == equation target && inversePair sameText == Nothing && losesPair sameText
    check "identical references in a conditional law do not prove a strong pair" $
      identifiers conditional == identifiers target && inversePair conditional == Nothing && losesPair conditional
    -- Independently corrupt each projection, leaving the other fields intact.
    let corrupt key value = case toJSON target of
          JSON.Object o -> case fromJSON (JSON.Object (KeyMap.insert key value o)) :: Result Law of
            Error _ -> True
            Success _ -> False
          _ -> False
    check "contradictory inverse metadata cannot be decoded" $
      and [corrupt "spans" (toJSON ([] :: [Int])), corrupt "kind" JSON.Null, corrupt "equation" "id", corrupt "identifiers" (toJSON ([] :: [LawIdentifier])),
           broken catalogue { concepts = replace conditional }, broken catalogue { concepts = replace sameText },
           corrupt "terms" (toJSON (foldr (:) [] (terms sameText))),
           corrupt "terms" (toJSON [Variable "x" :: Term LawIdentifier]),
           corrupt "terms" (toJSON ([] :: [Term LawIdentifier]))]
  check "even a consistent singleton conclusion cannot be decoded" $
    isLeft (eitherDecode
      "{\"name\":\"bad\",\"premises\":[{\"kind\":\"forAll\",\"contents\":[\"x\"]}],\"terms\":[{\"kind\":\"variable\",\"contents\":\"x\"}],\"equation\":\"x\",\"identifiers\":[],\"spans\":[\"x\"]}"
      :: Either String Law)
  check "a rendered formula cannot replace the tree" $
    isLeft (eitherDecode "{\"name\":\"bad\",\"kind\":\"leftInverse\",\"equation\":\"id\",\"identifiers\":[]}"
      :: Either String Law)
  check "all class and presentation IDs have matching entries" $
    Map.keys (concepts catalogue) == map Class localIds ++ map Form localIds
  check "complete package metadata" (Map.keys (packages catalogue) == localIds)
  let sourcesByKey = [(Key.fromText (Guide.referenceId item),toJSON item) | item <- Guide.references]
  check "every guide reference reaches its source under a distinct key" $
    case Guide.guide of
      JSON.Object obj | Just (JSON.Object refs) <- KeyMap.lookup "references" obj ->
        KeyMap.size refs == length sourcesByKey &&
        all (\(key,target) -> key /= "" && KeyMap.lookup key refs == Just target) sourcesByKey
      _ -> False
  check "Alt has the SumPairing presentation" $
    any (\r -> case r of Equivalence Alt SumPairing _ -> True; _ -> False) (relationships catalogue)
  check "public dictionary addresses are independent of class labels" $
    let rows = [(k,Text.intercalate "/" ["class",packageName p,m,n])
               | (Class k, Typeclass { package=p, moduleName=m, occurrence=n }) <- Map.toList (concepts catalogue)]
        linked (k,address) = toJSON k == JSON.object ["$class" JSON..= address] && toJSON (Class k) == toJSON k
                      && address /= conceptName (Class k) && eitherDecode (encode address) == Right k
    in not (null rows) && all linked rows && nub (map snd rows) == map snd rows
  check "wire identities may be newer than the local declarations" $
    let futureKey = "class/young-package-internal/New.Internal.Module/ZippedLater"
        renameWire key = Map.findWithDefault key key (Map.fromList
          [(conceptName (Class ZipWithKey),"ZippedLater"),(conceptKey (Class ZipWithKey),futureKey),("$" <> conceptKey (Class ZipWithKey),"$" <> futureKey),(conceptName (Form UnitAndJoin),"Updated presentation"),
           ("ApplyTransformation","ApplyTransformationV2"),("witherable","young-package-internal")])
        future (JSON.Object o) = JSON.Object (KeyMap.fromList
          [(Key.fromText (renameWire (Key.toText k)),future v) | (k,v) <- KeyMap.toList o])
        future (JSON.Array xs) = JSON.Array (fmap future xs)
        future (JSON.String s) = JSON.String (renameWire s)
        future v = v
        wire = future (toJSON catalogue)
    in case fromJSON wire of
      Success c -> toJSON c == wire && isLeft (checkBuild inputs c) &&
        Map.member (Class (ExternalClass futureKey)) (concepts c) &&
        Map.member (Form (ExternalForm "Updated presentation")) (concepts c) &&
        Map.member (ExternalPackage "young-package-internal") (packages c) &&
        ExternalSet "ApplyTransformationV2" `elem` map lawSetId (lawSets c) &&
        broken c { concepts = Map.delete (Class (ExternalClass futureKey)) (concepts c) }
      Error e -> error e
  check "an unrecognised class label cannot become an external dictionary" $
    all (\s -> isLeft (eitherDecode (encode (s::Text.Text)) :: Either String ClassId)) ["NeverDeclared", "class/missing", "Key.Zip"]
  check "empty identities cannot decode" (isLeft (eitherDecode "\"\"" :: Either String ClassId))
  check "a form cannot be a superclass" $
    isLeft (eitherDecode "{\"kind\":\"superclass\",\"superclass\":\"Monoidal\",\"subclass\":\"Monad\",\"constraint\":\"Monoidal m\"}" :: Either String Relationship)

checkOperations :: Catalogue -> IO ()
checkOperations catalogue = do
  -- Categorical order has one row per codomain. This table is independent
  -- of the operational chart used to construct the names.
  let sides = [Side Id Product, Side Id Sum, Side Dual Product, Side Dual Sum]
      rowNames =
        [ ["Apply","Alt","Divise","Decide"]
        , ["SumApply","SumAlt","SumDivise","SumDecide"]
        , ["Undivise","Undecide","Unapply","Unalt"]
        , ["SumUndivise","SumUndecide","SumUnapply","SumUnalt"] ]
      namedCells = [(Operation c d, n) | (d,row) <- zip sides rowNames, (c,n) <- zip sides row]
      distinguish by ops = length ops == Set.size (Set.fromList (map by ops))
      arrows op = (variance op,signature op)
  check "structural names at each coordinate in categorical order" $
    [(op,className op) | op <- binaryOperations] == namedCells &&
    and [Text.toUpper (Text.take 1 label) <> Text.drop 1 label == cls && label /= cls
        | (op,cls) <- namedCells, let label = operationName op]
  check "only variance-qualified arrows distinguish operations" $
    distinguish arrows binaryOperations && not (distinguish signature binaryOperations)
  let at c inner d outer = Operation (Side c inner) (Side d outer)
  let mixed = at Dual Sum Id Product
  check "identical arrow shapes retain different quantified mapping requirements" $
    let apply = at Id Product Id Product
        divise = at Dual Product Id Product
    in signature apply == signature divise &&
       all (\sig -> not (matches (sig apply) (sig divise))) [operationTy,unitTy]
  let ab = fun aTy bTy
  check "function arguments and results associate differently" $
    renderTy (fun ab aTy) == "(a -> b) -> a" &&
    renderTy (fun aTy ab) == "a -> a -> b"
  check "type applications bind tightly on both sides of an arrow" $
    renderTy (fun (fTy (fTy aTy)) (fTy bTy)) == "f (f a) -> f b" &&
    renderTy (fTy (tensor Sum aTy bTy)) == "f (Either a b)"
  check "function types nest under applications and tensor constructors" $
    renderTy (fTy ab) == "f (a -> b)" &&
    renderTy (tensor Sum ab (fTy ab)) == "Either (a -> b) (f (a -> b))" &&
    renderTy (tensor Product ab (unit Product)) == "(a -> b, ())"
  check "domain tensor inside, codomain outside" $
    signature mixed == "(f a, f b) -> f (Either a b)"
  check "dual codomain reverses the arrow" $
    signature (at Id Product Dual Sum) == "f (a, b) -> Either (f a) (f b)"
  check "double dual is covariant and oplax" $
    let op = at Dual Product Dual Product in polarity op == Positive && direction op == Oplax
  check "each witness belongs to exactly one closed operation or unit" $
    let tys = [ty op | op <- binaryOperations, ty <- [operationTy, unitTy]]
    in all (\(Provision _ t _) -> length (filter (== t) tys) == 1) provisions
  -- Compare the guide with the witnesses directly, independently of the
  -- provider lookup. Keep class order, including each class only once.
  timed "providers by operation" $ forM_ binaryOperations $ \op -> do
    let study = Guide.study op
        declared ty = nub [cls | Provision cls t _ <- provisions, t == ty op]
        base = case polarity op of Positive -> Functor; Negative -> M.Contravariant
    checkCase ("mapping class and providers at " ++ show op) $
      Guide.mappingClass study == base &&
      Guide.canonical study == (base `elem` declared operationTy) &&
      Guide.operationClasses study == declared operationTy &&
      Guide.unitClasses study == declared unitTy
  let choice = at Id Sum Id Product
      forms = Guide.conversions (Guide.study choice)
      documented cls = M.operations (M.documentation (M.concepts catalogue Map.! M.Class cls))
      choiceMethods = [(Alt,"<!>"),(Alternative,"<|>"),(MonadPlus,"mplus")]
      resolve = Guide.symbolicConversion documented
      codes subject = [label | Guide.Correspondence method label _ _ _ <- forms, method == subject]
  check "the binary guide conversion survives every provider and conversion order" $
    case (codes (Guide.Method Alt "<!>"), codes (Guide.Method Plus "zero")) of
      ([binary],[nullary]) -> binary /= nullary &&
        and [resolve methods conversions == Just binary
            | methods <- permutations choiceMethods, conversions <- permutations forms]
      _ -> False
  check "a unit conversion, a different method and a provider without operations cannot name choice" $
    let wrongMethod = Guide.Correspondence (Guide.Method Alt "zero") "zero" "" "" []
        stray = Guide.Correspondence (Guide.Method Plus "<!>") "stray" "" "" []
    in Guide.symbolicConversion (const ["<!>"]) choiceMethods [wrongMethod,stray] == Nothing &&
       resolve [(Alternative,"<|>")] forms == Nothing &&
       Guide.symbolicConversion (const []) choiceMethods forms == Nothing &&
       Guide.symbolicConversion (const ["<!>","some"]) choiceMethods forms == Nothing
  check "a counit alone supplies no binary class" $
    let study = Guide.study (at Dual Sum Dual Sum)
    in null (Guide.operationClasses study) && Guide.unitClasses study == [Comonad]
  check "each direction reverses both typed signatures" $
    and [let f = toCategorical (Operational x y Lax w)
             g = toCategorical (Operational x y Oplax w)
         in case (sig f, sig g) of
              (Quant Universal bs [] (App (Former Fun) [a,b]), Quant Universal cs [] (App (Former Fun) [c,d])) ->
                bs == cs && a == d && b == c
              _ -> False
        | x <- universe, y <- universe, w <- universe
        , sig <- [operationTy,unitTy]]
  check "unit signatures follow both tensors and the arrow direction" $
    and [renderTy (snd (splitUniversal (unitTy op))) == lhs <> " -> " <> rhs
        | op@(Operation (Side _ x) (Side _ w)) <- binaryOperations
        , let inside = if x == Product then "f ()" else "f Void"
              outside = if w == Product then "()" else "Void"
              (lhs,rhs) = case direction op of
                Lax -> (outside,inside)
                Oplax -> (inside,outside)]
  let bs = universe :: [Bool]
      ms = Nothing : map Just bs
  check "Apply and Alt conversions on Maybe" $
    and [C.pairFromAp (C.apFromPair (C.pairFromAp (<*>))) (x,y) == ((,) <$> x <*> y)
      && C.merge (C.tag (<|>)) x y == (x <|> y)
      && C.tag (C.merge (C.tag (<|>))) (x,y) == C.tag (<|>) (x,y)
      | x <- ms, y <- ms]
  check "unit conversions" $
    C.pureFromOne (C.oneFromPure Just) True == Just True &&
    C.emptyFromZero (C.zeroFromEmpty Nothing) == (Nothing :: Maybe Bool)
  let both h (Predicate p) (Predicate q) = Predicate (\x -> let (a,b) = h x in p a && q b)
      route h (Predicate p) (Predicate q) = Predicate (either p q . h)
      p1 = Predicate id
      p2 = Predicate not
      split = C.diviseFromPair (C.pairFromDivise both)
      choose = C.decideFromBranch (C.branchFromDecide route)
  check "consumer correspondences and units" $ and
    [getPredicate (split (\x -> (x,not x)) p1 p2) b == b
      && getPredicate (choose Left p1 p2) b == b
      && getPredicate (C.conquerFromOne (C.oneFromConquer (Predicate (const True)))) b
      && getPredicate (C.branchFromDecide route (p1,C.zeroFromConclude (Predicate . (absurd .)) ())) (Left b) == b
    | b <- universe]
  check "injections and projections" $
    C.sumAlt (Left (Just True)) == Just (Left True :: Either Bool Bool)
    && getPredicate (C.sumDivise (Right p1)) ((),True)
    && getPredicate (fst (C.undecide (route id p1 p2))) True
    && C.unapply (Just (True,False)) == (Just True,Just False)
  check "structural alternatives" $ and
    [C.copair (C.restrict (either id not)) e == either id not e
      && C.assemble (C.components (\x -> (x,x))) e == (e,e)
      && C.fromElim (C.toElim id) e == e
    | e <- map Left bs ++ map Right bs]
  let endpoints p = let (x,y) = E.endpoints p in (min x y,max x y)
      cells = sort binaryOperations
  check "every unordered pair has one stable key" $
    sort (map endpoints E.pairs) == [(x,y) | x <- cells, y <- cells, x < y] &&
    distinguish E.pairId E.pairs &&
    all (\p -> let (x,y) = endpoints p in E.pair x y == Just p && E.pair y x == Just p) E.pairs
  check "no loops" $ all (\op -> E.pair op op == Nothing) binaryOperations
  timed "edge generation by chart" $ forM_ universe $ \chartId -> do
    let es = E.edges chartId
        expected = sort [p | p <- E.pairs, length (E.differences chartId p) == 1]
        valid xs = sort xs == expected
        -- The other chart has the same size but different neighbours.
        other = concat [E.edges c | c <- universe, c /= chartId]
    checkCase ("axis flips generate exactly the edges of " ++ show chartId) $
      valid es && not (valid other)
  check "chart-sensitive reversal" $
    let f = at Id Product Id Product
        g = at Dual Product Dual Product
    in case E.pair f g of
         Just p -> E.differences E.OperationalChart p == [E.Z] &&
                   E.differences E.CategoricalChart p == [E.Y,E.Z] && E.reversed p
         Nothing -> False
  let left p = C.projectMap (C.productMap p)
      right p = C.productMap (C.projectMap p)
      unitRight p = C.pointMap (C.discardMap p)
      readers = [id,not] ++ map const bs
  check "Reader identities pointwise" $ and
    [ let (l,r) = left (p,q)
      in l x == p x && r x == q x && right (\t -> (p t,q t)) x == (p x,q x)
    | p <- readers, q <- readers, x <- bs ]
  checkAll "Maybe retraction" (Nothing : [Just (x,y) | x <- bs,y <- bs]) $
    roundTrip C.projectMap C.productMap
  check "Maybe failed section and units" $
    left (Nothing,Just True) == (Nothing :: Maybe Bool,Nothing) &&
    unitRight Nothing == Just ()
  check "list counterexamples" $
    left ([True],[]) == ([],[] :: [Bool]) &&
    right [(1::Int,3::Int),(2,4)] == [(1,3),(1,4),(2,3),(2,4)] &&
    unitRight [] == [()]
  check "each combination of section and retraction has a distinct label" $
    case fromJSON (atlasRoundTripCases (atlas catalogue)) :: Result [(Bool,Bool,Text.Text)] of
      Success rows ->
        let labels = [Text.strip label | (_,_,label) <- rows]
        in sort [(a,b) | (a,b,_) <- rows] == ((,) <$> bs <*> bs) &&
           all (not . Text.null) labels && distinguish id labels
      _ -> False
