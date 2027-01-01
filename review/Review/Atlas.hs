{-# LANGUAGE OverloadedStrings #-}
{-# OPTIONS_GHC -Werror=incomplete-patterns #-}
-- | Split an atlas into addressable changes. Cells repeat operation
-- terms and display labels. Their independent facts are their links.
module Review.Atlas (atlasFacts, addresses, arcFacts) where

import Data.Aeson
import qualified Data.Map.Strict as M
import qualified Data.Text as T
import qualified Functorium.Model as C
import qualified Functorium.Parallel as P
import qualified Functorium.Hierarchy as H
import Review.Print
import Review.Addresses

-- Resolve methods using their declared class and actual name. A dot
-- could be part of either the public name or the operator.
addresses :: Names -> C.Atlas -> (Value -> Value,Value -> Value)
addresses names catalogue = (address,method)
  where
    members = M.toList (fmap unmark (P.reportMembers (C.atlasParallel catalogue)))
    methods = M.fromList [(k,String (resolve names (str (get v "class")) <> "." <> str (get v "name")))
                         | (k,v) <- members]
    method x = maybe (error ("Unknown method " ++ show x)) id (M.lookup (str x) methods)
    address (String key)
      | Just label <- T.stripPrefix "method/" key = String ("method/" <> str (method (String label)))
      | otherwise = String (claim names key)
    address x = x

arcFacts :: Names -> (Value -> Value) -> H.Projection -> [Fact]
arcFacts ns address (H.Projection redundant suppressed added slots edges parents families conjunctions
                       _ruleChanges _releaseChanges assessments) =
  concat [ [([kind,toJSON [ref a,ref b]],toJSON [terms]) | (a,b,terms) <- arcs]
         | (kind,arcs) <- [("added",added),("suppressed",suppressed),
                            ("slotEdges",edges),("redundantCurrent",redundant)]] ++
  [([kind,ref n],toJSON (map ref ps)) | (kind,table) <- [("conjunctions",conjunctions),("slotParents",parents)],
                                      (n,ps) <- M.toList table] ++
  [(["operationSlots",ref n],String role) | (n,role) <- M.toList slots] ++
  [(["pairFamilies",ref n],toJSON [ref base,ref apply,ref zipped,unmark (toJSON laws)]) |
       (n,(base,apply,zipped,laws)) <- M.toList families] ++
  concat [ (["proposal",key],object ["support" .= support,"level" .= level,
                                     "links" .= sorted (map (address . String) links)]) :
           [(["model",toJSON (key,h)],toJSON (grade,status,role)) | (h,grade,status,role) <- models]
         | (k,(support,level,links,models)) <- M.toList assessments,let key=address (String k)]
  where ref = String . resolve ns

atlasFacts :: Names -> C.Atlas -> [Fact]
atlasFacts ns raw@(C.Atlas supers _labels _headAliases operations provisions _coverage
                        slices pairs' interactions _roundTrips _derivedGaps parallel) =
  [(["superclass",key [unmark (toJSON sub),unmark (toJSON sup)]],
    without ["subclass","superclass","constraint"] (toJSON edge)) |
    edge@(C.Superclass sup sub _display _binders _arguments _parent) <- supers] ++
  [(["operation",address (get op "id")],get op "term") |
    op <- map (requireFields ["id","term","name","signature"] . unmark) operations] ++
  [(["provision",key [get p "class",address (get p "operation"),get p "witness",get p "basis"]],
    without ["class","operation","witness","basis","display","effectDisplay","signature"] p)
    | p <- map unmark provisions] ++
  [(["flip",key [get p "a",get p "b"]],without ["id","a","b"] p) | p <- items (unmark pairs')] ++
  concatMap (slice . unmark) slices ++
  [(["interaction",key [get i "instance",get i "members"]],
    over "laws" (sorted . items) (without ["instance","members","assumptions","refs","title"] i)) |
    i <- map (requireFields ["instance","members","laws","keys","unit","binary","kinds",
          "implementations","assumptions","refs","title"]) (items (unmark interactions))] ++
  [(["member",method (String label)],over "class" owner . over "operation" address . over "source" method $ m)
    | (label,m) <- M.toList (fmap unmark members)] ++
  [(["mixed",key [method (String a),method (String b)]],sorted (map (unmark . toJSON) laws))
    | P.Mixed a b laws <- mixed] ++
  concatMap slot (M.toList slots)
  where
    key = toJSON :: [Value] -> Value
    (address,method) = addresses ns raw
    owner = String . resolve ns . str
    P.Report _bags _subjects members slots _lengths mixed _effects = parallel
    slice x =
      let s = requireFields ["id","cells","rows","name","shape","boundary","charts"] x
          entry k body = (["slice",key [get s "id",k]],body)
          display = ["className","codomain","domain","methods","operationName","signature",
                     "term","unitMethods","unitName","unitSignature","unitTerm","variance"]
          cell = requireFields (["id","operation","direction","unit","unitFree","converse","mirror"] ++ display)
          row = requireFields ["operation","direction","requires","strong","display","name","signature","term"]
      in case (opt s "cells",opt s "rows") of
        (Just cs,Nothing) -> [entry (get c "id") (without ("id":display) c) | c <- map cell (items cs)]
        (Nothing,Just rs) -> [entry (address (get r "operation")) (over "operation" address
                                  (without ["display","name","signature","term"] r)) | r <- map row (items rs)]
        _ -> error "A slice needs either cells or rows"
    slot (k,s) = (["slot",String k],normalized) :
      [(["slot trial",key [String k,unmark (toJSON law),toJSON (map (method . String) methods),String carrier]],
         without ["law","methods"] (unmark (toJSON t))) |
          t@(P.Trial methods (P.TrialDomain carrier _ _ _) law _ _ _ _) <- P.slotTrials s]
      where
        normalized = over "base" owner . over "fillers" (values method) . over "prototype" method
                   . over "adapters" adapters $ without ["trials"] (unmark (toJSON s))
        adapters a = toJSON (M.fromList [(str (method (String n)),v) | (n,v) <- fields a])
