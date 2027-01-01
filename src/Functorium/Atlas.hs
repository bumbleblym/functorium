{-# LANGUAGE OverloadedStrings #-}

-- | One node per component. Coordinates belong to occurrences of a node,
-- so a shared operation can have several cells, or none at all.
module Functorium.Atlas (atlas, entryId, provisionBasis, sliceRows) where

import Data.Aeson (Key, Value, object, toJSON, (.=))
import Data.List (nub, nubBy, sortOn)
import Data.Foldable (toList)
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
import qualified Functorium.Parallel as Parallel
import Functorium.Signature (signatureTerm)
import qualified Functorium.Ty as T
import Functorium.Operations hiding (direction)
import qualified Functorium.Shapes as S
import Functorium.Ty (Binder (..), Kind (..), Ty (..), Head (..), Former (Fun), nameText, renderTy, splitUniversal)
import Functorium.Universe (universe)
import qualified Functorium.Variance as V

-- These three fields of the open atlas payloads also govern which
-- entries are inferred and how public operations are ordered.
entryId, provisionBasis, sliceRows :: Key
entryId = "id"
provisionBasis = "basis"
sliceRows = "rows"

component :: Ty -> Int
component = (seedComponents catalogueIndex Map.!)

type Docs = M.ClassId -> M.Documentation

type Method = (M.ClassId,Text,Ty)

methods :: [Method]
methods = [(c,D.methodLabel (D.MethodDecl m t),t) | (t,(c,m)) <- indexedMethods catalogueIndex]

-- Public keys use a coordinate or qualified method, never a position
-- in the compiler's sorted normal forms.
keys :: Map.Map Int Text
keys = Map.fromListWith min $
  [(component t,"method/" <> D.classLabel c <> "." <> m) | (c,m,t) <- methods] ++
  [(component (ty op),"cube/" <> E.operationId op <> suffix)
   | op <- binaryOperations, (ty,suffix) <- [(operationTy,""),(unitTy,"/unit")]] ++
  [(component t,"shape/" <> name) | (_,name,_,t) <- S.seeds]

key :: Ty -> Text
key t = keys Map.! component t

display :: Ty -> Text
display = renderTy . snd . splitUniversal

-- The method edge retains its original signature, including constraints.
-- A derived witness is scoped to the exact construction that was checked.
provisionEdges :: [Value]
provisionEdges =
  [edge c "declared" (D.methodLabel (D.MethodDecl m t)) t (map renderTy args)
  | ((t,(c,m)),args) <- methodOwners] ++
  [edge c "derived" m t [derivedOwner c m t]
  | Provision c t (WitnessName m) <- derivedProvisions]
  where
    edge :: M.ClassId -> Text -> Text -> Ty -> [Text] -> Value
    edge c basis name t args
      | length parameters /= length args = error ("wrong owner arity for " ++ Text.unpack name)
      | otherwise = object $
          ["class" .= c, "operation" .= key t, provisionBasis .= basis,
           "display" .= renderTy named, "term" .= signatureTerm t,
           "witness" .= name, "signature" .= display t,
           "owner" .= Map.fromList (zip parameters args)] ++
          ["effectDisplay" .= (renderTy x,renderTy result)
          | Quant T.Universal [] [T.Class _ [x]] result <- [named]]
      where
        params = D.parameters (D.declaration c)
        parameters = [nameText n | Binder n _ <- params]
        named = Parallel.displayTerm params args t

-- The source determines the component. Display the slice coordinate
-- even when its arguments are curried in the opposite order.
data Row = Row { slice :: Text, title :: Text, direction :: Text, source :: Ty, coordinate :: Ty, printed :: Text }

rows :: [Row]
rows = [Row s n d t t (display t) | (s,n,d,t) <- S.seeds] ++
       [Row s (D.methodLabel (D.MethodDecl m t)) d t form (spelling c t form)
       | ((t,(c,m)),(s,d,form)) <- methodCoordinates]

spelling :: M.ClassId -> Ty -> Ty -> Text
spelling c t = Parallel.displaySignature (D.parameters (D.declaration c)) (owners Map.! (c,t))
  where owners = Map.fromList [((k,ty),map renderTy args) | ((ty,(k,_)),args) <- methodOwners]

-- Resolve aliases by kind of presentation, then by name and signature.
-- Neither GHC's enumeration nor the order of the guide decides a tie.
data Priority = Direct | Conversion | Structural | BaseMapping | Coordinate
              | UnitLabel | Introductory | Other deriving (Eq,Ord)

nodes :: Docs -> [Value]
-- Component numbers depend on the ordering of the internal type constructors.
-- Public operation addresses survive changes in that representation.
nodes docs = [object [entryId .= k,"name" .= name,"signature" .= text,"term" .= signatureTerm ty]
             | (i,k) <- sortOn snd (Map.toList keys), let (_,name,ty,text) = names Map.! i]
  where
    names = Map.fromListWith min $
      concatMap binary binaryOperations ++
      [(component (source r),(if slice r == S.sliceId S.Base then BaseMapping else Coordinate,title r,coordinate r,printed r))
       | r <- rows] ++
      [(component (unitTy op),(UnitLabel,unitName op,unitTy op,display (unitTy op))) | op <- binaryOperations] ++
      [(component t,(if m `elem` documented c then Introductory else Other,m,t,spelling c t t)) | (c,m,t) <- methods]
    documented = M.operations . docs
    binary op =
      let t = operationTy op
          i = component t
          members = [(c,m,u) | (c,m,u) <- methods, component u == i]
          -- A method named for its class directly presents this arrow.
          direct = [(i,(Direct,m,t,display t)) | (c,m,u) <- members,
                      Text.toCaseFold m == Text.toCaseFold (D.classLabel c),
                      N.factorise u == N.factorise t]
          aliases = [(c,m) | (c,m,_) <- members]
          conversion = G.symbolicConversion documented aliases (G.conversions (G.study op))
      in (i,(Structural,operationName op,t,display t)) : direct ++
         [(i,(Conversion,name,t,display t)) | Just name <- [conversion]]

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
    roundTrip c f g law = M.inversePair law == Just (M.MethodRef c f,M.MethodRef c g)
    hits = [(t,c,D.methodLabel (D.MethodDecl m t),form)
           | ((t,(c,m)),(s,_,form)) <- methodCoordinates, s == slice r]

-- A constructor supporting both independent variance actions needs
-- both dictionaries. This is a joint requirement, not two providers.
requires :: Ty -> [M.ClassId]
requires t = [baseClass p | Binder _ (Arrow v Type Type) <- fst (splitUniversal t),
                            and v, p <- universe, V.index v p]

-- Preserve the cell's witness order, even where several cells share a
-- component. Resolve declaration names before serialising the method keys.
membersAt :: Ty -> [Text]
membersAt t = nub [Parallel.memberKey (D.classLabel c) (short c n)
                  | Provision c u (WitnessName n) <- provisions, t == u]
  where
    short c n = case Text.stripPrefix (D.classModule (D.declaration c) <> ".") n of
      Just m -> m
      Nothing -> case [m | Provision d u (WitnessName m) <- derivedProvisions,c==d,component u==component t] of
        [m] -> m
        _ -> error ("Missing derived member " ++ Text.unpack n)

cell :: Operation -> Value
cell op = object $
  [ entryId .= E.operationId op
  , "operation" .= key (operationTy op), "unit" .= key (unitTy op)
  , "methods" .= membersAt (operationTy op), "unitMethods" .= membersAt (unitTy op)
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
  [ entryId .= S.sliceId S.Cube, "name" .= fst (description S.Cube)
  , "cells" .= map cell binaryOperations
  , "charts" .= object ["operational" .= chart E.OperationalChart,"categorical" .= chart E.CategoricalChart]
  ] : [table tab | tab <- universe, tab /= S.Cube]
  where
    description :: S.Slice -> (Text,Text)
    description S.Cube = ("Cube","")
    description S.Closed = ("Closed","f (a → b) → (f a → f b)")
    description S.Strengths = ("Strengths","c ⊗ f a → f (c ⊗ a)")
    description S.Distributive = ("Distributive laws","t (g a) ↔ g (t a)")
    description S.Fixed = ("Fixed functors","f a ↔ (k → a), [a], e")
    description S.Composition = ("Composition","f (f a) ↔ f a ↔ a")
    description S.Base = ("Base","Mapping actions")
    boundary :: S.Slice -> Text
    boundary S.Distributive = "A class constraint must apply to g. The exchange keeps the same element. A mapping argument may contract to identity. An extra index changes the shape."
    boundary S.Fixed = "The index k and constant e are independent of a. The reader returns a and the list contains a directly. Keyed lists, NonEmpty and contravariant representations have different shapes."
    boundary _ = ""
    table tab = object $
      [entryId .= s,"name" .= name,"shape" .= shape,
       sliceRows .= [object ["operation" .= key (source r),"name" .= title r,
                          "direction" .= direction r,"strong" .= strong docs r,
                          "requires" .= requires (coordinate r),
                          "display" .= printed r, "signature" .= display (coordinate r), "term" .= signatureTerm (coordinate r)]
                 | r <- nubBy same (filter ((== s) . slice) rows)]] ++
      ["boundary" .= boundary tab | boundary tab /= ""]
      where
        s = S.sliceId tab
        (name,shape) = description tab
    same x y = component (source x) == component (source y)

-- A documented carrier can lack an instance in this build. Keep the
-- cited key even in that case and use the producer's occurrence when known.
namedHeads :: M.LawRecord -> Map.Map Text Value
namedHeads record = Map.fromList
  [ (k,object ["key" .= n,"base" .= Map.findWithDefault n n bases,"arguments" .= args])
  | r <- M.recordReadings record, p <- toList r
  , M.Written _ w _ <- toList (M.assertions p), h@(M.NamedHead n args) <- mentioned w, [k] <- [M.namedKey h] ]
  where
    bases = Map.fromList [(D.constructorKey c,n) | c@(_,_,n) <- Map.elems D.publicConstructors]
    mentioned (M.Only hs) = toList hs
    mentioned (M.FailsAt hs) = toList hs
    mentioned (M.UpToLaziness hs) = toList hs
    mentioned _ = []

-- Preserve the argument boundary from the instance declaration. The
-- reader must not cut the class name out of the full constraint.
failedHeads :: [M.Observation] -> [[Text]]
failedHeads cases = [M.caseInstance t | t <- cases, M.caseOutcome t == M.Differs,
                                  M.LawSubject{} <- [M.caseSubject t]]

atlas :: M.LawRecord -> [M.Observation] -> [M.Relationship] -> Map.Map M.ConceptId M.Concept -> M.Atlas
atlas record cases links concepts = M.Atlas
  { M.atlasSuperclasses = superclassEdges
  , M.atlasNamedHeads = namedHeads record
  , M.atlasCounterexampleHeads = Map.toList $ Map.fromList
      [(k,map (renderTy . D.publicArgument) (D.instanceArguments i))
      | d <- D.declarations, i <- D.instanceDecls d, Just k <- [D.headKey i],
        k `elem` failedHeads cases]
  , M.atlasOperations = nodes docs
  , M.atlasProvisions = provisionEdges
  , M.atlasDerivedCoverage = "Curated lower bound. Other constructions may exist."
  , M.atlasSlices = slices docs
  , M.atlasPairs = toJSON E.comparisons
  , M.atlasInteractions = toJSON (map (I.interactionJSON key) I.interactions)
  , M.atlasRoundTripCases = toJSON I.roundTripCases
  , M.atlasContextGaps = M.contextReport cases superclassEdges links
  , M.atlasParallel = Parallel.report record key
  }
  where docs c = M.documentation (concepts Map.! M.Class c)
