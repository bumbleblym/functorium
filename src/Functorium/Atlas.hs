{-# LANGUAGE OverloadedStrings #-}

-- | One node per component. Coordinates belong to occurrences of a node,
-- so a shared operation can have several cells, or none at all.
module Functorium.Atlas (atlas) where

import Data.Aeson (Value, object, (.=))
import Data.List (nubBy, sortOn)
import qualified Data.Map.Strict as Map
import Data.Text (Text)
import qualified Functorium.Declarations as D
import qualified Functorium.Edges as E
import Functorium.Evidence
import qualified Functorium.Interactions as I
import qualified Functorium.Model as M
import Functorium.Operations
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

type Row = (Text,Text,Text,Term)

rows :: [Row]
rows = S.seeds ++
  [(slice,m,d,t) | (slice,match) <- [("distributive",S.distributive),("fixed",S.fixed)],
                   (_,m,t) <- methods, Just d <- [match t]]

nodes :: [Value]
nodes = [object ["id" .= k,"name" .= title,"signature" .= display t]
        | (i,k) <- Map.toList keys, let (title,t) = names Map.! i]
  where
    names = Map.fromListWith (flip const) $
      [(component (operationTerm op),(label op,operationTerm op)) | op <- sortOn (\o -> operationName o /= "unapply") binaryOperations] ++
      [(component t,(n,t)) | (_,n,_,t) <- sortOn (\(s,_,_,_) -> s /= "base") rows] ++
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
      , ("distributive","Distributive laws","t (g a) → g (t a)")
      , ("fixed","Fixed functors","f a ↔ (k → a), [a], e")
      , ("composition","Composition","f (f a) ↔ f a ↔ a")
      , ("base","Base","Mapping actions")
      ]
    -- The two Representable laws explicitly assert both directions.
    strong t = [M.Representable | (M.Representable,m,u) <- methods, u == t, m `elem` ["index","tabulate"]]
    table (s,name,shape) = object
      ["id" .= s,"name" .= name,"shape" .= shape,
       "rows" .= [object ["operation" .= key t,"name" .= n,"direction" .= d,"strong" .= strong t,"signature" .= display t]
                 | (_,n,d,t) <- nubBy same [r | r@(slice,_,_,_) <- rows, slice == s]]]
    same (_,_,_,x) (_,_,_,y) = component x == component y

atlas :: Value
atlas = object
  [ "operations" .= nodes, "provisions" .= provisionEdges, "slices" .= slices
  , "pairs" .= E.comparisons, "interactions" .= I.interactions
  , "roundTripCases" .= I.roundTripCases, "disagreements" .= I.disagreements
  ]
