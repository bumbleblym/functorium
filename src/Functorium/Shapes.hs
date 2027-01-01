{-# LANGUAGE OverloadedStrings #-}

-- | Additional closed roots, written independently of the class inventory.
-- They participate in the same search as methods and cube coordinates.
module Functorium.Shapes (Slice (..), sliceId, seeds, strength, classify) where

import Data.List (nub, nubBy, sortOn)
import Data.Text (Text)
import qualified Data.Text as Text
import Functorium.Normal (ReductionGraph, connected)
import Functorium.Ty

-- The constructor order is the presentation order. Each route,
-- seed and inferred coordinate uses the same public vocabulary.
data Slice = Cube | Closed | Strengths | Distributive | Fixed | Composition | Base
  deriving (Eq, Ord, Show, Enum, Bounded)

sliceId :: Slice -> Text
sliceId = Text.toLower . Text.pack . show

var :: Char -> Ty
var c = App (Var (singletonName c)) []

apply :: Char -> Ty -> Ty
apply c x = App (Var (singletonName c)) [x]

close :: Variance -> String -> Ty -> Ty
close v args = quantifyTy Universal
  (Binder (singletonName 'f') (Arrow v Type Type) : [Binder (singletonName x) Type | x <- args])

strength :: Former -> Ty
strength op = close Covariant "ca" (fun (combine (f a)) (f (combine a)))
  where
    combine x = App (Former op) [var 'c',x]
    a = var 'a'
    f = apply 'f'

-- Slice, coordinate name, direction, signature. The same component may
-- occur in several slices (notably application and pairing).
seeds :: [(Text,Text,Text,Ty)]
seeds =
  [ (sliceId Closed,"apply","lax",co "ab" (fun (f ab) (fun (f a) (f b))))
  , (sliceId Strengths,"product strength","lax",strength (Tensor Product))
  , (sliceId Strengths,"sum strength","lax",strength (Tensor Sum))
  , (sliceId Strengths,"function strength","lax",strength Fun)
  , (sliceId Composition,"join","lax",co "a" (fun (f (f a)) (f a)))
  , (sliceId Composition,"pure","lax",co "a" (fun a (f a)))
  , (sliceId Composition,"duplicate","oplax",co "a" (fun (f a) (f (f a))))
  , (sliceId Composition,"extract","oplax",co "a" (fun (f a) a))
  , (sliceId Base,"fmap","lax",co "ab" (fun ab (fun (f a) (f b))))
  , (sliceId Base,"contramap","oplax",close Contravariant "ab" (fun ab (fun (f b) (f a))))
  , (sliceId Base,"invmap","strong",close Invariant "ab" (fun ab (fun (fun b a) (fun (f a) (f b)))))
  , (sliceId Base,"phantom","strong",close Phantom "ab" (fun (f a) (f b)))
  ]
  where
    a = var 'a'
    b = var 'b'
    ab = fun a b
    f = apply 'f'
    co = close Covariant

-- Use GHC's owner, kinds and residual predicates to instantiate the
-- slice templates. The shared component decides membership, even when
-- the method has its arguments in a different order (peek and trace).
classify :: ReductionGraph -> [Ty] -> Ty -> [(Text,Text,Ty)]
classify graph owner source@(Quant Universal bs cs body) =
  -- Symmetric constraints can make both orientations alpha-equivalent.
  -- Prefer the written direction when the component admits both.
  nubBy (\(s,_,_) (r,_,_) -> s == r) . sortOn (\(_,_,t) -> t /= source) $
  [ (slice,direction,probe)
  | App (Var f) [] <- owner, f `elem` unary
  , Binder element Type <- bs
  , let a = App (Var element) []
        at x = App (Var f) [x]
  , (slice,x,y) <- fixed f a (at a) ++ exchanges f a at
  , (direction,arrow) <- [("lax",fun x y),("oplax",fun y x)]
  , let probe = Quant Universal bs cs arrow
  , connected graph source probe ]
  where
    unary = [n | Binder n (Arrow _ Type Type) <- bs]
    -- At least one class predicate must constrain the other constructor.
    -- A predicate on the owner alone cannot reverse the law.
    exchanges f a at =
      [ (sliceId Distributive,at (g a),g (at a))
      | h <- unary, h /= f, any (constrains h) cs, let g x = App (Var h) [x] ]
    constrains h (Class _ xs) = App (Var h) [] `elem` xs
    constrains _ _ = False

    -- A rigid index may depend on the owner (Rep f, Key f) but never
    -- the element. A reader returns the element, and a list carries
    -- that element unchanged. NonEmpty and keyed lists have other shapes.
    fixed f a fa =
      [(sliceId Fixed,target,fa) | target <- constants ++ map (`fun` a) indices ++ lists]
      where
        tys = nub (parts body)
        constants = filter rigid tys
        rigid (App ClassParameter{} []) = True
        rigid (App (Con _) xs) = null xs || xs == [App (Var f) []]
        rigid _ = False
        indices = filter index tys
        index (App (Former Fun) [x,y]) = index x && index y
        index t = rigid t
        lists = [Fix Least n (tensor Sum (unit Product) (tensor Product a (App (Var n) [])))
                | Fix Least n _ <- tys]
    parts t = t : case t of
      App _ xs -> concatMap parts xs
      Fix _ _ x -> parts x
      Quant _ _ _ x -> parts x
classify _ _ _ = []
