{-# LANGUAGE OverloadedStrings #-}
-- | Type-check the syntax before compiling a witness. Free type variables
-- are rigid. Each use of a polymorphic value gets fresh unknowns. GHC
-- separately discharges the qualified constraints and checks skolem escape.
module Functorium.Law.Typing (Binding(..), checkLaw, checkTerm) where

import Control.Monad (ap, foldM)
import Data.Foldable (toList)
import qualified Data.Map.Strict as M
import Data.Text (Text)
import qualified Data.Text as T
import Functorium.Law.Syntax
import Functorium.Ty

-- A reference to a local definition retains its lexical environment.
data Binding = Signature Ty | Definition Text deriving (Show,Eq)

data U = Meta Int | Rigid Head | Apply U U deriving (Eq,Show)
type Subst = M.Map Int U
newtype Check a = Check { run :: Int -> Either Text (a,Int) }
instance Functor Check where fmap f x = pure f <*> x
instance Applicative Check where
  pure a = Check (\s -> Right (a,s))
  (<*>) = ap
instance Monad Check where
  m >>= k = Check $ \s -> do (a,t) <- run m s; run (k a) t

bad :: Text -> Check a
bad msg = Check (const (Left msg))

fresh :: Check U
fresh = Check (\i -> Right (Meta i,i+1))

arrow :: U -> U -> U
arrow a = Apply (Apply (Rigid (Former Fun)) a)

instantiate :: Ty -> Check U
instantiate = go M.empty
  where
    go env (App h xs) = do
      let f = case h of
            Var v -> M.findWithDefault (Rigid h) v env
            _ -> Rigid h
      foldl Apply f <$> traverse (go env) xs
    go env (Quant Universal bs _ body) = do
      vs <- traverse (const fresh) bs
      go (M.union (M.fromList (zip [n | Binder n _ <- bs] vs)) env) body
    go _ _ = bad "Expected a source signature"

unify :: Subst -> U -> U -> Check Subst
unify s u v = case (walk u,walk v) of
  (a,b) | a==b -> pure s
  (Meta i,b) -> assign i b
  (a,Meta i) -> assign i a
  (Apply f x,Apply g y) -> unify s f g >>= \t -> unify t x y
  (a,b) -> bad ("Cannot unify " <> describe a <> " with " <> describe b)
  where
    describe (Rigid h) = renderTy (App h [])
    describe (Apply f x) = "(" <> describe f <> " " <> describe x <> ")"
    describe (Meta i) = "?" <> T.pack (show i)
    walk a@(Meta i) = maybe a walk (M.lookup i s)
    walk a = a
    assign i a | occurs i a = bad "Infinite type in application"
               | otherwise = pure (M.insert i a s)
    occurs i x = case walk x of
      Meta j -> i==j
      Apply f y -> occurs i f || occurs i y
      _ -> False


-- Collect equalities and solve them together. Lambda binders are
-- monomorphic, while non-recursive definitions may be instantiated afresh.
type Equations = [(U,U)]
data Local = ParameterTy (Check U) | Body Scope (Term Binding)
type Scope = M.Map Text Local

infer :: Scope -> Term Binding -> Check (U,Equations)
infer env expression = case expression of
  Variable v -> lookupLocal v
  Natural _ -> mono fresh
  Ref (Definition v) -> lookupLocal v
  Ref (Signature t) -> mono (instantiate t)
  f :@ x -> do
    (tf,fs) <- infer env f
    (tx,xs) <- infer env x
    r <- fresh
    pure (r,(tf,arrow tx r):fs++xs)
  Lambda ps body -> do
    args <- traverse (const fresh) (toList ps)
    (inner,eqs) <- foldM bind (env,[]) (zip (toList ps) args)
    (result,more) <- infer inner body
    pure (foldr arrow result args,eqs++more)
  where
    mono m = do t <- m; pure (t,[])
    lookupLocal v = case M.lookup v env of
      Just (ParameterTy t) -> mono t
      Just (Body scope t) -> infer scope t
      Nothing -> bad ("Unbound variable " <> v)
    bind (scope,es) (Parameter v,t) = pure (M.insert v (ParameterTy (pure t)) scope,es)
    bind state (Lazy p,t) = bind state (p,t)
    bind state (Wildcard,_) = pure state
    bind (scope,es) (Match (Signature ctor) ps,t) = do
      xs <- traverse (const fresh) ps
      c <- instantiate ctor
      foldM bind (scope,(c,foldr arrow t xs):es) (zip ps xs)
    bind _ _ = bad "A pattern needs a constructor signature"

solve :: Check Equations -> Either Text ()
solve action = fmap (const ()) (run (action >>= foldM (uncurry . unify) M.empty) 0)

checkTerm :: M.Map Text Ty -> Term Binding -> Ty -> Either Text ()
checkTerm environment t goal = solve $ do
  (a,cs) <- infer (M.map (ParameterTy . instantiate) environment) t
  b <- instantiate (case goal of Quant Universal _ _ body -> body; _ -> goal)
  pure ((a,b):cs)

-- The outer quantifiers are rigid. Consume the value binders in the
-- declared order and check each conclusion independently at the result.
checkLaw :: Ty -> LawF Binding -> Either Text ()
checkLaw signature (Law label ps conclusion) =
  either (Left . ((label <> ": ") <>)) Right $ solve $ do
    (scope,result,eqs) <- foldM premise (M.empty,body,[]) ps
    goal <- instantiate result
    sides <- traverse (infer scope) (toList conclusion)
    pure (eqs ++ concat [(t,goal):cs | (t,cs) <- sides])
  where
    body = case signature of Quant Universal _ _ t -> t; t -> t
    add (scope,App (Former Fun) [arg,r],cs) v = pure (M.insert v (ParameterTy (instantiate arg)) scope,r,cs)
    add _ _ = bad "Too many value binders"
    premise state (ForAll vs) = foldM add state vs
    premise (scope,r,cs) (Define v t) = do
      (_,more) <- infer scope t
      pure (M.insert v (Body scope t) scope,r,more++cs)
    premise (scope,r,cs) p = do
      more <- case p of
        Assuming a b -> do
          (x,xs) <- infer scope a
          (y,ys) <- infer scope b
          pure ((x,y):xs++ys)
        Strict t -> snd <$> infer scope t
        Transformation _ t -> snd <$> infer scope t
      pure (scope,r,more++cs)
