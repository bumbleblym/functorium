{-# LANGUAGE OverloadedStrings, EmptyDataDeriving, EmptyCase, FlexibleContexts, ScopedTypeVariables #-}
-- | Concrete interpretations, deliberately separate from the GHC hierarchy.
module Functorium.ProposalEvidence (experiments, Trial, Inputs, axis, cross, checkDomain, firstInput, domainValues, checkInputs, contrasts, counts, passed) where

import Control.Applicative (ZipList(..))
import Control.Arrow (first, left, loop, (***), (+++))
import Control.Comonad (duplicate, extract, (<@>))
import Control.Monad.Zip (mzip)
import Data.Functor.Contravariant (Contravariant(..))
import Data.Functor.Const (Const(..))
import Data.Functor.Identity (Identity(..))
import qualified Data.List as List
import Data.List.NonEmpty (NonEmpty(..))
import qualified Data.List.NonEmpty as NE
import Data.Profunctor (WrappedArrow(..), first', left', unfirst)
import Data.Profunctor.Product ((***!), (+++!))
import Data.Proxy (Proxy(..))
import Data.Text (Text)
import Functorium.Constructions (phantom)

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
  , comonad "pointwise" (law (NE.zipWith ($)) (NE.zipWith ($)))
  , comonad "cartesian" (law (<@>) (<@>))
  ]
  where
    observe key model domain xs predicate = record key model domain (checkInputs xs predicate)
    constant model domain xs = observe "class/Phantom" model domain xs roundTrip
    affine model domain xs = observe "class/AffineShape" model domain xs ((<=1) . length)
    arrow a b xs predicate =
      let trial = checkInputs xs predicate
      in [record key "wrapped-arrow" "All Boolean inputs of the stated arrow at not, id or feedback" trial
         | key <- ["edge/" <> a <> "/" <> b, "restate/" <> b <> "/" <> a]]
    feedback (x,y) = (not y,x)
    bits = [False,True]
    pairs = (,) <$> bits <*> bits
    sums = map Left bits ++ map Right bits
    samples vs = concat [sequence (replicate n vs) | n <- [0..3]]
    lists = samples bits
    functions = samples [id,not,const False,const True]
    zipper a b = getZipList ((,) <$> ZipList a <*> ZipList b)
    comonad model = observe "edge/Apply/ComonadApply" model
      "Nonempty Boolean function and value lists through length 3" [x :| xs | x:xs <- lists]
    law apply outer xs = and
      [ extract (apply fs xs) == extract fs (extract xs) &&
        duplicate (apply fs xs) == outer (fmap apply (duplicate fs)) (duplicate xs)
      | f:fs' <- functions, let fs = f :| fs' ]
