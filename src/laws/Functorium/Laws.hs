{-# OPTIONS_GHC -O0 #-}
{-# LANGUAGE AllowAmbiguousTypes, KindSignatures, ScopedTypeVariables, TypeApplications #-}
{-# LANGUAGE TypeFamilies, FlexibleContexts, OverloadedStrings, NoMonoLocalBinds #-}
{-# LANGUAGE NoMonomorphismRestriction, RankNTypes, TemplateHaskell #-}

-- | Typed class, presentation and transformation laws.
module Functorium.Laws (classLaws, classSource, formLaws, formOwner, formVocabulary, transformationSets) where

import qualified Data.Map.Strict as Map
import Functorium.Declarations (classPackage, declaration)
import qualified Data.Text as Text
import Functorium.Identifiers
import Functorium.Law
import Functorium.Law.Book
import Functorium.Law.Check

$(checkBook)

classLaws :: ClassId -> [Law]
classLaws c = let Article _ _ _ specs = article c in map (resolved c []) specs

formLaws :: PresentationId -> [Law]
formLaws f = map (resolved (formOwner f) (formVocabulary f)) (formSpecs f)

transformationSets :: [LawSet]
transformationSets = either (error . Text.unpack) id $ validateLawSets
  [LawSet key (fmap (resolved c []) specs)
  | key <- [minBound..maxBound], let (c,specs) = transformationSpecs key]

classSource :: ClassId -> LawSource
classSource c = LawSource origin (reviewed (classPackage (declaration c))) excerpt limits
  (Map.fromList [(name l,kind) | Spec kind _ l <- specs])
  where Article origin excerpt limits specs = article c

-- Keep these independent of the compiler's installed versions.
reviewed :: Package -> Text.Text
reviewed Base = "4.21.3.0"
reviewed Semigroupoids = "6.0.2"
reviewed ComonadPackage = "5.0.10"
reviewed ContravariantPackage = "1.5.6"
reviewed Profunctors = "5.6.3"
reviewed InvariantPackage = "0.6.5"
reviewed FunctorCombinators = "0.4.1.4"
reviewed SemialignPackage = "1.3.1.1"
reviewed Keys = "3.12.5"
reviewed Adjunctions = "4.4.4"
reviewed WitherablePackage = "0.5"
reviewed DistributivePackage = "0.6.3"
reviewed IndexedTraversable = "0.1.5"
