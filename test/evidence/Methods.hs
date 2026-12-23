{-# LANGUAGE TemplateHaskell #-}

module Methods
  ( Method, Keys, keys, methodIndex, matchCells
  , className, ancestors, signature
  ) where

import Control.Monad (forM, unless)
import Data.List (nub)
import Data.Map.Strict (Map)
import qualified Data.Map.Strict as Map
import Data.Set (Set)
import qualified Data.Set as Set
import qualified Data.Text as Text
import Data.Void (Void)
import qualified Functorium as C
import Functorium.Normal (Normal, normalise, structuralKey)
import qualified Functorium.Term as T
import Language.Haskell.TH

type Method = (C.ClassId, Name)
type Keys = (Normal, Normal)
type Index = Map Keys (Set Method)

keys :: T.Term -> Keys
keys t = (structuralKey t, normalise t)

-- Match from each method to the entire cube. A per-cell fallback would
-- assign a structurally matched method to every Yoneda-equivalent cell.
matchCells :: [T.Term] -> Index -> C.ClassId -> Keys -> [T.Term]
matchCells cells index = classify
  where
    by key = Map.fromListWith (++) [(key t,[t]) | t <- cells]
    structural = by structuralKey
    full = by normalise
    direct k = Map.findWithDefault [] k structural
    -- When a mapping argument obscures the shape (as in unzipWith), only
    -- a unique structural match from the same class can resolve a tie.
    structuralProviders = Set.fromList
      [(c,t) | ((k,_),ms) <- Map.toList index, t <- direct k, (c,_) <- Set.toList ms]
    classify cls (k,y)
      | ts@(_:_) <- direct k = ts
      | [t] <- candidates = [t]
      | [t] <- filter (\cell -> Set.member (cls,cell) structuralProviders) candidates = [t]
      | otherwise = []
      where candidates = Map.findWithDefault [] y full

-- Enumerate the actual declarations, including methods omitted from a
-- class's introductory example. Never discard a failed reification.
methodIndex :: Q Index
methodIndex = do
  entries <- forM [c | C.Class c <- Map.keys (C.concepts C.catalogue)] $ \cls -> do
    owner <- className cls
    ClassI (ClassD _ _ _ _ ds) _ <- reify owner
    forM [n | SigD n _ <- ds] $ \name -> do
      ClassOpI method ty parent <- reify name
      unless (parent == owner) (fail ("unexpected owner of " ++ show name))
      t <- signature cls owner ty
      pure (keys t, Set.singleton (cls,method))
  pure (Map.fromListWith Set.union (concat entries))

-- Resolve the public module's export. Re-exports may have a different
-- defining module, and two distinct classes in the catalogue are named Zip.
className :: C.ClassId -> Q Name
className cls = do
  let key = C.Class cls
      short = Text.takeWhileEnd (/= '.') (C.conceptName key)
  case Map.lookup key (C.concepts C.catalogue) of
    Just (C.Typeclass _ m _) -> do
      let qualified = Text.unpack m ++ "." ++ Text.unpack short
      lookupTypeName qualified >>= maybe (fail ("cannot resolve " ++ qualified)) pure
    _ -> fail ("missing class " ++ show cls)

ancestors :: C.ClassId -> [C.ClassId]
ancestors cls = nub [a | c <- C.superclasses C.catalogue cls, a <- c : ancestors c]

-- Only a declared mapping capability justifies a Yoneda reduction.
variance :: C.ClassId -> T.Variance
variance cls = case (has C.Functor, has C.Contravariant) of
  (True,False) -> T.Covariant
  (False,True) -> T.Contravariant
  _ -> T.Invariant
  where has target = target `elem` (cls : ancestors cls)

-- Strip the owner's constraint. Keep other constraints as opaque dictionary
-- inputs. A class parameter such as the i in RepeatWithIndex i f is fixed
-- by the instance. Quantifying it as a free choice would turn irepeat into
-- a spurious zero by Yoneda.
signature :: C.ClassId -> Name -> Type -> Q T.Term
signature cls owner ty = case ty of
  ForallT bs [constraint] body
    | (ConT c,args) <- unwind constraint, c == owner -> do
        let (locals,context,result) = split body
            params = [n | VarT n <- args]
        bindings <- forM (zip (bs ++ locals) ['a'..]) $ \(tv,letter) -> do
          let (n,k) = case tv of
                PlainTV a _ -> (a,StarT)
                KindedTV a _ t -> (a,t)
              x = T.singletonName letter
              v = if n `elem` params then variance cls else T.Invariant
          kind <- toKind v k
          if kind == T.Type && n `elem` params
            then do
              fixed <- opaque (show owner ++ "." ++ [letter])
              pure ((n,fixed),[])
            else pure ((n,x),[T.Binder x kind])
        let convert = term (map fst bindings)
            binders = concatMap snd bindings
        inputs <- traverse convert context
        output <- convert result
        pure (T.Quant T.Universal binders (foldr T.fun output inputs))
  _ -> fail ("expected a single " ++ show owner ++ " constraint, got " ++ pprint ty)
  where
    split (ForallT bs cs t) = let (ns,ds,r) = split t in (bs ++ ns,cs ++ ds,r)
    split t = ([],[],t)
    toKind v (AppT (AppT ArrowT a) b) =
      T.Arrow v <$> toKind T.Invariant a <*> toKind v b
    toKind _ StarT = pure T.Type
    toKind _ (VarT _) = pure T.Type  -- object kind of a poly-kinded category
    toKind _ k = fail ("unsupported kind " ++ pprint k ++ " in " ++ pprint ty)

unwind :: Type -> (Type,[Type])
unwind = go []
  where
    go xs (AppT f t) = go (t:xs) f
    go xs (SigT t _) = go xs t
    go xs (ParensT t) = go xs t
    go xs t = (t,xs)

-- Rigid, qualified heads keep lists, type families and dictionary types
-- distinct from the cube's formers. Their arguments still normalise.
opaque :: String -> Q T.Name
opaque s = case T.mkName (Text.pack s) of
  Just n -> pure n
  Nothing -> fail "empty reified name"

term :: [(Name,T.Name)] -> Type -> Q T.Term
term names t = do
  let (h,args) = unwind t
  head' <- case h of
    VarT n -> maybe (fail ("unbound witness variable " ++ show n)) (pure . T.Var) (lookup n names)
    ArrowT -> pure (T.Former T.Fun)
    TupleT 2 -> pure (T.Former (T.Tensor T.Product))
    TupleT 0 -> pure (T.Former (T.Unit T.Product))
    ConT c | c == ''Either -> pure (T.Former (T.Tensor T.Sum))
           | c == ''Void -> pure (T.Former (T.Unit T.Sum))
           | otherwise -> T.Var <$> opaque (show c)
    ListT -> T.Var <$> opaque "[]"
    _ -> fail ("unsupported witness type " ++ pprint t)
  T.App head' <$> traverse (term names) args
