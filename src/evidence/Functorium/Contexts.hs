{-# LANGUAGE OverloadedStrings #-}

-- | Superclass entailment on public instances with the same head.
module Functorium.Contexts (Gap(..), contextGaps, compareRows, notCompared, missing, separates, Confirmation) where

import Data.List (sort)
import qualified Data.Map.Strict as M
import qualified Data.Set as S
import Data.Text (Text)
import Functorium.Declarations
import qualified Functorium.Identifiers as C
import Functorium.Ty

-- A direction runs from the available dictionary to the one sought.
-- Ordinals distinguish declarations with the same class and public head.
data Gap = Gap [Text] (C.ClassId,Int) (C.ClassId,Int) (Either Text [Text]) [Text]
  deriving (Show,Eq)
type Context = S.Set Requirement

-- Free variables absent from the head have no shared interpretation.
-- Quantified constraints and their local premises are outside this pass.
aligned :: InstanceDecl -> Either Text Context
aligned i = S.fromList <$> traverse rename (instanceContext i)
  where
    env = headVariables i
    ty (App (Var n) xs) = App <$> (Var <$> maybe (Left "variable outside the head") Right (M.lookup n env)) <*> traverse ty xs
    ty (App h xs) = App h <$> traverse ty xs
    ty _ = Left "quantified type"
    rename (Assumes t) = Assumes <$> ty t
    rename (Requires [] [] c) = Requires [] [] <$> traverse ty c
    rename _ = Left "quantified constraint"

-- Report the scope limit even on a head with no adjacent dictionary.
notCompared :: InstanceDecl -> Maybe Text
notCompared = either Just (const Nothing) . aligned

-- Exact assumptions (including equalities and opaque predicates) remain
-- available. Only declared class dictionaries add superclasses.
rules :: M.Map ClassId [(ClassId,[Int])]
rules = M.fromList [(className c,[(className a,ix) | (a,ix) <- ancestorPositions c])
                   | d <- declarations, let c = classId d]

closure :: Context -> Context
closure xs = xs `S.union` S.fromList
  [Requires [] [] (Class p (map (args !!) ix))
  | Requires [] [] (Class c args) <- S.toList xs
  , (p,ix) <- M.findWithDefault [] c rules, all (< length args) ix]

-- Nothing means incomparable. Just [] means every requirement followed.
missing :: InstanceDecl -> InstanceDecl -> Maybe [Text]
missing a b = do
  k <- headKey a
  l <- headKey b
  if k /= l then Nothing else do
    either (const Nothing) Just (difference (aligned a) (aligned b))

difference :: Either Text Context -> Either Text Context -> Either Text [Text]
difference a b = do
  available <- a
  needed <- b
  pure (sort (map display (S.toList (needed S.\\ closure available))))

display :: Requirement -> Text
display (Assumes x) = renderTy (publicArgument x)
display (Requires [] [] c) = renderConstraint (publicPredicate c)
display _ = error "Unaligned quantified prerequisite"

-- Cross the two lists only for adjacent classes, in either direction.
-- An unsupported comparison is a result, distinct from entailment.
type Edge = (C.ClassId,C.ClassId)

type Confirmation = (InstanceDecl,InstanceDecl,Text)

contextGaps :: [Confirmation] -> [Edge] -> [Gap]
contextGaps trials edges = compareRows trials edges (concatMap instanceDecls declarations)

compareRows :: [Confirmation] -> [Edge] -> [InstanceDecl] -> [Gap]
compareRows trials edges rows =
  [Gap k (a,i) (b,j) result (confirm k a b x y)
  | (k,grouped) <- M.toAscList index
  , (a,as) <- M.toAscList grouped
  , b <- S.toAscList (M.findWithDefault S.empty a neighbours)
  , Just bs <- [M.lookup b grouped]
  , (i,x) <- zip [0..] as, (j,y) <- zip [0..] bs
  , let result = difference x y, result /= Right []]
  where
    neighbours = M.fromListWith S.union
      [(u,S.singleton v) | (a,b) <- edges, (u,v) <- [(a,b),(b,a)], u /= v]
    index = M.fromListWith (M.unionWith (flip (++)))
      [(k,M.singleton (instanceClass i) [aligned i]) | i <- rows, Just k <- [headKey i]]
    confirm k a b x y =
      [model | (p,q,model) <- trials, instanceClass p == a, instanceClass q == b,
        headKey p == Just k, headKey q == Just k, Right _ <- [x], Right _ <- [y],
        aligned p == x, aligned q == y]

-- Exhaust the two possible units and all eight associativity cases.
-- The pair dictionary is run at the same carrier and checked against
-- its semigroup operation. No negative dictionary lookup is involved.
separates :: Eq a => [a] -> (a -> a -> a) -> Bool
separates xs op = or [x /= y | x <- xs,y <- xs] &&
  and [op (op x y) z == op x (op y z) | x <- xs,y <- xs,z <- xs] &&
  not (any (\e -> all (\x -> op e x == x && op x e == x) xs) xs)
