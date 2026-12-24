{-# LANGUAGE DataKinds #-}

-- | REDUCTION.md, Catalogue signatures. Check a whole batch before
-- exploring any root. A term can be well kinded and still fail here.
module Functorium.Normal.Grammar
  ( Boundary (..), SeedError (..), checkSeed, checkPair, checkSeeds, checkForm ) where

import Data.Bifunctor (first)
import Functorium.Normal.Structure
import Functorium.Term

-- | The first enclosing constructor that requires a universal-free type.
data Boundary = ArrowInput | ArrowResult | Application | Witness
              | Recursion FixedPoint | ConstraintOperand
  deriving (Eq, Show)

-- | Source positions are one-based. The form entry points have no source term.
data SeedError = OutsideGrammar Int Term Boundary | OutsideForm Closed Boundary
  deriving (Eq, Show)

type Judgment = Either Boundary ()

universal :: Maybe Boundary -> Judgment
universal = maybe (Right ()) Left

predicate :: (t -> Judgment) -> Constraint t -> Judgment
predicate _ (Class _ _) = Right ()
predicate check (Equal x y) = check x >> check y

-- Once the path leaves T, all descendants must belong to M.
below :: Maybe Boundary -> Boundary -> Maybe Boundary
below Nothing b = Just b
below m _ = m

source :: Maybe Boundary -> Term -> Judgment
source m (App (Former (Tensor _)) [x,y]) = source m x >> source m y
source m (App (Former Fun) [u,v]) =
  source (below m ArrowInput) u >> source (below m ArrowResult) v
source m (App _ xs) = mapM_ (source (below m Application)) xs
source m (Fix fp _ t) = source (below m (Recursion fp)) t
source m (Quant _ [] [] t) = source m t
source m (Quant q _ cs t) = do
  mapM_ (predicate (source (Just ConstraintOperand))) cs
  case q of
    Universal -> universal m >> source m t
    Existential -> source (below m Witness) t

form :: Maybe Boundary -> Normal n -> Judgment
form m (Normal ps) = mapM_ power ps
  where
    power (Power (Normal []) a) = result m a
    power (Power u a) = form (below m ArrowInput) u >> result (below m ArrowResult) a
    result b (ASum xs) = mapM_ (form b) xs
    result b (AApp (Former Fun) [u,v]) =
      form (below b ArrowInput) u >> form (below b ArrowResult) v
    result b (AApp _ xs) = mapM_ (form (below b Application)) xs
    result b (ALocal _ xs) = mapM_ (form (below b Application)) xs
    result b (AFix fp t) = form (below b (Recursion fp)) t
    result b (AQuant q _ cs t) = do
      mapM_ (predicate (form (Just ConstraintOperand))) cs
      case q of
        Universal -> universal b >> form b t
        Existential -> form (below b Witness) t

-- Check the source before factorisation can move or erase a universal.
seed :: Int -> Term -> Either SeedError Closed
seed i t = first (OutsideGrammar i t) (source Nothing t) >> pure (factorise t)

checkSeed :: Term -> Either SeedError Closed
checkSeed = seed 1

checkPair :: Term -> Term -> Either SeedError (Closed,Closed)
checkPair x y = (,) <$> seed 1 x <*> seed 2 y

checkSeeds :: [Term] -> Either SeedError [Closed]
checkSeeds = sequence . zipWith seed [1..]

checkForm :: Closed -> Either SeedError ()
checkForm n = first (OutsideForm n) (form Nothing n)
