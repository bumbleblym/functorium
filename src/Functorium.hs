-- | The complete guide and its portable domain types.
module Functorium
  ( module Functorium.Model
  , catalogue
  , superclasses
  , equivalentForms
  ) where

import Functorium.Catalogue (catalogue)
import Functorium.Model

-- | Direct parents on bare variables. The atlas retains every constraint.
superclasses :: Catalogue -> ClassId -> [ClassId]
superclasses guide child =
  [superclass e | e <- atlasSuperclasses (atlas guide), subclass e == child, classParent e]

-- | Presentations of the same operations under the stated laws.
equivalentForms :: Catalogue -> ClassId -> [PresentationId]
equivalentForms guide cls =
  [form | Equivalence c form _ <- relationships guide, c == cls]
