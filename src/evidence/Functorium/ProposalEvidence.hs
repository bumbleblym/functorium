{-# LANGUAGE OverloadedStrings, EmptyDataDeriving, EmptyCase, FlexibleContexts, ScopedTypeVariables #-}
-- | Concrete interpretations, deliberately separate from the GHC hierarchy.
module Functorium.ProposalEvidence (experiments) where

import Control.Applicative (ZipList(..))
import Control.Arrow (first, left, loop, (***), (+++))
import Control.Comonad (duplicate, extract, (<@>))
import Control.Monad.Zip (mzip)
import Data.Functor.Contravariant (Contravariant(..))
import Data.Functor.Const (Const(..))
import Data.Functor.Identity (Identity(..))
import Data.List.NonEmpty (NonEmpty(..))
import qualified Data.List.NonEmpty as NE
import Data.Profunctor (WrappedArrow(..), first', left', unfirst)
import Data.Profunctor.Product ((***!), (+++!))
import Data.Proxy (Proxy(..))
import Data.Text (Text)

-- Const (f ()) is the representation. Neither map needs a value of a or b.
phantom :: (Functor f, Contravariant f) => f a -> f b
phantom = contramap (const ()) . fmap (const ())

data VoidF a deriving (Eq,Show)
instance Functor VoidF where fmap _ v = case v of {}
instance Contravariant VoidF where contramap _ v = case v of {}

roundTrip :: forall f. (Eq (f Bool), Functor f, Contravariant f) => f Bool -> Bool
roundTrip x = phantom (phantom x :: f ()) == x


-- The scope accompanies the outcome. A negative example in a different
-- interpretation cannot promote the claim or refute the named witness.
experiments :: (Text -> Text -> Text -> [String] -> Bool -> a) -> [a]
experiments record =
  concat
  [ arrow "Strong" "Arrow" $ all (\v -> unwrapArrow (first' (WrapArrow not)) v == first not v) pairs
  , arrow "Choice" "ArrowChoice" $ all (\v -> unwrapArrow (left' (WrapArrow not)) v == left not v) sums
  , arrow "Costrong" "ArrowLoop" $ all (\v -> unwrapArrow (unfirst (WrapArrow feedback)) v == loop feedback v) bits
  , arrow "ProductProfunctor" "Arrow" $
      all (\v -> unwrapArrow (WrapArrow not ***! WrapArrow id) v == (not *** id) v) pairs
  , arrow "SumProfunctor" "ArrowChoice" $
      all (\v -> unwrapArrow (WrapArrow not +++! WrapArrow id) v == (not +++ id) v) sums
  ] ++
  [ constant "proxy" "All Proxy Bool" [Proxy]
  , constant "void" "All VoidF Bool" ([] :: [VoidF Bool])
  , constant "const" "All Const Bool Bool" (map Const bits)
  , observe "class/AffineShape" "bounded-shapes" "Maybe Bool, Proxy Bool, Const Bool Bool and Identity Bool" (map Identity bits) $
      all ((<=1) . length) [Nothing,Just False,Just True] && length (Proxy :: Proxy Bool) == 0 &&
      length (Const True :: Const Bool Bool) == 0 && all ((==1) . length . Identity) bits
  , observe "class/SingletonShape" "identity" "Identity Bool" (map Identity bits) $ all ((==1) . length . Identity) bits
  , observe "class/SingletonShape" "nothing" "Nothing at Maybe Bool" [Nothing :: Maybe Bool] $ length (Nothing :: Maybe Bool) == 1
  , observe "class/ZipRetract" "mzip" "Equal-length Boolean lists through length 3" lists $
      and [unzip (mzip a b) == (a,b) | a <- lists, b <- lists, length a == length b]
  , observe "class/ZipRetract" "cartesian" "One two-element Boolean list" [bits] $
      unzip ((,) <$> bits <*> bits) == (bits,bits)
  , observe "class/ZipAssociative" "pointwise" "Triples of Boolean lists through length 3" lists $
      and [zipper a b == mzip a b && (length a /= length b || unzip (zipper a b) == (a,b)) &&
           zipper a (zipper b c) == map (\((x,y),z) -> (x,(y,z))) (zipper (zipper a b) c)
          | a <- lists,b <- lists,c <- lists]
  , observe "class/ZipIsomorphism" "zip-list" "Lists of Boolean pairs through length 3" (samples pairs) $
      and [uncurry zipper (unzip ps) == ps | ps <- samples pairs]
  , observe "edge/Apply/ComonadApply" "pointwise" "Nonempty Boolean function and value lists through length 3" (drop 1 lists) $
      law (NE.zipWith ($)) (NE.zipWith ($))
  , observe "edge/Apply/ComonadApply" "cartesian" "Nonempty Boolean function and value lists through length 3" (drop 1 lists) $ law (<@>) (<@>)
  ]
  where
    -- Each comparison checks both the proposed prerequisite and the
    -- published restatement, sharing the same evaluated result.
    constant model domain xs = observe "class/Phantom" model domain xs (all roundTrip xs)
    observe key model domain xs = record key model domain (map show xs)
    arrow a b result =
      [observe key "wrapped-arrow" "All Boolean inputs of the stated arrow at not, id or feedback" bits result
      | key <- ["edge/" <> a <> "/" <> b, "restate/" <> b <> "/" <> a]]
    feedback (x,y) = (not y,x)
    bits = [False,True]
    pairs = (,) <$> bits <*> bits
    sums = map Left bits ++ map Right bits
    samples vs = concat [sequence (replicate n vs) | n <- [0..3]]
    lists = samples bits
    functions = samples [id,not,const False,const True]
    zipper a b = getZipList ((,) <$> ZipList a <*> ZipList b)
    law apply outer = and
      [ extract (apply fs xs) == extract fs (extract xs) &&
        duplicate (apply fs xs) == outer (fmap apply (duplicate fs)) (duplicate xs)
      | f:fs' <- functions, x:xs' <- lists, let fs = f :| fs', let xs = x :| xs' ]
