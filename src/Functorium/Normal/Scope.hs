{-# LANGUAGE DataKinds, EmptyCase, GADTs, KindSignatures, ScopedTypeVariables, StandaloneDeriving #-}

-- | A scope extension adds one available index. Zero is always the
-- nearest binder. There is no local index at depth zero.
module Functorium.Normal.Scope
  ( Nat (..), Fin (..), index, KnownDepth, slotAt, remove, empty, extend
  , Binders (..), sorted, align
  ) where

import Data.List (delete)
import Functorium.Term (Kind)

data Nat = Z | S Nat

data Fin (n :: Nat) where
  FZ :: Fin ('S n)
  FS :: Fin n -> Fin ('S n)

deriving instance Eq (Fin n)
deriving instance Ord (Fin n)
deriving instance Show (Fin n)

index :: Fin n -> Int
index FZ = 0
index (FS i) = 1 + index i

-- Only the integer interface to strengthening needs to reify the bound.
class KnownDepth (n :: Nat) where
  slotAt :: Int -> Maybe (Fin n)

instance KnownDepth 'Z where
  slotAt _ = Nothing

instance KnownDepth n => KnownDepth ('S n) where
  slotAt 0 = Just FZ
  slotAt i | i > 0 = FS <$> slotAt (i-1)
           | otherwise = Nothing

empty :: Fin 'Z -> a
empty i = case i of {}

extend :: a -> (Fin n -> a) -> Fin ('S n) -> a
extend x _ FZ = x
extend _ f (FS i) = f i

-- Delete one position, closing the gap in every surviving reference.
remove :: Fin ('S n) -> Fin ('S n) -> Maybe (Fin n)
remove FZ = extend Nothing Just
remove (FS FZ) = below FZ
remove (FS i@(FS _)) = below i

below :: Fin ('S n) -> Fin ('S ('S n)) -> Maybe (Fin ('S n))
below i = extend (Just FZ) (fmap FS . remove i)

-- A temporary view of adjacent binders, from surrounding to body depth.
-- The last extension is the innermost binder.
data Binders n m where
  Here :: Binders n n
  Push :: Kind -> Binders n m -> Binders n ('S m)

sorted :: Binders n m -> Binders n m
sorted Here = Here
sorted (Push k ks) = insertKind k (sorted ks)
  where
    insertKind :: Kind -> Binders a b -> Binders a ('S b)
    insertKind x (Push y ys) | x < y = Push y (insertKind x ys)
    insertKind x ys = Push x ys

-- Inject source binders into distinct target slots of the same kind.
-- Both chains start at the same depth, so outer references stay shared.
align :: forall n a b. Binders n a -> Binders n b -> [Fin a -> Fin b]
align source target = match source (slots target)
  where
    slots :: Binders n m -> [(Kind,Fin m)]
    slots Here = []
    slots (Push k ks) = (k,FZ) : [(l,FS i) | (l,i) <- slots ks]
    outer :: Binders n m -> Fin n -> Fin m
    outer Here = id
    outer (Push _ ks) = FS . outer ks
    match :: Binders n m -> [(Kind,Fin b)] -> [Fin m -> Fin b]
    match Here _ = [outer target]
    match (Push k ks) available =
      [extend i f | s@(l,i) <- available, k == l, f <- match ks (delete s available)]
