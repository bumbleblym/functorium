{-# OPTIONS_GHC -O0 #-}
{-# LANGUAGE AllowAmbiguousTypes, KindSignatures, ScopedTypeVariables, TypeApplications #-}
{-# LANGUAGE TypeFamilies, FlexibleContexts, OverloadedStrings, NoMonoLocalBinds #-}
{-# LANGUAGE NoMonomorphismRestriction, RankNTypes, TemplateHaskell #-}

-- | Typed class, presentation and transformation laws.
module Functorium.Laws (classLaws, classSource, formLaws, formOwner, formVocabulary, transformationSets, bookReadings, supplementary) where

import Data.Foldable (toList)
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
  (lawSection c) (lawlessMethods c)
  (credits specs)
  where Article origin excerpt limits specs = article c

credits :: [Spec] -> Map.Map Text.Text Status
credits specs = Map.fromList [(name l,credit) | Spec credit _ l <- specs]

supplementary :: Map.Map Text.Text (Map.Map Text.Text Status)
supplementary = Map.fromList $
  [(conceptName (Form f), credits (formSpecs f)) | f <- [minBound..maxBound]] ++
  [(Text.pack (show k), credits (toList specs))
  | k <- [minBound..maxBound], let (_,specs) = transformationSpecs k]
