{-# LANGUAGE OverloadedStrings #-}
-- Run the assertions once per suite. Avoid specialising the many independent fixtures.
{-# OPTIONS_GHC -O0 #-}

module Main (main) where

import Control.Monad (forM_)
import Data.Aeson (eitherDecode, encode, fromJSON, toJSON, Result (..))
import qualified Data.Aeson as JSON
import qualified Data.Aeson.Key as Key
import qualified Data.Aeson.KeyMap as KeyMap
import Data.Either (isLeft)
import Data.Function (on)
import qualified Data.Text as Text
import Data.List (nub, permutations)
import qualified Data.List.NonEmpty as NE
import Data.List.NonEmpty (NonEmpty (..))
import qualified Data.Map.Strict as Map
import qualified Duality
import qualified Finite
import qualified Kinds
import qualified Reduction
import qualified Printer
import qualified Signatures
import Functorium hiding (Operational, Contravariant, left, right)
import qualified Data.Set as Set
import Functorium.Evidence (Provision (..), providers, provisions)
import qualified Functorium.Atlas as Atlas
import qualified Functorium.Model as M
import qualified Functorium.Laws as Book
import qualified Functorium.Hierarchy as H
import Checked
import qualified Functorium.Normal as Search
import Timing (timed)
import Functorium.Operations
import Functorium.Term hiding (Invariant, Contravariant, Class)
import qualified Functorium.Term as T
import Functorium.Universe (universe,localIds)
import qualified Functorium.Edges as E
import qualified Functorium.Guide as Guide
import qualified Functorium.Interactions as I
import qualified Functorium.Constructions as C
import Data.Functor.Contravariant (Predicate (..))
import Control.Applicative ((<|>))
import Data.Void (absurd)
import Laws (check, checkCase, checkAll, roundTrip)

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
    functorBinder op == f && unitBinders op == [f] && operationBinders op == [f,a,b]
  checkCase ("closed binary signature for " ++ show op) $
    kindOf [] (operationTerm op) == Right Type &&
    renderTerm (operationTerm op) == "forall f a b. " <> signature op
  checkCase ("closed unit signature for " ++ show op) $
    kindOf [] (unitTerm op) == Right Type

var :: Char -> Head
var = Var . singletonName

aTerm, bTerm :: Term
aTerm = App (var 'a') []
bTerm = App (var 'b') []

fTerm :: Term -> Term
fTerm x = App (var 'f') [x]

checkBindingSyntax :: IO ()
checkBindingSyntax = do
  let boundName = singletonName 'a'
      a = Binder boundName Type
      scope tag close =
        check "binder scope extends right and groups in an application or arrow input" $
          renderTerm (fun (close aTerm) (close aTerm)) == "(" <> tag <> ") -> " <> tag &&
          renderTerm (fTerm (close aTerm)) == "f (" <> tag <> ")"
  forM_ [(Universal,"forall a. a"),(Existential,"exists a. a")] $ \(q,tag) ->
    scope tag (quantifyTerm q [a])
  forM_ [(Least,"μ a. a"),(Greatest,"ν a. a")] $ \(fp,tag) ->
    scope tag (Fix fp boundName)
  let hidden = quantifyTerm Existential [a] aTerm
  check "only outer universals are implicit in a signature" $
    splitUniversal hidden == ([],hidden) &&
    splitUniversal (quantifyTerm Universal [a] hidden) == ([a],hidden)

checkQuantifiers :: IO ()
checkQuantifiers = do
  let a = Binder (singletonName 'a') Type
      b = Binder (singletonName 'b') Type
      c = Binder (singletonName 'c') Type
      unary v = T.Arrow v Type Type
      f = Binder (singletonName 'f') (unary T.Covariant)
      g = Binder (singletonName 'g') (unary T.Covariant)
      q = quantifyTerm Universal
      identity = q [a] (fun aTerm aTerm)
      same = (==) `on` factorise
  check "forall scopes over its body and groups under application and on the left of an arrow" $
    renderTerm identity == "forall a. a -> a" &&
    renderTerm (fun identity identity) == "(forall a. a -> a) -> forall a. a -> a" &&
    renderTerm (fTerm (q [a,b] (fun aTerm bTerm))) == "f (forall a b. a -> b)"
  check "opening one quantifier leaves inner scopes intact" $
    splitUniversal (q [b] identity) == ([b],identity) && splitUniversal aTerm == ([],aTerm)
  -- De Bruijn §§4–5. Bound references use positions, free names survive.
  check "alpha-conversion covers applied heads and references to outer binders" $
    same (q [f] (q [a] (fTerm aTerm))) (q [g] (q [b] (App (var 'g') [bTerm]))) &&
    same (q [a] (q [a] aTerm)) (q [a] (q [b] bTerm))
  check "renaming preserves free names and the nearest binding" $
    same (q [a] bTerm) (q [c] bTerm) &&
    not (same (q [a] bTerm) (q [a] (App (var 'c') []))) &&
    not (same (q [a] bTerm) (q [b] bTerm)) &&
    not (same (q [a] (fun aTerm (q [a] aTerm))) (q [a] (fun aTerm (q [b] aTerm))))
  -- Pistone & Tranchini, Fig. 4a and §4.1, Lemma 4.1.
  check "universal binders exchange without identifying distinct variables" $
    let arrow = fun aTerm bTerm
    in same (q [a,b] arrow) (q [b,a] arrow) &&
       same (q [a,b] aTerm) (q [a,b] bTerm) &&
       not (same (q [a,b] arrow) (q [a,b] (fun aTerm aTerm)))
  check "merge adjacent universals even when the product unit exposes them" $
    let arrow = fun aTerm bTerm
        nested = q [b] arrow
    in same (q [a] nested) (q [b,a] arrow) &&
       same (q [a] (tensor Product (unit Product) nested)) (q [b,a] arrow) &&
       same (q [a] (fun aTerm (q [b] bTerm))) (q [a,b] arrow)
  check "exchange moves kinds with their binders after resolving shadowing" $
    let outer = Binder (singletonName 'a') (unary T.Covariant)
        contra = Binder (singletonName 'g') (unary T.Contravariant)
    in same (q [outer] (q [a] aTerm)) (q [a,f] aTerm) &&
       same (q [f] (q [a] (fTerm aTerm))) (q [a,f] (fTerm aTerm)) &&
       not (same (q [f,contra] (fTerm aTerm)) (q [f,contra] (App (var 'g') [aTerm])))
  check "an outer exchange can change the least order of an inner scope" $
    let d = Binder (singletonName 'd') Type
        inner = q [c,d] (tensor Sum (fun aTerm (App (var 'c') []))
                                    (fun bTerm (App (var 'd') [])))
        body = fun aTerm (fTerm inner)
    in same (q [a,b] body) (q [b,a] body)
  check "normalisation under a quantifier respects renaming and nested applications" $
    same (q [a] (tensor Product aTerm (unit Product))) (q [b] bTerm) &&
    same (q [f] (q [a] (fTerm (tensor Sum aTerm (unit Sum)))))
         (q [g] (q [b] (App (var 'g') [bTerm])))
  check "renaming binders cannot change the order of curried input factors" $
    same (q [a,b] (fun (tensor Product aTerm bTerm) aTerm))
         (q [b,a] (fun bTerm (fun aTerm bTerm)))
  check "local variables sort before free variables inside a constructor argument" $
    let one = Normal []
        arg = Normal [Power one (ALocal FZ []), Power one (AApp (var 'b') [])]
        body = Normal [Power one (AApp (var 'f') [arg])]
    in uniqueForm (q [a] (fTerm (tensor Product bTerm aTerm))) ==
       Normal [Power one (AQuant Universal Type [] body)]
  check "quantified factors retain their binder kinds" $
    not (same (q [f] (fTerm (unit Product)))
              (q [Binder (singletonName 'f') (unary T.Contravariant)] (fTerm (unit Product)))) &&
    same (tensor Product identity (unit Product)) identity
  check "remove only vacuous binders, including shadowed names and unused constructors" $
    same (q [a] bTerm) bTerm && same (q [f,a,b] aTerm) (q [a] aTerm) &&
    same (q [a] identity) identity && same (q [] aTerm) aTerm &&
    same (q [a] (tensor Product aTerm (unit Sum))) (unit Sum) &&
    not (same (q [f] (fTerm bTerm)) (fTerm bTerm))
  check "outer occurrences survive vacuous binders and nested constructor arguments" $
    let inner = q [b] (fun bTerm aTerm)
    in same (q [a] (fTerm (q [c] inner))) (q [a] (fTerm inner)) &&
       not (same (q [a] (fTerm inner)) (fTerm inner))
  check "moving a universal out of the result avoids capturing the input" $
    same (fun aTerm identity) (q [b] (fun aTerm (fun bTerm bTerm))) &&
    not (same (fun aTerm identity) (q [a] (fun aTerm (fun aTerm aTerm)))) &&
    not (same (q [a] (fun (fTerm aTerm) aTerm)) (fun (fTerm aTerm) (q [a] aTerm))) &&
    not (same (fun identity bTerm) (q [a] (fun (fun aTerm aTerm) bTerm)))
  check "result quantifiers cross curried inputs and preserve nested scopes" $
    let x = fTerm (q [b] (fun bTerm aTerm))
        y = App (var 'c') []
    in same (q [a,f] (fun x (fun aTerm (q [c] y))))
            (q [a,f,c] (fun (tensor Product x aTerm) y))
  let independent = termsUpTo 1 bTerm (App (var 'c') [])
  timed "quantifier movement and vacuity" $ forM_ independent $ \x -> do
    checkCase ("unused universal over " ++ show x) $ same (q [a] x) x
    forM_ (termsUpTo 1 aTerm bTerm) $ \y ->
      checkCase ("universal in arrow result for " ++ show (x,y)) $
        same (q [b] (fun x (q [a] y))) (q [b,a] (fun x y))

checkYoneda :: IO ()
checkYoneda = do
  let x = App (var 'x') []
      ty n = Binder (singletonName n) Type
      unary n v = Binder (singletonName n) (T.Arrow v Type Type)
      q = quantifyTerm Universal
      at v = q [unary 'f' v]
      co = at T.Covariant
      contra = at T.Contravariant
      allX = q [ty 'x']
      fx = fTerm x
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
    same (co (represented aTerm)) (co (fTerm aTerm)) &&
    same (contra (corepresented aTerm)) (contra (fTerm aTerm)) &&
    not (same (contra (represented aTerm)) (contra (fTerm aTerm))) &&
    not (same (co (corepresented aTerm)) (co (fTerm aTerm)))
  check "invariant and unknown heads do not promise a mapping direction" $
    not (same (at T.Invariant (represented aTerm)) (at T.Invariant (fTerm aTerm))) &&
    not (same (represented aTerm) (fTerm aTerm)) &&
    not (same (corepresented aTerm) (fTerm aTerm))
  check "empty hom families give the initial and terminal arguments" $
    same (co (allX fx)) (co (fTerm zero)) &&
    same (contra (allX fx)) (contra (fTerm one)) &&
    same (allX x) zero && same (allX (fun x x)) one
  check "pure and conclude are represented by their respective units" $
    same (co (allX (fun x fx))) (co (fTerm one)) &&
    same (contra (corepresented zero)) (contra (fTerm zero)) &&
    not (same (co (allX (fun fx x))) (co (fun (fTerm zero) zero)))
  check "hom families combine before substitution, including repeated factors" $
    same (co (allX (fun (fun aTerm x) (fun (fun bTerm x) fx))))
         (co (fTerm (choice aTerm bTerm))) &&
    same (contra (allX (fun (fun x aTerm) (fun (fun x aTerm) fx))))
         (contra (fTerm (pair aTerm aTerm))) &&
    same (allX (fun (fun aTerm (fun bTerm x)) x)) (pair aTerm bTerm)
  check "co-Yoneda under an arrow, with independent arguments on both sides" $
    same (co (allX (fun fx (fun (fun x aTerm) bTerm)))) (co (fun (fTerm aTerm) bTerm)) &&
    same (contra (allX (fun (fun aTerm x) (fun fx bTerm)))) (contra (fun (fTerm aTerm) bTerm))
  -- Include factored products of sums. Splitting (a, Either b c) -> x
  -- into cases too early loses the original representing object.
  timed "generated Yoneda and co-Yoneda" $ forM_ (termsUpTo 2 aTerm bTerm) $ \t -> do
    let consume u = fun (fTerm u) bTerm
    checkCase ("Yoneda and co-Yoneda at " ++ show t) $
      same (co (represented t)) (co (fTerm t)) &&
      same (contra (corepresented t)) (contra (fTerm t)) &&
      same (co (allX (fun (fun x t) (consume x)))) (co (consume t)) &&
      same (contra (allX (fun (fun t x) (consume x)))) (contra (consume t))
  let binary u v w = fun (fTerm u) (fun (fTerm v) (fTerm w))
      both = q [ty 'a',ty 'b']
      cell op = both (binary aTerm bTerm (op aTerm bTerm))
      choiceAtX = allX (binary x x x)
  check "application, binary lifting and pairing share a key" $
    same (co (both (binary (fun aTerm bTerm) aTerm bTerm))) (co (cell pair)) &&
    same (co (both (allX (fun (fun aTerm (fun bTerm x)) (binary aTerm bTerm x)))))
         (co (cell pair))
  -- ExposeRepresentingMaps introduces fresh maps before family elimination.
  check "a shared parameter separates into independent inputs according to variance" $
    same (co choiceAtX) (co (cell choice)) &&
    same (contra choiceAtX) (contra (cell pair)) &&
    not (same (co choiceAtX) (co (cell pair))) &&
    not (same (contra choiceAtX) (contra (cell choice)))
  forM_ [pair,choice] $ \op ->
    check "a consumer's routing map is represented by its target" $
      same (contra (both (allX (fun (fun x (op aTerm bTerm)) (binary aTerm bTerm x)))))
           (contra (cell op))
  check "variance composes under nested constructors and function inputs" $
    let bind = q [unary 'f' T.Contravariant,unary 'g' T.Contravariant]
    in same (bind (allX (fun (fun aTerm x) (g fx)))) (bind (g (fTerm aTerm))) &&
       same (co (allX (fun (fun aTerm x) (fun (fun fx bTerm) bTerm))))
            (co (fun (fun (fTerm aTerm) bTerm) bTerm))
  check "mixed variance and open recursive objects forbid direct substitution" $
    not (same (co (allX (fun (fun aTerm x) (fun fx fx)))) (co (fun (fTerm aTerm) (fTerm aTerm)))) &&
    not (same (co (allX (fun (fun x x) fx))) (co (fTerm zero)))
  check "substitution respects shadowing and re-normalises exposed sums and products" $
    let y = App (var 'y') []
        inner t = q [ty 'y'] (fun (g y) (fTerm (pair t y)))
        nested t = q [unary 'f' T.Covariant,ty 'a'] (fTerm (pair aTerm t))
    in Set.member (Yoneda Positive,factorise (nested (inner aTerm)))
         (localSteps (nested (allX (fun (fun aTerm x) (inner x))))) &&
       same (allX (fun (fun (choice aTerm bTerm) x) x)) (choice aTerm bTerm) &&
       same (allX (fun (fun x (pair aTerm bTerm)) (fun x zero))) (fun (pair aTerm bTerm) zero)
  check "Yoneda commutes with exchange and semantic equality under the head" $
    let a = ty 'a'
        f = unary 'f' T.Covariant
        t = fun (fun (pair aTerm one) x) fx
    in same (q [a,f,ty 'x'] t) (q [ty 'x',f,a] t) &&
       same (q [a,f,ty 'x'] t) (q [f,a] (fTerm aTerm))

-- Both eliminations are available at the root. The first can prevent
-- the second, so each reduct must meet the source independently.
checkReductionOrders :: IO ()
checkReductionOrders = do
  let v n = App (var n) []
      q ns = quantifyTerm Universal [Binder (singletonName n) Type | n <- ns]
      x = v 'x'
      y = v 'y'
      context t = fun (fun t (v 'w')) (v 'z')
      fork t = q "xy" (fun (fun t (fun y x)) (context (fun y x)))
      firstX t = q "y" (context (fun y (tensor Product t y)))
      firstY t = q "x" (context (fun (fun t x) x))
      branches t = [firstX t, firstY t]
      forms = Set.unions . map normalise
      step rule t u = Set.member (rule,factorise u) (localSteps t)
      original = fork aTerm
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
    normalise original == forms (branches aTerm) &&
    not (matches (firstX aTerm) (firstY aTerm))
  timed "generated reduction forks" $ forM_ (termsUpTo 1 aTerm bTerm) $ \t ->
    checkCase ("each first reduction reaches a form of " ++ show (fork t)) $
      all (matches (fork t)) (branches t)
  let nested u v' = tensor Sum u (tensor Product v' bTerm)
      alternatives = [nested u v' | u <- branches aTerm, v' <- branches aTerm]
  check "independent nested occurrences can follow different paths" $
    Set.size (normalise (nested original original)) == 4 &&
    normalise (nested original original) == forms alternatives

-- Fig. 4b. A universal distributes over a product, including the empty product.
checkUniversalProducts :: IO ()
checkUniversalProducts = do
  let a = Binder (singletonName 'a') Type
      b = Binder (singletonName 'b') Type
      q = quantifyTerm Universal [a]
      both = quantifyTerm Universal [a,b]
      pair = tensor Product
      choice = tensor Sum
      one = unit Product
      same = (==) `on` factorise
  check "universal quantification preserves the empty product" $
    same (q one) one && same (both (fun aTerm one)) one &&
    matches (q (fun (unit Sum) aTerm)) one
  check "product factors exchange their binders independently and retain multiplicity" $
    let x = fTerm aTerm
        y = fTerm bTerm
    in same (both (pair x y)) (pair (both x) (both x)) &&
       not (same (both (pair x y)) (both x))
  check "each factor keeps only its own binders, even after shadowing" $
    same (q (pair aTerm (q aTerm))) (pair (q aTerm) (q aTerm)) &&
    same (q (pair aTerm bTerm)) (pair (q aTerm) bTerm)
  check "quantification splits products exposed by arrows" $
    let x = fun aTerm aTerm
        y = fun bTerm aTerm
    in matches (q (fun (choice aTerm bTerm) aTerm)) (pair (q x) (q y)) &&
       same (q (fun aTerm (pair aTerm bTerm))) (pair (q x) (q (fun aTerm bTerm)))
  check "quantification stays outside sums and opaque applications" $
    not (same (q (choice (fTerm aTerm) bTerm)) (choice (q (fTerm aTerm)) (q bTerm))) &&
    not (same (q (fTerm (pair aTerm bTerm))) (pair (q (fTerm aTerm)) (q (fTerm bTerm)))) &&
    not (same (q (fTerm aTerm)) (fTerm (q aTerm)))
  -- Absorption under aligned universal binders. Only a hypothesis
  -- at the same argument establishes the contextual contradiction.
  check "absurdity matches quantified inputs after removing unused binders" $
    let negative = fun (fTerm aTerm) (unit Sum)
        result = fun (fTerm aTerm) bTerm
        unrelated = fun aTerm bTerm
    in matches (pair (q negative) (both result)) (q negative) &&
       not (matches (pair (q negative) (both unrelated)) (q negative))
  let terms = termsUpTo 1 aTerm bTerm
  timed "generated universal products" $ forM_ terms $ \x -> forM_ terms $ \y ->
    checkCase ("universal product law for " ++ show (x,y)) $
      matches (both (pair x y)) (pair (both x) (both y))

-- Leaves have depth zero. Each composite occurs once, at its outer constructor.
termsUpTo :: Int -> Term -> Term -> [Term]
termsUpTo depth a b
  | depth <= 0 = leaves
  | otherwise = leaves ++ map fTerm ts ++
      [op x y | op <- [tensor Product, tensor Sum, fun], x <- ts, y <- ts]
  where
    leaves = [a, b, unit Product, unit Sum]
    ts = termsUpTo (depth - 1) a b

checkNormalSoundness :: IO ()
checkNormalSoundness = do
  let terms = termsUpTo 2 aTerm bTerm
      swapped = termsUpTo 2 bTerm aTerm
      keys = map uniqueForm terms
      groupByKeys ks = Map.fromListWith (<>) (zip ks (map (:| []) terms))
      classes = Set.fromList . Map.elems . groupByKeys
      close = quantifyTerm Universal [Binder (singletonName 'f') (T.Arrow T.Invariant Type Type),
                               Binder (singletonName 'a') Type, Binder (singletonName 'b') Type]
  -- An invariant head isolates binder exchange from Yoneda and product splitting.
  check "closing f t identifies exactly the open classes related by swapping a and b" $
    classes (map (uniqueForm . close . fTerm) terms) == classes (zipWith min keys (map uniqueForm swapped))
  timed "finite interpretations" (Finite.checkReductions terms)

-- These syntax checks expect exactly one form, including multiplicities.
uniqueForm :: Term -> Closed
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
    renderTerm (apply (fun aTerm bTerm) (fTerm aTerm)) == "mapping (a -> b) (f a)" &&
    renderTerm (fTerm (apply aTerm bTerm)) == "f (mapping a b)"
  check "applications of variables normalise each argument in order" $
    factorise (apply (tensor Product aTerm (unit Product)) (fun (unit Product) bTerm)) ==
      key h [aTerm,bTerm] &&
    factorise (apply aTerm bTerm) /= factorise (apply bTerm aTerm) &&
    factorise (App (Var eitherName) [aTerm,bTerm]) /= factorise (tensor Sum aTerm bTerm)
  check "only saturated formers use structural rules" $
    renderTerm (App (Former Fun) [aTerm]) == "(->) a" &&
    factorise (App (Former Fun) [aTerm]) == key (Former Fun) [aTerm] &&
    factorise (App (Former (Unit Sum)) [aTerm]) == key (Former (Unit Sum)) [aTerm]

-- Pistone & Tranchini, Fig. 4a–b. The numbered axioms below are from
-- Bruce, Di Cosmo & Longo, Theorem 2.6.
checkStructuralLaws :: IO ()
checkStructuralLaws = do
  let a = aTerm
      b = bTerm
      one = unit Product
      zero = unit Sum
      pair = tensor Product
      choice = tensor Sum
      same = (==) `on` factorise
      terms = [one,zero,a,b,fTerm a,fun a b,fun a zero,fun (fun a zero) b,
               pair a b,choice a b,choice one a,pair b (choice one a)]
      triples label law = timed label $ sequence_
        [checkCase (label ++ " for " ++ show (x,y,z)) (law x y z) | x <- terms, y <- terms, z <- terms]
  check "powers store their input first, including the empty product" $
    factorise a == Normal [Power (Normal []) (AApp (var 'a') [])] &&
    factorise (fun a (fTerm b)) == Normal [Power (factorise a) (AApp (var 'f') [factorise b])] &&
    factorise zero == Normal [Power (Normal []) (ASum [])] &&
    factorise (fun a zero) == Normal [Power (factorise a) (ASum [])]
  -- Axioms 1, 2 and 5 for products. Fig. 4b, rows 4–5 for sums and annihilation.
  check "products and sums retain multiplicities and eliminate their units" $
    factorise (pair b (pair a a)) == Normal [Power (Normal []) (AApp (var v) []) | v <- ['a','a','b']] &&
    factorise (choice b (choice a a)) == Normal [Power (Normal []) (ASum (map factorise [a,a,b]))] &&
    and [same (pair x one) x && same (choice x zero) x && same (pair x zero) zero | x <- terms]
  -- Axioms 6–7 for terminal arrows. Fig. 4b, row 4 for the initial domain.
  check "terminal and initial arrows" $
    and [same (fun one x) x && same (fun x one) one && matches (fun zero x) one | x <- terms]
  -- Axiom 3 for currying and Fig. 4a for argument exchange.
  triples "currying and argument permutation" $ \x y z ->
    same (fun (pair x y) z) (fun y (fun x z))
  -- Axiom 4 can compete with distribution, so compare reachable forms.
  triples "product results split even when one component is Void" $ \x y z ->
    matches (fun x (pair y z)) (pair (fun x y) (fun x z))
  -- Fig. 4b, row 6. In particular, splitting a result or body first
  -- can lose the shared factor, as can absorption inside one summand.
  let bindA k = quantifyTerm k [Binder (singletonName 'a') Type]
      recursive fp t = Fix fp (singletonName 'x') (choice (App (var 'x') []) t)
      contexts = [id,fTerm,flip fun b,fun b,bindA Universal,bindA Existential,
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
    and [same (fTerm (tensor t a b)) (fTerm (tensor t b a)) &&
         not (same (fTerm (tensor t a b)) (tensor t (fTerm a) (fTerm b))) &&
         not (same (fTerm (unit t)) (unit t)) | t <- universe]

main :: IO ()
main = do
  timed "Duality.checkDuality" Duality.checkDuality
  timed "Kinds.checkKinds" Kinds.checkKinds
  timed "checkBinders" checkBinders
  timed "checkBindingSyntax" checkBindingSyntax
  timed "Signatures.checkSignatures" Signatures.checkSignatures
  timed "Reduction.checkSteps" Reduction.checkSteps
  timed "checkYoneda" checkYoneda
  timed "checkQuantifiers" checkQuantifiers
  timed "checkUniversalProducts" checkUniversalProducts
  timed "checkStructuralLaws" checkStructuralLaws
  timed "checkApplications" checkApplications
  timed "checkReductionOrders" checkReductionOrders
  timed "checkNormalSoundness" checkNormalSoundness
  timed "law printer and scope" Printer.checkPrinter
  timed "catalogue and codecs" checkCatalogue
  timed "operation coordinates" checkOperations

checkHierarchy :: IO ()
checkHierarchy = do
  let ev = proposalEvidence catalogue
      record = lawRecord catalogue
      own = ourStatements record
      extra q a = Passage q (Assertion Nothing Nothing (Proposes a) :| []) : own
      reject xs = isLeft (hierarchy catalogue { lawRecord = record { ourStatements = xs } })
      without a = [p | p <- own, Proposes a `notElem` fmap assertionDisposition (assertions p)]
      key = "edge/Strong/Arrow"
      old = H.previous ev
      prior = old { H.levels = Map.singleton key H.Stated }
      bad change = isLeft (hierarchy catalogue { proposalEvidence = change })
  graph <- either (fail . Text.unpack) pure (hierarchy catalogue)
  check "only changes to covering arrows cross the wire" $
    ("Strong","Arrow",["a"]) `elem` H.added graph &&
    ("Decide","Decidable",["f"]) `notElem` H.added graph &&
    ("Functor","Applicative",["f"]) `elem` H.suppressed graph
  check "a previous level is distinct from a new claim" $
    H.transition ev { H.previous = prior } key H.Supported == (H.Supported,Just H.Stated) &&
    H.transition ev key H.Supported == (H.Supported,Just H.Supported) &&
    bad ev { H.previous = old { H.catalogueHash = "unversioned" } }
  check "renames translate class and edge endpoints without substring replacement" $
    let release = old { H.levels = Map.fromList [("class/A",H.Stated),("edge/A/AA",H.ByLaws)] }
        change = H.transition ev { H.previous = release, H.renames = [("A","B")] }
    in change "class/B" H.Supported == (H.Supported,Just H.Stated) &&
       change "edge/B/AA" H.Stated == (H.Stated,Just H.ByLaws) &&
       change "edge/A/AA" H.Stated == (H.Stated,Nothing)
  check "ambiguous, shadowing and dangling migrations are rejected" $
    case H.renames ev of
      (a,b):rest -> all (\rs -> bad ev { H.renames = rs })
        [[(a,b),(a,b)], [(a,b),(a,"Other")], [("absent",b)], [(a,"absent")], [(a,a)], (a,"Functor"):rest]
      [] -> False
  check "each earlier class needs continuity or a stated retirement" $
    let verify migration@(before,_) =
          let missing = ev { H.renames = filter (/=migration) (H.renames ev) }
              retirement = record { ourStatements = extra "Replaced by an existing class" (Retire before ["Functor"]) }
              retire e = hierarchy catalogue { proposalEvidence = e, lawRecord = retirement }
          in bad missing && either (const False) (const True) (retire missing) && isLeft (retire ev)
    in not (null (H.renames ev)) && all verify (H.renames ev)
  check "unbacked, duplicate, conflicting and cyclic proposals fail" $
    reject (extra "" (Restate "Arrow" "Choice")) &&
    reject (extra "Duplicate" (Introduce "Branch" "Branch")) &&
    reject (extra "Conflict" (Withdraw "Apply" "Bind")) &&
    reject (extra "Cycle" (RequireParent "Monad" "Bind")) &&
    reject (extra "Stale withdrawal" (Withdraw "Semialign" "Align")) &&
    reject (Passage "Lost path" (Assertion Nothing Nothing (Proposes (ParentsOf "Union" ["Branch","Lookup"])) :| []) :
      without (ParentsOf "Union" ["Branch","Lookup","Semialign"])) &&
    reject (without (Introduce "Branch" "Branch"))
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

-- These synthetic claims exercise the reading contract without a book.
-- Only a real law can supply an alternative infix rendering.
validateText :: LawRecord -> [(LawRef,Text.Text)] -> Either Text.Text ()
validateText record fixtures = validateReadings record
  [(r,Rendering (const t) (const Nothing) (const [])) | (r,t) <- fixtures]

checkCatalogue :: IO ()
checkCatalogue = do
  checkHierarchy
  bytes <- either (fail . Text.unpack) pure (checkedExport catalogue)
  check "the exporter writes the verified encoding" (bytes == encode catalogue)
  decoded <- either fail pure (eitherDecode bytes)
  check "Aeson byte round trip" (decoded == catalogue)
  let encoded = toJSON catalogue
  check "Aeson value round trip" (fromJSON encoded == Success catalogue)
  let sources = lawSources catalogue
      invalid key value = case encoded of
        JSON.Object o -> case fromJSON (JSON.Object (KeyMap.insert key value o)) :: Result Catalogue of
          Error _ -> True
          Success _ -> False
        _ -> False
      broken other = case fromJSON (toJSON other) :: Result Catalogue of
        Error _ -> True
        Success _ -> False
      rejects src = isLeft (checkBuild catalogue { lawSources = src })
      rejectReading record = broken catalogue { lawRecord = record }
      classRefs c = concatMap identifiers (laws (documentation (concepts catalogue Map.! Class c)))
      erase (MethodRef Category "id") = builtin QId
      erase ref = ref
  check "private paths cannot enter keys or supporting statement addresses" $
    all (not . publicAddress) ["ghc-internal:Max", "search/Alt/x/ghc-internal:Par1",
      "containers:Data.Sequence.Internal.Seq", "search/Alt/x/p:Internal.T"] &&
    publicAddress "base:GHC.Generics.Par1"
  check "compiler-private prerequisite and builtin paths fail decoding" $
    let hidden = Builtin "id" (Global "GHC.Internal.Base" Nothing) :: LawIdentifier
        alter entry = entry { documentation = doc { instances = map rewrite (instances doc) } }
          where doc = documentation entry
        rewrite i = i { instanceType = "GHC.Internal.Ix.Ix i => " <> instanceType i }
    in case fromJSON (toJSON hidden) :: Result LawIdentifier of
      Error _ ->
        let private = catalogue { concepts = Map.adjust alter (Class Functor) (concepts catalogue) }
        in broken private && isLeft (checkBuild private)
      Success _ -> False
  check "publication rejects a model that decodes to a different declaration" $
    let change entry@Typeclass{} = entry { moduleName = "Another.Module" }
        change entry = entry
        altered = catalogue { concepts = Map.adjust change (Class Functor) (concepts catalogue) }
    in encode altered == encode catalogue && isLeft (checkBuild altered)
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
      clearModule m = m { modHeader = [], modSections = [], modFunctions = [], modAdditional = [] }
      empty = LawRecord
        [mapClasses clear p { pkgModules = map clearModule (pkgModules p) }
        | p <- recordPackages audit] [] [] []
      edit f tree = tree { recordPackages = map f (recordPackages tree) }
      functorDocs f = edit (mapClasses (\c -> if clsName c == Functor then f c else c))
      wrongVersion p = p { pkgVersion = "0" }
      -- Keep every declaration and every valid module name. Only the
      -- association of classes with their modules is wrong.
      wrongModule p = case pkgModules p of
        m:n:ms -> p { pkgModules = m { modName = modName n } : n { modName = modName m } : ms }
        _ -> p
      withoutMethod c = c { clsMethods = filter ((/= "fmap") . fst) (clsMethods c) }
      withoutSections p = p { pkgModules = [m { modSections = [] } | m <- pkgModules p] }
      ref = LawRef (ClassOwner Functor) "Identity"
      statement d = Passage "An independent argument." (Assertion Nothing Nothing d :| [])
      claim q = Claim { docPassage = q, docEquation = Just q, docCorrection = Nothing, docDisposition = Written ref Required }
      sample es = functorDocs (\c -> c { clsDoc = passagesOf es }) empty
      one = [(ref,"fmap id = id")]
      readOne es = validateReadings (sample es)
        [(ref,rendering (Law "Identity" [] (Conclusion (Ref (MethodRef Functor "fmap") :@ Ref (builtin QId)) (Ref (builtin QId)) [])))]
      rejectsTree tree = isLeft (validateText tree [])
  check "empty readings are mandatory, unique, versioned and attached to declarations" $
    validateText empty [] == Right () &&
    null (lawSections empty) && not (null (lawSections audit)) &&
    all rejectsTree
      [edit wrongVersion empty, edit wrongModule empty, functorDocs withoutMethod empty,
       functorDocs (\c -> c { clsMethods = clsMethods c ++ clsMethods c }) empty,
       edit (\p -> p { pkgModules = [] }) empty, empty { recordPackages = recordPackages empty ++ recordPackages empty }] &&
    rejectReading (functorDocs withoutMethod audit) &&
    rejectReading (edit withoutSections audit) &&
    rejectReading (audit { documents = [] })
  check "precise references can address a part of a read source or an unread pinned file" $
    let link l = (claim "see") { docEquation = Nothing, docDisposition = Refers l "also required" }
        target = ClassTarget Functor
        cited = Citation "Title" ["Author"] (Just 2025) "https://example.org/"
        via = sample [link (DocumentTarget "report")]
        terminal = (link target) { docDisposition = Outside Leastness "Order required" }
        at l e = (l,NE.fromList (passagesOf [e]))
        doc = Document "report" cited (Doi "10.1234/article") Report [at (Page 2) terminal,at (Section "Proof") (link (ClassTarget Applicative))]
        tree = via { documents = [doc] }
        revisit = doc { entries = at (Equation "2a") (link target) : entries doc }
        referFromMethod c = c { clsMethods = [(n,passagesOf [link target | n == "fmap"]) | (n,_) <- clsMethods c] }
        aModule = "Data.Traversable"
        seeAlso p = p { pkgModules =
          [if modName m == aModule then m { modSections = [("also",passagesOf [link (DocumentTarget "report")])] }
           else m | m <- pkgModules p] }
        viaModule = edit seeAlso empty
        back = doc { entries = [at (Page 2) (link (ModuleTarget aModule))] }
        retrieved = Retrieved "https://example.org" "2025-01-01"
        archived = Just "https://archive.example.org/page"
    in validateText tree [] == Right () &&
       and [validateText (sample [link (Pinned (retrieved a h))]) [] == Right ()
           | a <- [Nothing,archived], h <- [Nothing,Just (Text.replicate 64 "a")]] &&
       validateText (sample [link (ModuleTarget aModule)]) [] == Right () &&
       validateText (sample [link (Within (PackageFile Base "doc/Laws.md") (Section "Naturality")),
         link (Within (Pinned (ArXiv "1202.2919v1")) (Equation "3"))]) [] == Right () &&
       all (rejectsTree . sample . pure . link)
         [PackageFile Base "../notes", Pinned (GitRevision "https://example.org/r" "main" "Laws.md"),
          Within (PackageFile Base "Laws.md") (Page 0), Within target (Section "Loop")] &&
       validateText (viaModule { documents = [doc] }) [] == Right () &&
       null (lawSections viaModule) &&
       lawSections (edit (\p -> p { pkgModules = [if Functor `elem` map clsName (modClasses m)
         then m { modSections = [("equations",passagesOf [claim "fmap id = id"])] } else m | m <- pkgModules p] }) empty)
           == [(Functor,"equations")] &&
       all rejectsTree [viaModule, viaModule { documents = [back] },
         sample [link target], sample [link (ModuleTarget "missing")], via,
         functorDocs referFromMethod empty, tree { documents = [revisit] },
         tree { documents = [doc,doc] }, tree { documents = [doc { entries = [at (Page 0) terminal] }] },
         tree { documents = [doc { documentId = "different" }] },
         tree { documents = [doc { pin = ArXiv "1202.2919" }] },
         tree { documents = [doc { pin = GitRevision "https://example.org/repo" "main" "README.md" }] },
         tree { documents = [doc { pin = retrieved (Just "") Nothing }] },
         tree { documents = [doc { pin = retrieved Nothing (Just "deadbeef") }] },
         tree { documents = [doc { pin = Release "pkg" "" }] }]
  check "the presentation cites the reviewed work and the exact location" $
    case concepts catalogue Map.! Form Monoidal of
      Presentation (PaperSource c (Section "7")) body ->
        let changeCitation d = if citation d == c then d { citation = c { authors = reverse (authors c) } } else d
            changeSection d = if citation d == c then d { entries = [(Page 7,ps) | (_,ps) <- entries d] } else d
            changed f = audit { documents = map f (documents audit) }
        in url c == "https://www.staff.city.ac.uk/~ross/papers/Applicative.pdf" &&
           publication audit Monoidal == PaperSource c (Section "7") &&
           publication (changed changeCitation) Monoidal /= PaperSource c (Section "7") &&
           publication (changed changeSection) Monoidal /= PaperSource c (Section "7") &&
           not (null (laws body))
      _ -> False
  check "restatements scope the actual quote and must predict the entire rendering" $
    let scoped how q = (claim q) { docCorrection = Just (Restated "Context" how) }
        subject how = scoped how "fmap id ≡ id"
        under = UnderHypothesis "p x = x"
        locally = WithDefinitions (("p","id") :| [("q","p")])
        hypothesis = "p x = x ⇒ fmap id = id"
        scopedText = "let p = id in\nlet q = p in fmap id = id"
        verify e t = validateText (sample [e]) [(ref,t)]
    in verify (subject under) hypothesis == Right () &&
       verify (subject locally) scopedText == Right () &&
       verify (scoped (DefaultOf "fmap id") "id") "fmap id = id" == Right () &&
       all (isLeft . uncurry verify)
         [(scoped under "fmap id == fmap id",hypothesis), (subject under,"q x = x ⇒ fmap id = id"),
          (scoped locally "id == id",scopedText), (subject locally,"let p = id in fmap id = id"),
          (subject (UnderHypothesis " "), "⇒ fmap id = id"),
          (subject (WithDefinitions (("p","") :| [])), "let p = in fmap id = id")]
  check "a spelling change preserves operands and a verbal claim needs its actual words" $
    let notation q = (claim q) { docCorrection = Just (Notation "Remove grouping" (Ungroup ("fmap id" :| []))) }
        verbal = (claim "The identity law") { docEquation = Nothing,
          docCorrection = Just (Formalised "Expand the identity" "identity law" "fmap id = id") }
    in readOne [notation "(fmap id) = id"] == Right () && readOne [verbal] == Right () &&
       all (isLeft . readOne . pure)
         [notation "(fmap id) = fmap id", notation "(fmap x) = id",
          verbal { docPassage = "Other text" }, verbal { docEquation = Just "identity law" },
          (claim "fmap id = id") { docDisposition = Written (ref { lawOwner = ClassOwner Applicative }) Required }]
  check "an exact replacement cannot turn grouping into an erratum" $
    let repair q = (claim q) { docCorrection = Just (Erratum "Source fault" q "fmap id = id") }
    in isLeft (readOne [repair "(fmap id) = id"]) && readOne [repair "fmap x = id"] == Right ()
  check "an inferred glyph preserves operand order without relying on another reading" $
    let l = Law "Identity" [] (Conclusion (Ref (builtin QPlus) :@ "x" :@ "y") "z" [])
        verify q = let err = (claim q) { docCorrection = Just (Erratum "Operand order" q (equation l)) }
                   in validateReadings (sample [err]) [(ref,rendering l)]
    in isLeft (verify "x ⊕ y = z") && verify "y ⊕ x = z" == Right ()
  check "moving a group or dropping a unit can change the expression" $
    let verify q t = validateText (sample [(claim q) { docCorrection = Just (Erratum "Structure" q t) }]) [(ref,t)]
    in verify "x = (a . b) . c" "x = a . (b . c)" == Right () &&
       verify "x = f ()" "x = f" == Right ()
  let compareGrouping lhs q rule =
        let law = Law "Identity" [] (Conclusion lhs "z" [])
            verify fix = validateReadings (sample [(claim q) { docCorrection = Just fix }]) [(ref,rendering law)]
        in (verify (Notation "Source grouping" rule),verify (Erratum "Structure" q (equation law)))
      structural lhs q rule = case compareGrouping lhs q rule of
        (Left _,Right ()) -> True
        _ -> False
      redundant lhs q rule = case compareGrouping lhs q rule of
        (Right (),Left why) -> "notation" `Text.isInfixOf` why
        _ -> False
      group part = Group (part :| [])
      ungroup part = Ungroup (part :| [])
      addition = Ref (builtin QPlus)
      times = Ref (builtin QTimes)
      dot = Ref (builtin QDot)
      apply = Ref (MethodRef Applicative "<*>")
      bind = Ref (MethodRef Monad ">>=")
      lam = Lambda ("x" :| []) ("f" :@ "x")
  check "grouping must preserve the typed application tree in both directions" $
    structural ("f" :@ ("g" :@ "x")) "f g x = z" (group "g x") &&
    structural ("f" :@ "g" :@ "x") "f (g x) = z" (ungroup "g x") &&
    redundant ("f" :@ "g" :@ "x") "(f g) x = z" (ungroup "f g")
  check "grouping observes typed precedence, associativity and the extent of a lambda" $
    structural (times :@ (addition :@ "a" :@ "b") :@ "c") "a + b * c = z" (group "a + b") &&
    structural (apply :@ "a" :@ (apply :@ "b" :@ "c")) "a <*> b <*> c = z" (group "b <*> c") &&
    structural (dot :@ (dot :@ "a" :@ "b") :@ "c") "a . b . c = z" (group "a . b") &&
    redundant (addition :@ (times :@ "a" :@ "b") :@ "c") "(a * b) + c = z" (ungroup "a * b") &&
    redundant (bind :@ "m" :@ lam) "m >>= \\x -> f x = z" (group "\\x -> f x") &&
    structural (bind :@ (bind :@ "m" :@ lam) :@ "g") "m >>= \\x -> f x >>= g = z" (group "\\x -> f x") &&
    structural ("m" :@ lam) "m \\x -> f x = z" (group "\\x -> f x")
  check "infix reprinting cannot make nested application optional" $
    let sourceOp = InfixNotation (("seq","`seq`") :| []) [group "g x"]
        term = Ref (builtin QSeq) :@ "a" :@ ("f" :@ ("g" :@ "x"))
    in structural term "a `seq` f g x = z" sourceOp
  check "a bad repair or misquoted original does not recommend notation" $
    let verify q t = readOne [(claim "fmap x = id") { docCorrection = Just (Erratum "Source fault" q t) }]
        noHint (Left why) = not ("notation" `Text.isInfixOf` why)
        noHint _ = False
    in noHint (verify "fmap x = id" "fmap wrong = id") && noHint (verify "other" "fmap id = id")
  check "no documented notation can masquerade as a correction of the typed equation" $
    let typed = Map.fromList [(LawRef owner (name l),l) | (owner,_,ls) <- Book.book, l <- ls]
        fixtures = [(q,typed Map.! r) | LawReading _ es <- lawReadings audit, e <- es,
          Just Notation{} <- [docCorrection e], Written r _ <- [docDisposition e], Just q <- [docEquation e]]
        rejectsSpelling (q,l) =
          let err = (claim q) { docCorrection = Just (Erratum "Source fault" q (equation l)) }
          in isLeft (validateReadings (sample [err]) [(ref,rendering l)])
    in not (null fixtures) && all rejectsSpelling fixtures
  check "infix notation preserves operands, definitions and all used binders" $
    let spell result extra = InfixNotation (("seq","`seq`") :| [])
          ([Group (("\\f -> " <> result) :| []),UnusedBinder "f"] ++ extra)
        body x y = Ref (builtin QSeq) :@ x :@ Lambda (Wildcard :| []) y
        verify result extra rhs =
          let quote = "x = x `seq` \\f -> " <> result
              quotedClaim = (claim quote) { docCorrection = Just (Notation "Source spelling" (spell result extra)) }
              law = Law "Identity" [] (Conclusion "x" rhs [])
          in validateReadings (sample [quotedClaim]) [(ref,rendering law)]
    in verify "y" [] (body "x" "y") == Right () &&
       isLeft (verify "y" [] (body "y" "x")) &&
       isLeft (verify "f" [] (body "x" "f")) &&
       isLeft (verify "y" [LocalDefinitions (("p","id") :| [])] (body "x" "y"))
  check "transcription can only remove declared source qualifiers" $
    let verify names quote printed = validateText
          ((sample [claim quote]) { sourceImports = names }) [(ref,printed)]
        transcribe = verify ["Prelude.fmap"] "Prelude.fmap id ≡ id"
    in transcribe "fmap id = id" == Right () &&
       isLeft (transcribe "fmap id = fmap id") &&
       isLeft (transcribe "fmap id = List.id") &&
       isLeft (verify [] "Other.Module.fmap id = id" "fmap id = id") &&
       isLeft (verify ["Prelude.fmap"] "MyPrelude.fmap id = id" "Myfmap id = id") &&
       isLeft (verify ["Prelude.fmap id"] "Prelude.fmap id = id" "fmap id = id")
  check "a list identity must name the concrete fold on the right" $
    let circular = "foldr f z = foldr f z . toList"
        qualifiedFold = "foldr f z = List.foldr f z . toList"
        folding = LawRef (ClassOwner Foldable) "Right fold via list"
        reading = Claim qualifiedFold (Just qualifiedFold) Nothing (Written folding Required)
        record = edit (mapClasses (\c -> if clsName c == Foldable then c { clsDoc = passagesOf [reading] } else c)) empty
        verify t = validateText record [(folding,t)]
    in verify qualifiedFold == Right () && isLeft (verify circular) &&
       all (\n -> isLeft (validateImports record { sourceImports = [n] } (classRefs Foldable)))
         ["List.foldr","Data.List.foldr","Other.List.Nested.foldr"]
  check "a formalised claim must match its reviewed equation, even when the replacement typechecks" $
    let plus = LawRef (ClassOwner Plus) "Agreement with Alternative"
        reading = Claim "If extended to an Alternative then zero should equal empty." Nothing
          (Just (Formalised "Agreement" "zero should equal empty" "zero = empty")) (Written plus Required)
        record = edit (mapClasses (\c -> if clsName c == Plus then c { clsDoc = passagesOf [reading] } else c)) empty
        verify t = validateText record [(plus,t)]
    in verify "zero ≡ empty" == Right () && isLeft (verify "zero = zero")
  check "the quoted equation itself must match, or have an explicit checked correction" $
    let good = claim "fmap id == id"
        wrong = claim "fmap id == fmap id"
        repair why t = wrong { docCorrection = Just (Erratum why "fmap id == fmap id" t) }
        spoof = (repair "Wrong right side" "fmap id = id")
          { docPassage = "fmap f = id", docEquation = Just "fmap f = id" }
        gap = good { docDisposition = Outside M.Operational "" }
    in all ((== Right ()) . readOne . pure)
         [good,claim "fmap id ≡ id",claim "fmap  id ≡\n id",repair "Wrong right side" "fmap id = id"] &&
       all (isLeft . readOne)
         [[],[wrong],[spoof],[claim "fmap id ≣ id"],[claim "fmap id ≡ fmap id"],[claim "(fmap id) = id"],[good { docPassage = "Unrelated" }],
          [good { docEquation = Nothing }],[repair "" "fmap id = id"],[repair "Wrong" "id = id"],
          [good,gap],[good,good]] &&
       isLeft (validateText ((sample [good]) { ourStatements = [statement (Original ref Derived Structural)] }) one) &&
       isLeft (readOne [good,good { docDisposition = Written ref Ideal }]) &&
       isLeft (readOne [good { docDisposition = Written ref (Denial "example" (0,1) (2,1) (4,1)) }]) &&
       lawLocations (sample [good]) == Map.singleton ref (Set.singleton (ClassDoc Functor)) &&
       lawLocations (sample [good]) /= Map.singleton ref (Set.singleton (ClassDoc Monad)) &&
       broken catalogue { lawCases = drop 1 (lawCases catalogue) } &&
       rejectReading audit { ourStatements = drop 1 (ourStatements audit) }
  check "incompatible schema on an otherwise valid catalogue" (invalid "schemaVersion" (toJSON (99 :: Int)))
  check "a different release round-trips, but cannot be published as this build" $
    let note = "An observation from a later edition."
        release = (edit wrongVersion audit) { ourStatements = ourStatements audit ++
          [Passage note (Assertion Nothing Nothing (Explains Functor) :| [])] }
        future = catalogue { packages = Map.map (const "0") (packages catalogue), lawRecord = release,
          lawSources = Map.adjust (\s -> s { notes = notes s ++ [note] }) (Class Functor) sources }
    in checkBuild catalogue == Right () && rejectsTree (edit wrongVersion empty) &&
       isLeft (checkBuild future) && eitherDecode (encode future) == Right future &&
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
    in validateText ours one == Right () &&
       isLeft (validateText empty one) && isLeft (validateText ours []) &&
       isLeft (validateText (ours { ourStatements = [own,own] }) one)
  check "the module universe is independent of the readings" $
    let missing p = p { pkgModules = drop 1 (pkgModules p) }
        missingOne = case recordPackages empty of
          p:ps -> empty { recordPackages = missing p:ps }
          [] -> empty
    in validateText empty [] == Right () && rejectsTree missingOne
  check "scope is independent of outcomes, rejects conflicts and checks statement identity" $
    let good = claim "fmap id = id"
        sampleFor fs = (sample [good { docDisposition = Written ref f } | f <- fs])
          { ourStatements = [statement (Supports "proof" (LawSubject ref) Differs)] }
        observation = Observation (LawSubject ref) ["Example"] "x = 0" "proof" "0" "error"
        verify record t = validateEvidence (\r h -> r == ref && h == ["Example"]) record [t]
        reading = sampleFor [Required]
        named = Only (NamedHead "Example" [] :| [])
        decision fs = (Map.! ref) <$> decisions (sampleFor fs) [observation]
        fails fs = (violations <$> decision fs) == Right [["Example"]]
    in verify reading observation == Right () && fails [Required] && fails [Ideal,named] &&
       (violations <$> decision [Ideal]) == Right [] &&
       all (isLeft . decision) [[Required,Ideal],[named,Required],[Ideal,Denial "bad" (0,1) (1,1) (2,1)]] &&
       all (isLeft . verify reading) [observation { caseSupport = "unknown" },
         observation { caseRight = "0" }, observation { caseInstance = ["Other"] }] &&
       isLeft (verify reading { ourStatements = [] } observation)
  check "generated tests find failures independently of the curated examples" $
    let probed t = (caseSubject t,caseInstance t) `elem`
          [(LawSubject r,h) | (r,heads) <- Map.toList (trialCoverage catalogue), (h,n) <- heads, n > 0]
        found t = probed t && caseOutcome t == Differs && "search/" `Text.isPrefixOf` caseSupport t
        verdict t = case caseSubject t of
          LawSubject r -> (Map.! r) <$> lawAssessment catalogue
          ProposalSubject _ -> Left "not a law"
    in any (\t -> found t && (obligation <$> verdict t) == Right Desirable) (lawCases catalogue) &&
       any (\t -> found t && (elem (caseInstance t) . violations <$> verdict t) == Right True) (lawCases catalogue) &&
       isLeft (checkBuild catalogue { trialCoverage = Map.empty })
  check "removing the backing of any actual observation is rejected" $
    let results = lawCases catalogue
        verify = validateEvidence (\_ _ -> True) audit
    in not (null results) && verify results == Right () &&
       all (\t -> isLeft (verify (t { caseSupport = "" } : filter (/=t) results))) results
  check "a documented counterexample needs this input, both outputs, and a mismatch" $
    let results = lawCases catalogue
        verify = validateEvidence (\_ _ -> True) audit
        witnesses = [t | t <- results, LawReading _ es <- lawReadings audit, e <- es,
                         Written _ (Denial k _ _ _) <- [docDisposition e], caseSupport t == k]
        rejectsChange t changed = isLeft (verify (changed : filter (/=t) results))
        guarded t = isLeft (verify (filter (/=t) results)) && all (rejectsChange t)
          [t { caseInput = "wrong witness" }, t { caseLeft = "other result" },
           t { caseRight = caseLeft t }, t { caseRight = "wrong right side" },
           t { caseSupport = "Only an explanation" }, t { caseInput = Text.take 1 (caseInput t) }]
    in verify results == Right () && not (null witnesses) && all guarded witnesses
  check "a builtin cannot silently stand for a method in the owner's scope" $
    let render = equationIn M.Arrow
        builtinIdentity = Law "Identity" []
          (Conclusion (Ref (MethodRef M.Arrow "arr") :@ Ref (builtin QId)) (Ref (MethodRef Category "id")) [])
    in render builtinIdentity == "arr id = id" &&
       identifiers builtinIdentity == [MethodRef M.Arrow "arr", builtin QId, MethodRef Category "id"]
  let docs = documentation (concepts catalogue Map.! Class Representable)
      inverses = [l | l <- laws docs, Just _ <- [inversePair l]]
  check "both Representable inverses declared" (length inverses == 2)
  forM_ inverses $ \target -> do
    let replace alt = Map.adjust (\c -> c { documentation = docs
          { laws = [if l == target then alt else l | l <- laws docs] } }) (Class Representable) (concepts catalogue)
        losesPair alt = atlasSlices (Atlas.atlas (replace alt)) /= atlasSlices (atlas catalogue)
        sameText = target { expressions = case expressions target of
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
           corrupt "expressions" (toJSON (foldr (:) [] (expressions sameText))),
           corrupt "expressions" (toJSON [Variable "x" :: Expr LawIdentifier]),
           corrupt "expressions" (toJSON ([] :: [Expr LawIdentifier]))]
  check "even a consistent singleton conclusion cannot be decoded" $
    isLeft (eitherDecode
      "{\"name\":\"bad\",\"premises\":[{\"kind\":\"forAll\",\"contents\":[\"x\"]}],\"expressions\":[{\"kind\":\"variable\",\"contents\":\"x\"}],\"equation\":\"x\",\"identifiers\":[],\"spans\":[\"x\"]}"
      :: Either String Law)
  check "a rendered formula cannot replace the tree" $
    isLeft (eitherDecode "{\"name\":\"bad\",\"kind\":\"leftInverse\",\"equation\":\"id\",\"identifiers\":[]}"
      :: Either String Law)
  check "all class and presentation IDs have matching entries" $
    Map.keys (concepts catalogue) == map Class localIds ++ map Form localIds
  check "complete package metadata" (Map.keys (packages catalogue) == localIds)
  check "declared parents only" (superclasses catalogue Monad == [Applicative])
  check "multiple parents" (superclasses catalogue Traversable == [Functor, Foldable])
  check "separate Zip declarations" $
    superclasses catalogue Zip == [Semialign] && superclasses catalogue KeyZip == [Functor]
      && superclasses catalogue ZipWithKey == [Keyed, KeyZip]
  check "invariant diamond" $
    superclasses catalogue Invariant == [] && superclasses catalogue Functor == []
      && superclasses catalogue Internative == [Inplicative, Inplus]
  check "indexed traversal" $
    superclasses catalogue WitherableWithIndex `elem`
      [[TraversableWithIndex, Witherable], [TraversableWithIndex, FilterableWithIndex, Witherable]]
  check "qualified names survive JSON" $
    eitherDecode "\"Contra.Representable\"" == Right ContraRepresentable
      && conceptName (Class KeyZip) == "Key.Zip"
      && Guide.referenceId (Guide.Haddock ContraAdjunction) == "Contra.Adjunction"
  check "reference keys are unique before indexing the guide" $
    let keys = map Guide.referenceId Guide.references
    in Set.size (Set.fromList keys) == length keys
  check "pairing" (equivalentForms catalogue Alt == [SumPairing])
  check "punctuation" (conceptName (Form UnitAndJoin) == "Unit & join")
  check "wire identities may be newer than the local declarations" $
    let renameWire key = Map.findWithDefault key key (Map.fromList
          [("ZipWithKey","ZippedLater"),("Unit & join","Updated presentation"),
           ("ApplyTransformation","UpdatedSet"),("witherable","young-package")])
        future (JSON.Object o) = JSON.Object (KeyMap.fromList
          [(Key.fromText (renameWire (Key.toText k)),future v) | (k,v) <- KeyMap.toList o])
        future (JSON.Array xs) = JSON.Array (fmap future xs)
        future (JSON.String s) = JSON.String (renameWire s)
        future v = v
        wire = future (toJSON catalogue)
    in case fromJSON wire of
      Success c -> toJSON c == wire && isLeft (checkBuild c) &&
        Map.member (Class (ExternalClass "ZippedLater")) (concepts c) &&
        Map.member (Form (ExternalForm "Updated presentation")) (concepts c) &&
        Map.member (ExternalPackage "young-package") (packages c) &&
        ExternalSet "UpdatedSet" `elem` map lawSetId (lawSets c) &&
        broken c { concepts = Map.delete (Class (ExternalClass "ZippedLater")) (concepts c) }
      Error e -> error e
  check "empty identities cannot decode" (isLeft (eitherDecode "\"\"" :: Either String ClassId))
  check "a form cannot be a superclass" $
    isLeft (eitherDecode "{\"kind\":\"superclass\",\"superclass\":\"Monoidal\",\"subclass\":\"Monad\",\"constraint\":\"Monoidal m\"}" :: Either String Relationship)
  check "incompatible schema" $
    isLeft (eitherDecode "{\"schemaVersion\":99,\"packages\":{},\"concepts\":{},\"relationships\":[],\"comparisons\":[]}" :: Either String Catalogue)

checkOperations :: IO ()
checkOperations = do
  check "two independent squares" $ length binaryOperations == 16 && Set.size (Set.fromList binaryOperations) == 16
  check "two variances for each arrow type" $
    Set.size (Set.fromList [(variance op, signature op) | op <- binaryOperations]) == 16
  let at c inner d outer = Operation (Side c inner) (Side d outer)
  let mixed = at Dual Sum Id Product
  check "unit and tensor use the same domain and codomain" $
    unitTerm mixed == quantifyTerm Universal (unitBinders mixed) (fun (unit Product) (fTerm (unit Sum))) &&
    operationTerm mixed == quantifyTerm Universal (operationBinders mixed)
      (fun (tensor Product (fTerm aTerm) (fTerm bTerm)) (fTerm (tensor Sum aTerm bTerm)))
  check "identical arrow shapes retain different quantified mapping requirements" $
    let apply = at Id Product Id Product
        divise = at Dual Product Id Product
    in signature apply == signature divise &&
       all (\sig -> not (matches (sig apply) (sig divise))) [operationTerm,unitTerm]
  let ab = fun aTerm bTerm
  check "function arguments and results associate differently" $
    renderTerm (fun ab aTerm) == "(a -> b) -> a" &&
    renderTerm (fun aTerm ab) == "a -> a -> b"
  check "type applications bind tightly on both sides of an arrow" $
    renderTerm (fun (fTerm (fTerm aTerm)) (fTerm bTerm)) == "f (f a) -> f b" &&
    renderTerm (fTerm (tensor Sum aTerm bTerm)) == "f (Either a b)"
  check "function types nest under applications and tensor constructors" $
    renderTerm (fTerm ab) == "f (a -> b)" &&
    renderTerm (tensor Sum ab (fTerm ab)) == "Either (a -> b) (f (a -> b))" &&
    renderTerm (tensor Product ab (unit Product)) == "(a -> b, ())"
  check "domain tensor inside, codomain outside" $
    signature mixed == "(f a, f b) -> f (Either a b)"
  check "dual codomain reverses the arrow" $
    signature (at Id Product Dual Sum) == "f (a, b) -> Either (f a) (f b)"
  check "double dual is covariant and oplax" $
    let op = at Dual Product Dual Product in polarity op == Positive && direction op == Oplax
  check "each witness belongs to exactly one closed operation or unit" $
    let terms = [term op | op <- binaryOperations, term <- [operationTerm, unitTerm]]
    in all (\(Provision _ t _) -> length (filter (== t) terms) == 1) provisions
  -- Compare the guide with the witnesses directly, independently of the
  -- provider lookup. Keep class order, including each class only once.
  timed "providers by operation" $ forM_ binaryOperations $ \op -> do
    let study = Guide.study op
        declared term = nub [cls | Provision cls t _ <- provisions, t == term op]
        base = case polarity op of Positive -> Functor; Negative -> M.Contravariant
    checkCase ("mapping class and providers at " ++ show op) $
      Guide.mappingClass study == base &&
      Guide.operationClasses study == declared operationTerm &&
      Guide.unitClasses study == declared unitTerm
  let choice = at Id Sum Id Product
      forms = Guide.conversions (Guide.study choice)
      documented cls = M.operations (M.documentation (M.concepts catalogue Map.! M.Class cls))
      choiceMethods = [(Alt,"<!>"),(Alternative,"<|>"),(MonadPlus,"mplus")]
      resolve = Guide.symbolicConversion documented
      subjects = [subject | Guide.Correspondence subject _ _ _ _ <- forms]
  check "the binary guide conversion survives every provider and conversion order" $
    Guide.Method Plus "zero" `elem` subjects &&
    and [resolve methods conversions == Just "choice"
        | methods <- permutations choiceMethods, conversions <- permutations forms]
  check "a unit conversion, a different method and a provider without operations cannot name choice" $
    let wrongMethod = Guide.Correspondence (Guide.Method Alt "zero") "zero" "" "" []
        stray = Guide.Correspondence (Guide.Method Plus "<!>") "stray" "" "" []
    in Guide.symbolicConversion (const ["<!>"]) choiceMethods [wrongMethod,stray] == Nothing &&
       resolve [(Alternative,"<|>")] forms == Nothing &&
       Guide.symbolicConversion (const []) choiceMethods forms == Nothing &&
       Guide.symbolicConversion (const ["<!>","some"]) choiceMethods forms == Nothing
  check "mapping alone supplies the four canonical operations" $
    [className op | op <- binaryOperations,
                    Guide.canonical (Guide.study op)]
      == ["SumAlt","SumDivise","Undecide","Unapply"]
  check "a counit alone supplies no binary class" $
    let op = at Dual Sum Dual Sum
    in relatedClass op == Nothing && providers (unitTerm op) == [Comonad]
  check "structural class names in categorical order" $
    map className binaryOperations ==
      [ "Apply","Alt","Divise","Decide","SumApply","SumAlt","SumDivise","SumDecide"
      , "Undivise","Undecide","Unapply","Unalt","SumUndivise","SumUndecide","SumUnapply","SumUnalt" ]
  check "each direction reverses both typed signatures" $
    and [let f = toCategorical (Operational x y Lax w)
             g = toCategorical (Operational x y Oplax w)
         in case (sig f, sig g) of
              (Quant Universal bs [] (App (Former Fun) [a,b]), Quant Universal cs [] (App (Former Fun) [c,d])) ->
                bs == cs && a == d && b == c
              _ -> False
        | x <- universe, y <- universe, w <- universe
        , sig <- [operationTerm,unitTerm]]
  check "unit signatures follow both tensors and the arrow direction" $
    and [renderTerm (snd (splitUniversal (unitTerm op))) == lhs <> " -> " <> rhs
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
  let oe = Set.fromList (E.edges E.OperationalChart)
      ce = Set.fromList (E.edges E.CategoricalChart)
  check "unordered stable pairs" $ Set.size (Set.fromList (map E.pairId E.pairs)) == 120 &&
    all (\p -> let (a,b) = E.endpoints p in E.pair a b == Just p && E.pair b a == Just p) E.pairs
  check "no loops" $ all (\op -> E.pair op op == Nothing) binaryOperations
  check "edge union and intersection" $
    map Set.size [oe,ce,Set.intersection oe ce,Set.union oe ce] == [32,32,24,40]
  timed "edge generation by chart" $ forM_ universe $ \chartId ->
    checkCase ("axis flips generate exactly the edges of " ++ show chartId) $
      let es = E.edges chartId
      in length es == 32 && Set.fromList es ==
           Set.fromList [p | p <- E.pairs, length (E.differences chartId p) == 1]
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
      && unitRight (const ()) x == () && C.discardMap (C.pointMap () :: Bool -> ()) == ()
    | p <- readers, q <- readers, x <- bs ]
  checkAll "Maybe retraction" (Nothing : [Just (x,y) | x <- bs,y <- bs]) $
    roundTrip C.projectMap C.productMap
  check "Maybe failed section and units" $
    left (Nothing,Just True) == (Nothing :: Maybe Bool,Nothing) &&
    unitRight Nothing == Just () && C.discardMap (C.pointMap () :: Maybe ()) == ()
  check "list counterexamples" $
    left ([True],[]) == ([],[] :: [Bool]) &&
    right [(1::Int,3::Int),(2,4)] == [(1,3),(1,4),(2,3),(2,4)] &&
    unitRight [] == [()] && C.discardMap (C.pointMap () :: [()]) == ()
  check "distinct independent identity flags" $
    Set.size (Set.fromList [(a,b) | (a,b,_) <- I.roundTripCases]) == 4
