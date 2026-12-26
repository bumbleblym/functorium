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
experiments :: [(Text,Text,Bool,Bool)]
experiments =
  concat
  [ arrow "Strong" "Arrow" $ all (\v -> unwrapArrow (first' (WrapArrow not)) v == first not v) pairs
  , arrow "Choice" "ArrowChoice" $ all (\v -> unwrapArrow (left' (WrapArrow not)) v == left not v) sums
  , arrow "Costrong" "ArrowLoop" $ all (\v -> unwrapArrow (unfirst (WrapArrow feedback)) v == loop feedback v) bits
  , arrow "ProductProfunctor" "Arrow" $
      all (\v -> unwrapArrow (WrapArrow not ***! WrapArrow id) v == (not *** id) v) pairs
  , arrow "SumProfunctor" "ArrowChoice" $
      all (\v -> unwrapArrow (WrapArrow not +++! WrapArrow id) v == (not +++ id) v) sums
  ] ++
  [ yes "class/AffineFunctor" "Maybe, Proxy, Const and Identity over Bool" $
      all ((<=1) . length) [Nothing,Just False,Just True] && length (Proxy :: Proxy Bool) == 0 &&
      length (Const True :: Const Bool Bool) == 0 && all ((==1) . length . Identity) bits
  , yes "class/SingletonFunctor" "Identity over Bool" $ all ((==1) . length . Identity) bits
  , no "class/SingletonFunctor" "Nothing has no position" $ length (Nothing :: Maybe Bool) == 1
  , yes "class/RetractingZip" "Lists with mzip, equal shapes up to length three" $
      and [unzip (mzip a b) == (a,b) | a <- lists, b <- lists, length a == length b]
  , no "class/RetractingZip" "Cartesian list application repeats elements" $
      unzip ((,) <$> bits <*> bits) == (bits,bits)
  , yes "class/AssociativeRetractingZip" "ZipList and list mzip on Bool lists through length three" $
      and [zipper a b == mzip a b && (length a /= length b || unzip (zipper a b) == (a,b)) &&
           zipper a (zipper b c) == map (\((x,y),z) -> (x,(y,z))) (zipper (zipper a b) c)
          | a <- lists,b <- lists,c <- lists]
  , yes "class/ShapeIsoZip" "ZipList, zipped Bool pairs through length three" $
      and [uncurry zipper (unzip ps) == ps | ps <- samples pairs]
  , yes "edge/Apply/ComonadApply" "NonEmpty with pointwise application, extraction and duplication" $
      law (NE.zipWith ($)) (NE.zipWith ($))
  , no "edge/Apply/ComonadApply" "Installed Cartesian NonEmpty fails duplication" $ law (<@>) (<@>)
  , yes "class/Branch" "List concatenation with Cartesian application" $
      and [((fs <|> gs) <*> xs) == ((fs <*> xs) <|> (gs <*> xs)) | fs <- functions, gs <- functions, xs <- lists]
  , yes "class/Fallback" "Maybe with left-biased choice" $
      and [(pure x <|> y) == Just x | x <- bits,y <- [Nothing, Just (not x)]]
  , no "class/Fallback" "Lists retain the second result" $ (pure False <|> [True]) == [False]
  ]
  where
    yes k s b = (k,s,True,b)
    no k s b = (k,s,False,b)
    -- Each comparison checks both the proposed prerequisite and the
    -- published restatement, sharing the same evaluated result.
    arrow a b result =
      [yes key "WrappedArrow (→) on Boolean inputs" result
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
