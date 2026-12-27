{-# LANGUAGE RankNTypes, OverloadedStrings, EmptyDataDeriving, EmptyCase, FlexibleContexts, ScopedTypeVariables #-}
-- | Concrete interpretations, deliberately separate from the GHC hierarchy.
module Functorium.ProposalEvidence (crosswalk1, Rows(..), LastChoice(..), experiments, Application(..), Operation(..), applicationModels, Trial, Inputs, axis, cross, checkDomain, firstInput, domainValues, checkInputs, contrasts, counts, passed) where

import Data.Crosswalk (Crosswalk(..))
import Control.Applicative (ZipList(..))
import Control.Arrow (first, left, loop, (***), (+++))
import Control.Comonad (Comonad)
import Control.Comonad.Env (env, runEnv)
import Control.Comonad.Store (store, peek, pos)
import Control.Comonad.Traced (traced, runTraced)
import Data.Monoid (Any(..))
import Functorium.Constructions (crosswalk1)
import Data.Tree (Tree(..))
import Data.Functor.Alt (Alt(..))
import Data.Functor.Apply ((<.>))
import qualified Data.Zip as Z
import Control.Monad.Zip (mzip)
import Data.Functor.Contravariant (Contravariant(..))
import Data.Functor.Const (Const(..))
import Data.Functor.Identity (Identity(..))
import qualified Data.List as List
import Data.List.NonEmpty (NonEmpty(..))
import Data.Profunctor (WrappedArrow(..), first', left', unfirst)
import Data.Profunctor.Product ((***!), (+++!))
import Data.Proxy (Proxy(..))
import Data.Text (Text)
import Functorium.Constructions (phantom)

-- NonEmpty has no Crosswalk dictionary in semialign. Give this
-- interpretation its own type, with the canonical forward traversal.
newtype Rows a = Rows (NonEmpty a) deriving (Eq,Show)
instance Functor Rows where fmap f (Rows xs) = Rows (fmap f xs)
instance Foldable Rows where foldMap f (Rows xs) = foldMap f xs
instance Crosswalk Rows where crosswalk k (Rows xs) = Rows <$> crosswalk1 k xs

-- One key of a partial map with right-biased collisions.
newtype LastChoice a = LastChoice (Maybe a) deriving (Eq,Show)
instance Functor LastChoice where fmap f (LastChoice x) = LastChoice (fmap f x)
instance Alt LastChoice where LastChoice x <!> LastChoice y = LastChoice (y <!> x)

data VoidF a deriving (Eq,Show)
instance Functor VoidF where fmap _ v = case v of {}
instance Contravariant VoidF where contramap _ v = case v of {}

roundTrip :: forall f. (Eq (f Bool), Functor f, Contravariant f) => f Bool -> Bool
roundTrip x = phantom (phantom x :: f ()) == x

-- Only this runner constructs a trial. The predicate and the contrast
-- consume the very same typed inputs, before rendering the two examples.
-- Keep the domain factored. Enumeration and the labels on its axes
-- are constructed together, including repeated and empty inputs.
data Inputs a = Inputs [[String]] [([String],a)]
data Trial = Trial [[String]] [[String]] !Int !Int

axis :: Show a => [a] -> Inputs a
axis xs = Inputs [labels] (zip (map (:[]) labels) xs)
  where labels = map show xs

cross :: Inputs a -> Inputs b -> Inputs (a,b)
cross (Inputs ds xs) (Inputs es ys) = Inputs (ds ++ es)
  [(i ++ j,(x,y)) | (i,x) <- xs, (j,y) <- ys]

firstInput :: Inputs a -> Maybe a
firstInput (Inputs _ ((_,x):_)) = Just x
firstInput _ = Nothing

domainValues :: Trial -> [[String]]
domainValues (Trial ds _ _ _) = ds

contrasts :: Trial -> [[String]]
contrasts (Trial _ xs _ _) = xs

counts :: Trial -> (Int,Int)
counts (Trial _ _ matches total) = (matches,total)

passed :: Trial -> Bool
passed t = uncurry (==) (counts t)

checkInputs :: (Eq a,Show a) => [a] -> (a -> Bool) -> Trial
checkInputs = checkDomain . axis

checkDomain :: Eq a => Inputs a -> (a -> Bool) -> Trial
checkDomain (Inputs ds xs) predicate = List.foldl' step (Trial ds examples 0 0) xs
  where
    examples = map fst (take 2 (List.nubBy (\a b -> snd a == snd b) xs))
    step (Trial d es matches total) (_,x) =
      Trial d es (if predicate x then matches + 1 else matches) (total + 1)

experiments :: (Text -> Text -> Text -> Trial -> a) -> [a]
experiments record =
  concat
  [ arrow "Strong" "Arrow" pairs $ \v -> unwrapArrow (first' (WrapArrow not)) v == first not v
  , arrow "Choice" "ArrowChoice" sums $ \v -> unwrapArrow (left' (WrapArrow not)) v == left not v
  , arrow "Costrong" "ArrowLoop" bits $ \v -> unwrapArrow (unfirst (WrapArrow feedback)) v == loop feedback v
  , arrow "ProductProfunctor" "Arrow" pairs $ \v ->
      unwrapArrow (WrapArrow not ***! WrapArrow id) v == (not *** id) v
  , arrow "SumProfunctor" "ArrowChoice" sums $ \v ->
      unwrapArrow (WrapArrow not +++! WrapArrow id) v == (not +++ id) v
  ] ++
  [ constant "proxy" "All Proxy Bool" [Proxy]
  , constant "void" "All VoidF Bool" ([] :: [VoidF Bool])
  , constant "const" "All Const Bool Bool" (map Const bits)
  , affine "maybe" "All Maybe Bool" (Nothing:map Just bits)
  , affine "proxy" "All Proxy Bool" [Proxy]
  , affine "const" "All Const Bool Bool" (map Const bits)
  , affine "identity" "All Identity Bool" (map Identity bits)
  , observe "class/SingletonShape" "identity" "Identity Bool" (map Identity bits) ((==1) . length)
  , observe "class/SingletonShape" "nothing" "Nothing at Maybe Bool" [Nothing :: Maybe Bool] ((==1) . length)
  , observe "class/ZipRetract" "mzip" "Equal-length Boolean lists through length 3"
      [(a,b) | a <- lists, b <- lists, length a == length b] $ \(a,b) -> unzip (mzip a b) == (a,b)
  , observe "class/ZipRetract" "cartesian" "One two-element Boolean list" [bits] $ \xs ->
      unzip ((,) <$> xs <*> xs) == (xs,xs)
  , record "class/ZipAssociative" "pointwise" "Triples of Boolean lists through length 3"
      $ checkDomain (axis lists `cross` axis lists `cross` axis lists) $ \((a,b),c) ->
        zipper a b == mzip a b && (length a /= length b || unzip (zipper a b) == (a,b)) &&
        zipper a (zipper b c) == map (\((x,y),z) -> (x,(y,z))) (zipper (zipper a b) c)
  , observe "class/ZipIsomorphism" "zip-list" "Lists of Boolean pairs through length 3" (samples pairs) $
      \ps -> uncurry zipper (unzip ps) == ps
  ]
  where
    observe key model domain xs predicate = record key model domain (checkInputs xs predicate)
    constant model domain xs = observe "class/Phantom" model domain xs roundTrip
    affine model domain xs = observe "class/AffineShape" model domain xs ((<=1) . length)
    arrow a b xs predicate =
      let trial = checkInputs xs predicate
      in [record key "wrapped-arrow" "WrappedArrow (→) on Boolean inputs" trial
         | key <- ["edge/" <> a <> "/" <> b, "restate/" <> b <> "/" <> a]]
    feedback (x,y) = (not y,x)
    bits = [False,True]
    pairs = (,) <$> bits <*> bits
    sums = map Left bits ++ map Right bits
    samples vs = concat [sequence (replicate n vs) | n <- [0..3]]
    lists = samples bits
    zipper a b = getZipList ((,) <$> ZipList a <*> ZipList b)

-- A single application is used at several types inside duplication.
newtype Application w = Application { runApplication :: forall a b. w (a -> b) -> w a -> w b }

data Operation = Declared | Zipped deriving (Eq,Show)

-- Every available interpretation runs on the very same finite domain.
-- Env has no Zip dictionary. Store also admits a second application.
applicationModels
  :: (forall w. Comonad w => Application w -> (w (w Bool) -> w (w Bool) -> Bool)
       -> w (Bool -> Bool) -> w Bool -> Bool)
  -> [(Operation,Text,Text,Trial)]
applicationModels compatible = concat
  [ run "Env" "All Boolean maps, arguments and Any environments"
      (axis environments `cross` axis environments `cross` basic)
      (\((e,d),(f,x)) -> (env e (fun f),env d x)) sameEnv []
  , run "NonEmpty" "NonEmpty Boolean maps and arguments of lengths 1 to 3"
      (axis (nonempty maps) `cross` axis (nonempty bits))
      (\(p,q) -> (fmap fun p,q)) (==) [Application (Z.zipWith ($))]
  , run "Tree" "Boolean leaves, chains of up to three nodes and binary forks"
      (axis (trees maps) `cross` axis (trees bits))
      (\(p,q) -> (fmap fun p,q)) (==) [Application (Z.zipWith ($))]
  , run "Identity" "All Boolean maps and arguments" basic
      (\(f,x) -> (Identity (fun f),Identity x)) (==) [Application (Z.zipWith ($))]
  , run "Traced" "All maps and arguments indexed by Any, at every pair of traces"
      (axis (pairs maps) `cross` axis maps)
      (\(p,q) -> (traced (fun . at p),traced (at q))) (sameAt runTraced) [Application traceZip]
  , [ (op,title', "All pairs of Any-indexed Boolean tables with independent foci",
          checkDomain (axis (pairs maps) `cross` axis maps `cross` axis environments `cross` axis environments) $
          \(((p,q),i),j) -> compatible method sameStore (store (fun . at p) i) (store (at q) j))
    | (op,title',method) <-
        [(Declared,"Store · Applicative",Application (<*>)),
         (Declared,"Store · left focus",Application leftFocus),
         (Zipped,"Store · retracting zip",Application leftFocus)] ]
  ]
  where
    run name domain inputs make equal zips =
      [(op,name,domain,checkDomain inputs (uncurry (compatible method equal) . make))
      | (op,method) <- (Declared,Application (<.>)) : [(Zipped,z) | z <- zips]]
    bits = [False,True]
    environments = map Any bits
    pairs xs = (,) <$> xs <*> xs
    maps = pairs bits
    basic = axis maps `cross` axis bits
    fun (a,b) x = if x then b else a
    at p = fun p . getAny
    sameAt :: (forall a. w a -> Any -> a) -> w (w Bool) -> w (w Bool) -> Bool
    sameAt get p q = and [get (get p a) b == get (get q a) b | a <- environments,b <- environments]
    sameEnv a b = fmap runEnv (runEnv a) == fmap runEnv (runEnv b)
    sameStore a b = pos a == pos b && all (\s -> pos (peek s a) == pos (peek s b)) environments &&
      sameAt (flip peek) a b
    traceZip p q = traced (\t -> runTraced p t (runTraced q t))
    leftFocus p q = store (\s -> peek s p (peek s q)) (pos p)
    nonempty xs = [x :| ys | x <- xs, n <- [0..2], ys <- sequence (replicate n xs)]
    trees xs = let leaves = [Node x [] | x <- xs]
                   branch ts = [Node x [t] | x <- xs,t <- ts]
               in leaves ++ branch leaves ++ branch (branch leaves) ++
                  [Node x [a,b] | x <- xs,a <- leaves,b <- leaves]
