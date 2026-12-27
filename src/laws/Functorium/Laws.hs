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
  $(do let path = "src/laws/readings.json"
       addDependentFile path
       bytes <- runIO (BS.readFile path)
       record <- either fail pure (eitherDecodeStrict' bytes)
       let snapshots = "src/laws/sources.json"
       addDependentFile snapshots
       frozen <- runIO (BS.readFile snapshots)
       sources <- either fail pure (eitherDecodeStrict' frozen)
       either (fail . Text.unpack) pure (validateSources sources record)
       either (fail . Text.unpack) pure (validateReadings record bookClaims)
       either (fail . Text.unpack) pure (validateArticles record [(c,articleSource record c) | c <- localIds])
       curated <- runIO observeBook
       trials <- runIO runSearch
       let checked = map coverageOf trials
           failures = discrepancies trials
           observe key model result =
             Observation (ProposalSubject key) [model] "finite Boolean inputs"
               ("model/" <> key <> "/" <> model) (if result then "True" else "False") "True"
           cases = curated ++ failures ++ Proposals.experiments observe
       either (\why -> fail (Text.unpack why ++ "\n" ++ unlines (map show failures))) pure
         (validateEvidence knownHead record cases)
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
