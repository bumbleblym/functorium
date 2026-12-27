-- The audit has already executed in TH. Keep its serialised result as a compact literal.
{-# OPTIONS_GHC -O0 #-}
{-# LANGUAGE OverloadedStrings, TemplateHaskell #-}

-- | The law book with its checked publication record.
module Functorium.Laws (classLaws, classSource, formLaws, formOwner, formVocabulary, transformationOwner, transformationSets, bookRecord, lawCases, probeCoverage, book) where

import Functorium.Universe (localIds)
import Data.Aeson (encode, eitherDecodeStrict')
import qualified Data.ByteString.Lazy as BL
import qualified Data.ByteString as BS
import qualified Data.Text as Text
import Functorium.Identifiers
import Functorium.Law
import Functorium.Law.Book
import Functorium.Law.Check (formVocabulary)
import Functorium.Law.Typed
import qualified Functorium.ProposalEvidence as Proposals
import Functorium.Law.Probes (runSearch)
import Functorium.Law.Search (coverageOf, discrepancies)
import Functorium.Law.Examples (observeBook, knownHead)
import Language.Haskell.TH.Syntax (addDependentFile, lift, runIO)

-- A new quotation must pass the full audit, but cannot affect the GHC
-- witnesses. Keep their splice upstream of this file dependency.
bookRecord :: LawRecord
bookRecord = either error id (eitherDecodeStrict' (fst audited))

audited :: (BS.ByteString,BS.ByteString)
audited =
  $(do let path = "readings.json"
       addDependentFile path
       bytes <- runIO (BS.readFile path)
       record <- either fail pure (eitherDecodeStrict' bytes)
       either (fail . Text.unpack) pure (validateReadings record bookClaims)
       either (fail . Text.unpack) pure (validateArticles record [(c,articleSource record c) | c <- localIds])
       curated <- runIO observeBook
       trials <- runIO runSearch
       let checked = map coverageOf trials
           failures = discrepancies trials
           observe key model domain trial =
             Observation (ProposalSubject key) [model] domain
               ("model/" <> key <> "/" <> model) (if Proposals.passed trial then "True" else "False") "True"
               (Exhaustive domain (case Proposals.contrasts trial of
                 [x,y] -> Just (Text.pack x,Text.pack y)
                 _ -> Nothing))
           cases = curated ++ failures ++ Proposals.experiments observe
       _ <- either (\why -> fail (Text.unpack why ++ "\n" ++ unlines (map show failures))) pure
         (validateEvidence bookTerms knownHead record cases)
       lift (bytes,BL.toStrict (encode (cases,checked))))

classSource :: ClassId -> LawSource
classSource = articleSource bookRecord

transformationOwner :: LawSetId -> ClassId
transformationOwner = fst . transformationSpecs

-- Execute observations once during compilation. Retain only portable
-- results so clients never repeat IO or have to load the evidence packages.
lawCases :: [Observation]
lawCases = fst observations

probeCoverage :: [(LawRef,[Text.Text],Int)]
probeCoverage = snd observations

observations :: ([Observation],[(LawRef,[Text.Text],Int)])
observations = either error id (eitherDecodeStrict' (snd audited))
