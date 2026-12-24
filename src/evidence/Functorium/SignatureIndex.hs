-- | Project one graph onto the methods and cells that seeded it.
module Functorium.SignatureIndex
  ( SignatureIndex (..), indexSignatures, indexWithShapes, declaredProvisions ) where

import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import qualified Data.Text as Text
import qualified Functorium.Declarations as D
import Functorium.Identifiers (ClassId)
import Functorium.Normal (SeedError, ReductionGraph, reductionGraph, graphEdges, componentIds, factorise)
import Functorium.Reification (Method)
import Functorium.Term (Term)
import Language.Haskell.TH (nameBase)

-- | The three projections of a family of signatures. Keep the original
-- terms for cell identity, even when several share a component.
data SignatureIndex method = SignatureIndex
  { indexedMethods :: [(Term,method)]
  , seedComponents :: Map.Map Term Int
  , signatureGraph :: ReductionGraph
  , methodMatches :: Map.Map Term (Set.Set method)
  , cellMerges :: Set.Set (Set.Set Term)
  , restatements :: Set.Set (Set.Set method)
  }

indexSignatures :: Ord method => [(Term,method)] -> [Term] -> Either SeedError (SignatureIndex method)
indexSignatures = indexWithShapes []

-- Extra roots have no cube coordinate. Keep them out of the checks
-- specific to multiple canonical cells at a single method.
indexWithShapes :: Ord method => [Term] -> [(Term,method)] -> [Term] -> Either SeedError (SignatureIndex method)
indexWithShapes shapes declarations cells = do
  let roots = map fst declarations ++ cells ++ shapes
  graph <- reductionGraph roots
  pure (project graph roots declarations cells)

project :: Ord method => ReductionGraph -> [Term] -> [(Term,method)] -> [Term] -> SignatureIndex method
project graph roots declarations cells = SignatureIndex declarations labels graph hits (groups cs) (groups ms)
  where
    -- Every entry is a seed, including cells with no declared method.
    labels = Map.fromList [(t,Map.findIndex (componentIds graph Map.! factorise t) (graphEdges graph)) | t <- roots]
    component = (labels Map.!)
    bucket entries = Map.fromListWith Set.union
      [(component t,Set.singleton name) | (t,name) <- entries]
    cs = bucket [(t,t) | t <- cells]
    ms = bucket declarations
    hits = Map.fromList [(t,Map.findWithDefault Set.empty key ms)
                        | (key,ts) <- Map.toList cs, t <- Set.toList ts]
    groups entries = Set.fromList (filter ((>1) . Set.size) (Map.elems entries))

-- | Keep the GHC identities until the final display projection.
declaredProvisions :: SignatureIndex Method -> [(Term,[(ClassId,Text.Text)])]
declaredProvisions i =
  [(t,[(cls,witness cls n) | (cls,n) <- Set.toAscList group])
  | (t,group) <- Map.toAscList (methodMatches i), not (Set.null group)]
  where
    witness cls n = D.classModule (D.declaration cls) <> Text.pack ('.' : nameBase n)
