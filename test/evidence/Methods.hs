module Methods (module Functorium.Reification, ancestors) where

import Data.List (nub)
import qualified Functorium as C
import Functorium.Reification

ancestors :: C.ClassId -> [C.ClassId]
ancestors cls = nub
  [a | edge <- C.atlasSuperclasses (C.atlas C.catalogue), C.classParent edge, C.subclass edge == cls,
       let c = C.superclass edge, a <- c : ancestors c]
