{-# LANGUAGE OverloadedStrings #-}

-- | Additional closed roots, written independently of the class inventory.
-- They participate in the same search as methods and cube coordinates.
module Functorium.Shapes (seeds, strength, fixed, distributive) where

import Data.Text (Text)
import Functorium.Term

var :: Char -> Term
var c = App (Var (singletonName c)) []

apply :: Char -> Term -> Term
apply c x = App (Var (singletonName c)) [x]

close :: Variance -> String -> Term -> Term
close v args = quantifyTerm Universal
  (Binder (singletonName 'f') (Arrow v Type Type) : [Binder (singletonName x) Type | x <- args])

strength :: Former -> Term
strength op = close Covariant "ca" (fun (combine (f a)) (f (combine a)))
  where
    combine x = App (Former op) [var 'c',x]
    a = var 'a'
    f = apply 'f'

-- Slice, coordinate name, direction, signature. The same component may
-- occur in several slices (notably application and pairing).
seeds :: [(Text,Text,Text,Term)]
seeds =
  [ ("closed","apply","lax",co "ab" (fun (f ab) (fun (f a) (f b))))
  , ("strengths","product strength","lax",strength (Tensor Product))
  , ("strengths","sum strength","lax",strength (Tensor Sum))
  , ("strengths","function strength","lax",strength Fun)
  , ("composition","join","lax",co "a" (fun (f (f a)) (f a)))
  , ("composition","pure","lax",co "a" (fun a (f a)))
  , ("composition","duplicate","oplax",co "a" (fun (f a) (f (f a))))
  , ("composition","extract","oplax",co "a" (fun (f a) a))
  , ("base","fmap","lax",co "ab" (fun ab (fun (f a) (f b))))
  , ("base","contramap","oplax",close Contravariant "ab" (fun ab (fun (f b) (f a))))
  , ("base","invmap","strong",close Invariant "ab" (fun ab (fun (fun b a) (fun (f a) (f b)))))
  , ("base","phantom","strong",close Phantom "ab" (fun (f a) (f b)))
  ]
  where
    a = var 'a'
    b = var 'b'
    ab = fun a b
    f = apply 'f'
    co = close Covariant

-- The constrained constructor must be exactly the other functor.
-- A map into g or an indexed traversal has a different source.
distributive :: Term -> Maybe Text
distributive (Quant Universal [Binder t _,Binder g _,Binder a Type]
              [Class _ [App (Var h) []]] (App (Former Fun) [x,y]))
  | g == h, t /= g, x == nest t g, y == nest g t = Just "lax"
  | g == h, t /= g, x == nest g t, y == nest t g = Just "oplax"
  where nest u v = App (Var u) [App (Var v) [App (Var a) []]]
distributive _ = Nothing

-- Constant targets include rigid class indices such as ComonadEnv.e.
-- Rep f and Key f are fixed at the chosen constructor, independently of a.
fixed :: Term -> Maybe Text
fixed (Quant Universal [Binder f (Arrow _ Type Type),Binder a Type] [] (App (Former Fun) [x,y]))
  | x == fa, target y = Just "oplax"
  | y == fa, target x = Just "lax"
  where
    v = App (Var a) []
    fa = App (Var f) [v]
    target (App (Former Fun) [k,r]) = r == v && constant k
    target (Fix Least n body) = body == tensor Sum (unit Product) (tensor Product v (App (Var n) []))
    target t = constant t
    constant (App (Con _) []) = True
    constant (App (Con _) [u]) = u == App (Var f) []
    constant _ = False
fixed _ = Nothing
