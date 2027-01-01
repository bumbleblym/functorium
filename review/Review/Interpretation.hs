{-# LANGUAGE OverloadedStrings #-}
{-# OPTIONS_GHC -Werror=incomplete-patterns #-}
-- | The exporter owns the vocabulary. Pattern match the complete product
-- at each split so that extending it requires deciding where to print the
-- new field. Keep whole values at leaves, including additions to them.
module Review.Interpretation (project, editorial, lawFacts, researchFacts) where

import Data.Aeson
import Data.Foldable (toList)
import Data.Text (Text)
import qualified Data.Text as T
import qualified Data.IntMap.Strict as I
import qualified Data.Map.Strict as M
import qualified Functorium.Findings as N
import qualified Functorium.Law.Facts as F
import qualified Functorium.LawExchange as X
import qualified Functorium.Laws as L
import qualified Functorium.Model as C
import qualified Functorium.Research as R
import Review.Addresses
import Review.Atlas
import Review.Findings (Finding(..), Backed, findingFacts)
import Review.Hash (decodeCatalogue)
import Review.Print
import Review.Stored (stored)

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
  C.Equivalence cls form assumptions ->
    (["relationship",public (cls,form)],object ["kind" .= String "equivalence","assumptions" .= assumptions])
  C.Conceptual basis from to _reason ->
    (["relationship",public (from,to)],object ["kind" .= String "conceptual","basis" .= basis])

-- Traverse the actual term (including patterns) to remove the edition's
-- local symbol numbers. A new constructor cannot hide a reference.
lawFacts :: [C.LawIdentifier] -> [X.Block] -> [Fact]
lawFacts symbols blocks =
  [(["law",public (C.LawRef owner name)],public (object ["premises" .= premises,"terms" .= toList terms])) |
    X.Block owner definitions <- blocks, C.Law name premises terms <- map (fmap reference) definitions]
  where
    table = I.fromList (zip [0..] symbols)
    reference (C.Symbol i) = maybe (error "Unknown law symbol") id (I.lookup i table)

bookFacts :: Names -> (Text -> Text) -> X.Exchange -> [Fact]
bookFacts ns address (X.Exchange _pinKinds symbols blocks contexts parameters
                    (F.Normal _readings propositions _unread) shapes trials _articles) =
  lawFacts [s | (s,_,_) <- symbols] blocks ++
  [(["symbol",public s],object ["fixity" .= precedence,"role" .= role]) | (s,precedence,role) <- symbols] ++
  [(["context",toJSON k],public owner) | (k,owner) <- contexts] ++
  [(["parameter",toJSON (k,law)],String op) | (k,law,op) <- parameters] ++
  concatMap row propositions ++
  [(["trial",public (law,h)],toJSON (n,support (Just law) <$> failure))
     | (law,heads) <- trials,(h,n,failure) <- heads] ++
  [(["shape",public (law,h,carrier)],
    object ["domain" .= domain,"cases" .= cases,"prefixes" .= prefixes,"difference" .= difference,
            "failure" .= (support (Just law) <$> failure)])
     | L.Report law h domain@(L.Region carrier _ _) cases prefixes difference failure <- shapes]
  where
    aliases = M.fromList [(v,k) | (k,v) <- M.toList ns]
    support (Just (C.LawRef (C.ClassOwner cls) _)) v =
      let key = classKey cls in witness (aliases M.! key) key (address v)
    support _ v = address v
    row (F.Row subject credits evidence candidates) =
      let prop = public (qualify ns subject)
          law = case subject of F.LawAt r _ _ -> Just r; _ -> Nothing
          -- Only the reasons belong in this layer.
          credit (F.Credit attitude polarity review source original about) =
            public (F.Credit attitude polarity (reasons <$> review) (support law <$> source) original about)
          reasons (C.Review why _raw _rendered _printed) = object ["reasons" .= why]
          trial (C.Reuses ref) = public (C.Reuses (address ref))
          trial measured@C.Measured{} = public measured
      in (["proposition",prop],Bool True) :
         [(["attribution",toJSON (prop,source)],sorted claims) |
           (source,claims) <- M.toList (M.fromListWith (++) [(key,[credit c]) | (key,c) <- credits])] ++
         [(["evidence",toJSON (prop,support law key)],public (input,l,r,scope)) |
           F.Result key input l r scope <- evidence] ++
         [(["candidate",toJSON (prop,h)],trial t) | table <- maybe [] pure candidates,(h,t) <- M.toList table]

verdicts :: [C.Verdict] -> [Fact]
verdicts = concatMap rows
  where
    rows :: C.Verdict -> [Fact]
    rows (r,scope,failed,level,carriers) =
      (["verdict",public r],object ["modality" .= scope,"level" .= level]) :
      [(["failure",toJSON (public r,h)],Bool True) | h <- failed] ++
      [(["carrier",toJSON (public r,h)],object ["support" .= l,"outcome" .= status])
         | (h,l,status) <- carriers]

researchFacts :: Names -> (Text -> Text) -> N.Publication -> [Backed] -> [Fact]
researchFacts names address (N.Publication _ _ heads notes proofs trials) findings =
  [(["claim",String k],object ["subject" .= resolve names subject,"category" .= category,"basis" .= basis,
        "cites" .= map address refs,"evidence" .= evidence,"statements" .= statements,"example" .= example])
    | N.Note k subject _headline _argument category basis refs evidence _place statements example <- notes] ++
  [(["experiments",String k],toJSON x) | (k,x) <- M.toList trials] ++
  [(["derivations",String k],toJSON p) | (k,p) <- M.toList proofs] ++
  [(["headComparisons",String (address k)],toJSON n) | (k,n) <- M.toList heads] ++
  map finding findings
  where
    finding (item,refs) =
      let emit family key columns = (["finding",toJSON (String family,key)],
              object (("sourceRefs" .= sorted (map toJSON refs)):columns))
      in case item of
        OnCarrier law h level status ->
          emit "carriers" (public (law,h)) ["level" .= level,"status" .= status]
        OnModel k h level status role ->
          emit "models" (toJSON (address k,h)) ["level" .= level,"status" .= status,"role" .= role]
        Research k kind subject claims status ->
          emit "research" (String (address k)) ["kind" .= kind,"subject" .= resolve names subject,
            "claims" .= sorted (map (String . address) claims),"status" .= status]

editorial :: [N.Note] -> R.Journey -> [Fact]
editorial notes (R.Journey milestones corners) =
  concat [columns ["note",String k] (object ["headline" .= headline,"argument" .= argument,"place" .= place])
          | N.Note k _ headline argument _ _ _ _ place _ _ <- notes] ++
  [(["journey","corners"],toJSON corners),(["order"],toJSON (map R.milestoneId milestones))] ++
  concat [let root = ["milestone",String k]
              field fieldName = optional root fieldName toJSON
          in [(root ++ [name],v) | (name,v) <- [("title",String title),("summary",String summary),
                                      ("requires",toJSON requires),("unlocks",toJSON unlocks)]] ++
             field "revision" revision ++ field "date" date ++ field "introduced" introduced ++ field "reading" reading ++
             concat [columns ["later",String k,toJSON i] (toJSON ext)
                    | (i,ext) <- zip [0::Int ..] (maybe [] id later)]
          | R.Milestone k title summary requires unlocks revision date introduced later reading <- milestones]
  where columns key v = [(key ++ [String k],x) | (k,x) <- fields v]

optional :: [Value] -> Text -> (a -> Value) -> Maybe a -> [Fact]
optional key field renderValue = maybe [] (\v -> [(key ++ [String field],renderValue v)])

-- Preserve every authored review field independently of which selectors
-- currently contribute evidence on the site. A selector is an address,
-- while its caption and prose belong in the editorial layer.
reviewRows :: Names -> (Text -> Text) -> R.Review -> ([Fact],[Fact])
reviewRows names method (R.Review refs relations examples repairs) =
  (concatMap fst split,concatMap snd split ++ table "reference" refs ++ table "counterexample" examples ++ table "repair" repairs)
  where
    split = map relation (M.toList relations)
    table tag m = [([tag,String k],toJSON x) | (k,x) <- M.toList m]
    law (owner,name) = (named names owner,name)
    trial (R.Single carrier name a) = toJSON [String carrier,String name,String (method a)]
    trial (R.Paired carrier name a b) = toJSON [String carrier,String name,String (method a),String (method b)]
    relation (k,R.Relation known contribution reproduces related laws definitions equations sketch
                              table' trials heading lead model modelsFor positions axes) =
      let key = ["relation",String (maybe k (const (resolve names k)) model)]
          selector field = optional key field
          selected = selector "laws" (toJSON . map law) laws ++ selector "trials" (toJSON . map trial) trials ++
                     selector "model" toJSON model ++ selector "modelsFor" (String . claim names) modelsFor ++
                     selector "positions" (toJSON . map law) positions ++ selector "axes" toJSON axes
          text field = selector field toJSON
          copy = [(key ++ ["known"],String known),(key ++ ["contribution"],String contribution)] ++
                 text "reproduces" reproduces ++ text "related" related ++ text "definitions" definitions ++
                 text "equations" equations ++ text "sketch" sketch ++ text "table" table' ++
                 text "heading" heading ++ text "lead" lead
      in (selected,copy)

project :: L.RecordFiles -> Value -> Either String Layers
project inputs wire = do
  catalogue <- decodeCatalogue wire
  graph <- either (Left . T.unpack) Right (C.hierarchy catalogue)
  decisions <- either (Left . T.unpack) Right (C.lawAssessment catalogue)
  let book = C.lawBook catalogue
      names = dictionary catalogue (X.facts book)
      comparison = C.verdicts (C.language catalogue) decisions
      counts rows = [(["count",k],toJSON n) | (k,n) <- M.toList (M.fromListWith (+) [(tag,1::Int) | (tag:_,_) <- rows])]
  layers <- stored inputs names (X.facts book)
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
      pure (M.insert "export" published (M.insert "interpretation" semantics (M.insert "content" content layers)))
