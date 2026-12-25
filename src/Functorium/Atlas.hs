{-# LANGUAGE OverloadedStrings #-}

-- | One node per component. Coordinates belong to occurrences of a node,
-- so a shared operation can have several cells, or none at all.
module Functorium.Atlas (atlas) where

import Data.Aeson (Value, object, toJSON, (.=))
import Data.List (nub, nubBy)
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
import Functorium.Term (Binder (..), Kind (..), Term (..), Head (..), Former (Fun), nameText, renderTerm, splitUniversal)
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
  [edge c "declared" (D.methodLabel (D.MethodDecl m t)) t (map renderTerm args)
  | ((t,(c,m)),args) <- methodOwners] ++
  [edge c "derived" m t [nameText x | Binder x (Arrow _ Type Type) <- fst (splitUniversal t)]
  | Provision c t (WitnessName m) <- derivedProvisions]
  where
    edge :: M.ClassId -> Text -> Text -> Term -> [Text] -> Value
    edge c basis name t args
      | length parameters /= length args = error ("wrong owner arity for " ++ Text.unpack name)
      | otherwise = object
          ["class" .= c, "operation" .= key t, "basis" .= basis,
           "witness" .= name, "signature" .= display t,
           "owner" .= Map.fromList (zip parameters args)]
      where parameters = [nameText n | Binder n _ <- D.parameters (D.declaration c)]

-- The source determines the component. Display the slice coordinate
-- even when its arguments are curried in the opposite order.
data Row = Row { slice :: Text, title :: Text, direction :: Text, source :: Term, coordinate :: Term }

rows :: [Row]
rows = [Row s n d t t | (s,n,d,t) <- S.seeds] ++
       [Row s (D.methodLabel (D.MethodDecl m t)) d t form
       | ((t,(_,m)),(s,d,form)) <- methodCoordinates]

-- Resolve aliases by kind of presentation, then by name and signature.
-- Neither GHC's enumeration nor the order of the guide decides a tie.
data Priority = Direct | Conversion | Structural | Mapping | Coordinate
              | UnitLabel | Introductory | Other deriving (Eq,Ord)

nodes :: Docs -> [Value]
nodes docs = [object ["id" .= k,"name" .= name,"signature" .= display t]
             | (i,k) <- Map.toList keys, let (_,name,t) = names Map.! i]
  where
    names = Map.fromListWith min $
      concatMap binary binaryOperations ++
      [(component (source r),(if slice r == "base" then Mapping else Coordinate,title r,coordinate r))
       | r <- rows] ++
      [(component (unitTerm op),(UnitLabel,unitName op,unitTerm op)) | op <- binaryOperations] ++
      [(component t,(if m `elem` documented c then Introductory else Other,m,t)) | (c,m,t) <- methods]
    documented = M.operations . docs
    binary op =
      let t = operationTerm op
          i = component t
          members = [(c,m,u) | (c,m,u) <- methods, component u == i]
          -- A method named for its class directly presents this arrow.
          direct = [(i,(Direct,m,t)) | (c,m,u) <- members,
                      Text.toCaseFold m == Text.toCaseFold (D.classLabel c),
                      N.factorise u == N.factorise t]
          aliases = [(c,m) | (c,m,_) <- members]
          conversion = G.symbolicConversion documented aliases (G.conversions (G.study op))
      in (i,(Structural,operationName op,t)) : direct ++
         [(i,(Conversion,name,t)) | Just name <- [conversion]]

-- Both round trips must be stated by the same provider and the two
-- method components must supply opposite coordinates in this slice.
strong :: Docs -> Row -> [M.ClassId]
strong docs r = nub
  [ c | (t,c,m,Quant q bs cs (App (Former Fun) [x,y])) <- hits
  , component t == component (source r)
  , (u,d,n,other) <- hits, d == c, component u /= component t
  , N.factorise other == N.factorise (Quant q bs cs (App (Former Fun) [y,x]))
  , let inverse f g = any (roundTrip c f g) (M.laws (docs c))
  , inverse m n, inverse n m ]
  where
    roundTrip c f g law = Text.words (M.equation law) == [f,".",g,"=","id"] &&
      M.identifiers law == [M.MethodRef c f,M.Builtin ".",M.MethodRef c g,M.Builtin "id"]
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
    boundary "distributive" = "A class constraint must apply to g. The exchange keeps the same element. A mapping argument may contract to identity. An extra index changes the shape."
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
  , M.atlasDerivedCoverage = "Curated lower bound. Other constructions may exist."
  , M.atlasSlices = slices docs
  , M.atlasPairs = toJSON E.comparisons
  , M.atlasInteractions = toJSON (map (I.interactionJSON key) I.interactions)
  , M.atlasStatuses = I.statuses
  , M.atlasMissingComparison = Text.pack (show I.Open)
  , M.atlasRoundTripCases = toJSON I.roundTripCases
  , M.atlasDisagreements = toJSON
      [object ["operation" .= key t, "instance" .= inst, "left" .= a, "right" .= b, "evidence" .= e]
      | (t,inst,a,b,e) <- I.disagreements]
  }
  where docs c = M.documentation (concepts Map.! M.Class c)
