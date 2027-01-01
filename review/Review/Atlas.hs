{-# LANGUAGE OverloadedStrings #-}
{-# OPTIONS_GHC -Werror=incomplete-patterns #-}
-- | Split an atlas into addressable changes. Cells repeat operation
-- terms and display labels. Their independent facts are their links.
module Review.Atlas (atlasFacts, addresses, arcFacts) where

import Data.Aeson
import Data.Text (Text)
import qualified Data.Map.Strict as M
import qualified Data.Text as T
import qualified Functorium.Atlas.Types as A
import qualified Functorium.Model as C
import qualified Functorium.Parallel as P
import qualified Functorium.Hierarchy as H
import Review.Print
import Review.Addresses

-- Resolve methods using their declared class and actual name. A dot
-- could be part of either the public name or the operator.
addresses :: Names -> C.Atlas -> (Text -> Text,Text -> Text)
addresses names catalogue = (address,method)
  where
    members = P.reportMembers (C.atlasParallel catalogue)
    methods = M.map (\(A.Member cls name _ _ _ _ _ _) -> owner names cls <> "." <> name) members
    method x = maybe (error ("Unknown method " ++ show x)) id (M.lookup x methods)
    address key
      | Just label <- T.stripPrefix "method/" key = "method/" <> method label
      | otherwise = claim names key

owner :: Names -> A.MemberOwner -> Text
owner names (A.Declaring c) = resolve names (C.conceptKey (C.Class c))
owner names (A.Proposed n) = resolve names n

arcFacts :: Names -> (Text -> Text) -> H.Projection -> [Fact]
arcFacts ns address (H.Projection redundant suppressed added slots edges parents families conjunctions
                       _ruleChanges _releaseChanges assessments) =
  concat [ [([kind,toJSON [ref a,ref b]],toJSON [terms]) | (a,b,terms) <- arcs]
         | (kind,arcs) <- [("added",added),("suppressed",suppressed),
                            ("slotEdges",edges),("redundantCurrent",redundant)]] ++
  [([kind,ref n],toJSON (map ref ps)) | (kind,table) <- [("conjunctions",conjunctions),("slotParents",parents)],
                                      (n,ps) <- M.toList table] ++
  [(["operationSlots",ref n],String role) | (n,role) <- M.toList slots] ++
  [(["pairFamilies",ref n],toJSON [ref base,ref apply,ref zipped,public laws]) |
       (n,(base,apply,zipped,laws)) <- M.toList families] ++
  concat [ (["proposal",key],object ["support" .= support,"level" .= level,
                                     "links" .= sorted (map (String . address) links)]) :
           [(["model",toJSON (key,h)],toJSON (grade,status,role)) | (h,grade,status,role) <- models]
         | (k,(support,level,links,models)) <- M.toList assessments,let key=String (address k)]
  where ref = String . resolve ns

atlasFacts :: Names -> C.Atlas -> [Fact]
atlasFacts ns raw@(C.Atlas supers _labels _headAliases operations provisions _coverage
                        slices pairs' interactions _roundTrips _derivedGaps parallel) =
  [(["superclass",public (sub,sup)],object ["kind" .= String "superclass","binders" .= binders,
                                             "arguments" .= args,"classParent" .= parent]) |
    C.Superclass sup sub _display binders args parent <- supers] ++
  [(["operation",String (address ident)],public term) | A.Node ident _name _signature term <- operations] ++
  [(["provision",public (cls,address op,methodName,basis)],public (object ["term" .= term,"owner" .= args])) |
    A.Provision cls op basis _display term methodName _sig args _effect <- provisions] ++
  [(["flip",toJSON (a,b)],object ["operational" .= op,"categorical" .= cat,"reversed" .= rev]) |
    A.Flip _id a b op cat rev <- pairs'] ++
  concatMap slice slices ++
  [(["interaction",toJSON (inst,participants)],public (object
     ["keys" .= keys,"laws" .= sorted (map public laws),"unit" .= unit,"binary" .= binary,
      "kinds" .= kinds,"implementations" .= implementations])) |
    A.Interaction _title inst participants keys kinds _assumptions laws implementations binary unit _refs <- interactions] ++
  [(["member",String (method label)],public (A.Member (canonical cls) name (address op)
                                           composition basis (method <$> source) count observed)) |
    (label,A.Member cls name op composition basis source count observed) <- M.toList members] ++
  [(["mixed",toJSON (method a,method b)],sorted (map public laws)) | P.Mixed a b laws <- mixed] ++
  concatMap slot (M.toList slots)
  where
    (address,method) = addresses ns raw
    canonical (A.Declaring c) = A.Declaring (qualifiedClass ns c)
    canonical (A.Proposed n) = A.Proposed (resolve ns n)
    P.Report _bags _subjects members slots _lengths mixed _effects = parallel
    slice (A.Cube ident _name cells _charts) =
      [(["slice",toJSON (ident,k)],object ["operation" .= op,"unit" .= unit,"mirror" .= mirror,
           "converse" .= converse,"direction" .= direction,"unitFree" .= free]) |
        A.Cell (A.Links k op unit _methods _units mirror converse)
          (A.Details _from _to _variance direction _class _operation _term _sig _unit _ut _us free) <- cells]
    slice (A.Table ident _name _shape _boundary rows) =
      [(["slice",toJSON (ident,address k)],public (object ["operation" .= address k,"direction" .= direction,
                                                          "requires" .= requires,"strong" .= strong]))
       | A.Row k _title direction strong requires _display _signature _term <- rows]
    slot (k,P.Slot role base variance refines prototype fillers adapters laws trials agreements) =
      (["slot",String k],public (object
        ["role" .= role,"base" .= resolve ns base,"variance" .= variance,"refines" .= refines,
         "prototype" .= method prototype,"fillers" .= map method fillers,"adapters" .= M.mapKeys method adapters,
         "laws" .= laws,"agreements" .= agreements])) :
      [(["slot trial",public (k,law,map method methods,carrier)],
        object ["domain" .= domain,"scope" .= scope,"cases" .= cases,"failure" .= failure,"difference" .= difference]) |
          P.Trial methods domain@(P.TrialDomain carrier _ _ _) law scope cases failure difference <- trials]
