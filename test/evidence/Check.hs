{-# LANGUAGE TemplateHaskell #-}

module Check (checkProvisions) where

import Control.Monad (forM_, unless, when)
import Data.List (intersect, nub)
import qualified Data.Map.Strict as Map
import qualified Data.Text as Text
import Data.Void (Void)
import qualified Functorium as C
import Functorium.Evidence
import Functorium.Normal (normalise)
import Functorium.Operations (Operation (..), Orientation (..), Side (..), binaryOperations, operationTerm, unitTerm)
import qualified Functorium.Term as T
import Language.Haskell.TH

-- Run after the witness declaration group, so reify sees GHC's checked types.
checkProvisions :: Q [Dec]
checkProvisions = do
  unique "witness" [w | Provision _ _ w <- provisions]
  unique "provision" [(cls,t) | Provision cls t _ <- provisions]
  forM_ provisions $ \p@(Provision cls t (WitnessName label)) -> do
    inherited <- check p
    unless (null inherited) $ reportError $
      Text.unpack label ++ " (" ++ show cls ++ ") at " ++ Text.unpack (T.renderTerm t)
      ++ " is already provided by " ++ show inherited

  -- Each change isolates one mismatch while leaving a real witness in scope.
  let pair = operationTerm (Operation (Side Id T.Product) (Side Id T.Product))
      choice = operationTerm (Operation (Side Id T.Sum) (Side Id T.Product))
      zero = unitTerm (Operation (Side Id T.Sum) (Side Id T.Product))
      consumer = operationTerm (Operation (Side Dual T.Product) (Side Id T.Product))
      candidate cls t w = Provision cls t (WitnessName (Text.pack w))
  forM_ [ candidate C.KeyZip pair "Data.Zip.zip"
        , candidate C.Zip choice "Data.Zip.zip"
        , candidate C.Applicative zero "Control.Applicative.pure"
        , candidate C.Apply choice "zip'Apply"
        , candidate C.Apply consumer "zip'Apply"
        , candidate C.Apply pair "missingWitness" ] $ \bad -> do
    accepted <- recover (pure False) (check bad >> pure True)
    when accepted (fail ("accepted invalid evidence " ++ show bad))

  -- The corresponding class methods are retained. Local aliases must
  -- pass the type check and still expose the direct or transitive provider.
  forM_ [ (candidate C.MonadPlus zero "derivedZero", C.Alternative)
        , (candidate C.MonadZip pair "derivedZip", C.Applicative) ] $ \(p,parent) -> do
    inherited <- check p
    unless (inherited == [parent]) (fail ("expected " ++ show parent ++ " to supply " ++ show p))
  pure []
  where
    unique what xs = unless (nub xs == xs) (fail ("duplicate " ++ what))

-- Check the witness first, then report any superclasses that make a
-- local derivation redundant. Declared methods always stand on their own.
check :: Provision -> Q [C.ClassId]
check (Provision cls expected (WitnessName label)) = do
  let witness = Text.unpack label
      reject msg = fail (witness ++ " (" ++ show cls ++ "): " ++ msg)
  here <- loc_module <$> location
  owner <- className cls
  name <- lookupValueName witness >>= maybe (reject "missing witness") pure
  info <- reify name
  (ty,unit,inherited) <- case info of
    ClassOpI _ t c | c == owner -> pure (t, innerUnit expected, [])
                   | otherwise -> reject ("method belongs to " ++ show c)
    VarI _ t _ | nameModule name == Just here ->
      pure (t, Nothing, ancestors cls `intersect` providers expected)
    _ -> reject "expected a class method or a local definition"
  v <- variance cls
  actual <- signature owner v unit ty
  unless (T.kindOf [] actual == Right T.Type && T.kindOf [] expected == Right T.Type &&
          normalise actual == normalise expected) $
    reject ("expected " ++ Text.unpack (T.renderTerm expected) ++ ", got " ++ pprint ty)
  pure inherited

-- Instantiate a declared unit method at the unit inside f. The exact
-- closed term determines the cell before we compare normal forms.
innerUnit :: T.Term -> Maybe T.Tensor
innerUnit t = lookup t [(unitTerm op,x) | op@(Operation (Side _ x) _) <- binaryOperations]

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

-- Follow only declared constraints, including through classes which
-- have no provision of their own at this cell.
ancestors :: C.ClassId -> [C.ClassId]
ancestors cls = nub [a | c <- C.superclasses C.catalogue cls, a <- c : ancestors c]

-- Haskell kinds omit variance. Recover it from the class's mapping
-- superclasses independently of the cell we are checking.
variance :: C.ClassId -> Q T.Variance
variance cls = case (has C.Functor, has C.Contravariant) of
  (True,False) -> pure T.Covariant
  (False,True) -> pure T.Contravariant
  _ -> fail ("ambiguous or missing mapping for " ++ show cls)
  where
    has target = target `elem` (cls : ancestors cls)

signature :: Name -> T.Variance -> Maybe T.Tensor -> Type -> Q T.Term
signature expected v unit ty =
  case ty of
    ForallT bs [constraint] body
      | Just (actual,f,indices) <- provider constraint, actual == expected -> do
          -- Keep GHC's variable identities even if printed names coincide.
          let (locals,result) = methodBinders body
              vars = map binderName bs ++ locals
              -- Only the method's own element variable can be specialised.
              inst = case (unit, filter (`notElem` (f:indices)) vars) of
                (Just x,[a]) -> [(a,T.Former (T.Unit x))]
                _ -> []
              names = zip [n | n <- vars, n `notElem` map fst inst] (map T.singletonName ['a'..])
              heads = inst ++ [(n,T.Var x) | (n,x) <- names]
              kind n = if n == f then T.Arrow v T.Type T.Type else T.Type
          T.Quant T.Universal [T.Binder x (kind n) | (n,x) <- names] <$> term heads result
    _ -> fail ("expected a single " ++ show expected ++ " constraint, got " ++ pprint ty)
  where
    -- ClassOpI can quantify method variables after the class constraint.
    methodBinders (ForallT bs [] t) =
      let (ns,body) = methodBinders t in (map binderName bs ++ ns,body)
    methodBinders t = ([],t)
    binderName (PlainTV n _) = n
    binderName (KindedTV n _ _) = n
    provider (AppT (ConT c) (VarT f)) = Just (c,f,[])
    -- For indexed classes the index is determined by f and absent from
    -- the body. Normalisation removes its vacuous quantifier.
    provider (AppT (AppT (ConT c) (VarT i)) (VarT f)) = Just (c,f,[i])
    provider _ = Nothing

term :: [(Name,T.Head)] -> Type -> Q T.Term
term names = go
  where
    go (VarT n) = variable n []
    go (AppT (VarT n) a) = go a >>= \x -> variable n [x]
    go (AppT (AppT ArrowT x) y) = T.fun <$> go x <*> go y
    go (AppT (AppT (TupleT 2) x) y) = T.tensor T.Product <$> go x <*> go y
    go (AppT (AppT (ConT c) x) y) | c == ''Either = T.tensor T.Sum <$> go x <*> go y
    go (TupleT 0) = pure (T.unit T.Product)
    go (ConT c) | c == ''Void = pure (T.unit T.Sum)
    go (SigT t _) = go t
    go (ParensT t) = go t
    go t = fail ("unsupported witness type " ++ pprint t)
    variable n args = case lookup n names of
      Just h -> pure (T.App h args)
      Nothing -> fail ("unbound witness variable " ++ show n)
