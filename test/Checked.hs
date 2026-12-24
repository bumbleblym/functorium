-- Tests expecting a successful search should fail immediately on rejection.
-- Boundary tests exercise the Either API directly.
module Checked
  ( module N, oneStep, measure, normalise, reductions, reductionGraph, matches
  , localSteps ) where

import qualified Data.Set as Set
import Functorium.Normal as N hiding (oneStep, measure, normalise, reductions, reductionGraph, matches)
import qualified Functorium.Normal as Search
import Functorium.Term (Term)

accepted :: Either SeedError a -> a
accepted = either (error . ("Unexpected seed rejection: " ++) . show) id

oneStep :: Closed -> Set.Set (Rule,Closed)
oneStep = accepted . Search.oneStep

measure :: Closed -> Measure
measure = accepted . Search.measure

normalise :: Term -> Set.Set Closed
normalise = accepted . Search.normalise

reductions :: Term -> [(Closed, Set.Set Closed)]
reductions = accepted . Search.reductions

reductionGraph :: [Term] -> ReductionGraph
reductionGraph = accepted . Search.reductionGraph

matches :: Term -> Term -> Bool
matches x = accepted . Search.matches x

-- One explicitly requested local judgment, with no graph or measure.
localSteps :: Term -> Set.Set (Rule,Closed)
localSteps = Set.fromList . candidates . factorise
