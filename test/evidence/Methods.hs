{-# LANGUAGE TemplateHaskell #-}

module Methods (Method, methodSignatures, className, ancestors, qualifiedSignature, signature) where

import Control.Monad (forM, unless)
import Data.List (nub)
import qualified Data.Map.Strict as Map
import qualified Data.Text as Text
import Data.Void (Void)
import qualified Functorium as C
import Functorium.Evidence (baseClass)
import qualified Functorium.Term as T
import Functorium.Variance (tabulate)
import Language.Haskell.TH

type Method = (C.ClassId, Name)

-- Enumerate the actual declarations, including methods omitted from a
-- class's introductory example. Never discard a failed reification.
methodSignatures :: Q [(T.Term,Method)]
methodSignatures = do
  entries <- forM [c | C.Class c <- Map.keys (C.concepts C.catalogue)] $ \cls -> do
    owner <- className cls
    ClassI (ClassD _ _ _ _ ds) _ <- reify owner
    forM [n | SigD n _ <- ds] $ \name -> do
      ClassOpI method ty parent <- reify name
      unless (parent == owner) (fail ("unexpected owner of " ++ show name))
      t <- signature cls owner ty
      pure (t,(cls,method))
  pure (concat entries)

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
variance cls = tabulate (has . baseClass)
  where has target = target `elem` (cls : ancestors cls)

-- Compare methods under their declaring class, already recorded by Method.
-- Project out exactly that predicate, keeping all residual requirements.
signature :: C.ClassId -> Name -> Type -> Q T.Term
signature cls owner ty = do
  T.Quant q bs (T.Class _ _ : cs) t <- qualifiedSignature cls owner ty
  pure (T.Quant q bs cs t)

-- Put the owner first. An index such as i in RepeatWithIndex i f is
-- fixed by the instance. A free choice of i would turn irepeat into a
-- spurious zero by Yoneda.
qualifiedSignature :: C.ClassId -> Name -> Type -> Q T.Term
qualifiedSignature cls owner ty = case ty of
  ForallT bs constraints body
    | ([args],extra) <- owners constraints -> do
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
        let convert = term True (map fst bindings)
            binders = concatMap snd bindings
            declared = foldl AppT (ConT owner) args
        predicates <- traverse (predicate (map fst bindings)) (declared : extra ++ context)
        output <- convert result
        pure (T.Quant T.Universal binders predicates output)
  _ -> fail ("expected a single " ++ show owner ++ " constraint, got " ++ pprint ty)
  where
    owners = foldr collect ([],[])
      where collect t (os,cs) = case unwind t of
              (ConT c,args) | c == owner -> (args:os,cs)
              _ -> (os,t:cs)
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

-- Preserve residual evidence. Reject compound class arguments explicitly
-- rather than losing their free variables in a printed name.
predicate :: [(Name,T.Name)] -> Type -> Q (T.Constraint T.Term)
predicate names t = case unwind t of
  (EqualityT,[x,y]) -> equal x y
  (ConT c,[x,y]) | nameBase c == "~" -> equal x y
  (ConT c,args) -> T.Class <$> opaque (show c) <*> traverse argument args
  _ -> fail ("unsupported predicate " ++ pprint t)
  where
    equal x y = T.Equal <$> term False names x <*> term False names y
    argument arg = case unwind arg of
      (VarT n,[]) | Just x <- lookup n names -> pure x
      (ConT n,[]) -> opaque (show n)
      _ -> fail ("expected a named argument in " ++ pprint t)

-- Rigid, qualified heads keep type families distinct from the cube's formers.
opaque :: String -> Q T.Name
opaque s = case T.mkName (Text.pack s) of
  Just n -> pure n
  Nothing -> fail "empty reified name"

-- Interpret the list and Maybe isomorphisms only in value signatures.
-- Under nominal equality these are the original named constructors.
term :: Bool -> [(Name,T.Name)] -> Type -> Q T.Term
term structural names t = do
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
  xs <- traverse (term structural names) args
  case (h,xs) of
    (ListT,[a]) | structural -> do
      -- Fresh with respect to the letter names assigned by signature.
      r <- opaque "$list"
      pure (T.Fix T.Least r (T.tensor T.Sum (T.unit T.Product)
                          (T.tensor T.Product a (T.App (T.Var r) []))))
    (ConT c,[a]) | structural, c == ''Maybe -> pure (T.tensor T.Sum (T.unit T.Product) a)
    _ -> pure (T.App head' xs)
