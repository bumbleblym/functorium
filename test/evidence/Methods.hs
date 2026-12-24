module Methods (module Functorium.Reification, ancestors) where

import Data.List (nub)
import qualified Functorium as C
import Functorium.Reification

ancestors :: C.ClassId -> [C.ClassId]
ancestors cls = nub [a | c <- C.superclasses C.catalogue cls, a <- c : ancestors c]
