{-# OPTIONS_GHC -O0 #-}
{-# LANGUAGE AllowAmbiguousTypes, KindSignatures, ScopedTypeVariables, TypeApplications #-}
{-# LANGUAGE TypeFamilies, FlexibleContexts, OverloadedStrings, NoMonoLocalBinds #-}
{-# LANGUAGE NoMonomorphismRestriction, RankNTypes, TemplateHaskell #-}

-- | Typed class, presentation and transformation laws.
module Functorium.Law.Typed (classLaws, formLaws, transformationSets, supplementary, credits, bookClaims) where

import Data.Foldable (toList)
import qualified Data.Map.Strict as Map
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

credits :: [Spec] -> Map.Map Text.Text Status
credits specs = Map.fromList [(name l,credit) | Spec credit _ l <- specs]

supplementary :: Map.Map Text.Text (Map.Map Text.Text Status)
supplementary = Map.fromList $
  [(conceptName (Form f), credits (formSpecs f)) | f <- [minBound..maxBound]] ++
  [(Text.pack (show k), credits (toList specs))
  | k <- [minBound..maxBound], let (_,specs) = transformationSpecs k]

-- Use the resolved equations the exporter consumes, including presentations
-- and the laws used as premises. A documentation edit only needs this value.
bookClaims :: [(LawRef, Status, Text.Text)]
bookClaims = concat $
  [rows c ClassLaw (credits specs) (classLaws c)
  | c <- [minBound..maxBound], let Article _ _ _ specs = article c] ++
  [rows (formOwner f) (PresentationLaw f) (supplementary Map.! conceptName (Form f)) (formLaws f) | f <- [minBound..maxBound]] ++
  [rows (fst (transformationSpecs k)) (TransformationLaw k)
     (supplementary Map.! Text.pack (show k)) (toList (conditions s))
  | s <- transformationSets, let k = lawSetId s]
  where
    rows owner qualify labels ls =
      [(LawRef owner (qualify (name l)), labels Map.! name l, equation l) | l <- ls]
