-- | The complete guide and its portable domain types.
module Functorium
  ( module Functorium.Model
  , catalogue
  , superclasses
  , equivalentForms
  ) where

import Functorium.Catalogue (catalogue)
import Functorium.Model

-- | Only direct constraints from class declarations, in qualified-name order.
superclasses :: Catalogue -> ClassId -> [ClassId]
superclasses guide child =
  [parent | Superclass parent sub _ _ _ <- atlasSuperclasses (atlas guide), sub == child]

-- | Presentations of the same operations under the stated laws.
equivalentForms :: Catalogue -> ClassId -> [PresentationId]
equivalentForms guide cls =
  [form | Equivalence c form _ <- relationships guide, c == cls]
