{-# LANGUAGE OverloadedStrings #-}

module Main (main) where

import Control.Monad (forM_, unless)
import Data.Aeson (eitherDecode, encode, fromJSON, toJSON, Result (..))
import Data.Either (isLeft)
import Data.List.NonEmpty (NonEmpty (..))
import qualified Data.Map.Strict as Map
import Functorium hiding (Contravariant, left, right)
import qualified Data.Set as Set
import Functorium.Normal
import Functorium.Operations
import Functorium.Term
import qualified Functorium.Edges as E
import qualified Functorium.Guide as Guide
import qualified Functorium.Interactions as I
import qualified Functorium.Constructions as C
import Data.Functor.Contravariant (Predicate (..))
import Control.Applicative ((<|>))
import Data.Void (absurd)

check :: String -> Bool -> IO ()
check label ok = unless ok (fail label)

-- Leaves have depth zero. Each composite occurs once, at its outer constructor.
termsUpTo :: Int -> [Term]
termsUpTo depth
  | depth <= 0 = leaves
  | otherwise = leaves ++ map F ts ++
      [op x y | op <- [Tensor Product, Tensor Sum, Fun], x <- ts, y <- ts]
  where
    leaves = [Var A, Var B, Unit Product, Unit Sum]
    ts = termsUpTo (depth - 1)

-- Interpret the original syntax independently of normalisation. In particular,
-- there is one function from the empty set to itself, so 0 ^ 0 = 1.
cardinality :: Integer -> Integer -> (Term -> Term) -> Term -> Integer
cardinality a b f = size
  where
    size (Var A) = a
    size (Var B) = b
    size (F x) = size (f x)
    size (Unit Product) = 1
    size (Unit Sum) = 0
    size (Tensor Product x y) = size x * size y
    size (Tensor Sum x y) = size x + size y
    size (Fun x y) = size y ^ size x

checkNormalSoundness :: IO ()
checkNormalSoundness = do
  let maybeOf = Tensor Sum (Unit Product)
      functors =
        [ ("Maybe a", maybeOf)
        , ("Either a a", \x -> Tensor Sum x x)
        , ("Maybe (a, a)", \x -> maybeOf (Tensor Product x x))
        ]
      models = [(a,b,label,f) | a <- [0..3], b <- [0..3], (label,f) <- functors]
      groups = Map.fromListWith (<>) [(normalise t, t :| []) | t <- termsUpTo 2]
  -- Equality with one representative implies equality for every pair in the group.
  forM_ (Map.toList groups) $ \(key, x :| xs) ->
    forM_ models $ \(a,b,label,f) -> do
      let size = cardinality a b f
          expected = size x
      forM_ xs $ \y -> do
        let actual = size y
        unless (expected == actual) $ fail $
          "Unequal cardinalities for key " ++ show key ++
          " with |a|=" ++ show a ++ ", |b|=" ++ show b ++ ", f a = " ++ label ++
          "\n  " ++ show x ++ " has size " ++ show expected ++
          "\n  " ++ show y ++ " has size " ++ show actual

checkNormal :: IO ()
checkNormal = do
  let a = Var A
      b = Var B
      one = Unit Product
      zero = Unit Sum
      pair = Tensor Product
      choice = Tensor Sum
      same x y = normalise x == normalise y
      terms = [one,zero,a,b,F a,Fun a b,Fun a zero,Fun (Fun a zero) b,
               pair a b,choice a b,choice one a,pair b (choice one a)]
      triples label law = sequence_
        [check (label ++ " for " ++ show (x,y,z)) (law x y z) | x <- terms, y <- terms, z <- terms]
  check "powers store their input first, including the empty product" $
    normalise a == Normal [Power (Normal []) (AVar A)] &&
    normalise (Fun a (F b)) == Normal [Power (normalise a) (AF (normalise b))] &&
    normalise zero == Normal [Power (Normal []) (ASum [])] &&
    normalise (Fun a zero) == Normal [Power (normalise a) (ASum [])]
  check "products and sums retain multiplicities and eliminate their units" $
    normalise (pair b (pair a a)) == Normal [Power (Normal []) (AVar v) | v <- [A,A,B]] &&
    normalise (choice b (choice a a)) == Normal [Power (Normal []) (ASum (map normalise [a,a,b]))] &&
    and [same (pair x one) x && same (choice x zero) x && same (pair x zero) zero | x <- terms]
  check "terminal and initial arrows" $
    and [same (Fun one x) x && same (Fun x one) one && same (Fun zero x) one | x <- terms]
  triples "currying and argument permutation" $ \x y z ->
    same (Fun (pair x y) z) (Fun y (Fun x z))
  triples "product results split even when one component is Void" $ \x y z ->
    same (Fun x (pair y z)) (pair (Fun x y) (Fun x z))
  triples "sum inputs split into cases" $ \x y z ->
    same (Fun (choice x y) z) (pair (Fun x z) (Fun y z))
  check "a function into Void only determines factors with the required input" $
    same (pair (Fun a zero) (Fun (pair a b) b)) (Fun a zero) &&
    not (same (pair (Fun a zero) (Fun b a)) (Fun a zero))
  check "a choice of functions is different from a function returning a choice" $
    not (same (choice (Fun a a) (Fun a b)) (Fun a (choice a b)))
  check "F preserves isomorphisms without distributing over tensors" $
    and [same (F (Tensor t a b)) (F (Tensor t b a)) &&
         not (same (F (Tensor t a b)) (Tensor t (F a) (F b))) &&
         not (same (F (Unit t)) (Unit t)) | t <- [Product,Sum]]

main :: IO ()
main = do
  checkNormalSoundness
  checkNormal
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
    unitTerm mixed == Fun (Unit Product) (F (Unit Sum)) &&
    operationTerm mixed == Fun (Tensor Product (F (Var A)) (F (Var B)))
                               (F (Tensor Sum (Var A) (Var B)))
  let ab = Fun (Var A) (Var B)
  check "function arguments and results associate differently" $
    renderTerm (Fun ab (Var A)) == "(a -> b) -> a" &&
    renderTerm (Fun (Var A) ab) == "a -> a -> b"
  check "type applications bind tightly on both sides of an arrow" $
    renderTerm (Fun (F (F (Var A))) (F (Var B))) == "f (f a) -> f b" &&
    renderTerm (F (Tensor Sum (Var A) (Var B))) == "f (Either a b)"
  check "function types nest under applications and tensor constructors" $
    renderTerm (F ab) == "f (a -> b)" &&
    renderTerm (Tensor Sum ab (F ab)) == "Either (a -> b) (f (a -> b))" &&
    renderTerm (Tensor Product ab (Unit Product)) == "(a -> b, ())"
  check "domain tensor inside, codomain outside" $
    signature mixed == "(f a, f b) -> f (Either a b)"
  check "dual codomain reverses the arrow" $
    signature (at Id Product Dual Sum) == "f (a, b) -> Either (f a) (f b)"
  check "double dual is covariant and oplax" $
    let op = at Dual Product Dual Product in variance op == Covariant && direction op == Oplax
  check "related classes are explicit" $
    [c | op <- binaryOperations, Just c <- [relatedClass op]] == [Apply, Alt, Divise, Decide]
  let chart = [Operational x y z w | x <- [Product,Sum], y <- [Covariant,Contravariant]
                                   , z <- [Lax,Oplax], w <- [Product,Sum]]
  check "categorical round trip" $ all (\op -> toCategorical (toOperational op) == op) binaryOperations
  check "operational round trip" $ all (\o -> toOperational (toCategorical o) == o) chart
  check "structural class names in categorical order" $
    map className binaryOperations ==
      [ "Apply","Alt","Divise","Decide","SumApply","SumAlt","SumDivise","SumDecide"
      , "Undivise","Undecide","Unapply","Unalt","SumUndivise","SumUndecide","SumUnapply","SumUnalt" ]
  check "operation names" $
    map operationName binaryOperations ==
      [ "apply","alt","divise","decide","sumApply","sumAlt","sumDivise","sumDecide"
      , "undivise","undecide","unapply","unalt","sumUndivise","sumUndecide","sumUnapply","sumUnalt" ]
  check "each direction reverses both typed signatures" $
    and [let f = toCategorical (Operational x y Lax w)
             g = toCategorical (Operational x y Oplax w)
         in case (sig f, sig g) of
              (Fun a b, Fun c d) -> a == d && b == c
              _ -> False
        | x <- [Product,Sum], y <- [Covariant,Contravariant], w <- [Product,Sum]
        , sig <- [operationTerm,unitTerm]]
  check "unit arrows" $
    map (renderTerm . unitTerm) binaryOperations ==
      [ "() -> f ()","() -> f Void","() -> f ()","() -> f Void"
      , "Void -> f ()","Void -> f Void","Void -> f ()","Void -> f Void"
      , "f () -> ()","f Void -> ()","f () -> ()","f Void -> ()"
      , "f () -> Void","f Void -> Void","f () -> Void","f Void -> Void" ]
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
  check "all degrees" $ and [length [p | p <- Set.toList es, let (a,b) = E.endpoints p, op==a || op==b] == 4
                           | es <- [oe,ce], op <- binaryOperations]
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
