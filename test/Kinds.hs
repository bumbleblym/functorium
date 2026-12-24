{-# OPTIONS_GHC -Werror=incomplete-patterns #-}

-- Martin Steffen, Polarized Higher-Order Subtyping, §4.4 and Def. 5.16.
-- Assume the declarations of built-in formers and the actions of binders.
module Kinds (checkKinds) where

import Control.Monad (forM_, unless)
import Data.List.NonEmpty (NonEmpty (..))
import Functorium.Dual (dual)
import Functorium.Term
import Functorium.Variance (Polarity (..))
import qualified Functorium.Variance as V

check :: String -> Bool -> IO ()
check label ok = unless ok (fail label)

-- §4.4, pp. 51–52. List the requirements each declaration can satisfy.
-- Each row checks both membership and exclusion against the whole lattice.
requirements :: Variance -> [Variance]
requirements Invariant = [Invariant]
requirements Covariant = [Invariant,Covariant]
requirements Contravariant = [Invariant,Contravariant]
requirements Phantom = [Invariant,Covariant,Contravariant,Phantom]

checkVariance :: IO ()
checkVariance = do
  let vs = [minBound .. maxBound] :: [Variance]
      -- Steffen orders stronger capabilities below weaker ones.
      meets leq x y = [m | m <- lower, all (flip leq m) lower]
        where lower = [z | z <- vs, leq z x, leq z y]
      meet = meets subsumes
      join = meets (flip subsumes)
  check "each pattern supplies exactly its declared directions" $
    [(v,[p | p <- [Positive,Negative], V.index v p]) | v <- vs] ==
      [(Invariant,[]),(Covariant,[Positive]),(Contravariant,[Negative]),(Phantom,[Positive,Negative])]
  check "index retrieves either entry of a tabulated function" $
    and [V.index (V.tabulate f) p == f p | f <- [id,dual], p <- [Positive,Negative]]
  check "variance subsumption is reflexive" $ all (\x -> subsumes x x) vs
  check "variance subsumption is antisymmetric" $
    and [x == y | x <- vs, y <- vs, subsumes x y, subsumes y x]
  check "variance subsumption is transitive" $
    and [subsumes x z | x <- vs, y <- vs, z <- vs, subsumes x y, subsumes y z]
  check "every pair of variances has a unique meet and join" $
    and [length (boundOf x y) == 1 | x <- vs, y <- vs, boundOf <- [meet,join]]
  check "covariance and contravariance meet at phantom and join at invariant" $
    meet Covariant Contravariant == [Phantom] &&
    join Covariant Contravariant == [Invariant]
  forM_ vs $ \v ->
    check ("subsumes at " ++ show v) $
      filter (subsumes v) vs == requirements v

unary :: Variance -> Kind
unary v = Arrow v Type Type

-- §4.4, K-Refl and K-Sub. Change one premise at a time. In particular,
-- a comparison can fail K-Refl and still be admitted by K-Sub.
checkSubkind :: SubkindRule -> IO ()
checkSubkind rule = forM_ [Covariant,Contravariant] $ \v -> do
  let here = unary v
      other = unary (dual v)
      weak = unary Invariant
      strong = unary Phantom
      admit a b = check (show (rule,"admit",a,b)) (subkindBy rule a b && subkind a b)
      reject a b = check (show (rule,"reject",a,b)) (not (subkindBy rule a b))
  case rule of
    KRefl -> do
      admit Type Type
      admit here here
      reject here weak
    KSub -> do
      admit here weak
      let required = Arrow v here here
      admit (Arrow v weak strong) required
      reject (Arrow Invariant weak strong) required
      reject (Arrow v other strong) required
      reject (Arrow v weak other) required
      reject Type required
      reject required Type

-- Test the public dispatch independently, including both nested positions.
checkOrder :: IO ()
checkOrder = do
  let takes k = Arrow Covariant k Type
      returns k = Arrow Covariant Type k
      vs = [minBound .. maxBound]
  forM_ vs $ \v -> do
    check "Type and constructors are incomparable" $
      not (subkind (unary v) Type || subkind Type (unary v))
    forM_ vs $ \w ->
      check ("subkind at " ++ show (v,w)) $
        subkind (unary v) (unary w) == subsumes v w &&
        subkind (takes (unary v)) (takes (unary w)) == subsumes w v &&
        subkind (returns (unary v)) (returns (unary w)) == subsumes v w

-- The first input must yield the stated kind. The second must fail at
-- the same rule with the exact diagnostic, including expected and actual.
data Example = Example ([Binder],Term,Kind) ([Binder],Term,KindError)

examples :: KindRule -> NonEmpty Example
examples rule = case rule of
  DistinctBinders ->
    Example ([bindA],a,Type) ([bindA,bindA],a,DuplicateBinder x) :|
      [Example ([],Quant q [bindA] a,Type) ([],Quant q [bindA,bindA] a,DuplicateBinder x)
      | q <- [Universal,Existential]]
  KTVar ->
    Example ([bindF],f,co) ([],f,UnboundName y) :|
      [Example ([bindF,bindA],apply a,Type) ([bindF],apply a,UnboundName x)] ++
      [Example ([],fun (close a) one,Type) ([],fun (close a) a,UnboundName x)
      | close <- closures] ++
      [Example ([],close a,Type) ([],close f,UnboundName y) | close <- closures]
  KArrowEA ->
    let more = App (Former Fun) [one,one,one]
        accepts v = [Binder y (Arrow Covariant (unary v) Type)]
        higher bs v arg = Example (bs ++ accepts Invariant,apply arg,Type)
          (bs ++ accepts (dual v),apply arg,KindMismatch arg (unary (dual v)) (unary v))
    in Example ([],fun one one,Type) ([],more,TooManyArguments more) :|
       [Example ([],fun one one,Type) ([],fun one partial,KindMismatch partial Type co)
       ,higher [] Covariant partial] ++
       [higher [Binder x (unary v)] v a | v <- [Covariant,Contravariant]]
  KQuant q ->
    body (Quant q [bindA]) :|
      [Example ([bindF],Quant q [bindA] (apply a),Type)
               ([bindF],Quant q [bindA] f,KindMismatch f Type co)]
  KFix fp -> body (Fix fp x) :| []
  where
    x = singletonName 'a'
    y = singletonName 'f'
    a = App (Var x) []
    f = App (Var y) []
    apply arg = App (Var y) [arg]
    co = unary Covariant
    bindA = Binder x Type
    bindF = Binder y co
    one = unit Product
    partial = App (Former Fun) [one]
    closures = [Quant q [bindA] | q <- [Universal,Existential]] ++
               [Fix fp x | fp <- [Least,Greatest]]
    -- Shadow the outer constructor, then use it again outside the body.
    body close =
      let outer t = fun (close t) (App (Var x) [one])
      in Example ([Binder x co],outer a,Type)
           ([Binder x co],outer partial,KindMismatch partial Type co)

checkRule :: KindRule -> IO ()
checkRule rule = forM_ (examples rule) $ \(Example (bs,t,k) (cs,u,err)) -> do
  let actual = inferKind bs t
      rejected = inferKind cs u
  check (show (rule,"admit",bs,t,k,actual)) (actual == Right k)
  check (show (rule,"reject",cs,u,err,rejected)) (rejected == Left (rule,err))
  check "kindOf preserves the result and diagnostic" $
    kindOf bs t == Right k && kindOf cs u == Left err

checkKinds :: IO ()
checkKinds = do
  checkVariance
  mapM_ checkSubkind [minBound .. maxBound]
  checkOrder
  let co = unary Covariant
  forM_ [Product,Sum] $ \t -> do
    check "units have kind Type" $ formerKind (Unit t) == Type
    check "tensors are covariant in both arguments" $
      formerKind (Tensor t) == Arrow Covariant Type co
  check "functions reverse the input and preserve the result" $
    kindOf [] (App (Former Fun) []) == Right (Arrow Contravariant Type co) &&
    kindOf [] (App (Former Fun) [unit Product]) == Right co
  mapM_ checkRule [DistinctBinders,KTVar,KArrowEA]
  mapM_ (checkRule . KQuant) [minBound .. maxBound]
  mapM_ (checkRule . KFix) [minBound .. maxBound]
