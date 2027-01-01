{-# LANGUAGE OverloadedStrings #-}
{-# OPTIONS_GHC -Werror=incomplete-patterns #-}
-- | Compare stable facts, including unread targets, empty slots,
-- archival and superseded decisions. A visit is distinct from a slot.
module Review.Stored (stored, recordFacts, restore, unordered, revisions, canonicalLedger) where

import Control.Monad (unless)
import Data.Aeson.Types (parseEither)
import Data.Aeson hiding (pairs,decode)
import qualified Data.ByteString.Lazy as BL
import Data.Foldable (toList)
import Data.List (sort)
import qualified Data.Map.Strict as M
import Functorium.Law (Reading(..),ModuleF(..),ClassF(..),DocumentF(..),OtherClass(..),Dated(..))
import Functorium.Law.Facts (Proposition,CreditF,Selection,WordsAt(..))
import qualified Functorium.Law.Facts as F
import Functorium.Law.Record
import Functorium.Law.Source (reviewed)
import Review.Addresses
import Review.Print

type Ledger = [Batch (Proposition,CreditF Selection)]

recordFacts :: Record -> [Fact]
recordFacts (Record active old pending) =
  [(["target",String key,toJSON edition],Bool True) | (key,edition) <- pending] ++
  concatMap (source False) active ++ concatMap (source True) old
  where
    flag k = (k,Bool True)
    source archived row =
      let root k body = [flag ("archived":k) | archived] ++ body
      in case row of
        LocalReading xs ->
          let k = ["functorium"]
          in root k (flag k:[pass k entry ["observation" .= without ["entry"] (toJSON x)] |
                              x@(Dated _ _ _ entry) <- xs])
        DocumentReading (Document name cite edition entries) ->
          let d = ["document",String name,toJSON edition]
          in root d $ flag ["target",String name,toJSON edition] :
             (d,object ["citation" .= cite]) :
             concat [slot (d ++ [toJSON loc]) (Just (toList ps)) | (loc,ps) <- entries]
        ModuleReading pkg version (ModuleDocs name header sections classes instances extra functions) ->
          let m = ["module",toJSON pkg,String version,String name]
              home kind key = m ++ [kind,key]
              cls subject docs methods = slot subject docs ++
                concat [slot (subject ++ [String method]) ps | (method,ps) <- methods]
              pairs table rows = concat [slot (home table (String key)) ps | (key,ps) <- rows]
          in root m $ flag m : slot (m ++ ["header"]) (Just header)
              ++ pairs "sections" (map (fmap Just) sections)
              ++ pairs "instances" (map (fmap Just) instances)
              ++ pairs "functions" functions
              ++ concat [cls (home "classes" (unmark (toJSON key))) (Just ps) (map (fmap Just) methods) |
                         ClassDocs key ps methods <- classes]
              ++ concat [cls (home "additional" (String key)) ps methods | OtherClass key ps methods <- extra]
    slot k rows = flag ("slot":k) : case rows of
      Nothing -> []
      Just ps -> flag ("visited":k) : [pass k p [] | p <- ps]
    pass k p@(Window (Address key) _ _) meta =
      (["passage",String key],object (["slot" .= k,"passage" .= without ["address"] (toJSON p)] ++ meta))

-- Reassemble the tree from printed facts alone. Use the same independent
-- order-insensitive comparison for both complete authored trees.
restore :: [Fact] -> Value
restore rows = object ["readings" .= partition False,"archive" .= partition True,
                       "unread" .= [ks | ("target":ks,_) <- rows,not (has ("document":ks))]]
  where
    table = M.fromList rows
    has = flip M.member table
    slots = M.fromListWith (++) [(reverse key,[name]) | ("slot":path,_) <- rows,name:key <- [reverse path]]
    windows = M.fromListWith (++) [(get p "slot",[(put "address" a (get p "passage"),p)]) |
                                   (["passage",a],p) <- rows]
    children k = M.findWithDefault [] k slots
    passages k = M.findWithDefault [] (toJSON k) windows
    docs k | has ("visited":k) = toJSON (map fst (passages k))
           | otherwise = Null
    pairs k = [[a,docs (k++[a])] | a <- children k]
    partition old = [entry | (k,v) <- rows,has ("archived":k) == old,entry <- case k of
      ["functorium"] -> [object ["functorium" .= [put "entry" e (get p "observation") | (e,p) <- passages k]]]
      ["document",name,pin] -> [object ["document" .= put "documentId" name
                             (put "pin" pin (put "entries" (toJSON (pairs k)) v))]]
      ["module",pkg,ver,name] ->
        [object ["package" .= pkg,"version" .= ver,"module" .= object
          ["name" .= name,"header" .= docs (k++["header"]),
           "sections" .= pairs (k++["sections"]),"instances" .= pairs (k++["instances"]),
           "functions" .= pairs (k++["functions"]),
           "classes" .= [object ["name" .= c,"doc" .= docs key,"methods" .= pairs key]
             | c <- children (k++["classes"]),let key=k++["classes",c]],
           "additional" .= [[c,docs key,toJSON (pairs key)] | c <- children (k++["additional"]),let key=k++["additional",c]]]]]
      _ -> []]

unordered :: Value -> Value
unordered = over "readings" readings' . over "archive" readings' . over "unread" ordered
  where
    ordered Null = Null
    ordered xs = toJSON (sort (items xs))
    pairs = ordered . values (\v -> let (k,ps) = decodeAs v :: (Value,Value) in toJSON (k,ordered ps))
    readings' = ordered . values (over "functorium" ordered . over "document" (over "entries" pairs) . over "module" mdl)
    mdl = over "header" ordered . over "sections" pairs . over "instances" pairs . over "functions" pairs
        . over "classes" (ordered . values (over "doc" ordered . over "methods" pairs))
        . over "additional" (ordered . values (\v -> let (k,docs,ms) = decodeAs v :: (Value,Value,Value)
                                                       in toJSON (k,ordered docs,pairs ms)))

revisions :: Ledger -> [Fact]
revisions batches = concat
  [ let batch = toJSON (by,day,why)
    in (["batch",batch],without ["judgements"] (toJSON b)) :
       [(["judgement",String p,toJSON (maybe 1 (+1) prev)],
          object ["batch" .= batch,"decision" .= without ["passage"] (toJSON d)])
        | d@(Judgement (Address p) prev _ _) <- toList ds]
  | b@(Batch by day why ds) <- batches]

restoreLedger :: [Fact] -> Value
restoreLedger rows = toJSON
  [put "judgements" (toJSON (M.findWithDefault [] k grouped)) batch | (["batch",k],batch) <- rows]
  where
    grouped = M.fromListWith (++) [(get body "batch",[put "passage" p (get body "decision")])
                                  | (["judgement",p,_],body) <- rows]

canonicalLedger :: Names -> Value -> Either String Value
canonicalLedger names old = do
  let canonical = qualify names old
  unless (old == canonical || qualify (M.fromList [(v,k) | (k,v) <- M.toList names]) canonical == old)
    (Left "Irreversible class migration")
  pure canonical

stored :: Value -> Value -> Names -> F.Normal -> Either String Layers
stored raw rows names (F.Normal sources _ _) = do
  let old = values (without ["inheritedFrom"]) rows
      normal = sorted . map (over "judgements" (sorted . items)) . items
      decode :: FromJSON a => Value -> Either String a
      decode = eitherDecode . encode
      positions = [(text,at,key) | source <- sources,WordsAt (key,_) text (Just at) _ _ <- toList source]
  canonical <- canonicalLedger names old
  ledger <- decode canonical
  record <- if any (maybe False (const True) . flip opt "address") (passages raw)
    then do
      (rs,archived,waiting,_) <- parseEither parseSource raw
      pure (Record rs archived waiting)
    else reviewed (BL.toStrict (encode raw)) ledger positions
  -- The publication derives a URL from a Git or release pin. Preserve
  -- whether the original citation actually contained that field.
  let authored = M.fromList [((get d "documentId",get d "pin"),get d "citation") |
                    part <- ["readings","archive"],r <- many part raw,Just d <- [opt r "document"]]
      preserve (k@["document",name,pin],v) =
        let cite = authored M.! (name,pin)
        in (k,over "citation" (if opt cite "url" == Nothing then without ["url"] else id) v)
      preserve fact = fact
      original r = over "document" (\d -> put "citation" (authored M.! (get d "documentId",get d "pin")) d) r
      input = over "readings" (values original) (over "archive" (values original) (unmark (toJSON record)))
  lines' <- checked (map preserve (recordFacts record))
  decoded <- parseRows lines'
  unless (unordered (restore decoded) == unordered input) (Left "Reading lost data in print")
  decisions <- checked [(k,qualify names (unmark x)) | (k,x) <- revisions ledger]
  recovered <- restoreLedger <$> parseRows decisions
  unless (normal canonical == normal recovered) (Left "Judgement lost data in print")
  material <- checked $
    [(["address",key],maybe (object []) (\s -> object ["firstLine" .= get s "firstLine"]) (opt p "site"))
     | p <- passages raw,Just key <- [opt p "address"]] ++
    [(["batch",toJSON i],object ["inheritedFrom" .= origin]) |
      (i,b) <- zip [0::Int ..] (items rows),Just origin <- [opt b "inheritedFrom"]]
  pure $ M.fromList [("record",lines'),("judgements",decisions),("materialised",material)]
  where
    passages p | Just _ <- opt p "quotationText" = [p]
    passages (Object o) = concatMap passages o
    passages (Array xs) = concatMap passages xs
    passages _ = []
