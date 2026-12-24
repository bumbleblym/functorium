-- | Project one graph onto the methods and cells that seeded it.
module Functorium.SignatureIndex
  ( SignatureIndex (..), indexSignatures, declaredProvisions ) where

import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import qualified Data.Text as Text
import qualified Functorium.Declarations as D
import Functorium.Identifiers (ClassId)
import Functorium.Normal (SeedError, ReductionGraph, reductionGraph, componentIds, factorise)
import Functorium.Reification (Method)
import Functorium.Term (Term)
import Language.Haskell.TH (nameBase)

-- | The three projections of a family of signatures. Keep the original
-- terms for cell identity, even when several share a component.
data SignatureIndex method = SignatureIndex
  { indexedMethods :: [(Term,method)]
  , signatureGraph :: ReductionGraph
  , methodMatches :: Map.Map Term (Set.Set method)
  , cellMerges :: Set.Set (Set.Set Term)
  , restatements :: Set.Set (Set.Set method)
  }

indexSignatures :: Ord method => [(Term,method)] -> [Term] -> Either SeedError (SignatureIndex method)
indexSignatures declarations cells = do
  graph <- reductionGraph (map fst declarations ++ cells)
  pure (project graph declarations cells)

project :: Ord method => ReductionGraph -> [(Term,method)] -> [Term] -> SignatureIndex method
project graph declarations cells = SignatureIndex declarations graph hits (groups cs) (groups ms)
  where
    -- Every entry is a seed, including cells with no declared method.
    component t = componentIds graph Map.! factorise t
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
