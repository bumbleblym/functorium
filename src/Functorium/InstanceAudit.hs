{-# LANGUAGE OverloadedStrings #-}

-- | A build-side register, separate from the public catalogue. The reason
-- identifies the unexported GHC names without inventing public keys.
module Functorium.InstanceAudit (exclusions, checkInventory, checkRegister, writeExclusions) where

import System.FilePath ((</>))
import Control.Monad (unless, forM_)
import Data.Aeson (encode, object, (.=))
import qualified Data.ByteString as BS
import qualified Data.ByteString.Char8 as B
import qualified Data.ByteString.Lazy as BL
import Data.List (sort,partition)
import qualified Data.Map.Strict as Map
import Data.Text (Text)
import qualified Data.Text as T
import qualified Functorium.Declarations as D
import Functorium.Identifiers (ClassId)

type Exclusions = Map.Map ClassId [([Text],[Text])]

exclusions :: Exclusions
exclusions = Map.fromListWith (++)
  [(D.classId d,[(D.headLabel i,missing)]) | d <- D.declarations, i <- D.instanceDecls d,
    let missing = D.unexported i, not (null missing)]

report :: Exclusions -> BS.ByteString
report table = B.unlines $ sort
  [BL.toStrict (encode (object ["class" .= D.classLabel c, "arguments" .= args, "noPublicExport" .= names]))
  | (c,rows) <- Map.toList table, (args,names) <- rows]

register :: FilePath
register = "src/evidence/exclusions.jsonl"

checkRegister :: FilePath -> IO ()
checkRegister root = do
  reviewed <- BS.readFile (root </> register)
  unless (report exclusions == reviewed)
    (fail "Instance exclusions changed. Review src/evidence/exclusions.jsonl against the current GHC reading.")

-- Regenerate explicitly for review when updating the dependency closure.
writeExclusions :: IO ()
writeExclusions = BS.writeFile register (report exclusions)

checkInventory :: Exclusions -> (ClassId -> Maybe [[Text]]) -> Either Text ()
checkInventory omitted published = do
  forM_ D.declarations $ \d -> do
    let c = D.classId d
        rows = D.instanceDecls d
        (missing,resolved) = partition ((== Nothing) . snd) [(i,D.headKey i) | i <- rows]
        visible = [key | (_,Just key) <- resolved]
        hidden = Map.findWithDefault [] c omitted
        reason = [(D.headLabel i,D.unexported i) | (i,_) <- missing]
    case published c of
      Just keys | length keys + length hidden == length rows,
                  sort keys == sort visible, all (not . null . snd) hidden, sort hidden == sort reason -> pure ()
      _ -> Left ("Incomplete instance inventory for " <> D.classLabel c <> " (" <> T.pack (show (length rows)) <> " declarations)")
