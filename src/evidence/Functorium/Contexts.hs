{-# LANGUAGE OverloadedStrings #-}

-- | Superclass entailment on public instances with the same head.
module Functorium.Contexts (Gap, contextGaps, missing, separates) where

import Data.Functor.Apply ((<.>))
import Data.List (sort)
import qualified Data.Map.Strict as M
import qualified Data.Set as S
import Data.Semigroup (First(..))
import Data.Text (Text)
import Functorium.Declarations
import qualified Functorium.Identifiers as C
import Functorium.Ty

-- A direction runs from the available dictionary to the one sought.
-- Factor identical comparisons across classes sharing a context.
type Gap = ([Text],[C.ClassId],[(Text,[Int],[Int])],[(C.ClassId,C.ClassId,Text)])
type Context = S.Set Requirement

-- Free variables absent from the head have no shared interpretation.
-- Quantified constraints and their local premises are outside this pass.
aligned :: InstanceDecl -> Maybe Context
aligned i = S.fromList <$> traverse rename (instanceContext i)
  where
    env = headVariables i
    ty (App (Var n) xs) = App <$> (Var <$> M.lookup n env) <*> traverse ty xs
    ty (App h xs) = App h <$> traverse ty xs
    ty _ = Nothing
    rename (Assumes t) = Assumes <$> ty t
    rename (Requires [] [] c) = Requires [] [] <$> traverse ty c
    rename _ = Nothing

-- Exact assumptions (including equalities and opaque predicates) remain
-- available. Only declared class dictionaries add superclasses.
rules :: M.Map Name [(Name,[Int])]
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
    available <- aligned a
    needed <- aligned b
    pure (sort (map display (S.toList (needed S.\\ closure available))))

display :: Requirement -> Text
display (Assumes x) = renderTy (publicArgument x)
display (Requires [] [] c) = renderConstraint (publicPredicate c)
display _ = error "Unaligned quantified prerequisite"

-- A missing prerequisite describes a whole rectangle of comparisons.
-- Index into this head's dictionary list instead of enumerating pairs.
contextGaps :: [Gap]
contextGaps =
  [(k,map fst rows,gaps,models k grouped)
  | (k,grouped) <- M.toAscList index
  , let rows = M.toAscList grouped
        contexts = [(i,ctx,closure ctx) | (i,(_,ctx)) <- zip [0..] rows]
        gaps = [(display constraint,without,needs)
               | constraint <- S.toAscList (S.unions (M.elems grouped))
               , let without = [i | (i,_,have) <- contexts,S.notMember constraint have]
                     needs = [i | (i,need,_) <- contexts,S.member constraint need]
               , not (null without)]
  , not (null gaps)]
  where
    index = M.fromListWith M.union
      [(k,M.singleton (classId d) ctx) | d <- declarations, i <- instanceDecls d,
        Just k <- [headKey i], Just ctx <- [aligned i]]

-- Exhaust the two possible units and all eight associativity cases.
-- The pair dictionary is run at the same carrier and checked against
-- its semigroup operation. No negative dictionary lookup is involved.
separates :: Eq a => [a] -> (a -> a -> a) -> Bool
separates xs op = or [x /= y | x <- xs,y <- xs] &&
  and [op (op x y) z == op x (op y z) | x <- xs,y <- xs,z <- xs] &&
  not (any (\e -> all (\x -> op e x == x && op x e == x) xs) xs)

models :: [Text] -> M.Map C.ClassId Context -> [(C.ClassId,C.ClassId,Text)]
models k grouped =
  [(C.Apply,C.Applicative,"Data.Semigroup.First Bool uses left projection. All eight triples associate. Neither value is a two-sided identity, so this Apply cannot extend to a compatible Applicative.")
  | Just k == headKey pairHead,
    M.lookup C.Apply grouped == Just (constraint C.Semigroup),
    M.lookup C.Applicative grouped == Just (constraint C.Monoid),
    separates values (<>),
    and [x <> y == x && ((x,not) <.> (y,b)) == (x <> y,not b) | x <- values,y <- values,b <- [False,True]]]
  where
    values = map First [minBound..maxBound] :: [First Bool]
    a = App (Var (singletonName 'a')) []
    pairHead = InstanceDecl [] C.Apply [App (Former (Tensor Product)) [a]]
    constraint n = S.singleton (Requires [] [] (Class (className n) [a]))
