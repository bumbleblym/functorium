{-# LANGUAGE OverloadedStrings #-}

-- | One node per component. Coordinates belong to occurrences of a node,
-- so a shared operation can have several cells, or none at all.
module Functorium.Atlas (atlas, key) where

import Data.Aeson (Value, object, (.=))
import Data.List (nubBy, sortOn)
import qualified Data.Map.Strict as Map
import Data.Text (Text)
import qualified Functorium.Declarations as D
import qualified Functorium.Edges as E
import Functorium.ClassEntry (superclassEdges)
import Functorium.Evidence
import qualified Functorium.Interactions as I
import qualified Functorium.Model as M
import Functorium.Operations hiding (direction)
import qualified Functorium.Shapes as S
import Functorium.Term (Term, renderTerm, splitUniversal)

component :: Term -> Int
component = (seedComponents catalogueIndex Map.!)

type Method = (M.ClassId,Text,Term)

methods :: [Method]
methods = [(c,D.methodLabel (D.MethodDecl m t),t) | (t,(c,m)) <- indexedMethods catalogueIndex]

-- Public keys use a coordinate or qualified method, never a position
-- in the compiler's sorted normal forms.
keys :: Map.Map Int Text
keys = Map.fromListWith min $
  [(component t,"method/" <> D.classLabel c <> "." <> m) | (c,m,t) <- methods] ++
  [(component (term op),"cube/" <> E.operationId op <> suffix)
   | op <- binaryOperations, (term,suffix) <- [(operationTerm,""),(unitTerm,"/unit")]] ++
  [(component t,"shape/" <> name) | (_,name,_,t) <- S.seeds]

key :: Term -> Text
key t = keys Map.! component t

display :: Term -> Text
display = renderTerm . snd . splitUniversal

-- The method edge retains its original signature, including constraints.
-- A derived witness is scoped to the exact construction that was checked.
provisionEdges :: [Value]
provisionEdges =
  [edge c "declared" m t | (c,m,t) <- methods] ++
  [edge c "derived" m t | Provision c t (WitnessName m) <- derivedProvisions]
  where
    edge :: M.ClassId -> Text -> Text -> Term -> Value
    edge c basis name t = object
      ["class" .= c, "operation" .= key t, "basis" .= basis,
       "witness" .= name, "signature" .= display t]

-- The source determines the component. Display the slice coordinate
-- even when its arguments are curried in the opposite order.
data Row = Row { slice :: Text, title :: Text, direction :: Text, source :: Term, coordinate :: Term }

rows :: [Row]
rows = [Row s n d t t | (s,n,d,t) <- S.seeds] ++
       [Row s (D.methodLabel (D.MethodDecl m t)) d t form
       | ((t,(_,m)),(s,d,form)) <- methodCoordinates]

nodes :: [Value]
nodes = [object ["id" .= k,"name" .= name,"signature" .= display t]
        | (i,k) <- Map.toList keys, let (name,t) = names Map.! i]
  where
    names = Map.fromListWith (flip const) $
      [(component (operationTerm op),(label op,operationTerm op)) | op <- sortOn (\o -> operationName o /= "unapply") binaryOperations] ++
      [(component (source r),(title r,coordinate r)) | r <- sortOn ((/= "base") . slice) rows] ++
      [(component (unitTerm op),(unitName op,unitTerm op)) | op <- binaryOperations] ++
      [(component t,(n,t)) | (_,n,t) <- sortOn priority methods]
    label op = case operationName op of
      "apply" -> "zip"
      "unapply" -> "unzip"
      "alt" -> "choice"
      n -> n
    priority (_,m,_) = (m `notElem` ["traverse","traverse1","crosswalk","mfix"],m)

cell :: Operation -> Value
cell op = object $
  [ "id" .= E.operationId op
  , "operation" .= key (operationTerm op), "unit" .= key (unitTerm op)
  , "providers" .= providers (operationTerm op), "unitProviders" .= providers (unitTerm op)
  , "relatedClass" .= M.relatedClass op
  , "mirror" .= E.operationId (E.flipAxis E.OperationalChart E.Y op)
  , "converse" .= E.operationId (E.flipAxis E.OperationalChart E.Z op)
  ] ++ operationFields op

chart :: E.Chart -> Value
chart system = object ["coordinates" .= coordinates, "flips" .= flips]
  where
    coordinates = Map.fromList [(E.operationId op,bits op) | op <- binaryOperations]
    bits op = case system of
      E.OperationalChart -> let Operational x y z w = toOperational op
                            in [fromEnum x,fromEnum y,fromEnum z,fromEnum w]
      E.CategoricalChart -> let Operation (Side y x) (Side z w) = op
                            in [fromEnum x,fromEnum y,fromEnum z,fromEnum w]
    flips =
      [object ["a" .= E.operationId a,"b" .= E.operationId b,"axis" .= fromEnum axis]
      | p <- E.edges system, let (a,b) = E.endpoints p, axis <- E.differences system p]

slices :: [Value]
slices = object
  [ "id" .= ("cube" :: Text), "name" .= ("Cube" :: Text)
  , "cells" .= map cell binaryOperations
  , "charts" .= object ["operational" .= chart E.OperationalChart,"categorical" .= chart E.CategoricalChart]
  ] : map table tables
  where
    tables :: [(Text,Text,Text)]
    tables =
      [ ("closed","Closed","f (a → b) → (f a → f b)")
      , ("strengths","Strengths","c ⊗ f a → f (c ⊗ a)")
      , ("distributive","Distributive laws","t (g a) ↔ g (t a)")
      , ("fixed","Fixed functors","f a ↔ (k → a), [a], e")
      , ("composition","Composition","f (f a) ↔ f a ↔ a")
      , ("base","Base","Mapping actions")
      ]
    boundary :: Text -> Text
    boundary "distributive" = "A class constraint must apply to g. The exchange keeps the same element and takes no mapping function."
    boundary "fixed" = "The index k and constant e are independent of a. The reader returns a and the list contains a directly. Keyed lists, NonEmpty and contravariant representations have different shapes."
    boundary _ = ""
    -- The two Representable laws explicitly assert both directions.
    strong t = [M.Representable | (M.Representable,m,u) <- methods,
                 component u == component t, m `elem` ["index","tabulate"]]
    table (s,name,shape) = object $
      ["id" .= s,"name" .= name,"shape" .= shape,
       "rows" .= [object ["operation" .= key (source r),"name" .= title r,
                          "direction" .= direction r,"strong" .= strong (source r),
                          "signature" .= display (coordinate r)]
                 | r <- nubBy same (filter ((== s) . slice) rows)]] ++
      ["boundary" .= boundary s | boundary s /= ""]
    same x y = component (source x) == component (source y)

atlas :: Value
atlas = object
  [ "superclasses" .= superclassEdges
  , "operations" .= nodes, "provisions" .= provisionEdges, "slices" .= slices
  , "pairs" .= E.comparisons, "interactions" .= I.interactions
  , "roundTripCases" .= I.roundTripCases
  , "disagreements" .= [(key t,a,b,e) | (t,a,b,e) <- I.disagreements]
  ]
