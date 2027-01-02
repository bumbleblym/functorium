{-# LANGUAGE OverloadedStrings #-}
-- | Small changes at the actual projection boundaries. Controls which
-- were about exhausting JavaScript objects are now constructor matches.
module Review.Controls (check) where

import Control.Exception (ErrorCall,displayException,evaluate,try)
import Control.Monad (unless)
import Data.Aeson
import qualified Data.ByteString.Lazy as BL
import Data.List (isInfixOf)
import Data.List.NonEmpty (NonEmpty(..))
import qualified Data.Map.Strict as M
import qualified Data.Text as T
import qualified Functorium.Findings as N
import qualified Functorium.Hierarchy as H
import qualified Functorium.Law.Facts as F
import qualified Functorium.Law.Record as R
import qualified Functorium.LawExchange as X
import qualified Functorium.Laws as L
import qualified Functorium.Model as C
import qualified Functorium.Parallel as P
import System.IO.Error (tryIOError)
import qualified Functorium.Research as E
import Review.Addresses
import Review.Findings (Finding(..), carrierFacts, backings, slotClaims)
import Review.Hash
import Review.Interpretation
import qualified Functorium.Law.Source as Source
import Review.Policy
import Review.Print
import Review.Stored

rejected :: String -> Either String a -> IO ()
rejected why (Left msg) | why `isInfixOf` msg = pure ()
rejected why (Left other) = fail ("Expected rejection mentioning " ++ why ++ ", got " ++ other)
rejected why (Right _) = fail ("Review did not reject " ++ why)

invalid :: String -> [Fact] -> IO ()
invalid why xs = do
  result <- try (evaluate (T.length (render xs))) :: IO (Either ErrorCall Int)
  case result of
    Left err | why `isInfixOf` displayException err -> pure ()
    _ -> fail ("Review did not detect " ++ why)

check :: IO ()
check = do
  let expect ok msg = unless ok (fail msg)
      rename key row = put "renamed" (get row key) (without [key] row)
      failsRename :: (FromJSON a, ToJSON a, Eq a) => T.Text -> a -> Bool
      failsRename key row = fromJSON (toJSON row) == Success row &&
        case fromJSON (rename key (toJSON row)) `asTypeOf` Success row of
          Error _ -> True
          Success _ -> False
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
  a <- either fail pure (exported changed)
  b <- either fail pure (exported (payload [False,False]))
  rejected "Refactor changed exported fields" (assess a b ["refactor"])
  expect (assess a b [] == Right "export changed") "Missed an export-only change"
  -- A revision reader supplies bytes. Unknown fields in either file
  -- must follow the same rejection path as a local authored edition.
  let source = "{\"readings\":[],\"archive\":[],\"unread\":[]}"
      files raw logBytes path = case path of
        "record/readings.json" -> pure raw
        "record/judgements.json" -> pure logBytes
        _ -> fail ("Unexpected authored input " ++ path)
      refused path reader = do
        result <- tryIOError (L.readRecordFiles reader "record")
        case result of
          Left e | path `isInfixOf` displayException e -> pure ()
          _ -> fail ("Invalid historical input accepted: " ++ path)
  _ <- L.readRecordFiles (files source "[]") "record"
  refused "readings.json" (files "{\"future\":true}" "[]")
  refused "judgements.json" (files source "[{\"future\":true}]")
  -- A release URL may be given or inferred. Keep the author's choice
  -- across active and archived documents even when their names coincide.
  let release version = object ["documentId" .= String "release", "pin" .= C.Release "base" version,
          "citation" .= C.Citation "Title" [] Nothing "https://hackage.haskell.org/package/base-1",
          "entries" .= ([] :: [Value])]
      explicit = release "1"
      inferred = over "citation" (without ["url"]) (release "2")
      documents active old = object ["readings" .= [object ["document" .= active]],
                      "archive" .= [object ["document" .= old]],"unread" .= ([] :: [Value])]
      readDocs active old = files (BL.toStrict (encode (documents active old))) "[]"
  mapM_ (\k -> refused "readings.json" (readDocs (rename k explicit) inferred))
    ["documentId","pin","citation"]
  refused "readings.json" (readDocs inferred (over "citation" (rename "url") explicit))
  refused "readings.json" (readDocs (release "2") inferred)
  refused "readings.json" (readDocs explicit (put "pin" (toJSON (C.Doi "paper" "digest")) inferred))
  docs@(L.RecordFiles tree logRows _) <- L.readRecordFiles (readDocs explicit inferred) "record"
  let emptyBook = F.Normal [] [] []
      expectedReadings = documents explicit inferred
  decoded <- either fail pure (publishedRecord tree logRows emptyBook)
  expect (restore (recordFacts decoded) == expectedReadings) "Typed record lost authored citation URLs"
  let linked = over "citation" (put "url" "https://hackage.haskell.org/package/base-2") inferred
  expect (map (toJSON . C.publicationLinks) (R.archive decoded) == [object ["document" .= linked]])
    "Publication lost its pinned citation URL"
  printed <- either fail pure (stored docs M.empty emptyBook)
  restored <- either fail pure (maybe (Left "Missing record") parseRows (M.lookup "record" printed))
  expect (restore restored == expectedReadings) "Review changed authored citation URLs"
  let absent :: FromJSON a => T.Text -> a -> Value -> Bool
      absent field witnessValue original =
        case fromJSON (put field Null original) `asTypeOf` Success witnessValue of
          Error msg -> "Omit absent field" `isInfixOf` msg
          _ -> False
  let k = R.Address (T.replicate 64 "a")
      p = R.Window k "A\nquotation\twith \"escapes\"" (Just (C.Site 3 Nothing))
      d = C.DocumentReading (C.Document "id" (C.Citation "Title" [] Nothing "url")
                          (C.Doi "doi" "hash") [(C.Section "A",p:|[])])
      pending :: C.Reading R.Window
      pending = C.ModuleReading C.Base "1" (C.ModuleDocs "M" [] [] [] [] [] [("unread",Nothing),("empty",Just [])])
      record = R.Record [d,pending] [] []
      rows = recordFacts record
  -- Independently computed content addresses. Swapping two real IDs
  -- preserves the set of abbreviations but attaches each to the wrong text.
  let firstKey = "4b1136cc0abc1f3e9a6f772eb7ed60bfe542bc0a935cbe6d9c7e69d9c2404a6b"
      secondKey = "7ee411c6fcf076ac42605d72ec8a84a5b7b2411e22ddfb69042169ec58ba5df1"
      readingOf xs = C.ModuleReading C.Base "1" (C.ModuleDocs "Demo" xs [] [] [] [] [])
      sourceBlock = Source.Source [readingOf [Source.Quote "First" Nothing,Source.Quote "Second" Nothing]] [] [] M.empty
      atLine key txt i = F.WordsAt (T.take 16 key,1) txt (Just (C.Site i Nothing)) [] []
      receipt key = R.Judgement (R.Address key) Nothing (R.Reference (C.ModuleTarget "M") "note" :| [])
                      (R.Judged "Reader" "2027-01-01T00:00:00Z")
      decisions = [R.Batch "Reader" "2027-01-01" "Review" (receipt firstKey :| [receipt secondKey])]
      recover a b = publishedRecord sourceBlock decisions
        (F.Normal [readingOf [atLine a "First" 1,atLine b "Second" 2]] [] [])
  _ <- either fail pure (recover firstKey secondKey)
  rejected "published position" (recover secondKey firstKey)
  let unlocated = object ["readings" .= [fmap (const (object ["quotationText" .= String "missing"])) d],
                          "archive" .= ([] :: [Value]),"unread" .= ([] :: [Value])]
  rejected "published position" (publishedRecord (decodeAs unlocated) [] (F.Normal [] [] []))
  expect (unordered (restore rows) == unordered (restore (reverse rows))) "Source order changed the review"
  expect (restore rows /= restore (filter ((/= "visited") . headKey) rows)) "Lost a visit"
  expect (restore rows /= restore (filter ((/= "passage") . headKey) rows)) "Lost a passage"
  let batch :: Maybe Int -> T.Text -> R.Batch (F.Proposition,F.CreditF F.Selection)
      batch n why = R.Batch "Reader" "2027-01-01" "Review" (R.Judgement k n
                    (R.Reference (C.ModuleTarget "M") why :| []) (R.Judged "Reader" "2027-01-01T00:00:00Z") :| [])
      ledger = revisions [batch Nothing "first"]
      adjust n = ledger ++ drop 1 (revisions [batch (Just n) "second"])
      before = M.fromList [("record",render rows),("judgements",render ledger),("interpretation",encoded)]
      changed = M.insert "interpretation" "" before
      amend ds = M.insert "judgements" (render ds) changed
  expect (assess before before [] == Right "unchanged") "Identical catalogue changed"
  let content = M.insert "content" encoded before
      declared xs = assess before changed xs
  rejected "Conflicting" (declared ["interpretation","content"])
  rejected "Unknown" (declared ["interpretaton"])
  rejected "Unknown" (declared [""])
  rejected "Refactor changed catalogue facts" (declared ["refactor"])
  rejected "Refactor changed catalogue facts" (assess before content ["refactor"])
  rejected "Refactor changed catalogue facts" (assess before (amend (adjust 1)) ["refactor"])
  rejected "without new" (declared [])
  rejected "without new" (declared ["content"])
  rejected "without new" (assess before (M.insert "content" encoded changed) [])
  expect (declared ["interpretation","interpretation"] ==
          Right "interpretation changed, declared interpretation") "Lost interpretation change"
  expect (assess before before ["content"] == Right "unchanged, unused declaration content" &&
          assess before content ["interpretation"] ==
          Right "editorial content changed, unused declaration interpretation") "Unused declaration hidden"
  expect (assess before before ["refactor"] == Right "unchanged, declared refactor") "Refactor rejected"
  expect (assess before (amend (adjust 1)) [] == Right "new source or judgement, interpretation changed") "Revision rejected"
  rejected "Removed or edited record" (assess before (M.insert "record" "" before) [])
  rejected "edited judgements" (assess before (amend (revisions [batch Nothing "rewritten"])) [])
  rejected "Missing judgement predecessor" (assess before (amend (adjust 2)) [])
  -- Change one layer at a time. An interpretation change in the same
  -- fixture must not mask missing record or judgement guards.
  let extra = (["target","new"],Bool True)
      reading = M.insert "record" (render (extra:rows))
      revision = M.insert "judgements" (render (adjust 1))
      wrong (["judgement",key,Number 2],v) = (["judgement",key,Number 3],v)
      wrong fact = fact
  let editDecision f (key@["judgement",_,_],v) = (key,f v)
      editDecision _ row = row
      badDecision f = assess before (amend (ledger ++ map (editDecision f) (drop (length ledger) (adjust 1)))) []
  rejected "renamed" (badDecision (rename "decision"))
  rejected "renamed" (badDecision (over "decision" (rename "supersedes")))
  rejected "renamed" (badDecision (over "decision" (rename "recorded")))
  rejected "Wrong judgement revision" (assess before (amend (map wrong (adjust 1))) [])
  rejected "Truncated review" (assess before (M.adjust (<> "truncated") "judgements" before) [])
  rejected "Refactor changed catalogue facts" (assess before (reading before) ["refactor"])
  rejected "Refactor changed catalogue facts" (assess before (revision before) ["refactor"])
  rejected "Removed or edited record" (assess before (M.delete "record" before) ["content"])
  rejected "edited judgements" (assess before (M.delete "judgements" before) ["interpretation"])
  expect (assess before (reading changed) [] == Right "new source or judgement, interpretation changed" &&
          assess before (reading changed) ["content"] ==
            Right "new source or judgement, interpretation changed, declared content" &&
          assess before (revision changed) ["interpretation"] ==
            Right "new source or judgement, interpretation changed, unused declaration interpretation")
    "Lost the evidence for an interpretation change"
  expect (assess before content ["content"] == Right "editorial content changed, declared content" &&
          assess before (revision before) ["content"] == Right "new source or judgement, declared content" &&
          assess a b ["content"] == Right "export changed, unused declaration content")
    "Misclassified the content declaration"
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
  let claimAt x = F.LawAt (C.LawRef (C.ClassOwner (C.ExternalClass x)) alias) C.Every C.Strictly
  expect (public (qualify names (claimAt alias)) == public (claimAt ident)) "Changed law name"
  invalid "Unknown stored class" [(["class"],public (qualify names (claimAt "unknown")))]
  let fill x = F.Hierarchy (C.FillSlot x (C.ExternalClass ident) (C.ViaEffect x))
  expect (public (qualify names (fill "Band")) == public (fill label)) "Slot binding lost a class"
  let classRef = C.LawRef (C.ClassOwner (C.ExternalClass ident)) alias
      region = L.Region "Maybe" (Left 2) 4
      example = L.Report classRef ["Maybe"] region 3 2 Nothing Nothing
  expect (failsRename "class" (C.ClassOwner (C.ExternalClass ident)) &&
          failsRename "lawOwner" classRef && failsRename "carrier" region && failsRename "domain" example)
    "Renamed class, law or shape field was accepted"
  let symbol name = C.Builtin name (C.Global "M" (Just 0))
      block i = let ref = C.Symbol i
                in X.Block (C.SetOwner C.ApplyTransformation)
                   [C.Law "test" [] (C.Conclusion (C.Lambda (C.Match ref []:|[]) (C.Ref ref)) (C.Ref ref) [])]
      one = lawFacts [symbol "C"] [block 0]
  expect (one == lawFacts [symbol "A",symbol "C"] [block 1]) "Renumbering symbols changed the law"
  expect (one /= lawFacts [symbol "B"] [block 0]) "Renaming a symbol did not change the law"
  invalid "Unknown law symbol" (lawFacts [symbol "C"] [block 1])
  let graph = H.Projection [] [] [] M.empty [] M.empty M.empty M.empty M.empty M.empty M.empty
      law = C.LawRef (C.SetOwner C.ApplyTransformation) "test"
      reference = ("source" :: T.Text,2 :: Int)
      reading = C.LocalReading [C.Dated "2026-12-01" Nothing Nothing
                  (F.WordsAt reference "claim" Nothing [] [])]
      statement = F.Credit C.States C.Fails Nothing Nothing Nothing Nothing
      traces = backings graph (F.Normal [reading]
        [F.Row (F.LawAt law (C.Heads [["x"]]) C.Strictly) [(fst reference,statement)] [] Nothing] [])
      carrier h = carrierFacts traces [(law,C.AllInstances,[],C.ByType,[([h],C.ByType,C.Falsified)])]
  expect (carrier "x" == Right [(OnCarrier law ["x"] C.ByType C.Falsified,[reference])])
     "Lost a carrier finding, verdict or judgement revision"
  rejected "No judgement" (carrier "y")
  let atlas = C.Atlas [] M.empty [] [] [] "" [] [] []
              Null [] (P.Report [] M.empty M.empty M.empty [] [] [])
      extra = object ["futureFact" .= True]
      cls name = decodeAs (object ["$class" .= String ("class/p/M/" <> name)])
      superclass = C.Superclass (cls "Parent") (cls "Unzip") "constraint" [] [] True
      withEdge edge = atlasFingerprint atlas {C.atlasSuperclasses = [edge]}
      decodeEntry field entries = fromJSON (put field (toJSON (entries :: [Value])) (toJSON (atlas :: C.Atlas))) :: Result C.Atlas
      malformed field entry = case decodeEntry field [entry] of
        Error _ -> True
        Success _ -> False
      fingerprint field entries = case decodeEntry field entries of
        Error msg -> error msg
        Success a' -> atlasFingerprint a'
      term = object ["binders" .= ([]::[Value]),"context" .= ([]::[Value]),"body" .= object []]
      node name = object ["id" .= String name,"name" .= String name,"signature" .= String "a","term" .= term]
      provision origin = object ["basis" .= String origin,"class" .= (cls "Parent" :: C.ClassId),"operation" .= String "id",
                            "display" .= String "a","signature" .= String "a","term" .= term,
                            "witness" .= String "f","owner" .= object []]
      table name = object ["id" .= String name,"name" .= String name,"shape" .= String "s","rows" .= ([]::[Value])]
      retitle field v = put field (String "changed") v
  expect (withEdge superclass /= atlasFingerprint atlas &&
          withEdge superclass /= withEdge superclass {C.superclass = cls "Other"})
    "A prerequisite was dropped from the edition hash"
  let report = C.atlasParallel atlas
      trial = P.Trial ["m","n"] (P.TrialDomain "x" (Left 2) [] Nothing) law "Sample" 2 Nothing Nothing
      slot = P.Slot "role" "base" "Covariant" [] "m" ["m","n"] M.empty [law] [trial] []
      selected = slotClaims report { P.reportSlots = M.singleton "s" slot }
  expect (selected (E.Paired "x" "test" "m" "n") == Right "law/ApplyTransformation/test")
    "Wrong law for the selected trial"
  rejected "Missing trial" (selected (E.Paired "y" "test" "m" "n"))
  rejected "Missing trial" (selected (E.Paired "x" "test" "n" "m"))
  rejected "Missing trial" (selected (E.Single "x" "test" "m"))
  expect (case fromJSON (put "futureFact" Null (toJSON report)) :: Result P.Report of
            Error _ -> True
            Success _ -> False) "Unclassified parallel report field"
  expect (malformed "provisions" (without ["basis"] (provision "derived")) &&
          malformed "provisions" (provision "unsupported"))
    "Accepted an unclassified provision"
  expect (malformed "operations" (put "futureFact" Null (node "a")) &&
          malformed "operations" (without ["term"] (node "a")))
    "Accepted an unclassified operation"
  expect (malformed "slices" (without ["rows"] (table "fixed")) &&
          malformed "slices" (put "cells" (toJSON ([]::[Value])) (table "closed")) &&
          malformed "slices" (put "futureFact" Null (table "fixed")))
    "Accepted an unclassified or incomplete slice"
  let ops = fingerprint "operations"
  expect (ops [node "z",node "a"] == ops [node "a",node "z"] &&
          all (\field -> ops [node "a"] /= ops [retitle field (node "a")]) ["name","signature"])
    "Operation ordering or material escaped the edition hash"
  expect (fingerprint "provisions" [provision "declared"] == atlasFingerprint atlas &&
          fingerprint "provisions" [provision "derived"] /= atlasFingerprint atlas)
    "Lost the distinction between declared and derived provisions"
  let tables = map table ["closed","fixed","future-inferred"]
  expect (map (`opt` "rows") (many "slices" (fingerprint "slices" tables)) ==
          [Just (toJSON ([]::[Value])),Nothing,Nothing])
    "The edition hash must retain only seeded table rows"
  expect (malformed "interactions" extra) "Unclassified interaction"
  let note = N.Note "n" ident "Question?" "Explanation" "Question" "Argument" [] [] N.Headline Nothing Nothing
      stop = E.Milestone "s" "Stop" "" [] [] Nothing Nothing (Just ["a"]) Nothing Nothing
      book n s = editorial [n] (E.Journey [s] M.empty)
      initial = book note stop
  let decision :| _ = R.judgements (batch Nothing "first")
      cite = C.Citation "Title" [] Nothing "url"
  expect (absent "reading" stop (toJSON stop) && absent "year" cite (toJSON cite)
          && absent "supersedes" decision (toJSON decision))
    "An explicit null changed on re-encoding"
  expect (fromJSON (toJSON pending) == Success pending) "Lost positional null in an unvisited slot"
  expect (initial /= book note stop{E.milestoneIntroduced=Nothing}) "Lost introduced files"
  expect (initial /= book note{N.headline="Why?"} stop) "Lost headline"
  expect (initial /= book note stop{E.milestoneExtensions=Just [E.Extension "rev" "Later"]}) "Lost extension"
  let emptyAtlas = object [k .= ([] :: [Value]) | k <- ["superclasses","operations","provisions","slices"]]
      partial = object ["concepts" .= object [],"atlas" .= emptyAtlas]
      package = C.Archive (json partial) "[]" "{}" "[]"
      bytes = encode package
  rejected "Invalid catalogue" (edition bytes)
  expect (all (\field -> failsRename field package)
          ["catalogue.json","operations.json","guide.json","comparisons.json"])
    "Renamed publication file was accepted"
  rejected "renamed" (edition (encode (rename "guide.json" (toJSON package))))
  expect (digest "abc" == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad") "Wrong publication digest"
  where
    headKey (h:_,_) = h
    headKey _ = error "Empty review key"
