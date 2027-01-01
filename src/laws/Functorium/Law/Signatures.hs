{-# LANGUAGE TemplateHaskell, OverloadedStrings #-}
-- | The type environment for the core checker. Only this adapter needs
-- to know how GHC spells a type or where a method was declared.
module Functorium.Law.Signatures (signatureTy, equalities, methodTy, globalTy, presentedTy) where

import qualified Data.Map.Strict as M
import Data.Text (Text)
import qualified Data.Text as Text
import Data.Void (Void)
import qualified Functorium.Constructors as C
import qualified Functorium.Declarations as D
import Functorium.Identifiers (ClassId)
import Functorium.Ty hiding (ClassId)
import qualified Language.Haskell.TH as H

variable :: H.TyVarBndr a -> H.Name
variable (H.PlainTV n _) = n
variable (H.KindedTV n _ _) = n

-- Keep GHC uniques on local names, including shadowed rank-two binders.
local :: H.Name -> Name
local = maybe (error "Empty type variable") id . mkName . ("$" <>) . Text.pack . show

-- GHC checks the predicates and kinds on the original declaration. The
-- value-type pass works on its universal skeleton, expanding type aliases.
signatureTy :: H.Type -> H.Q Ty
signatureTy = go M.empty []
  where
    go env args t = case t of
      H.ForallT bs _ body -> quantifyTy Universal [Binder (local (variable b)) Type | b <- bs] <$> go env args body
      H.AppT H.MulArrowT _ -> go env args H.ArrowT
      H.AppT f x -> do a <- go env [] x; go env (a:args) f
      H.SigT u _ -> go env args u
      H.ParensT u -> go env args u
      H.VarT n -> pure (apply (M.findWithDefault (App (Var (local n)) []) n env) args)
      H.MulArrowT -> pure (App (Former Fun) (drop 1 args))
      H.ArrowT -> pure (App (Former Fun) args)
      H.TupleT 2 -> pure (App (Former (Tensor Product)) args)
      H.TupleT 0 -> pure (App (Former (Unit Product)) args)
      H.ListT -> go env args (H.ConT ''[])
      H.ConT n | n == ''(->) -> go env args H.ArrowT
               | n == ''(,) -> go env args (H.TupleT 2)
               | n == ''() -> go env args (H.TupleT 0)
               | n == ''Either -> pure (App (Former (Tensor Sum)) args)
               | n == ''Void -> pure (App (Former (Unit Sum)) args)
               | Just c <- M.lookup n C.byGHC -> pure (App (Con c) args)
               | otherwise -> do
          info <- H.reify n
          case info of
            H.TyConI (H.TySynD _ bs rhs) | length args >= length bs ->
              go (M.union (M.fromList (zip (map variable bs) args)) env) (drop (length bs) args) rhs
            _ -> pure (App (Con (Constructor (Text.pack (show n)) Type [])) args)
      _ -> fail ("Unsupported law type " ++ H.pprint t)

apply :: Ty -> [Ty] -> Ty
apply (App h xs) args = App h (xs++args)
apply t [] = t
apply _ _ = error "Applied a polytype"

specialise :: M.Map Name Ty -> Ty -> Ty
specialise env = go
  where
    go (App (Var n) xs) | Just t <- M.lookup n env = apply t (map go xs)
    go (App h xs) = App h (map go xs)
    go (Quant q bs cs t) = let sub = specialise (foldr M.delete env [v | Binder v _ <- bs])
                            in Quant q bs (map (fmap sub) cs) (sub t)
    go (Fix k n t) = Fix k n (specialise (M.delete n env) t)

methodTy :: ClassId -> Text -> [H.Type] -> H.Q Ty
methodTy c label ts = do
  let d = D.declaration c
  args <- traverse signatureTy ts
  case [t | m@(D.MethodDecl _ t) <- D.methods d, D.methodLabel m == label] of
    [t] | length args == length (D.parameters d) ->
      pure (specialise (M.fromList (zip [x | Binder x _ <- D.parameters d] args)) t)
    _ -> fail ("Missing method type " ++ show (c,label))

globalTy :: H.Name -> [H.Type] -> H.Q Ty
globalTy n ts = do
  info <- H.reify n
  t <- case info of
    H.VarI _ ty _ -> pure ty
    H.ClassOpI _ ty _ -> pure ty
    H.DataConI _ ty _ -> pure ty
    _ -> fail ("Missing value type " ++ show n)
  args <- traverse signatureTy ts
  case t of
    H.ForallT bs cx body -> do
      let explicit b = case b of
            H.PlainTV _ s -> s == H.SpecifiedSpec
            H.KindedTV _ s _ -> s == H.SpecifiedSpec
          targets = map variable (filter explicit bs)
          env = M.fromList (zip (map local targets) args)
      specialise env <$> signatureTy (H.ForallT [b | b <- bs,M.notMember (local (variable b)) env] cx body)
    _ -> signatureTy t

presentedTy :: H.Type -> Text -> H.Q Ty
presentedTy f n = do
  h <- signatureTy f
  let wrap t = apply h [t]
      a = App (Var (singletonName 'a')) []
      b = App (Var (singletonName 'b')) []
      pair k = quantifyTy Universal [Binder (singletonName v) Type | v <- "ab"] $
        fun (wrap a) (fun (wrap b) (wrap (tensor k a b)))
  case n of
    "pair" -> pure (pair Product)
    "branch" -> pure (pair Sum)
    "unit" -> pure (wrap (unit Product))
    "none" -> pure (wrap (unit Sum))
    "join" -> pure (quantifyTy Universal [Binder (singletonName 'a') Type] (fun (wrap (wrap a)) (wrap a)))
    _ -> fail ("Unknown presentation type " ++ show n)

-- Substitute the variable equalities in a law's local context into
-- both the goal and the receiver arguments. No type-family reduction.
equalities :: H.Cxt -> H.Q (Ty -> Ty)
equalities predicates = do
  pairs <- traverse readPair [(a,b) | H.AppT (H.AppT h a) b <- predicates, equality h]
  pure (foldl extend id pairs)
  where
    equality H.EqualityT = True
    equality (H.ConT n) = H.nameBase n == "~"
    equality _ = False
    readPair (a,b) = (,) <$> signatureTy a <*> signatureTy b
    extend f (a,b) = case (f a,f b) of
      (App (Var n) [],t) -> specialise (M.singleton n t) . f
      (t,App (Var n) []) -> specialise (M.singleton n t) . f
      _ -> f
