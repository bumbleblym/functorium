{-# LANGUAGE OverloadedStrings #-}
-- | The exporter owns the file boundary. Tests and projections share one
-- validated in-memory edition, independent of the compiler's worktree.
module Functorium.Inputs (Inputs(..), load, loadInputs) where

import Data.Aeson (withObject, (.:))
import Data.Aeson.Types (parseEither)
import Data.Text (Text)
import Functorium.Findings (Research(..))
import Functorium.Hierarchy (Evidence, currentEvidence)
import Functorium.InstanceAudit (checkRegister)
import Functorium.Law (LawRecord, Observation)
import Functorium.Laws (loadBook)
import Functorium.Law.Source (decodeFile)
import System.Environment (getEnv, lookupEnv)
import System.FilePath ((</>))

data Inputs = Inputs
  { inputBook :: (LawRecord,[Observation])
  , inputHierarchy :: Evidence
  , inputResearch :: Research
  , inputRevision :: Text }

load :: IO Inputs
load = maybe "." id <$> lookupEnv "FUNCTORIUM_DATA" >>= loadInputs

loadInputs :: FilePath -> IO Inputs
loadInputs root = do
  let table name = decodeFile (root </> "src/Functorium" </> name)
      revision = withObject "lock" $ \o -> do
        nodes <- o .: "nodes"
        project <- o .: "root"
        inputs <- nodes .: project >>= (.: "inputs")
        packageSet <- inputs .: "nixpkgs"
        nodes .: packageSet >>= (.: "locked") >>= (.: "rev")
  checkRegister root
  notes <- Research <$> table "findings.json" <*> table "review.json" <*> table "journey.json"
  prior <- getEnv "FUNCTORIUM_PREVIOUS" >>= decodeFile
  graph <- currentEvidence prior <$> decodeFile (root </> "web/renames.json")
  let path = root </> "flake.lock"
  lock <- decodeFile path
  rev <- either (fail . ((path ++ ": ") ++)) pure (parseEither revision lock)
  book <- loadBook (root </> "src/laws")
  pure (Inputs book graph notes rev)
