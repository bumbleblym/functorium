-- The audit has already executed in TH. Keep its serialised result as a compact literal.
{-# OPTIONS_GHC -O0 #-}
{-# LANGUAGE OverloadedStrings, TemplateHaskell #-}

-- | The law book with its checked publication record.
module Functorium.Laws (module Functorium.Law.Examples,Sides(..), operationParameters, pairParameters, checkedParallels, classLaws, classSource, formLaws, formOwner, formVocabulary, transformationOwner, transformationSets, ownedSets, bookRecord, lawCases, probeCoverage, G.Report(..), shapeCoverage, shapeControl, book) where

import Functorium.Universe (localIds)
import Data.Aeson (encode, eitherDecodeStrict')
import qualified Data.ByteString.Lazy as BL
import qualified Data.ByteString as BS
import qualified Data.Text as Text
import qualified Data.Text.Encoding as UTF8
import System.Environment (getEnv)
import System.Process (readProcess)
import Functorium.Identifiers
import Functorium.Law
import Functorium.Law.Facts
import Data.Aeson.Types (parseEither)
import Functorium.Law.Book
import Functorium.Law.Check (Sides(..), operationBinders, formVocabulary)
import Functorium.Law.Typed
import qualified Functorium.ProposalEvidence as Proposals
import Functorium.Law.Probes (runSearch,runShapes)
import qualified Functorium.Law.Shapes as G
import Functorium.Law.Search (coverageOf, discrepancies)
import Functorium.Law.Examples
import Language.Haskell.TH.Syntax (addDependentFile, lift, dataToExpQ, runIO)

-- A new quotation must pass the full audit, but cannot affect the GHC
-- witnesses. Keep their splice upstream of this file dependency.
operationParameters :: [(Text.Text,Text.Text,Text.Text,[(ClassId,Text.Text)])]
operationParameters = $(operationBinders >>= dataToExpQ (const Nothing))

pairParameters :: [(Text.Text,Text.Text,Text.Text)]
pairParameters = [(k,l,v) | (k,l,v,ms) <- operationParameters,(Zip,"zip") `elem` ms]

bookRecord :: LawRecord
bookRecord = fst projection

projection :: (LawRecord,[Observation])
projection = either error id (eitherDecodeStrict' (fst audited) >>= parseEither project)

audited :: (BS.ByteString,BS.ByteString)
audited =
  $(do let readLayer path = do
             addDependentFile path
             bytes <- runIO (BS.readFile path)
             either fail pure (eitherDecodeStrict' bytes)
       addDependentFile "readings.json"
       locate <- runIO (getEnv "FUNCTORIUM_LOCATE")
       resolved <- runIO (readProcess locate ["."] "")
       recordLayer <- either fail pure (eitherDecodeStrict' (UTF8.encodeUtf8 (Text.pack resolved)))
       reviews <- readLayer "judgements.json"
       authored <- either fail pure (parseEither (interpretRecord bookClaims recordLayer) reviews)
       curated <- runIO observeBook
       positions <- runIO runShapes
       trials <- runIO runSearch
       let checked = map coverageOf trials
           failures = discrepancies trials ++ [t | G.Run _ _ _ _ _ (Just (_,t)) <- positions]
           observe key model domain = exhaustive (ProposalSubject key) [model] domain
             (modelId key model)
           facts = compile authored (curated ++ failures ++ Proposals.experiments observe ++ proposalTrials observe) applications
           examples = [(r,caseInstance t,1,Nothing) | t <- curated, LawSubject r <- [caseSubject t],
                       caseScope t == Sampled,caseOutcome t == Agrees]
       case coverageGaps (checked ++ examples) [(r,h,n) | G.Run r h _ n _ _ <- positions] of
         [] -> pure ()
         missing -> fail ("Missing generic law probes " ++ show missing)
       (record,cases) <- either fail pure (parseEither project facts)
       either (fail . Text.unpack) pure (validateReadings record bookClaims)
       either (fail . Text.unpack) pure (validateArticles record [(c,articleSource record c) | c <- localIds])
       _ <- either (\why -> fail (Text.unpack why ++ "\n" ++ unlines (map show failures))) pure
         (validateEvidence bookTerms knownHead record cases)
       lift (BL.toStrict (encode facts),BL.toStrict (encode (checked,map G.report positions))))

classSource :: ClassId -> LawSource
classSource = articleSource bookRecord

transformationOwner :: LawSetId -> ClassId
transformationOwner = fst . transformationSpecs

-- Execute observations once during compilation. Retain only portable
-- results so clients never repeat IO or have to load the evidence packages.
lawCases :: [Observation]
lawCases = snd projection

probeCoverage :: [(LawRef,[Text.Text],Int,Maybe Text.Text)]
probeCoverage = fst runs

shapeCoverage :: [G.Report]
shapeCoverage = snd runs

runs :: ([(LawRef,[Text.Text],Int,Maybe Text.Text)],[G.Report])
runs = either error id (eitherDecodeStrict' (snd audited))

shapeControl :: Bool
shapeControl = G.controls
