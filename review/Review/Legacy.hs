{-# LANGUAGE OverloadedStrings #-}
-- | Frozen adapters for the pre-ledger and pre-address formats in Git.
-- No current reading is interpreted here. Validate migrations in both
-- directions before handing the reduced record to the current decoder.
module Review.Legacy (split, attest, transfer, qualify, condense, corrections,
                      passages, checkAddresses, entries, signed, layers, modifyEach) where
import Data.Aeson
import qualified Data.Aeson.Key
import qualified Data.Map.Strict as M
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import qualified Data.Text as T
import qualified Functorium.Law.Source as Source
import qualified Functorium.Law.Record as R
import Review.Addresses (qualifiedLedger)
import Review.Print

layers :: Value -> [Value]
layers v = many "readings" v ++ maybe [] items (opt v "archive")

modifyEach :: Text -> (Value -> Value) -> Value -> Value
modifyEach k f = over k (values f)

entries :: Value -> [Value]
entries r = [x | reading <- layers r, Just rows <- [opt reading "functorium"], x <- items rows]

-- In the original allocation a local address included its sequence number.
-- Use that number only while replaying the transfer.
passages :: Value -> [([Value],Value)]
passages = concatMap collect . layers
  where
    collect r | Just logRows <- opt r "functorium" =
      [(["functorium",toJSON i,fromMaybe Null (opt x "date")],fromMaybe x (opt x "entry"))
        | (i,x) <- zip [1::Int ..] (items logRows)]
    collect r | Just d <- opt r "document" =
      [( [get d "pin",get d "documentId",pos],p) | pair <- many "entries" d,
       [pos,ps] <- [items pair], p <- items ps]
    collect r = let
      m = get r "module"
      home = [get r "package",get r "version",get m "name"]
      at path xs = [(home ++ path,p) | xs /= Null, p <- items xs]
      named path rows = concat [at (path++[n]) ps | row <- items rows, [n,ps] <- [items row]]
      cls c = let path = ["class",get c "name"]
              in at path (get c "doc") ++ named path (get c "methods")
      extra row = case items row of
        [n,ps,ms] -> at ["additional",n] ps ++ named ["additional",n] ms
        _ -> error "Invalid historical subject"
      in at ["header"] (get m "header") ++
         concat [named [String k] xs | k <- ["sections","instances","functions"], Just xs <- [opt m k]] ++
         concatMap cls (many "classes" m) ++ maybe [] (concatMap extra . items) (opt m "additional")

coordinates :: [Value] -> Value -> Value
coordinates slot p = toJSON (Source.address slot (decodeAs <$> opt p "site") (str (get p "quotationText")))

checkAddresses :: Value -> Bool
checkAddresses r = all (\(k,p) -> coordinates k p == get p "address") (passages r)

kinds :: [(Text,Value)]
kinds = [("attributions","assertion"),("references","reference"),("notes","coverage")]

signed :: Value -> [Value]
signed p = [object ["kind" .= tag,"contents" .= x] | (field,tag) <- kinds,x <- many field p]

isPackage :: Value -> Bool
isPackage v = opt v "kind" `elem` map Just ["release","moduleSource","releaseFile"]

-- Restore inline statements and erase precisely the version fields added
-- in the split. Check the pairing, order, address and inverse independently.
split :: Value -> Value -> Value -> Bool
split inline record ledger =
  null (many "archive" record) && checkAddresses record &&
  length rows == M.size table &&
  map (\(_,p) -> get p "address") ps == map (\x -> get x "passage") rows &&
  inverse (without ["archive"] record) == inline &&
  all (\j -> let body = many "statements" j in not (null body) &&
         j == object ["passage" .= get j "passage","statements" .= signed (restore (get j "passage"))]) rows
  where
    ps = passages record
    rows = case items ledger of
      [batch] -> many "judgements" batch
      _ -> error "Expected one transferred batch"
    table = M.fromList [(get j "passage",many "statements" j) | j <- rows]
    restore k = object [key .= [get s "contents" | s <- table M.! k, get s "kind" == tag]
                       | (name,tag) <- kinds,let key = fromStringKey name]
    fromStringKey = Data.Aeson.Key.fromText
    inverse x | Just k <- opt x "address", Object decisions <- restore k,
                Object p <- without ["address"] x = values inverse (Object (p <> decisions))
              | Just _ <- opt x "module", Just _ <- opt x "version" = values inverse (without ["version"] x)
              | isPackage x = over "contents" (\args -> case items args of
                  pkg:_:more -> toJSON (pkg:more)
                  _ -> error "Short package pin") x
              | otherwise = values inverse x

-- Compare complete decisions against earlier readings. Only chronology
-- and ordinal allocation are irrelevant to a local statement's identity.
attest :: Value -> [(Text,Text,Value)] -> M.Map Value R.Recorded
attest first history = M.fromList [(key,earliest M.! subject) | (key,subject) <- identities (last history)]
  where
    releases = M.fromList (packages first)
    packages v | isPackage v, pkg:version:_ <- many "contents" v = [(pkg,version)]
    packages v | Just pkg <- opt v "package", Just ver <- opt v "version" = (pkg,ver) : nested v
    packages v = nested v
    nested (Object o) = concatMap packages o
    nested (Array a) = concatMap packages a
    nested _ = []
    pinned x | isPackage x = over "contents" (\args -> case items args of
                 pkg:rest -> toJSON (pkg:releases M.! pkg:rest)
                 _ -> error "Short package pin") x
             | Just pkg <- opt x "package", Just _ <- opt x "module" =
                 put "version" (releases M.! pkg) (values pinned x)
             | otherwise = values pinned x
    identities (_,_,v) = [(coordinates slot p, toJSON (scope slot,opt p "site",get p "quotationText",signed p))
                         | (slot,p) <- passages (pinned v)]
    scope ("functorium":_) = ["functorium"]
    scope slot = slot
    earliest = M.fromListWith (flip const) [(subject,R.Repository rev stamp) |
        row@(rev,stamp,_) <- history, (_,subject) <- identities row]

transfer :: Value -> M.Map Value R.Recorded -> Value -> Value
transfer record dates = values (modifyEach "judgements" update)
  where
    texts = M.fromList [(get p "address",str (get p "quotationText")) | (_,p) <- passages record]
    update j = let k = get j "passage" in
      put "recorded" (toJSON (dates M.! k)) (modifyEach "statements" (amend (texts M.! k)) j)
    amend t s | get s "kind" == "assertion", [prop,credit] <- many "contents" s =
      case opt credit "disposition" of
        Nothing -> put "contents" (toJSON [prop,over "review" (excerpt t) credit]) s
        Just d | get prop "kind" == "lawAt", [law,extent,"Strictly"] <- many "contents" prop,
                 get extent "kind" == "heads", [h] <- many "contents" extent,
                 without ["disposition"] credit == object ["polarity" .= String "Fails","attitude" .= String "States"] ->
          object ["kind" .= String "coverage", "contents" .= object
            ["kind" .= String "judges","contents" .= [law,h,d]]]
        _ -> error "Unrecognised historical disposition"
    amend _ s = s
    excerpt txt v = let raw = str (get v "raw")
                    in case T.splitOn raw txt of
        [before,_] -> put "excerpt" (toJSON [T.length before,T.length raw]) (without ["raw","rendered","printed"] v)
        _ -> error "Missing or ambiguous historical excerpt"

qualify :: Value -> Value -> Value
qualify record = qualifiedLedger (M.fromListWith same [(label,T.intercalate "/" ["class",str (get r "package"),
  str (get m "name"),last (T.splitOn "." label)]) | r <- layers record,Just m <- [opt r "module"],
  c <- many "classes" m,let label = str (get c "name")])
  where same a b | a == b = a
                 | otherwise = error "Ambiguous historical class"

condense :: Value -> Value
condense v | Just _ <- opt v "address" =
               let p = without ["address"] v in case opt p "site" of
                 Just loc | Just via <- opt loc "via" -> put "site" (object ["via" .= via]) p
                 _ -> without ["site"] p
           | otherwise = values condense v

corrections :: Value -> Value
corrections = modifyEach "readings" (over "functorium" fixLog)
  where fixLog xs = values (over "supersedes" (replace (items xs))) xs
        replace rows (Number n) = get (get (rows !! (round n - 1)) "entry") "address"
        replace _ k = k
