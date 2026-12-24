{-# LANGUAGE TemplateHaskell #-}
{-# OPTIONS_GHC -Wno-unused-imports -O0 #-}

-- | These imports fix the instance environment and public constructor labels.
module Functorium.Reading (reading) where

import Functorium.Inventory
import Functorium.Identifiers
import Functorium.Reify (readCatalogue)
import Control.Comonad.Store ()
import Data.Key (Key)
import Data.Functor.Contravariant (Predicate (..), Op (..), Comparison (..), Equivalence (..))
import Data.List.NonEmpty (NonEmpty (..))
import Data.Functor.Const (Const (..))
import Data.Functor.Identity (Identity (..))
import Data.Monoid (Endo (..), Sum (..), Product (..))
import Data.Proxy (Proxy (..))
import Data.These (These (..))
import qualified Data.IntMap
import qualified Data.Sequence
import Text.ParserCombinators.ReadP (ReadP)
import Language.Haskell.TH (reify)

-- Since base 4.20 ReadP is re-exported from ghc-internal. Load its
-- defining interface before the open instance queries. The query results
-- alone determine whether ReadP enters the constructor inventory.
$(reify ''ReadP >> readCatalogue classSources)
