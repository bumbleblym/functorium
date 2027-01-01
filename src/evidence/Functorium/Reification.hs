{-# LANGUAGE TemplateHaskell #-}

-- | Project reified method types and independently typed witnesses into
-- signatures for the same search. The declaration splice owns discovery.
module Functorium.Reification
  ( Method, methodSignatures, methodReadings, className, qualifiedSignature, signature, fromTH, term, inClosure, validClosure, publicHome, valueHome, exposedClass, WrappedFunctor, StoreT ) where

import Control.Comonad.Trans.Store (StoreT)
import Data.Functor.Invariant (WrappedFunctor)
import Control.Monad (forM, unless)
import Functorium.Constructors (byGHC)
import qualified Functorium.Declarations as D
import qualified Functorium.Identifiers as C
import Functorium.ClassNames (exposedClass)
import Functorium.Reify (binder, inClosure, validClosure, publicHome, valueHome, predicate, readType, split, reifyTy, variable, variables, names)
import qualified Functorium.Ty as T
import qualified Functorium.Variance as V
import Language.Haskell.TH

type Method = (C.ClassId, Name)

classes :: [(Name,C.ClassId)]
classes = [(D.classNameGHC d,D.classId d) | d <- D.declarations]

-- | The declaration side of the reading. No list or Maybe expansion,
-- owner specialisation or reduction takes place here.
fromTH :: Type -> Either String T.Ty
fromTH = readType (classes ++ D.externalClasses) byGHC []

-- Quoted instance arguments share the very same scope and constructor
-- identities as the heads collected from GHC.
term :: [Type] -> Either String [T.Ty]
term args = traverse (reifyTy byGHC False (names [] (concatMap variables args))) args

className :: C.ClassId -> Q Name
className = pure . D.classNameGHC . D.declaration

methodSignatures :: Q [(T.Ty,Method)]
methodSignatures = map (\(t,m,_) -> (t,m)) <$> methodReadings

-- Keep the actual owner arguments until the slice coordinates are chosen.
-- After removing the owner predicate, binder order cannot identify them.
methodReadings :: Q [(T.Ty,Method,[T.Ty])]
methodReadings = fmap concat $ forM D.declarations $ \d -> do
  let cls = D.classId d
  either (fail . ((show cls ++ ": ") ++) . show) pure (D.checkDeclaration d)
  forM (D.methods d) $ \(D.MethodDecl name _) -> do
    ClassOpI method full owner <- reify name
    unless (owner == D.classNameGHC d) (fail ("wrong owner for " ++ show name))
    (projected,args) <- signature cls owner full
    case T.inferKindWith (Just D.classKinds) [] projected of
      Right T.Type -> pure (projected,(cls,method),args)
      err -> fail (show name ++ " has an invalid projection " ++ show err)

-- Compare under the declaring class and keep all residual requirements.
signature :: C.ClassId -> Name -> Type -> Q (T.Ty,[T.Ty])
signature cls owner ty = do
  T.Quant q bs (T.Class _ args : cs) t <- qualifiedSignature cls owner ty
  pure (T.Quant q bs cs t,args)

qualifiedSignature :: C.ClassId -> Name -> Type -> Q T.Ty
qualifiedSignature cls owner ty = do
  let (bs,cs,result) = split ty
      isOwner t = fst (unwind t) == ConT owner
      decl = D.declaration cls
  case [args | c <- cs, isOwner c, let (_,args) = unwind c] of
    [args] -> do
      let params = [(n,p) | (VarT n,p) <- zip args (D.parameters decl)]
      unless (length params == length (D.parameters decl)) (fail ("invalid owner " ++ pprint ty))
      -- Each bare constructor can be licensed by several dictionaries.
      -- Never transfer a direction through an application such as C (g a).
      let directional n (T.Arrow _ T.Type T.Type) = T.Arrow actions T.Type T.Type
            where
              actions = foldr (V./\) V.Invariant
                [ v | constraint <- cs, (ConT c,xs) <- [unwind constraint]
                , Just identity <- [lookup c classes], let d = D.declaration identity
                , (VarT x,p) <- zip xs (D.parameters d), x == n
                , T.Arrow v T.Type T.Type <- [D.parameterKind d p] ]
          directional _ k = k
      bindings <- forM (zip bs ['a'..]) $ \(tv,letter) -> do
        let n = variable tv
            x = T.singletonName letter
        T.Binder _ k <- binder tv
        case lookup n params of
          -- The instance fixes a Type index such as i in RepeatWithIndex i f.
          Just (T.Binder param T.Type) ->
            pure ((n,T.ClassParameter (D.className cls) param),[])
          _ -> pure ((n,T.Var x),[T.Binder x (directional n k)])
      let scope = map fst bindings
      ownerArgs <- either fail pure $ traverse (reifyTy byGHC False scope) args
      let declared = T.Class (D.className cls) ownerArgs
      extra <- either fail pure $ traverse (predicate (classes ++ D.externalClasses) byGHC scope) (filter (not . isOwner) cs)
      either fail pure $ T.Quant T.Universal (concatMap snd bindings) (declared:extra) <$> reifyTy byGHC True scope result
    _ -> fail ("expected a single " ++ show owner ++ " constraint, got " ++ pprint ty)

unwind :: Type -> (Type,[Type])
unwind = go []
  where
    go xs (AppT f t) = go (t:xs) f
    go xs (SigT t _) = go xs t
    go xs (ParensT t) = go xs t
    go xs t = (t,xs)
