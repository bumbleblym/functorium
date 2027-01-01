{-# LANGUAGE OverloadedStrings #-}
-- | Small changes at the actual projection boundaries. Controls which
-- were about exhausting JavaScript objects are now constructor matches.
module Review.Controls (check) where

import Control.Exception (ErrorCall,displayException,evaluate,try)
import Control.Monad (unless)
import Data.Aeson
import Data.List (isInfixOf)
import Data.List.NonEmpty (NonEmpty(..))
import qualified Data.Map.Strict as M
import qualified Data.Text as T
import qualified Functorium.Findings as N
import qualified Functorium.Law.Record as R
import qualified Functorium.LawExchange as X
import qualified Functorium.Model as C
import qualified Functorium.Research as E
import Review.Addresses
import Review.Atlas
import Review.Hash
import Review.Interpretation
import Review.Policy
import Review.Print
import Review.Stored

rejected :: String -> Either String a -> IO ()
rejected why (Left msg) | why `isInfixOf` msg = pure ()
rejected why _ = fail ("Review did not reject " ++ why)

invalid :: String -> [Fact] -> IO ()
invalid why xs = do
  result <- try (evaluate (T.length (render xs))) :: IO (Either ErrorCall Int)
  case result of
    Left err | why `isInfixOf` displayException err -> pure ()
    _ -> fail ("Review did not detect " ++ why)

check :: IO ()
check = do
  let expect ok msg = unless ok (fail msg)
      facts = [(["law","id"],object ["claim" .= True,"scope" .= String "all"])]
      broken xs = render [(k,without ["scope"] v) | (k,v) <- xs]
      encoded = render facts
  rejected "preserve" (printWith broken facts)
  rejected "Duplicate" (parseRows (encoded <> encoded))
  rejected "Truncated" (parseRows (T.dropEnd 1 encoded))
  expect (parseRows encoded == Right facts) "Review codec failed"
  let payload values = object ["labels" .= values,"empty" .= object []]
      changed = payload [False,True]
      exported v = M.singleton "export" <$> checked (exportRows v)
  expect (exportRows changed /= exportRows (payload [True,False]) &&
          exportRows changed /= exportRows (without ["empty"] changed))
    "Export lost ordering or an empty field"
  rejected "Refactor" (do a <- exported changed
                          b <- exported (payload [False,False])
                          assess a b "refactor")
  let k = R.Address (T.replicate 64 "a")
      p = R.Window k "A\nquotation\twith \"escapes\"" (Just (C.Site 3 Nothing))
      d = C.DocumentReading (C.Document "id" (C.Citation "Title" [] Nothing "url")
                          (C.Doi "doi" "hash") [(C.Section "A",p:|[])])
      pending = C.ModuleReading C.Base "1" (C.ModuleDocs "M" [] [] [] [] [] [("unread",Nothing),("empty",Just [])])
      record = R.Record [d,pending] [] []
      rows = recordFacts record
  expect (unordered (restore rows) == unordered (restore (reverse rows))) "Source order changed the review"
  expect (restore rows /= restore (filter ((/= "visited") . headKey) rows)) "Lost a visit"
  expect (restore rows /= restore (filter ((/= "passage") . headKey) rows)) "Lost a passage"
  let batch n why = R.Batch "Reader" "2027-01-01" "Review" (R.Judgement k n
                    (R.Reference (C.ModuleTarget "M") why :| []) (R.Judged "Reader" "2027-01-01T00:00:00Z") :| [])
      ledger = revisions [batch Nothing "first"]
      adjust n = ledger ++ drop 1 (revisions [batch (Just n) "second"])
      before = M.fromList [("record",render rows),("judgements",render ledger),("interpretation",encoded)]
      changed = M.insert "interpretation" "" before
      amend ds = M.insert "judgements" (render ds) changed
  expect (assess before before "refactor" == Right "refactor") "Identical catalogue changed"
  expect (assess before changed "interpretation" == Right "interpretation, interpretation changed") "Declared interpretation rejected"
  expect (assess before (amend (adjust 1)) "" == Right "content, new source or judgement, interpretation changed") "Revision rejected"
  rejected "without new sources" (assess before changed "")
  rejected "Refactor" (assess before (amend (adjust 1)) "refactor")
  rejected "Removed or edited record" (assess before (M.insert "record" "" before) "interpretation")
  rejected "edited judgements" (assess before (amend (revisions [batch Nothing "rewritten"])) "")
  rejected "Conflicting" (assess before before "interpretation\nrefactor")
  rejected "Missing judgement predecessor" (assess before (amend (adjust 2)) "")
  let ident = "class/p/M/Zip"
      alias = "M.Zip"
      label = "class/functorium/Functorium.Hierarchy/Band"
      names = M.fromList [(alias,ident),("Band",label)]
      change = witness alias ident
  expect (claim names "edge/Band/class/p/M/Zip" == "edge/" <> label <> "/" <> ident) "Misidentified edge"
  expect (claim names "class/Band/M/N" == label <> "/M/N") "Changed suffix"
  expect (change "search/M.Zip/Law/M.Zip" == "search/" <> ident <> "/Law/M.Zip") "Misidentified search"
  expect (change "positions/ClassOwner MZip/Law/x" == "positions/" <> ident <> "/Law/x") "Misidentified position"
  expect (change "search/Other/Law/M.Zip" == "search/Other/Law/M.Zip") "Changed data"
  let claimAt x = object ["class" .= String x,"lawName" .= String alias]
  expect (qualify names (claimAt alias) == claimAt ident) "Changed law name"
  rejected "Irreversible" (canonicalLedger names (toJSON [claimAt alias,claimAt ident]))
  invalid "Unknown stored class" [(["class"],qualify names (claimAt "unknown"))]
  let symbol name = C.Builtin name (C.Global "M" (Just 0))
      block i = let ref = C.Symbol i
                in X.Block (C.SetOwner C.ApplyTransformation)
                   [C.Law "test" [] (C.Conclusion (C.Lambda (C.Match ref []:|[]) (C.Ref ref)) (C.Ref ref) [])]
      one = lawFacts [symbol "C"] [block 0]
  expect (one == lawFacts [symbol "A",symbol "C"] [block 1]) "Renumbering symbols changed the law"
  expect (one /= lawFacts [symbol "B"] [block 0]) "Renaming a symbol did not change the law"
  invalid "Unknown law symbol" (lawFacts [symbol "C"] [block 1])
  let atlas = C.Atlas [] M.empty [] [] [] "" [] (toJSON ([]::[Value])) (toJSON ([]::[Value]))
              Null [] (object ["members" .= object [],"mixed" .= ([]::[Value]),"slots" .= object []])
      extra = object ["futureFact" .= True]
      bad op = atlasFacts names atlas {C.atlasOperations = [op]}
  invalid "Unclassified" (bad extra)
  invalid "Unclassified" (atlasFacts names atlas {C.atlasParallel = extra})
  invalid "Unclassified" (atlasFacts names atlas {C.atlasSlices = [extra]})
  invalid "Unclassified" (atlasFacts names atlas {C.atlasInteractions = toJSON [extra]})
  let note = N.Note "n" ident "Question?" "Explanation" "Question" "Argument" [] [] N.Headline Nothing Nothing
      stop = E.Milestone "s" "Stop" "" [] [] Nothing Nothing (Just ["a"]) Nothing Nothing
      book n s = editorial [n] (E.Journey [s] M.empty)
      initial = book note stop
  expect (initial /= book note stop{E.milestoneIntroduced=Nothing}) "Lost introduced files"
  expect (initial /= book note{N.headline="Why?"} stop) "Lost headline"
  expect (initial /= book note stop{E.milestoneExtensions=Just [E.Extension "rev" "Later"]}) "Lost extension"
  let emptyAtlas = object [k .= ([] :: [Value]) | k <- ["superclasses","operations","provisions","slices"]]
      partial = object ["concepts" .= object [],"atlas" .= emptyAtlas]
      bytes = encode (object ["catalogue.json" .= json partial])
  either fail (const (pure ())) (archive bytes)
  rejected "Invalid catalogue" (edition bytes)
  expect (digest "abc" == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad") "Wrong publication digest"
  where
    headKey (h:_,_) = h
    headKey _ = error "Empty review key"
