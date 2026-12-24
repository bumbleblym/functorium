-- | Lookup by stable spelling for display, or by GHC identity for evidence.
module Functorium.Constructors
  ( constructors, known, byGHC, reifiedConstructor, origin, directionalWitnesses ) where

import qualified Data.Map.Strict as Map
import Data.Text (Text)
import Functorium.Constructor.Infer (witnesses)
import Functorium.Inventory
import Functorium.Reading (reading)
import Functorium.Term (Constructor (..), Role (..))
import Functorium.Variance (Polarity)
import qualified Language.Haskell.TH as TH

constructors :: [Constructor]
constructors = [c | (_,c,_) <- constructorRows reading]

known :: Text -> Maybe Constructor
known = flip Map.lookup byName
  where byName = Map.fromList [(constructorName c,c) | c <- constructors]

byGHC :: Map.Map TH.Name Constructor
byGHC = Map.fromList [(n,c) | (n,c,_) <- constructorRows reading]

reifiedConstructor :: TH.Name -> Maybe Constructor
reifiedConstructor = flip Map.lookup byGHC

origin :: Constructor -> Maybe Origin
origin = flip Map.lookup origins
  where origins = Map.fromList [(c,o) | (_,c,o) <- constructorRows reading]

directionalWitnesses :: Constructor -> [(Polarity,InstanceDecl)]
directionalWitnesses c
  | origin c == Just Abstract, Representational:_ <- reverse (constructorRoles c) =
      evidence c
  | otherwise = []
  where evidence = witnesses (classRows reading)
