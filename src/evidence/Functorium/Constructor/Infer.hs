{-# LANGUAGE TemplateHaskell #-}

-- | Roles and field paths are read once per discovered head. Only the
-- finite variance calculation is iterated for recursive definitions.
module Functorium.Constructor.Infer (inferConstructors, kind, directionalClasses, witnesses) where

import Control.Monad (forM, unless)
import Data.List (nub)
import qualified Data.Map.Strict as Map
import qualified Data.Text as Text
import Functorium.Inventory
import qualified Functorium.Identifiers as C
import qualified Functorium.Term as T
import qualified Functorium.Variance as V
import Language.Haskell.TH

-- Type arguments in the catalogue specialise poly-kinded parameters to Type.
kind :: Applicative f => Type -> f T.Kind
kind (ForallT _ _ t) = kind t
kind (SigT t _) = kind t
kind (AppT (AppT ArrowT a) b) = T.Arrow V.Invariant <$> kind a <*> kind b
kind StarT = pure T.Type
kind (VarT _) = pure T.Type
-- Indices such as Nat and promoted lists in instance heads are rigid
-- atoms in this language. They never create a higher-order action.
kind _ = pure T.Type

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

fields :: Con -> ([Name],Maybe [Type])
fields (NormalC c xs) = ([c],Just (map snd xs))
fields (RecC c xs) = ([c],Just [t | (_,_,t) <- xs])
fields (InfixC x c y) = ([c],Just [snd x,snd y])
fields (ForallC _ _ c) = (fst (fields c),Nothing)
fields (GadtC cs _ _) = (cs,Nothing)
fields (RecGadtC cs _ _) = (cs,Nothing)

-- A visible constructor can be analysed even if no instance is in scope.
-- A reified interface alone can reveal the representation of an abstract
-- newtype, so also check access through the imports at the splice.
definition :: Name -> Q (Origin,Maybe ([Name],[Type]))
definition n = reify n >>= \info -> case info of
  TyConI (DataD _ _ bs _ cs _) -> inspect (map variable bs) cs
  TyConI (NewtypeD _ _ bs _ c _) -> inspect (map variable bs) [c]
  TyConI (TySynD _ bs t) -> pure (Fields,Just (map variable bs,[t]))
  FamilyI _ _ -> pure (Family,Nothing)
  _ -> pure (Abstract,Nothing)
  where
    variable (PlainTV a _) = a
    variable (KindedTV a _ _) = a
    inspect bs cs = do
      let (names,ts) = unzip (map fields cs)
      accessible <- traverse (\c -> (== Just c) <$> lookupValueName (nameBase c)) (concat names)
      pure $ if n == ''[] || and accessible then (Fields,(,) bs . concat <$> sequence ts) else (Abstract,Nothing)

directionalClasses :: [(C.ClassId,V.Polarity)]
directionalClasses = [(C.Functor,V.Positive),(C.Contravariant,V.Negative)]

-- Only a universally available instance can give an action on the
-- entire last parameter. A specialised or conditional instance remains
-- in the catalogue with its own prerequisites.
witnesses :: [ClassDecl] -> T.Constructor -> [(V.Polarity,InstanceDecl)]
witnesses ds = \ctor -> Map.findWithDefault [] ctor byHead
  where
    -- Build one lookup per reading. Preserve duplicate instances so
    -- the ambiguity check can reject them.
    byHead = Map.fromListWith (flip (++))
      [(c,[(direction,i)])
      | (cls,direction) <- directionalClasses
      , d <- ds, classId d == cls
      , i@(InstanceDecl [] owner [T.App (T.Con c) args]) <- instanceDecls d, owner == cls
      , let vars = [x | T.App (T.Var x) [] <- args]
      , length args + 1 == length (T.constructorRoles c), length (nub vars) == length args]

inferConstructors :: [(Name,Text.Text)] -> ([T.Constructor] -> Q [ClassDecl])
                  -> Q [(Name,T.Constructor,Origin)]
inferConstructors heads readClasses = do
  rows <- forM heads $ \(n,label) -> do
    k <- reifyType n >>= kind
    rs <- reifyRoles n
    let args = domains k
        visible = drop (length rs - length args) rs
        roles = take (length args) (map role visible ++ repeat T.Nominal)
    (source,def) <- definition n
    pure (n,T.Constructor label k roles,source,def)
  -- Read the instance heads against the kind skeleton first. This breaks
  -- the dependency of abstract actions on the kinds they will annotate.
  ds <- readClasses [c | (_,c,_,_) <- rows]
  let evidence = witnesses ds
      row (n,ctor,source,def) = do
        let rs = T.constructorRoles ctor
            arity = length rs
            dirs = [p | source == Abstract, (p,_) <- evidence ctor]
            actions env = case (source,def) of
              (Fields,Just (bs,ts)) | length bs == arity ->
                [foldr (V.\/) V.Phantom (map (field env b) ts) | b <- bs]
              (Abstract,_) | arity > 0 -> replicate (arity-1) V.Invariant ++ [V.tabulate (`elem` dirs)]
              _ -> replicate arity V.Invariant
        unless (nub dirs == dirs) (fail ("ambiguous directional instance for " ++ show n))
        pure (n,\env -> zipWith restrict rs (actions env))
  steps <- traverse row rows
  let initial = Map.fromList [(n,replicate (length (T.constructorRoles c)) V.Phantom) | (n,c,_,_) <- rows]
      solve env = let next = Map.fromList [(n,f env) | (n,f) <- steps]
                  in if next == env then env else solve next
      solved = solve initial
      annotate n c = c { T.constructorKind = foldr (uncurry T.Arrow) T.Type
                         (zip (solved Map.! n) (domains (T.constructorKind c))) }
  pure [(n,annotate n c,source) | (n,c,source,_) <- rows]
  where
    domains (T.Arrow _ a b) = a : domains b
    domains T.Type = []
    role PhantomR = T.PhantomRole
    role RepresentationalR = T.Representational
    role _ = T.Nominal
    restrict T.PhantomRole _ = V.Phantom
    restrict T.Nominal _ = V.Invariant
    restrict T.Representational v = v
