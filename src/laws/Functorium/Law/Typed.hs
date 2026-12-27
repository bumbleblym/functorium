-- The witness bindings establish types at compile time and need no runtime optimisation.
{-# OPTIONS_GHC -O0 #-}
{-# LANGUAGE AllowAmbiguousTypes, KindSignatures, ScopedTypeVariables, TypeApplications #-}
{-# LANGUAGE TypeFamilies, FlexibleContexts, OverloadedStrings, NoMonoLocalBinds #-}
{-# LANGUAGE NoMonomorphismRestriction, RankNTypes, TemplateHaskell #-}

-- | Typed class, presentation and transformation laws.
module Functorium.Law.Typed (articleSource, classLaws, formLaws, transformationSets, book, bookClaims, bookTerms) where

import Functorium.Universe (localIds)
import qualified Data.Map.Strict as Map
import Data.Foldable (toList)
import qualified Data.Text as Text
import Functorium.Identifiers
import Functorium.Law
import Functorium.Law.Book
import Functorium.Law.Check

$(checkBook)

articleSource :: LawRecord -> ClassId -> LawSource
articleSource record c = projectArticle record c origin excerpt (lawlessMethods c)
  where Article origin excerpt _ = article c

classLaws :: ClassId -> [Law]
classLaws c = let Article _ _ specs = article c in map (resolved c []) specs

formLaws :: PresentationId -> [Law]
formLaws f = map (resolved (formOwner f) (formVocabulary f)) (formSpecs f)

transformationSets :: [LawSet]
transformationSets = either (error . Text.unpack) id $ validateLawSets
  [LawSet key (fmap (resolved c []) specs)
  | key <- localIds, let (c,specs) = transformationSpecs key]

bookTerms :: Map.Map LawRef Law
bookTerms = Map.fromList [(LawRef who (name l),l) | (who,_,ls) <- book, l <- ls]

-- A separate projection for comparing the scoped printer with the readings.
bookClaims :: [(LawRef, Text.Text)]
bookClaims = [(LawRef who (name l),equation l) | (who,_,ls) <- book, l <- ls]

book :: [(Owner,ClassId,[Law])]
book =
  [(ClassOwner c,c,classLaws c) | c <- localIds] ++
  [(PresentationOwner f,formOwner f,formLaws f) | f <- localIds] ++
  [(SetOwner k,fst (transformationSpecs k),toList (conditions s))
  | s <- transformationSets, let k = lawSetId s]
