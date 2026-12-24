{-# LANGUAGE OverloadedStrings #-}

module Main (main) where

import Control.Monad (forM_, unless)
import Data.Aeson (eitherDecode, encode, fromJSON, toJSON, Result (..))
import Data.Either (isLeft)
import Data.Function (on)
import Data.List (nub)
import Data.List.NonEmpty (NonEmpty (..))
import qualified Data.Map.Strict as Map
import qualified Duality
import qualified Finite
import qualified Reduction
import Functorium hiding (Contravariant, left, right)
import qualified Data.Set as Set
import Functorium.Dual (dual)
import Functorium.Evidence (Provision (..), providers, provisions)
import qualified Functorium.Model as M
import Functorium.Normal
import Functorium.Operations
import Functorium.Term hiding (Invariant, Contravariant)
import qualified Functorium.Term as T
import qualified Functorium.Variance as V
import qualified Functorium.Edges as E
import qualified Functorium.Guide as Guide
import qualified Functorium.Interactions as I
import qualified Functorium.Constructions as C
import Data.Functor.Contravariant (Predicate (..))
import Control.Applicative ((<|>))
import Data.Void (absurd)

check :: String -> Bool -> IO ()
check label ok = unless ok (fail label)

checkVariance :: IO ()
checkVariance = do
  let vs = [minBound .. maxBound] :: [T.Variance]
      -- Reversing the order turns greatest lower bounds into least upper bounds.
      meets above x y = [m | m <- lower, all (above m) lower]
        where lower = [z | z <- vs, above x z, above y z]
      meet = meets subsumes
      join = meets (flip subsumes)
  check "each pattern supplies exactly its declared directions" $
    [(v,[p | p <- [Positive,Negative], V.index v p]) | v <- vs] ==
      [(T.Invariant,[]),(T.Covariant,[Positive]),(T.Contravariant,[Negative]),(T.Phantom,[Positive,Negative])]
  check "index retrieves either entry of a tabulated function" $
    and [V.index (V.tabulate f) p == f p | f <- [id,dual], p <- [Positive,Negative]]
  check "variance subsumption is reflexive" $ all (\x -> subsumes x x) vs
  check "variance subsumption is antisymmetric" $
    and [x == y | x <- vs, y <- vs, subsumes x y, subsumes y x]
  check "variance subsumption is transitive" $
    and [subsumes x z | x <- vs, y <- vs, z <- vs, subsumes x y, subsumes y z]
  check "every pair of variances has a unique meet and join" $
    and [length (boundOf x y) == 1 | x <- vs, y <- vs, boundOf <- [meet,join]]
  check "covariance and contravariance meet at invariant and join at phantom" $
    meet T.Covariant T.Contravariant == [T.Invariant] &&
    join T.Covariant T.Contravariant == [T.Phantom]

checkSubkind :: IO ()
checkSubkind = do
  let unary v = T.Arrow v Type Type
      co = unary T.Covariant
      takes k = T.Arrow T.Covariant k Type
      returns k = T.Arrow T.Covariant Type k
      vs = [minBound .. maxBound]
  check "units are types and tensors are covariant in both arguments" $
    and [formerKind (Unit t) == Type && formerKind (Tensor t) == returns co
        | t <- [Product,Sum]]
  check "functions are contravariant in the input and covariant in the result" $
    formerKind Fun == T.Arrow T.Contravariant Type co
  check "Type and constructors are incomparable" $
    subkind Type Type && not (subkind co Type || subkind Type co)
  check "subkinding reverses the domain and preserves the result and variance" $
    and [subkind (unary v) (unary w) == subsumes v w &&
         subkind (takes (unary v)) (takes (unary w)) == subsumes w v &&
         subkind (returns (unary v)) (returns (unary w)) == subsumes v w
        | v <- vs, w <- vs]

checkBinders :: IO ()
checkBinders = forM_ binaryOperations $ \op -> do
  let Operation (Side c _) (Side d _) = op
      Operational _ v _ _ = toOperational op
      f = Binder (singletonName 'f') (T.Arrow (toVariance v) Type Type)
      a = Binder (singletonName 'a') Type
      b = Binder (singletonName 'b') Type
  check ("variance follows both orientations for " ++ show op) $
    toVariance v == (if c == d then T.Covariant else T.Contravariant)
  check ("both signatures bind f at the coordinate variance for " ++ show op) $
    functorBinder op == f && unitBinders op == [f] && operationBinders op == [f,a,b]
  check ("closed binary signature for " ++ show op) $
    kindOf [] (operationTerm op) == Right Type &&
    renderTerm (operationTerm op) == "forall f a b. " <> signature op
  check ("closed unit signature for " ++ show op) $
    kindOf [] (unitTerm op) == Right Type

var :: Char -> Head
var = Var . singletonName

aTerm, bTerm :: Term
aTerm = App (var 'a') []
bTerm = App (var 'b') []

fTerm :: Term -> Term
fTerm x = App (var 'f') [x]

checkKindOf :: IO ()
checkKindOf = do
  let a = singletonName 'a'
      f = singletonName 'f'
      one = unit Product
      unary v = T.Arrow v Type Type
      co = unary T.Covariant
      partial = App (Former Fun) [one]
      extra = App (Former Fun) [one,one,one]
      accepts v = kindOf [Binder f (T.Arrow T.Covariant (unary v) Type)] . fTerm
  check "a binder supplies the kind of a bare name" $
    kindOf [Binder f co] (App (Var f) []) == Right co
  check "one scope cannot bind the same name twice" $
    kindOf [Binder a Type, Binder a co] aTerm == Left (DuplicateBinder a)
  check "a nested argument must be in scope" $
    kindOf [Binder f co] (fTerm aTerm) == Left (UnboundName a)
  check "each argument consumes one kind arrow" $
    kindOf [] (App (Former Fun) []) == Right (formerKind Fun) &&
    kindOf [] partial == Right co &&
    kindOf [] (fun one one) == Right Type &&
    kindOf [] extra == Left (TooManyArguments extra)
  check "an unapplied constructor cannot stand for a type" $
    kindOf [] (fun one partial) == Left (KindMismatch partial Type co)
  check "a covariant partial application supports invariant but not contravariant mapping" $
    accepts T.Invariant partial == Right Type &&
    accepts T.Contravariant partial == Left (KindMismatch partial (unary T.Contravariant) co)

checkBindingSyntax :: IO ()
checkBindingSyntax = do
  let boundName = singletonName 'a'
      a = Binder boundName Type
      other = Binder boundName (T.Arrow T.Covariant Type Type)
      partial = App (Former Fun) [unit Product]
      badBody = Left (KindMismatch partial Type (T.Arrow T.Covariant Type Type))
      scope tag close = do
        check "each binder introduces its own Type slot and requires a Type body" $
          kindOf [other] (close aTerm) == Right Type &&
          kindOf [] (close partial) == badBody &&
          kindOf [] (close bTerm) == Left (UnboundName (singletonName 'b'))
        check "binder scope extends right and groups in an application or arrow input" $
          renderTerm (fun (close aTerm) (close aTerm)) == "(" <> tag <> ") -> " <> tag &&
          renderTerm (fTerm (close aTerm)) == "f (" <> tag <> ")"
  forM_ [(Universal,"forall a. a"),(Existential,"exists a. a")] $ \(q,tag) -> do
    scope tag (Quant q [a])
    check "a quantifier group cannot duplicate a name" $
      kindOf [] (Quant q [a,a] aTerm) == Left (DuplicateBinder boundName)
  forM_ [(Least,"μ a. a"),(Greatest,"ν a. a")] $ \(fp,tag) ->
    scope tag (Fix fp boundName)
  let hidden = Quant Existential [a] aTerm
  check "only outer universals are implicit in a signature" $
    splitUniversal hidden == ([],hidden) &&
    splitUniversal (Quant Universal [a] hidden) == ([a],hidden)

checkQuantifiers :: IO ()
checkQuantifiers = do
  let a = Binder (singletonName 'a') Type
      b = Binder (singletonName 'b') Type
      c = Binder (singletonName 'c') Type
      unary v = T.Arrow v Type Type
      f = Binder (singletonName 'f') (unary T.Covariant)
      g = Binder (singletonName 'g') (unary T.Covariant)
      q = Quant Universal
      identity = q [a] (fun aTerm aTerm)
      same = (==) `on` factorise
  check "forall scopes over its body and groups under application and on the left of an arrow" $
    renderTerm identity == "forall a. a -> a" &&
    renderTerm (fun identity identity) == "(forall a. a -> a) -> forall a. a -> a" &&
    renderTerm (fTerm (q [a,b] (fun aTerm bTerm))) == "f (forall a b. a -> b)"
  check "nested binders inherit and can shadow an outer scope locally" $
    kindOf [] (q [f] (q [a] (fTerm aTerm))) == Right Type &&
    kindOf [] (q [Binder (singletonName 'a') (unary T.Covariant)]
      (fun identity (App (var 'a') [unit Product]))) == Right Type
  check "a binder cannot escape its body or occur twice in one group" $
    kindOf [] (fun identity aTerm) == Left (UnboundName (singletonName 'a')) &&
    kindOf [] (q [a,a] aTerm) == Left (DuplicateBinder (singletonName 'a'))
  check "opening one quantifier leaves inner scopes intact" $
    splitUniversal (q [b] identity) == ([b],identity) && splitUniversal aTerm == ([],aTerm)
  check "a quantified body must have kind Type" $
    let bare = App (var 'f') []
    in kindOf [] (q [f] bare) == Left (KindMismatch bare Type (unary T.Covariant))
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
       Normal [Power one (AQuant Universal Type body)]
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
  forM_ independent $ \x -> do
    check ("unused universal over " ++ show x) $ same (q [a] x) x
    forM_ (termsUpTo 1 aTerm bTerm) $ \y ->
      check ("universal in arrow result for " ++ show (x,y)) $
        same (q [b] (fun x (q [a] y))) (q [b,a] (fun x y))

checkYoneda :: IO ()
checkYoneda = do
  let x = App (var 'x') []
      ty n = Binder (singletonName n) Type
      unary n v = Binder (singletonName n) (T.Arrow v Type Type)
      q = Quant Universal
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
  forM_ (termsUpTo 2 aTerm bTerm) $ \t -> do
    let consume u = fun (fTerm u) bTerm
    check ("Yoneda and co-Yoneda at " ++ show t) $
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
    in same (nested (allX (fun (fun aTerm x) (inner x)))) (nested (inner aTerm)) &&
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
      q ns = Quant Universal [Binder (singletonName n) Type | n <- ns]
      x = v 'x'
      y = v 'y'
      context t = fun (fun t (v 'w')) (v 'z')
      fork t = q "xy" (fun (fun t (fun y x)) (context (fun y x)))
      firstX t = q "y" (context (fun y (tensor Product t y)))
      firstY t = q "x" (context (fun (fun t x) x))
      branches t = [firstX t, firstY t]
      forms = Set.unions . map normalise
      step rule t u = Set.member (rule,factorise u) (oneStep (factorise t))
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
    and (zipWith3 step (map Yoneda [Positive,Positive,Negative,Positive]) fig2 (tail fig2)) &&
    Set.member (factorise six) (normalise start)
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
  check "the head of E1 cannot be a modular occurrence" $
    step (Yoneda Positive) e1 (fun (q "y" (fun initial y)) initial) &&
    all ((/= Yoneda Negative) . fst) (oneStep (factorise e1))
  check "the second elimination of X in E2 uses the final coalgebra" $
    step (Yoneda Negative) e2 (q "y" (fun (fun y final) y))
  check "Example 5.2 reaches the least fixed point through X, Z, Y and keeps the other branch" $
    and (zipWith3 step (repeat (Yoneda Positive)) (e2:path) path) &&
    all (matches e2) (zero:path) &&
    normalise e2 == forms [zero, at zero zero]
  check "overlap with both branches does not imply overlap between them" $
    Set.size (normalise original) == 2 &&
    normalise original == forms (branches aTerm) &&
    not (matches (firstX aTerm) (firstY aTerm))
  forM_ (termsUpTo 1 aTerm bTerm) $ \t ->
    check ("each first reduction reaches a form of " ++ show (fork t)) $
      all (matches (fork t)) (branches t)
  let nested u v' = fun (fTerm u) (tensor Sum v' aTerm)
      alternatives = [nested u v' | u <- branches aTerm, v' <- branches aTerm]
  check "independent nested occurrences can follow different paths" $
    Set.size (normalise (nested original original)) == 4 &&
    normalise (nested original original) == forms alternatives

-- Fig. 4b. A universal distributes over a product, including the empty product.
checkUniversalProducts :: IO ()
checkUniversalProducts = do
  let a = Binder (singletonName 'a') Type
      b = Binder (singletonName 'b') Type
      q = Quant Universal [a]
      both = Quant Universal [a,b]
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
  forM_ terms $ \x -> forM_ terms $ \y ->
    check ("universal product law for " ++ show (x,y)) $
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
      close = Quant Universal [Binder (singletonName 'f') (T.Arrow T.Invariant Type Type),
                               Binder (singletonName 'a') Type, Binder (singletonName 'b') Type]
  -- An invariant head isolates binder exchange from Yoneda and product splitting.
  check "closing f t identifies exactly the open classes related by swapping a and b" $
    classes (map (uniqueForm . close . fTerm) terms) == classes (zipWith min keys (map uniqueForm swapped))
  Finite.checkReductions terms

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
      triples label law = sequence_
        [check (label ++ " for " ++ show (x,y,z)) (law x y z) | x <- terms, y <- terms, z <- terms]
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
  let bindA k = Quant k [Binder (singletonName 'a') Type]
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
         not (same (fTerm (unit t)) (unit t)) | t <- [Product,Sum]]

main :: IO ()
main = do
  Duality.checkDuality
  checkVariance
  checkSubkind
  checkBinders
  checkKindOf
  checkBindingSyntax
  Reduction.checkSteps
  checkYoneda
  checkQuantifiers
  checkUniversalProducts
  checkStructuralLaws
  checkApplications
  checkReductionOrders
  checkNormalSoundness
  check "Aeson byte round trip" (eitherDecode (encode catalogue) == Right catalogue)
  check "Aeson value round trip" (fromJSON (toJSON catalogue) == Success catalogue)
  check "all class and presentation IDs have matching entries" $
    Map.keys (concepts catalogue) == map Class [minBound .. maxBound] ++ map Form [minBound .. maxBound]
  check "complete package metadata" (Map.keys (packages catalogue) == [minBound .. maxBound])
  check "declared parents only" (superclasses catalogue Monad == [Applicative])
  check "multiple parents" (superclasses catalogue Traversable == [Functor, Foldable])
  check "separate Zip declarations" $
    superclasses catalogue Zip == [Semialign] && superclasses catalogue KeyZip == [Functor]
      && superclasses catalogue ZipWithKey == [Keyed, KeyZip]
  check "invariant diamond" $
    superclasses catalogue Invariant == [] && superclasses catalogue Functor == []
      && superclasses catalogue Internative == [Inplus, Inplicative]
  check "indexed traversal" $
    superclasses catalogue WitherableWithIndex == [TraversableWithIndex, FilterableWithIndex, Witherable]
  check "qualified names survive JSON" $
    eitherDecode "\"Contra.Representable\"" == Right ContraRepresentable
      && conceptName (Class KeyZip) == "Key.Zip"
      && Guide.referenceId (Guide.Haddock ContraAdjunction) == "Contra.Adjunction"
  check "reference keys are unique before indexing the guide" $
    let keys = map Guide.referenceId Guide.references
    in Set.size (Set.fromList keys) == length keys
  check "pairing" (equivalentForms catalogue Alt == [SumPairing])
  check "punctuation" (conceptName (Form UnitAndJoin) == "Unit & join")
  check "unknown class" (isLeft (eitherDecode "\"Unknown\"" :: Either String ClassId))
  check "a form cannot be a superclass" $
    isLeft (eitherDecode "{\"kind\":\"superclass\",\"superclass\":\"Monoidal\",\"subclass\":\"Monad\",\"constraint\":\"Monoidal m\"}" :: Either String Relationship)
  check "incompatible schema" $
    isLeft (eitherDecode "{\"schemaVersion\":2,\"packages\":{},\"concepts\":{},\"relationships\":[],\"comparisons\":[]}" :: Either String Catalogue)

  check "two independent squares" $ length binaryOperations == 16 && Set.size (Set.fromList binaryOperations) == 16
  check "two variances for each arrow type" $
    Set.size (Set.fromList [(variance op, signature op) | op <- binaryOperations]) == 16
  let at c inner d outer = Operation (Side c inner) (Side d outer)
  let mixed = at Dual Sum Id Product
  check "unit and tensor use the same domain and codomain" $
    unitTerm mixed == Quant Universal (unitBinders mixed) (fun (unit Product) (fTerm (unit Sum))) &&
    operationTerm mixed == Quant Universal (operationBinders mixed)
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
  forM_ binaryOperations $ \op -> do
    let study = Guide.study op
        declared term = nub [cls | Provision cls t _ <- provisions, t == term op]
        base = case polarity op of Positive -> Functor; Negative -> M.Contravariant
    check ("mapping class and providers at " ++ show op) $
      Guide.mappingClass study == base &&
      Guide.operationClasses study == declared operationTerm &&
      Guide.unitClasses study == declared unitTerm
  check "mapping alone supplies the four canonical operations" $
    [className op | op <- binaryOperations,
                    Guide.canonical (Guide.study op)]
      == ["SumAlt","SumDivise","Undecide","Unapply"]
  check "a counit alone supplies no binary class" $
    let op = at Dual Sum Dual Sum
    in relatedClass op == Nothing && providers (unitTerm op) == [Comonad]
  let chart = [Operational x y z w | x <- [Product,Sum], y <- [Positive,Negative]
                                   , z <- [Lax,Oplax], w <- [Product,Sum]]
  check "categorical round trip" $ all (\op -> toCategorical (toOperational op) == op) binaryOperations
  check "operational round trip" $ all (\o -> toOperational (toCategorical o) == o) chart
  check "structural class names in categorical order" $
    map className binaryOperations ==
      [ "Apply","Alt","Divise","Decide","SumApply","SumAlt","SumDivise","SumDecide"
      , "Undivise","Undecide","Unapply","Unalt","SumUndivise","SumUndecide","SumUnapply","SumUnalt" ]
  check "each direction reverses both typed signatures" $
    and [let f = toCategorical (Operational x y Lax w)
             g = toCategorical (Operational x y Oplax w)
         in case (sig f, sig g) of
              (Quant Universal bs (App (Former Fun) [a,b]), Quant Universal cs (App (Former Fun) [c,d])) ->
                bs == cs && a == d && b == c
              _ -> False
        | x <- [Product,Sum], y <- [Positive,Negative], w <- [Product,Sum]
        , sig <- [operationTerm,unitTerm]]
  check "unit signatures follow both tensors and the arrow direction" $
    and [renderTerm (snd (splitUniversal (unitTerm op))) == lhs <> " -> " <> rhs
        | op@(Operation (Side _ x) (Side _ w)) <- binaryOperations
        , let inside = if x == Product then "f ()" else "f Void"
              outside = if w == Product then "()" else "Void"
              (lhs,rhs) = case direction op of
                Lax -> (outside,inside)
                Oplax -> (inside,outside)]
  let ms = [Nothing,Just True,Just False]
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
    | b <- [True,False]]
  check "injections and projections" $
    C.sumAlt (Left (Just True)) == Just (Left True :: Either Bool Bool)
    && getPredicate (C.sumDivise (Right p1)) ((),True)
    && getPredicate (fst (C.undecide (route id p1 p2))) True
    && C.unapply (Just (True,False)) == (Just True,Just False)
  check "structural alternatives" $ and
    [C.copair (C.restrict (either id not)) e == either id not e
      && C.assemble (C.components (\x -> (x,x))) e == (e,e)
      && C.fromElim (C.toElim id) e == e
    | e <- [Left True,Right False]]
  let oe = Set.fromList (E.edges E.OperationalChart)
      ce = Set.fromList (E.edges E.CategoricalChart)
  check "unordered stable pairs" $ Set.size (Set.fromList (map E.pairId E.pairs)) == 120 &&
    all (\p -> let (a,b) = E.endpoints p in E.pair a b == Just p && E.pair b a == Just p) E.pairs
  check "no loops" $ all (\op -> E.pair op op == Nothing) binaryOperations
  check "edge union and intersection" $
    map Set.size [oe,ce,Set.intersection oe ce,Set.union oe ce] == [32,32,24,40]
  forM_ [minBound .. maxBound] $ \chartId ->
    check ("axis flips generate exactly the edges of " ++ show chartId) $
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
      bs = [True,False]
      readers = [id,not,const True,const False]
  check "Reader identities pointwise" $ and
    [ let (l,r) = left (p,q)
      in l x == p x && r x == q x && right (\t -> (p t,q t)) x == (p x,q x)
      && unitRight (const ()) x == () && C.discardMap (C.pointMap () :: Bool -> ()) == ()
    | p <- readers, q <- readers, x <- bs ]
  check "Maybe retraction and failed section" $
    all (\p -> right p == p) (Nothing : [Just (x,y) | x <- bs,y <- bs]) &&
    left (Nothing,Just True) == (Nothing :: Maybe Bool,Nothing) &&
    unitRight Nothing == Just () && C.discardMap (C.pointMap () :: Maybe ()) == ()
  check "list counterexamples" $
    left ([True],[]) == ([],[] :: [Bool]) &&
    right [(1::Int,3::Int),(2,4)] == [(1,3),(1,4),(2,3),(2,4)] &&
    unitRight [] == [()] && C.discardMap (C.pointMap () :: [()]) == ()
  check "distinct independent identity flags" $
    Set.size (Set.fromList [(a,b) | (a,b,_) <- I.roundTripCases]) == 4
