{-# LANGUAGE TemplateHaskell #-}

-- | The same constructors are used by declarations, kind checking and
-- reification. Keep distinct GHC names even for the two Rep families.
module Functorium.Constructors
  ( constructors, known, reifiedConstructor
  , Source (..), Spec (..), checkConstructor ) where

import qualified Data.Map.Strict as Map
import Data.Text (Text)
import Functorium.Constructor.Infer (Source (..), Spec (..), derive, table)
import Functorium.Constructor.Registry (registry)
import Functorium.Term (Constructor (..), Kind (..))
import qualified Language.Haskell.TH as TH

constructors :: [Constructor]
constructors = $(table registry)

known :: Text -> Maybe Constructor
known = flip Map.lookup byName
  where byName = Map.fromList [(constructorName c,c) | c <- constructors]

reifiedConstructor :: TH.Name -> Maybe Constructor
reifiedConstructor = flip Map.lookup byGHC
  where byGHC = Map.fromList (zip [n | Spec _ n _ _ <- registry] constructors)

-- Check a new row against the same environment as the catalogue.
checkConstructor :: Spec -> TH.Q Constructor
checkConstructor spec = fst <$> derive actions spec
  where
    actions = Map.fromList [(n,arrows (constructorKind c))
                           | Spec _ n _ _ <- registry, Just c <- [reifiedConstructor n]]
    arrows (Arrow v _ k) = v : arrows k
    arrows Type = []
