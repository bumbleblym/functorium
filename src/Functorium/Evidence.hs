{-# LANGUAGE OverloadedStrings, TemplateHaskell #-}

-- | Class operations and units, witnessed in the evidence test suite.
module Functorium.Evidence
  ( WitnessName (..), Provision (..), provisions, derivedProvisions, strengthProvisions, providers, baseClass, isCanonical
  , SignatureIndex (..), indexSignatures, searchRoot, catalogueIndex, methodOwners, methodCoordinates, derivedOwner
  ) where

import Data.List (nub, nubBy, partition, sortOn)
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import Data.Text (Text)
import qualified Data.Text as Text
import Functorium.Witnesses (witnessOwners)
import Functorium.Reification (Method)
import Functorium.SignatureIndex
import Functorium.SignatureIndex.Compile (compileIndex, searchRoot)
import qualified Functorium.Identifiers as C
import Functorium.Operations
import Functorium.Shapes (seeds, strength, classify)
import Functorium.Term (Former (..), Tensor (..), Term, Binder (..), Kind (..), nameText, splitUniversal)

newtype WitnessName = WitnessName Text deriving (Eq, Ord, Show)
data Provision = Provision C.ClassId Term WitnessName deriving (Eq, Ord, Show)

-- | The mapping action available at a cell is determined by its variance.
baseClass :: Polarity -> C.ClassId
baseClass Positive = C.Functor
baseClass Negative = C.Contravariant

-- | Check the particular closed term. Operation and unit are independent.
isCanonical :: Polarity -> Term -> Bool
isCanonical v t = baseClass v `elem` providers t

-- Declared witnesses come from the shared graph, including methods
-- restating an operation under a different class or method name.
catalogueIndex :: SignatureIndex Method
methodOwners :: [((Term,Method),[Term])]
methodCoordinates :: [((Term,Method),(Text,Text,Term))]
(catalogueIndex,methodOwners,methodCoordinates) = $(compileIndex [f op | op <- binaryOperations, f <- [operationTerm,unitTerm]]
                    [t | (_,_,_,t) <- seeds] classify)

-- | Translate the witness's owner into the catalogue term's binder scope.
derivedOwner :: C.ClassId -> Text -> Term -> Text
derivedOwner c name term =
  case drop (positions Map.! (c,name)) (fst (splitUniversal term)) of
    Binder x (Arrow _ Type Type) : _ -> nameText x
    _ -> error ("missing constructor binder for " ++ Text.unpack name)
  where
    positions = Map.fromList [((cls,Text.pack n),i) | ((cls,n),i) <- $(witnessOwners)]

-- Only constructions without a declared method need a supplied witness.
-- Their types and minimality are checked separately in the evidence suite.
derived :: [(Term,[(C.ClassId,Text)])]
derived = concat
  [ at Product Positive Lax Product
      [(C.Representable, "zip'Representable")] [(C.Distributive, "one'Distributive")]
  , at Sum Negative Lax Product
      [(C.ContraRepresentable, "decide'ContraRepresentable")]
      [(C.ContraRepresentable, "zero'ContraRepresentable")]
  , at Product Positive Oplax Product [(C.Functor, "unzip'Functor")] []
  , at Sum Positive Oplax Product
      [(C.Filterable, "unalt'Filterable"), (C.Unalign, "unalt'Unalign")] []
  , at Sum Negative Oplax Product [(C.Contravariant, "undecide'Contravariant")] []
  , at Sum Positive Lax Sum [(C.Functor, "sumAlt'Functor")] []
  , at Product Negative Lax Sum [(C.Contravariant, "sumDivise'Contravariant")] []
  , at Sum Positive Oplax Sum [] [(C.Comonad, "sumUnzero'Comonad")]
  ]
  where
    at x v z w binary units =
      let op = toCategorical (Operational x v z w)
      in [(operationTerm op,binary),(unitTerm op,units)]

provisions :: [Provision]
provisions =
  [ Provision cls t (WitnessName name)
  | op <- binaryOperations, t <- [operationTerm op,unitTerm op]
  , let methods = at declared t
        (base,others) = partition ((== baseClass (polarity op)) . fst) (methods ++ at derived t)
        matches (cls,_) = C.conceptName (C.Class cls) == className op
  , (cls,name) <- base ++ sortOn (not . matches) others ]
  where
    declared = declaredProvisions catalogueIndex
    at table t = maybe [] id (lookup t table)

-- | Show each class once, even when several methods supply the same cell.
-- Use the closed term for identity since all maps to () share a key.
providers :: Term -> [C.ClassId]
providers term = nub [cls | Provision cls provided _ <- provisions, provided == term]

-- Independent constructions, checked like the cube witnesses.
strengthProvisions :: [Provision]
strengthProvisions =
  [ Provision C.Functor (strength (Tensor Product)) (WitnessName "strength'Functor")
  , Provision C.Applicative (strength (Tensor Sum)) (WitnessName "strength'Applicative")
  , Provision C.Distributive (strength Fun) (WitnessName "strength'Distributive")
  ]

-- | Curated lower bound on constructions, one edge per class and
-- component. Keep the cell-specific witnesses above for verification.
derivedProvisions :: [Provision]
derivedProvisions = nubBy same $ filter independent (strengthProvisions ++
  [Provision cls t (WitnessName name) | (t,ws) <- derived, (cls,name) <- ws])
  where
    component = (seedComponents catalogueIndex Map.!)
    declared = Set.fromList [(cls,component t) | (t,(cls,_)) <- indexedMethods catalogueIndex]
    identity (Provision cls t _) = (cls,component t)
    same a b = identity a == identity b
    independent p = Set.notMember (identity p) declared
