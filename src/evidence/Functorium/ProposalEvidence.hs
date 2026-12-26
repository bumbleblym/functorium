{-# LANGUAGE OverloadedStrings #-}
-- | Concrete interpretations, deliberately separate from the GHC hierarchy.
module Functorium.ProposalEvidence (experiments) where

import Control.Applicative (ZipList(..), (<|>))
import Control.Arrow (first, left, loop, (***), (+++))
import Control.Comonad (duplicate, extract, (<@>))
import Control.Monad.Zip (mzip)
import Data.Functor.Const (Const(..))
import Data.Functor.Identity (Identity(..))
import Data.List.NonEmpty (NonEmpty(..))
import qualified Data.List.NonEmpty as NE
import Data.Profunctor (WrappedArrow(..), first', left', unfirst)
import Data.Profunctor.Product ((***!), (+++!))
import Data.Proxy (Proxy(..))
import Data.Text (Text)

-- The scope accompanies the outcome. A negative example in a different
-- interpretation cannot promote the claim or refute the named witness.
experiments :: (Text -> Text -> Bool -> a) -> [a]
experiments observe =
  concat
  [ arrow "Strong" "Arrow" $ all (\v -> unwrapArrow (first' (WrapArrow not)) v == first not v) pairs
  , arrow "Choice" "ArrowChoice" $ all (\v -> unwrapArrow (left' (WrapArrow not)) v == left not v) sums
  , arrow "Costrong" "ArrowLoop" $ all (\v -> unwrapArrow (unfirst (WrapArrow feedback)) v == loop feedback v) bits
  , arrow "ProductProfunctor" "Arrow" $
      all (\v -> unwrapArrow (WrapArrow not ***! WrapArrow id) v == (not *** id) v) pairs
  , arrow "SumProfunctor" "ArrowChoice" $
      all (\v -> unwrapArrow (WrapArrow not +++! WrapArrow id) v == (not +++ id) v) sums
  ] ++
  [ observe "class/AffineShape" "bounded-shapes" $
      all ((<=1) . length) [Nothing,Just False,Just True] && length (Proxy :: Proxy Bool) == 0 &&
      length (Const True :: Const Bool Bool) == 0 && all ((==1) . length . Identity) bits
  , observe "class/SingletonShape" "identity" $ all ((==1) . length . Identity) bits
  , observe "class/SingletonShape" "nothing" $ length (Nothing :: Maybe Bool) == 1
  , observe "class/ZipRetract" "mzip" $
      and [unzip (mzip a b) == (a,b) | a <- lists, b <- lists, length a == length b]
  , observe "class/ZipRetract" "cartesian" $
      unzip ((,) <$> bits <*> bits) == (bits,bits)
  , observe "class/ZipAssociative" "pointwise" $
      and [zipper a b == mzip a b && (length a /= length b || unzip (zipper a b) == (a,b)) &&
           zipper a (zipper b c) == map (\((x,y),z) -> (x,(y,z))) (zipper (zipper a b) c)
          | a <- lists,b <- lists,c <- lists]
  , observe "class/ZipIsomorphism" "zip-list" $
      and [uncurry zipper (unzip ps) == ps | ps <- samples pairs]
  , observe "edge/Apply/ComonadApply" "pointwise" $
      law (NE.zipWith ($)) (NE.zipWith ($))
  , observe "edge/Apply/ComonadApply" "cartesian" $ law (<@>) (<@>)
  , observe "class/Branch" "list" $
      and [((fs <|> gs) <*> xs) == ((fs <*> xs) <|> (gs <*> xs)) | fs <- functions, gs <- functions, xs <- lists]
  , observe "class/Fallback" "maybe" $
      and [(pure x <|> y) == Just x | x <- bits,y <- [Nothing, Just (not x)]]
  , observe "class/Fallback" "list" $ (pure False <|> [True]) == [False]
  ]
  where
    -- Each comparison checks both the proposed prerequisite and the
    -- published restatement, sharing the same evaluated result.
    arrow a b result =
      [observe key "wrapped-arrow" result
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
