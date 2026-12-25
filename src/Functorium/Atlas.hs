{-# LANGUAGE OverloadedStrings #-}

-- | One node per component. Coordinates belong to occurrences of a node,
-- so a shared operation can have several cells, or none at all.
module Functorium.Atlas (atlas) where

import Data.Aeson (Value, object, toJSON, (.=))
import Data.Char (isAlpha)
import Data.List (nub, nubBy, sortOn)
import qualified Data.Map.Strict as Map
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Functorium.Guide as G
import qualified Functorium.Normal as N
import qualified Functorium.Declarations as D
import qualified Functorium.Edges as E
import Functorium.ClassEntry (superclassEdges)
import Functorium.Evidence
import qualified Functorium.Interactions as I
import qualified Functorium.Model as M
import Functorium.Operations hiding (direction)
import qualified Functorium.Shapes as S
import Functorium.Term (Binder (..), Kind (..), Term (..), Head (..), Former (Fun), renderTerm, splitUniversal)
import Functorium.Universe (universe)
import qualified Functorium.Variance as V

component :: Term -> Int
component = (seedComponents catalogueIndex Map.!)

type Docs = M.ClassId -> M.Documentation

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

nodes :: Docs -> [Value]
nodes docs = [object ["id" .= k,"name" .= name,"signature" .= display t]
        | (i,k) <- Map.toList keys, let (name,t) = names Map.! i]
  where
    names = Map.fromListWith (flip const) $
      [(component (operationTerm op),(n,operationTerm op)) | (op,n,_) <- sortOn rank binary] ++
      [(component (source r),(title r,coordinate r)) | r <- sortOn ((/= "base") . slice) rows] ++
      [(component (unitTerm op),(unitName op,unitTerm op)) | op <- binaryOperations] ++
      [(component t,(n,t)) | (_,n,t) <- ranked]
    -- Prefer a class's introductory operations to its derived vocabulary.
    ranked = sortOn priority methods
    priority (c,m,_) = (m `notElem` M.operations (docs c),m)
    -- Among aliases, prefer the cell whose arrow directly presents a
    -- named method (up to currying and renaming). A symbolic interface
    -- can instead take its readable name from the guide's conversion.
    binary = [(op,n,order) | op <- binaryOperations, let (n,order) = label op]
    rank (_,_,order) = order
    label :: Operation -> (Text,Int)
    label op
      | m:_ <- direct = (m,0)
      | Just cls <- M.relatedClass op
      , all (not . Text.any isAlpha) (M.operations (docs cls))
      , G.Correspondence _ code _ _ _ : _ <- G.conversions (G.study op) = (code,1)
      | otherwise = (operationName op,2)
      where
        t = operationTerm op
        direct = [m | (c,m,u) <- ranked, component u == component t,
                      Text.toCaseFold m == Text.toCaseFold (D.classLabel c),
                      N.factorise u == N.factorise t]

-- Both round trips must be stated by the same provider and the two
-- method components must supply opposite coordinates in this slice.
strong :: Docs -> Row -> [M.ClassId]
strong docs r = nub
  [ c | (t,c,m,Quant q bs cs (App (Former Fun) [x,y])) <- hits
  , component t == component (source r)
  , (u,d,n,other) <- hits, d == c, component u /= component t
  , N.factorise other == N.factorise (Quant q bs cs (App (Former Fun) [y,x]))
  , let equations = map (Text.words . M.equation) (M.laws (docs c))
        inverse f g = [f,".",g,"=","id"] `elem` equations
  , inverse m n, inverse n m ]
  where
    hits = [(t,c,D.methodLabel (D.MethodDecl m t),form)
           | ((t,(c,m)),(s,_,form)) <- methodCoordinates, s == slice r]

-- A constructor supporting both independent variance actions needs
-- both dictionaries. This is a joint requirement, not two providers.
requires :: Term -> [M.ClassId]
requires t = [baseClass p | Binder _ (Arrow v Type Type) <- fst (splitUniversal t),
                            and v, p <- universe, V.index v p]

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

slices :: Docs -> [Value]
slices docs = object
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
    table (s,name,shape) = object $
      ["id" .= s,"name" .= name,"shape" .= shape,
       "rows" .= [object ["operation" .= key (source r),"name" .= title r,
                          "direction" .= direction r,"strong" .= strong docs r,
                          "requires" .= requires (coordinate r),
                          "signature" .= display (coordinate r)]
                 | r <- nubBy same (filter ((== s) . slice) rows)]] ++
      ["boundary" .= boundary s | boundary s /= ""]
    same x y = component (source x) == component (source y)

atlas :: Map.Map M.ConceptId M.Concept -> M.Atlas
atlas concepts = M.Atlas
  { M.atlasSuperclasses = superclassEdges
  , M.atlasOperations = nodes docs
  , M.atlasProvisions = provisionEdges
  , M.atlasSlices = slices docs
  , M.atlasPairs = toJSON E.comparisons
  , M.atlasInteractions = toJSON I.interactions
  , M.atlasRoundTripCases = toJSON I.roundTripCases
  , M.atlasDisagreements = toJSON [(key t,a,b,e) | (t,a,b,e) <- I.disagreements]
  }
  where docs c = M.documentation (concepts Map.! M.Class c)
