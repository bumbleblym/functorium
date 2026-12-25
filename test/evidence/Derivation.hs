{-# LANGUAGE TemplateHaskell #-}

module Derivation (derivations, DerivationCheck (..), checkDerivation) where

import Data.Distributive (distribute)
import Data.Functor.Const (Const (..))
import qualified Data.Functor.Rep as Rep
import Data.List (delete, intersect)
import qualified Data.Map.Strict as Map
import Data.These (These (..))
import Data.Void (absurd)
import qualified Functorium as C
import qualified Functorium.Constructions as Examples
import Functorium.Witnesses (witnesses)
import Functorium.Evidence (Provision (..))
import Language.Haskell.TH
import Language.Haskell.TH.Syntax (getQ, putQ)
import Methods (ancestors, className)

-- Reification gives us GHC's checked type but no function body. Retain
-- the very declarations we emit, then inspect them at the witness splice.
newtype Definitions = Definitions [Dec]

derivations :: Q [Dec] -> Q [Dec]
derivations quoted = do
  ds <- (++) <$> witnesses <*> quoted
  putQ (Definitions ds)
  pure ds

-- Return named violations so that tests can distinguish a failed premise
-- from an unrelated failure to resolve or type-check a witness.
-- Parametricity motivates uniform use of the declared evidence (Wadler
-- §3.4). See ARCHITECTURE.md, Derived provisions, for our two criteria.
data DerivationCheck = NoChosenValues | Minimality deriving (Eq, Ord, Show)

checkDerivation :: [Provision] -> Provision -> Name -> Q [(DerivationCheck,String)]
checkDerivation catalogue p@(Provision cls _ _) witness = do
  problems <- noChosenValues cls witness
  pure ([(NoChosenValues,reason) | reason <- problems] ++
        [(Minimality,"already provided by " ++ show owner) | owner <- minimality catalogue p])

-- Exclude only the candidate itself. A different local witness, a method
-- of the same class or an inherited provider can make it redundant. Use
-- the exact closed term because different cells can share a normal form.
minimality :: [Provision] -> Provision -> [C.ClassId]
minimality catalogue p@(Provision cls t _) =
  (cls : ancestors cls) `intersect` [c | Provision c u _ <- delete p catalogue, u == t]

-- Inspect the quoted body independently of the catalogue of other providers.
noChosenValues :: C.ClassId -> Name -> Q [String]
noChosenValues cls witness = do
  Just (Definitions ds) <- getQ
  -- The declaration group has been renamed by GHC. Only local, top-level
  -- definitions reach here, so the binding is unique within this module.
  let bodies = [(n,ps,e) | FunD n [Clause ps (NormalB e) []] <- ds]
            ++ [(n,[],e) | ValD (VarP n) (NormalB e) [] <- ds]
  case [(ps,e) | (n,ps,e) <- bodies, nameBase n == nameBase witness] of
    [(ps,e)] | Just args <- traverse argument ps -> do
      owner <- className cls
      parents <- traverse className (ancestors cls)
      VarI _ ty _ <- reify witness
      let (_,cs,body) = signature ty
      case [n | AppT (ConT c) (VarT n) <- cs, c == owner] of
        [own] -> do
          (uses,equations) <- visit (owner:parents) [] (rigid body) (foldr (LamE . pure . VarP) e args)
          pure $ case solve Map.empty equations of
            Left why -> [why]
            Right env -> concatMap (checkUse (owner:parents) (ConT own) (rigid body) env) uses
        _ -> pure ["expected one unary witness parameter"]
    _ -> pure ["expected one quoted definition with variable arguments and no local bindings"]
  where
    argument (VarP n) = Just n
    argument _ = Nothing
    rigid t = replace ConT t

-- GHC has already checked the definition. Recover each occurrence's
-- instantiation in the admitted first-order fragment. Witness variables
-- are rigid, while each use of a polymorphic name gets fresh variables.
-- Never assume the desired dictionary when solving for its argument.
data Use = Rejected String | Dictionary Name Name Type
type Equations = [(Type,Type)]

signature :: Type -> ([Name],Cxt,Type)
signature (ForallT bs cs t) = (map variable bs ++ ns,cs ++ ds,body)
  where
    (ns,ds,body) = signature t
    variable (PlainTV n _) = n
    variable (KindedTV n _ _) = n
signature t = ([],[],t)

replace :: (Name -> Type) -> Type -> Type
replace f (VarT n) = f n
replace f (AppT (AppT (AppT MulArrowT _) a) b) = replace f (arrow a b)
replace f (AppT a b) = AppT (replace f a) (replace f b)
replace f (SigT t _) = replace f t
replace f (ParensT t) = replace f t
replace _ t = t

arrow :: Type -> Type -> Type
arrow x = AppT (AppT ArrowT x)

type Env = Map.Map Name Type

apply :: Env -> Type -> Type
apply env = replace (\n -> maybe (VarT n) (apply env) (Map.lookup n env))

solve :: Env -> Equations -> Either String Env
solve env [] = Right env
solve env ((x,y):rest) = case (apply env x,apply env y) of
  (a,b) | a == b -> solve env rest
  (VarT n,t) | not (occurs n t) -> solve (Map.insert n t env) rest
  (t,VarT n) | not (occurs n t) -> solve (Map.insert n t env) rest
  (AppT f a, AppT g b) -> solve env ((f,g):(a,b):rest)
  (a,b) -> Left ("cannot establish method parameter at " ++ pprint a ++ " and " ++ pprint b)
  where
    occurs n (AppT a b) = occurs n a || occurs n b
    occurs n t = VarT n == t

-- Check the solved argument of every predicate, including those on
-- method-local variables. An eligible class alone cannot license Maybe.
checkUse :: [Name] -> Type -> Type -> Env -> Use -> [String]
checkUse _ _ _ _ (Rejected why) = [why]
checkUse owners own body env (Dictionary ref cls arg)
  | cls `notElem` owners = ["unapproved constraint " ++ constraint ++ " on " ++ show ref]
  | actual == own = []
  | ref == 'distribute, cls == ''Functor, structuralSlot own body actual = []
  | otherwise = ["use of " ++ show ref ++ " via " ++ constraint ++ " needs the witness parameter"]
  where
    actual = apply env arg
    constraint = nameBase cls ++ " " ++ pprint actual

-- The two structural uses of distribute get their local functor from
-- the witness parameter. Reader carries its domain unchanged through
-- strength. Const carries the supplied unit through the unit map.
structuralSlot :: Type -> Type -> Type -> Bool
structuralSlot f (AppT (AppT ArrowT input) (AppT g out)) slot
  | f == g = case slot of
      AppT ArrowT c | AppT (AppT ArrowT d) a <- out ->
        c == d && input == arrow c (AppT f a)
      AppT (ConT k) u | k == ''Const ->
        u == TupleT 0 && input == u && out == u
      _ -> False
structuralSlot _ _ _ = False

visit :: [Name] -> [(Name,Type)] -> Type -> Exp -> Q ([Use],Equations)
visit owners args target = go
  where
    fresh = VarT <$> newName "slot"
    reject why = pure ([Rejected why],[])
    use ref method ty = do
      let (ns,cs,body) = signature ty
      xs <- traverse (const fresh) ns
      let instantiate = replace (\n -> maybe (ConT n) id (lookup n (zip ns xs)))
          -- A class method can require further dictionaries. Freshen
          -- them with the very same variables as this occurrence's body.
          require (AppT (ConT cls) arg) = Dictionary ref cls (instantiate arg)
          require constraint = Rejected ("unapproved constraint " ++ pprint constraint ++ " on " ++ show ref)
          uses = case method of
            Just owner | length (filter (owns owner) cs) /= 1 ->
              [Rejected ("expected one owner for " ++ show ref)]
            _ -> map require cs
      pure (uses,[(target,instantiate body)])
    owns owner (AppT (ConT c) _) = c == owner
    owns _ _ = False
    go (AppE f x) = do
      a <- fresh
      (<>) <$> visit owners args (arrow a target) f <*> visit owners args a x
    go (LamE (VarP n:ps) body) = do
      a <- fresh
      b <- fresh
      (uses,eqs) <- visit owners ((n,a):args) b (if null ps then body else LamE ps body)
      pure (uses,(target,arrow a b):eqs)
    go (InfixE (Just x) op (Just y)) = go (AppE (AppE op x) y)
    go (ParensE x) = go x
    go (TupE [Just x,Just y]) = go (AppE (AppE (ConE '(,)) x) y)
    go (TupE [Nothing,Nothing]) = go (ConE '(,))
    go (ConE n) | n `elem` ['(,), 'Const, 'Just, 'Nothing, 'This, 'That, 'Left, 'Right] = do
      DataConI _ ty _ <- reify n
      use n Nothing ty
    go (VarE n) | Just ty <- lookup n args = pure ([],[(target,ty)])
    go (VarE n) = do
      info <- reify n
      case info of
        ClassOpI _ ty owner | owner `elem` owners -> use n (Just owner) ty
        VarI _ ty@(ForallT (_:_) _ _) _ | n `elem` fixed -> use n Nothing ty
        _ -> reject ("unapproved reference " ++ show n)
    go e = reject ("expected structural construction, got " ++ pprint e)

-- Trust these polymorphic combinators by resolved identity. Polymorphism
-- alone would admit undefined, or a helper that hides an arbitrary choice.
fixed :: [Name]
fixed = [ '($), '(<$>), 'either, 'const, 'absurd, 'getConst, 'Rep.liftR2
        , 'Examples.unapply, 'Examples.undecide, 'Examples.sumAlt, 'Examples.sumDivise ]
