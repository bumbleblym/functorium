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
import qualified Functorium.Model as C
import qualified Functorium.Law.Record as R
import qualified Functorium.Law.Facts as F
import Review.Print (values)

type Names = M.Map Text Text

-- At the print boundary erase class tags, including tagged dictionary
-- keys. Only the exporter's class decoder decides what a reference is.
public :: ToJSON a => a -> Value
public = unmark . toJSON

classKey :: C.ClassId -> Text
classKey = C.conceptKey . C.Class

unmark :: Value -> Value
unmark v@(Object o) = case fromJSON v of
  Success c -> String (classKey c)
  Error _ ->
    let key k | Just name <- T.stripPrefix "$" (K.toText k)
              , Success c <- fromJSON (String name) = K.fromText (classKey c)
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

-- Use the same traversal as the exporter. Only the direction of the
-- dictionary changes. Law names, descriptions and quoted text are opaque.
qualify :: Names -> F.Proposition -> F.Proposition
qualify ns = F.mapRoutes (named ns) (claim ns) (qualifiedClass ns)

qualifiedClass :: Names -> C.ClassId -> C.ClassId
qualifiedClass ns = C.ExternalClass . resolve ns . classKey

qualifyStatement :: Names -> R.Statement (F.Proposition,F.CreditF a)
                 -> R.Statement (F.Proposition,F.CreditF a)
qualifyStatement ns statement = case statement of
  R.Assertion (p,c) ->
    R.Assertion (qualify ns p,c {F.witness = change p <$> F.witness c})
  R.Reference t why -> R.Reference (target t) why
  R.Coverage item -> R.Coverage (case item of
    C.Explains cls -> C.Explains (qualifiedClass ns cls)
    C.Summary cls -> C.Summary (qualifiedClass ns cls)
    C.StatedType cls m -> C.StatedType (qualifiedClass ns cls) m
    C.StatedInstance cls h -> C.StatedInstance (qualifiedClass ns cls) h
    C.Omitted{} -> item
    C.Outside{} -> item
    C.Judges{} -> item
    C.Proposes{} -> invalid
    C.Written{} -> invalid
    C.Original{} -> invalid
    C.Refers{} -> invalid
    C.Models{} -> invalid
    C.ExpectationFor{} -> invalid)
  where
    invalid = error "A coverage note cannot assert a proposition"
    change _ w | "model/" `T.isPrefixOf` w = claim ns w
    change (F.LawAt (C.LawRef (C.ClassOwner c) _) _ _) w =
      witness (classKey c) (resolve ns (classKey c)) w
    change _ w = w
    target t = case t of
      C.ClassTarget cls -> C.ClassTarget (qualifiedClass ns cls)
      C.Within parent loc -> C.Within (target parent) loc
      C.ModuleTarget{} -> t
      C.DocumentTarget{} -> t

dictionary :: C.Catalogue -> F.Normal -> Names
dictionary catalogue normal
  | M.size labels /= length names = error "Ambiguous stored class"
  | not (M.disjoint labels aliases) = error "Ambiguous hierarchy name"
  | otherwise = labels <> aliases
  where
    names = [(anchor,C.conceptKey k) | (k,C.Typeclass _ _ _ anchor _ _) <- M.toList (C.concepts catalogue)]
    labels = M.fromList names
    aliases = M.fromList [(n,"class/functorium/Functorium.Hierarchy/" <> n) |
      F.Row (F.Hierarchy (C.Introduce n _)) _ _ _ <- F.propositions normal,not ("class/" `T.isPrefixOf` n)]
