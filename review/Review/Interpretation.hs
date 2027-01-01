{-# LANGUAGE OverloadedStrings #-}
{-# OPTIONS_GHC -Werror=incomplete-patterns #-}
-- | The exporter owns the vocabulary. Pattern match the complete product
-- at each split so that extending it requires deciding where to print the
-- new field. Keep whole values at leaves, including additions to them.
module Review.Interpretation (project, editorial, lawFacts, researchFacts) where

import Data.Aeson
import qualified Data.IntMap.Strict as I
import qualified Data.Map.Strict as M
import qualified Functorium.Findings as N
import qualified Functorium.Hierarchy as H
import qualified Functorium.Law.Facts as F
import qualified Functorium.LawExchange as X
import qualified Functorium.Laws as L
import qualified Functorium.Model as C
import qualified Functorium.Research as R
import Review.Addresses
import Review.Atlas
import Review.Findings (Verdict, findingFacts)
import Review.Hash (decodeCatalogue, digest)
import Data.Text (Text)
import Review.Print
import Review.Stored (Snapshot, stored)
import qualified Review.Migration as Migration

public :: ToJSON a => a -> Value
public = unmark . toJSON

conceptFacts :: C.ConceptId -> C.Concept -> [Fact]
conceptFacts k entry = case entry of
  C.Typeclass _home _module occurrence _anchor binders docs ->
    rows docs ["kind" .= String "class","occurrence" .= occurrence,"inferredBinders" .= binders]
  C.Presentation _origin docs -> rows docs ["kind" .= String "presentation"]
  where
    name = String (C.conceptKey k)
    rows (C.Documentation methods _intro _definition _alternative _laws instances _example _detail) kind =
      (["concept",name],object (("operations" .= sorted (map String methods)):kind)) : concatMap headFact instances
    headFact (C.DeclaredInstance key _display _description) = [(["instance",toJSON (name,key)],Bool True)]
    headFact (C.Instance _example _description) = []

relationship :: C.Relationship -> Fact
relationship link = case link of
  C.Equivalence cls form _assumptions -> edge (public cls) (public form)
  C.Conceptual _basis from to _reason -> edge (public from) (public to)
  where edge a b = (["relationship",toJSON [a,b]],without ["classId","presentationId","from","to","reason"] (public link))

-- Traverse the actual term (including patterns) to remove the edition's
-- local symbol numbers. A new constructor cannot hide a reference.
lawFacts :: [C.LawIdentifier] -> [X.Block] -> [Fact]
lawFacts symbols blocks =
  [(["law",public (C.LawRef owner name)],without ["name"] (public (fmap reference law))) |
    X.Block owner definitions <- blocks,law@(C.Law name _premises _terms) <- definitions]
  where
    table = I.fromList (zip [0..] symbols)
    reference (C.Symbol i) = maybe (error "Unknown law symbol") id (I.lookup i table)

bookFacts :: Names -> (Value -> Value) -> X.Exchange -> [Fact]
bookFacts ns address (X.Exchange _pinKinds symbols blocks contexts parameters
                    (F.Normal _readings propositions _unread) shapes trials _articles) =
  lawFacts [s | (s,_,_) <- symbols] blocks ++
  [(["symbol",public s],object ["fixity" .= precedence,"role" .= role]) | (s,precedence,role) <- symbols] ++
  [(["context",toJSON k],public owner) | (k,owner) <- contexts] ++
  [(["parameter",toJSON (k,law)],String op) | (k,law,op) <- parameters] ++
  concatMap row propositions ++
  [(["trial",toJSON (public law,h)],toJSON (n,fmap (support (Just law) . String) failure))
     | (law,heads) <- trials,(h,n,failure) <- heads] ++
  [(["shape",toJSON (public law,h,get (get v "domain") "carrier")],
    without ["law","head"] (over "failure" (support (Just law)) v))
     | t@(L.Report law h _domain _cases _prefixes _difference _failure) <- shapes,let v=public t]
  where
    aliases = M.fromList [(v,k) | (k,v) <- M.toList ns]
    support (Just (C.LawRef (C.ClassOwner cls) _)) v@(String _) =
      let key = str (public cls) in String (witness (aliases M.! key) key (str (address v)))
    support _ v = address v
    row (F.Row subject credits evidence candidates) =
      let prop = qualify ns (public subject)
          law = case subject of F.LawAt r _ _ -> Just r; _ -> Nothing
          -- The quote belongs to the reading, the rendered law to the
          -- book. An attribution contributes the judgement and reasons.
          credit c@(F.Credit _attitude _polarity _review _witness _original _about) =
            over "witness" (support law) (over "review" (without ["raw","rendered","printed"]) (public c))
          trial x | get x "kind" == String "reuses" = over "contents" address x
                  | otherwise = x
      in (["proposition",prop],Bool True) :
         [(["attribution",toJSON (prop,source)],sorted claims) |
           (source,claims) <- M.toList (M.fromListWith (++) [(key,[credit c]) | (key,c) <- credits])] ++
         [(["evidence",toJSON (prop,support law (String key))],public (input,l,r,scope)) |
           F.Result key input l r scope <- evidence] ++
         [(["candidate",toJSON (prop,h)],trial (public t)) | table <- maybe [] pure candidates,(h,t) <- M.toList table]

verdicts :: [Verdict] -> [Fact]
verdicts = concatMap rows
  where
    rows :: Verdict -> [Fact]
    rows (r,scope,failed,level,carriers) =
      (["verdict",public r],object ["modality" .= scope,"level" .= level]) :
      [(["failure",toJSON (public r,h)],Bool True) | h <- failed] ++
      [(["carrier",toJSON (public r,h)],object ["support" .= l,"outcome" .= status])
         | (h,l,status) <- carriers]

researchFacts :: Names -> (Value -> Value) -> N.Publication -> Value -> [Fact]
researchFacts names address (N.Publication _ _ heads notes proofs trials) findings =
  [(["claim",String k],normalize (without ["slug","headline","argument","place"] (toJSON n)))
    | n@(N.Note k _subject _headline _argument _category _basis _references _evidence _place _statements _example) <- notes] ++
  [(["experiments",String k],toJSON x) | (k,x) <- M.toList trials] ++
  [(["derivations",String k],toJSON p) | (k,p) <- M.toList proofs] ++
  [(["headComparisons",address (String k)],toJSON n) | (k,n) <- M.toList heads] ++
  [(["finding",toJSON (family,identity (get item "id"))],
    normalize (over "sourceRefs" (sorted . items) (without ["id"] item))) |
    (family,rs) <- fields findings,item <- items rs]
  where
    owner = String . resolve names . str
    normalize = over "subject" owner . over "claims" (sorted . map address . items) . over "cites" (values address)
    identity (Array a) = toJSON (mapFirst subject (items (Array a)))
    identity x = address x
    subject x@(String _) = address x
    subject x = over "lawOwner" (over "class" owner) x

editorial :: [N.Note] -> R.Journey -> [Fact]
editorial notes (R.Journey milestones corners) =
  concat [columns ["note",String k] (object ["headline" .= headline,"argument" .= argument,"place" .= place])
          | N.Note k _ headline argument _ _ _ _ place _ _ <- notes] ++
  [(["journey","corners"],toJSON corners),(["order"],toJSON (map R.milestoneId milestones))] ++
  concat [columns ["milestone",String k] (without ["id","extensions"] (toJSON m)) ++
          concat [columns ["later",String k,toJSON i] (toJSON ext)
                  | (i,ext) <- zip [0::Int ..] (maybe [] id later)]
          | m@(R.Milestone k _ _ _ _ _ _ _ later _) <- milestones]
  where columns key v = [(key ++ [String k],x) | (k,x) <- fields v]

-- Preserve every authored review field independently of which selectors
-- currently contribute evidence on the site. A selector is an address,
-- while its caption and prose belong in the editorial layer.
reviewRows :: Names -> (Value -> Value) -> R.Review -> ([Fact],[Fact])
reviewRows names method (R.Review refs relations examples repairs) =
  (concatMap fst split,concatMap snd split ++ table "reference" refs ++ table "counterexample" examples ++ table "repair" repairs)
  where
    split = map relation (M.toList relations)
    table tag m = [([tag,String k],toJSON x) | (k,x) <- M.toList m]
    law (owner,name) = (named names owner,name)
    trial (R.Single carrier name a) = toJSON [String carrier,String name,method (String a)]
    trial (R.Paired carrier name a b) = toJSON [String carrier,String name,method (String a),method (String b)]
    relation (k,r@(R.Relation _known _contribution _reproduces _related laws _definitions _equations _sketch
                              _table trials _heading _lead model modelsFor positions axes)) =
      let key = maybe k (const (resolve names k)) model
          selector field renderValue xs =
            [(["relation",String key,String field],renderValue value) | Just value <- [xs]]
          selected = selector "laws" (toJSON . map law) laws ++ selector "trials" (toJSON . map trial) trials ++
                     selector "model" toJSON model ++ selector "modelsFor" (String . claim names) modelsFor ++
                     selector "positions" (toJSON . map law) positions ++ selector "axes" toJSON axes
          keys = [field | ([_,_,String field],_) <- selected]
          copy = [(["relation",String key,String field],value) | (field,value) <- fields (without keys (toJSON r))]
      in (selected,copy)

project :: Bool -> Snapshot -> Value -> Either String (Layers,[Migration.Move],Text)
project released inputs@(migration,L.RecordFiles source _ _ _) wire = do
  catalogue <- decodeCatalogue wire
  let names = dictionary wire
      book = decodeAs (get wire "lawBook")
      h = get wire "hierarchy"
      graph = decodeAs (get h "projection") :: H.Projection
      comparison = decodeAs (get wire "lawAssessment")
      counts rows = [(["count",k],toJSON n) | (k,n) <- M.toList (M.fromListWith (+) [(tag,1::Int) | (tag:_,_) <- rows])]
  moves <- if released then Migration.verify source (X.facts book) migration else pure []
  let expected = Migration.rekey moves (X.facts book)
  layers <- stored inputs names expected
  case catalogue of
    C.Catalogue _lock packages _language _sources _sets _record _cases _trials concepts links
                _comparisons _release research index' -> do
      let (address,method) = addresses names index'
          N.Publication review journey _heads notes _proofs _trials = research
          (selectors,copy) = reviewRows names method review
      findings <- findingFacts catalogue book graph comparison
      let records = [(["package",String (C.packageName k)],String v) | (k,v) <- M.toList packages] ++
                    concatMap (uncurry conceptFacts) (M.toList concepts) ++ map relationship links ++
                    bookFacts names address book ++ verdicts comparison ++
                    atlasFacts names index' ++ arcFacts names address graph ++
                    researchFacts names address research findings ++ selectors
      semantics <- checked (records ++ counts records)
      content <- checked (editorial notes journey ++ copy)
      published <- checked (exportRows (toJSON catalogue))
      pure (M.insert "export" published (M.insert "interpretation" semantics (M.insert "content" content layers)),moves,digest (encode expected))
