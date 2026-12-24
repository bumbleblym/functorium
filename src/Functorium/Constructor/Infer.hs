{-# LANGUAGE TemplateHaskell #-}

-- | Inspect source fields and GHC roles when compiling the constructor table.
-- Reification and instance resolution never run during signature search.
module Functorium.Constructor.Infer
  ( Source (..), Spec (..), derive, table ) where

import Control.Monad (forM_, unless, when)
import Data.Functor.Contravariant (Contravariant)
import Data.List (nub, sort)
import qualified Data.Map.Strict as Map
import qualified Data.Text as Text
import qualified Functorium.Term as T
import qualified Functorium.Variance as V
import Language.Haskell.TH

data Source = Visible | Family | Abstract V.Variance [(V.Polarity,Name)]
data Spec = Spec String Name [T.Kind] Source

-- Type arguments in the catalogue specialise poly-kinded parameters to Type.
kind :: Type -> Q T.Kind
kind (ForallT _ _ t) = kind t
kind (SigT t _) = kind t
kind (AppT (AppT ArrowT a) b) = T.Arrow V.Invariant <$> kind a <*> kind b
kind StarT = pure T.Type
kind (VarT _) = pure T.Type
kind t = fail ("unsupported constructor kind " ++ pprint t)

type Actions = Map.Map Name [V.Variance]

-- Join the actions required by every occurrence. Empty fields contribute
-- both directions. The domain of an arrow reverses a path.
field :: Actions -> Name -> Type -> V.Variance
field env x = go []
  where
    go xs (AppT h t) = go (t:xs) h
    go xs (SigT t _) = go xs t
    go xs (ParensT t) = go xs t
    go xs (VarT y) | x == y = if null xs then V.Covariant else V.Invariant
    go xs (VarT _) = applied xs []
    go xs ArrowT = applied xs [V.Contravariant,V.Covariant]
    go xs (TupleT arity) = applied xs (replicate arity V.Covariant)
    go xs ListT = applied xs [V.Covariant]
    go xs (ConT n) = applied xs (Map.findWithDefault [] n env)
    -- An unanalysed field may hide occurrences even without arguments.
    go _ _ = V.Invariant
    applied xs actions = foldr (V.\/) V.Phantom $
      zipWith V.after (actions ++ repeat V.Invariant) (map (field env x) xs)

fields :: Con -> Q [Type]
fields (NormalC _ xs) = pure (map snd xs)
fields (RecC _ xs) = pure [t | (_,_,t) <- xs]
fields (InfixC x _ y) = pure [snd x,snd y]
fields c = fail ("unsupported constructor declaration " ++ pprint c)

-- A reified interface can describe even a hidden newtype constructor.
-- Only use the abstract route if its constructors are out of scope.
checkAbstract :: Name -> Q ()
checkAbstract n = do
  cs <- reify n >>= \info -> case info of
    TyConI (DataD _ _ _ _ constructors _) -> pure constructors
    TyConI (NewtypeD _ _ _ _ c _) -> pure [c]
    _ -> fail ("expected an abstract datatype " ++ show n)
  let names (NormalC c _) = [c]
      names (RecC c _) = [c]
      names (InfixC _ c _) = [c]
      names (ForallC _ _ c) = names c
      names (GadtC ns _ _) = ns
      names (RecGadtC ns _ _) = ns
  forM_ (concatMap names cs) $ \c -> do
    accessible <- lookupValueName (nameBase c)
    when (accessible == Just c) (fail ("visible constructor " ++ show c))

-- A role qualifies transport, independently of a field's polarity.
-- Nominal type functions have no assumed lifting of an isomorphism.
derive :: Actions -> Spec -> Q (T.Constructor, [V.Variance])
derive env (Spec label n kinds source) = do
  actual <- reifyType n >>= kind
  let expected = foldr (T.Arrow V.Invariant) T.Type kinds
  unless (actual == expected) (fail (label ++ " has kind " ++ show actual ++ ", expected " ++ show expected))
  roles <- reifyRoles n
  let arity = length kinds
      -- GHC includes invisible kind parameters before the visible ones.
      visible = drop (length roles - arity) roles
      role PhantomR = T.PhantomRole
      role NominalR = T.Nominal
      role RepresentationalR = T.Representational
      role InferR = T.Nominal
      restrict PhantomR _ = V.Phantom
      restrict NominalR _ = V.Invariant
      restrict RepresentationalR v = v
      restrict InferR _ = V.Invariant
      variable (PlainTV a _) = a
      variable (KindedTV a _ _) = a
      analyse bs ts =
        [foldr (V.\/) V.Phantom (map (field env (variable b)) ts) | b <- bs]
  unless (length visible == arity) (fail ("wrong role count for " ++ label))
  paths <- case source of
    Visible -> reify n >>= \info -> case info of
      TyConI (DataD [] _ bs _ cs _) -> analyse bs . concat <$> traverse fields cs
      TyConI (NewtypeD [] _ bs _ c _) -> analyse bs <$> fields c
      TyConI (TySynD _ bs t) -> pure (analyse bs [t])
      _ -> fail ("expected a visible data, newtype or synonym definition for " ++ label)
    Family -> do
      FamilyI _ _ <- reify n
      unless (all (== NominalR) visible) (fail ("non-nominal family " ++ label))
      pure (replicate arity V.Invariant)
    Abstract variance witnesses -> do
      checkAbstract n
      unless (kinds == [T.Type]) (fail ("expected an abstract unary constructor " ++ label))
      let directions = map fst witnesses
          admitted = filter (V.index variance) [V.Positive,V.Negative]
      unless (sort directions == admitted) $
        fail ("expected one instance per direction for " ++ label ++ ": " ++ show admitted)
      when (map role visible /= [T.Representational]) $
        fail ("role already determines transport for " ++ label)
      forM_ witnesses $ \(p,cls) -> do
        let required = case p of V.Positive -> ''Functor; V.Negative -> ''Contravariant
        unless (cls == required) (fail ("wrong mapping class for " ++ label))
        exists <- isInstance cls [ConT n]
        unless exists (fail ("missing " ++ show cls ++ " instance for " ++ label))
      pure [variance]
  unless (length paths == arity) (fail ("wrong parameter count for " ++ label))
  let vs = zipWith restrict visible paths
      k = foldr (uncurry T.Arrow) T.Type (zip vs kinds)
  pure (T.Constructor (Text.pack label) k (map role visible),vs)

-- Recursive occurrences start with no requirements. Repeated joins
-- descend the finite lattice of available actions to its fixed point.
table :: [Spec] -> Q Exp
table specs = do
  let names = [n | Spec _ n _ _ <- specs]
      labels = [s | Spec s _ _ _ <- specs]
      initial = Map.fromList [(n,replicate (length ks) V.Phantom) | Spec _ n ks _ <- specs]
      solve env = do
        rows <- traverse (derive env) specs
        let next = Map.fromList (zip names (map snd rows))
        if next == env then pure (map fst rows) else solve next
  unless (nub names == names && nub labels == labels) (fail "duplicate constructor")
  result <- solve initial
  listE (map emit result)
  where
    emit (T.Constructor label k rs) =
      [| T.Constructor (Text.pack $(litE (stringL (Text.unpack label))))
           $(emitKind k) $(listE (map emitRole rs)) |]
    emitKind T.Type = [| T.Type |]
    emitKind (T.Arrow (V.VarianceF p q) a b) =
      [| T.Arrow (V.VarianceF p q) $(emitKind a) $(emitKind b) |]
    emitRole T.Nominal = [| T.Nominal |]
    emitRole T.Representational = [| T.Representational |]
    emitRole T.PhantomRole = [| T.PhantomRole |]
