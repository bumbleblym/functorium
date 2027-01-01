-- Load one edition per process. Avoid specialising each validation pass.
{-# OPTIONS_GHC -O0 #-}
{-# LANGUAGE OverloadedStrings, TemplateHaskell #-}

-- | The law book with its checked publication record.
module Functorium.Laws (module Functorium.Law.Examples,Sides(..), operationParameters, pairParameters, checkedParallels, classLaws, articleSource, formLaws, formOwner, formVocabulary, transformationOwner, transformationSets, ownedSets, Ledger, RecordFiles(..), readRecordFiles, readBatchesAt, loadBatches, loadBook, probeCoverage, G.Report(..), shapeCoverage, shapeControl, book) where

import Functorium.Universe (localIds)
import Data.Aeson (Value, encode, eitherDecodeStrict')
import qualified Data.ByteString as BS
import qualified Data.ByteString.Lazy as BL
import qualified Data.Text as Text
import System.FilePath ((</>))
import Functorium.Law.Locate (locate)
import Functorium.Law.Source (Source,readTyped,readSourceAt,loadMigration,aliases)
import Functorium.Law.Record (Batch)
import Functorium.Identifiers
import Functorium.Law
import Functorium.Law.Facts (Proposition, CreditF, Selection, compile, project, interpretRecord)
import Data.Aeson.Types (parseEither)
import Functorium.Law.Book
import Functorium.Law.Check (Sides(..), operationBinders, formVocabulary)
import Functorium.Law.Typed
import qualified Functorium.ProposalEvidence as Proposals
import Functorium.Law.Probes (runSearch,runShapes)
import qualified Functorium.Law.Shapes as G
import Functorium.Law.Search (coverageOf, discrepancies)
import Functorium.Law.Examples
import Language.Haskell.TH.Syntax (lift, dataToExpQ, runIO)

operationParameters :: [(Text.Text,Text.Text,Text.Text,[(ClassId,Text.Text)])]
operationParameters = $(operationBinders >>= dataToExpQ (const Nothing))

pairParameters :: [(Text.Text,Text.Text,Text.Text)]
pairParameters = [(k,l,v) | (k,l,v,ms) <- operationParameters,(Zip,"zip") `elem` ms]

type Ledger = [Batch (Proposition,CreditF Selection)]

-- Preserve authored spelling for the independent round-trip checks.
data RecordFiles = RecordFiles Source Ledger Value Value

readBatchesAt :: (FilePath -> IO BS.ByteString) -> FilePath -> IO (Ledger,Value)
readBatchesAt reader dir = readTyped reader (dir </> "judgements.json")

readRecordFiles :: (FilePath -> IO BS.ByteString) -> FilePath -> IO RecordFiles
readRecordFiles reader dir = do
  (source,raw) <- readSourceAt reader dir
  (ledger,rows) <- readBatchesAt reader dir
  pure (RecordFiles source ledger raw rows)

loadBatches :: FilePath -> IO Ledger
loadBatches dir = fst <$> readBatchesAt BS.readFile dir

-- Decode and interpret each edition against the same checked GHC witnesses.
-- Only this step depends on the current passages or judgement log.
loadBook :: FilePath -> IO (LawRecord,[Observation])
loadBook dir = do
  batches <- loadBatches dir
  recordLayer <- locate dir batches
  public <- loadMigration dir >>= either fail pure . aliases
  let (evidence,_,_) = observations
  (record,cases) <- either fail pure $ parseEither (\reviews -> do
    authored <- interpretRecord public bookClaims recordLayer reviews
    project (compile authored evidence applications)) batches
  either (fail . Text.unpack) pure (validateReadings record bookClaims)
  either (fail . Text.unpack) pure (validateArticles record [(c,articleSource record c) | c <- localIds])
  _ <- either (fail . Text.unpack) pure (validateEvidence bookTerms knownHead record cases)
  pure (record,cases)

-- Evaluate each independent trial once in the compiler. Preserve its
-- outcome even when a later edition credits it to different claims.
observations :: ([Observation],[(LawRef,[Text.Text],Int,Maybe Text.Text)],[G.Report])
observations = either error id $ eitherDecodeStrict'
  $(do curated <- runIO observeBook
       positions <- runIO runShapes
       trials <- runIO runSearch
       let checked = map coverageOf trials
           failures = discrepancies trials ++ [t | G.Run _ _ _ _ _ (Just (_,t)) <- positions]
           observe key model domain = exhaustive (ProposalSubject key) [model] domain
             (modelId key model)
           evidence = curated ++ failures ++ Proposals.experiments observe ++ proposalTrials observe
           examples = [(r,caseInstance t,1,Nothing) | t <- curated, LawSubject r <- [caseSubject t],
                       caseScope t == Sampled,caseOutcome t == Agrees]
       case coverageGaps (checked ++ examples) [(r,h,n) | G.Run r h _ n _ _ <- positions] of
         [] -> pure ()
         missing -> fail ("Missing generic law probes " ++ show missing)
       lift (BL.toStrict (encode (evidence,checked,map G.report positions))))

transformationOwner :: LawSetId -> ClassId
transformationOwner = fst . transformationSpecs

probeCoverage :: [(LawRef,[Text.Text],Int,Maybe Text.Text)]
shapeCoverage :: [G.Report]
(_,probeCoverage,shapeCoverage) = observations

shapeControl :: Bool
shapeControl = G.controls
