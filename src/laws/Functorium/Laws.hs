{-# OPTIONS_GHC -O0 #-}
{-# LANGUAGE OverloadedStrings, TemplateHaskell #-}

-- | The law book with its checked publication record.
module Functorium.Laws (classLaws, classSource, formLaws, formOwner, formVocabulary, transformationOwner, transformationSets, bookRecord, lawCases, supplementary) where

import Data.Aeson (encode, eitherDecodeStrict')
import qualified Data.ByteString.Lazy as BL
import qualified Data.ByteString as BS
import qualified Data.Map.Strict as Map
import qualified Data.Text as Text
import Functorium.Identifiers
import Functorium.Law
import Functorium.Law.Book
import Functorium.Law.Check (formVocabulary)
import Functorium.Law.Typed
import Language.Haskell.TH.Syntax (addDependentFile, lift, runIO)

-- A new quotation must pass the full audit, but cannot affect the GHC
-- witnesses. Keep their splice upstream of this file dependency.
bookRecord :: LawRecord
bookRecord = either error id . eitherDecodeStrict' $
  $(do let path = "src/laws/readings.json"
       addDependentFile path
       bytes <- runIO (BS.readFile path)
       record <- either fail pure (eitherDecodeStrict' bytes)
       either (fail . Text.unpack) pure (validateReadings record bookClaims)
       lift bytes)

transformationOwner :: LawSetId -> ClassId
transformationOwner = fst . transformationSpecs

classSource :: ClassId -> LawSource
classSource c = LawSource origin excerpt limits (lawlessMethods c) (credits specs)
  where
    Article origin selection limits specs = article c
    excerpt = case selection of
      Excerpt text -> text
      FullPassage -> passages Map.! c

-- Keep the article and its quotations together as the record changes.
passages :: Map.Map ClassId Text.Text
passages = Map.fromList
  [(clsName d, Text.intercalate "\n" (map quotationText (clsDoc d ++ concatMap snd (clsMethods d))))
  | p <- recordPackages bookRecord, m <- pkgModules p, d <- modClasses m]

-- Execute observations once during compilation. Retain only portable
-- results so clients never repeat IO or have to load the evidence packages.
lawCases :: [LawCase]
lawCases = either error id . eitherDecodeStrict' $
  $(runIO observeBook >>= lift . BL.toStrict . encode)
