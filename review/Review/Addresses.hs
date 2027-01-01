{-# LANGUAGE OverloadedStrings #-}
-- | Resolve references in their original edition. Never substitute text
-- inside quotations or in the suffix naming a particular law or model.
module Review.Addresses where

import Data.Aeson
import qualified Data.Aeson.Key as K
import qualified Data.Aeson.KeyMap as KM
import qualified Data.Map.Strict as M
import Data.Text (Text)
import qualified Data.Text as T
import Review.Print

type Names = M.Map Text Text

-- Class references in the interchange are tagged. Even literal strings
-- shaped like public names remain text in the review.
unmark :: Value -> Value
unmark (Object o) = case KM.lookup "$class" o of
  Just s@(String _) | KM.size o == 1 -> s
  Just _ -> error "Invalid class reference"
  Nothing ->
    let key k | Just name <- T.stripPrefix "$class/" (K.toText k) = K.fromText ("class/" <> name)
              | otherwise = k
        out = KM.fromList [(key k,unmark x) | (k,x) <- KM.toList o]
    in if KM.size out == KM.size o then Object out else error "Duplicate class key"
unmark v = values unmark v

named :: Names -> Text -> Text
named ns x = M.findWithDefault x x ns

resolve :: Names -> Text -> Text
resolve ns x
  | Just y <- M.lookup x ns = y
  | x `elem` M.elems ns = x
  | otherwise = error ("Unknown stored class " ++ T.unpack x)

claim :: Names -> Text -> Text
claim ns raw = case T.splitOn "/" raw of
  "model":rest -> "model/" <> claim ns (join rest)
  "class":(n:rest)
    | null rest || M.member n ns ->
        let y = named ns n
        in join ((if "class/" `T.isPrefixOf` y then y else "class/" <> y):rest)
  tag:xs | tag `elem` ["edge","withdraw","restate","heads"] ->
            let (a,ys) = endpoint xs; (b,zs) = endpoint ys
            in join (tag:a:b:zs)
         | tag `elem` ["law","erratum","slot","explains","retire"] ->
            let (a,ys) = endpoint xs in join (tag:a:ys)
  _ -> raw
  where
    join = T.intercalate "/"
    endpoint ("class":p:m:n:xs) = (named ns (join ["class",p,m,n]),xs)
    endpoint (n:xs) = (named ns n,xs)
    endpoint [] = error "Missing endpoint"

witness :: Text -> Text -> Text -> Text
witness old new original
  | Just suffix <- T.stripPrefix ("search/" <> old <> "/") original = "search/" <> new <> "/" <> suffix
  | Just suffix <- T.stripPrefix ("positions/" <> position old <> "/") original =
      "positions/" <> position new <> "/" <> suffix
  | otherwise = original
  where
    position x | "class/" `T.isPrefixOf` x = x
               | otherwise = "ClassOwner " <> T.filter (/='.') x

-- These argument positions are the frozen vocabulary of the old
-- judgement format, before references were keyed in the authored file.
qualify :: Names -> Value -> Value
qualify names = go
  where
    name = String . named names . str
    required = String . resolve names . str
    address = String . claim names . str
    go raw@(Object _) =
      let base = over "class" required (values go raw)
          args f = over "contents" f base
          first f = args (toJSON . mapFirst f . items)
          tag = maybe "" str (opt base "kind")
      in case tag of
        "assertion" -> args $ \xs -> case (many "contents" raw,items xs) of
          ([prior,_],[p,credit]) ->
            let owner q = case many "contents" q of
                  r:_ -> opt (get r "lawOwner") "class"
                  [] -> Nothing
                change w | "model/" `T.isPrefixOf` str w = address w
                         | get p "kind" == String "lawAt",Just a <- owner prior,Just b <- owner p =
                              String (witness (str a) (str b) (str w))
                         | otherwise = w
            in toJSON [p,over "witness" change credit]
          _ -> error "Malformed assertion"
        t | t `elem` ["explains","summary","classTarget"] -> args required
          | t `elem` ["statedType","statedInstance","methodType","instanceAt","viaMethod"] -> first required
          | t `elem` ["fillSlot","providesSlot"] -> args (toJSON . mapTwo name required . items)
          | t `elem` ["restate","withdraw","requireParent","adjoints","pairFamily"] -> args (values name)
          | t `elem` ["parentsOf","retire","conjunction"] -> args (toJSON . mapTwo name (values name) . items)
          | t `elem` ["viaEffect","viaZip"] -> args name
          | t `elem` ["introduce","operationSlot","derivesOperation"] -> first name
          | t `elem` ["modelAt","mapsLaw","usesWitness"] -> first address
        "worksAs" -> args $ \xs -> let (a,b) = splitAt 2 (items xs) in toJSON (a ++ map name b)
        _ -> base
    go v = values go v
    mapTwo f g (a:b:xs) = f a:g b:xs
    mapTwo _ _ _ = error "Missing judgement arguments"

mapFirst :: (a -> a) -> [a] -> [a]
mapFirst f (x:xs) = f x:xs
mapFirst _ [] = error "Missing judgement argument"

introductions :: [Value] -> Names
introductions ps = M.fromList
  [(n,"class/functorium/Functorium.Hierarchy/" <> n) |
    p <- ps,get p "kind" == String "hierarchy",let h = get p "contents",
    get h "kind" == String "introduce",String n:_ <- [many "contents" h],not ("class/" `T.isPrefixOf` n)]

qualifiedLedger :: Names -> Value -> Value
qualifiedLedger declared ledger = qualify (declared <> introduced) ledger
  where
    introduced = introductions [p | b <- items ledger,j <- many "judgements" b,s <- many "statements" j,
                       get s "kind" == String "assertion",p:_ <- [many "contents" s]]

dictionary :: Value -> Names
dictionary wire
  | M.size labels /= length names = error "Ambiguous stored class"
  | not (M.disjoint labels aliases) = error "Ambiguous hierarchy name"
  | otherwise = labels <> aliases
  where
    names = [(str (get c "anchor"),k) | (k,c) <- index "concepts" wire,get c "kind" == String "class"]
    labels = M.fromList names
    aliases = introductions (map (\p -> get p "proposition") (many "propositions" (get (get wire "lawBook") "facts")))
