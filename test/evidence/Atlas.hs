{-# LANGUAGE OverloadedStrings, TemplateHaskell #-}
-- The independent atlas audit runs once. Avoid specialising each JSON projection.
{-# OPTIONS_GHC -O0 -fno-ignore-interface-pragmas #-}

-- | An independent reading of the exported atlas. Start with GHC's
-- method owners and types, and query the graph without using the
-- exporter's seed positions, keys, coordinate list or provision filter.
module Atlas (checkAtlas) where

import Control.Monad (forM, unless)
import qualified Data.ByteString as BS
import qualified Data.ByteString.Lazy as BL
import Data.Aeson (encode, eitherDecodeStrict', Value, toJSON, withObject, (.:))
import Data.Aeson.Types (Parser, parseEither)
import Data.List (sort, (\\))
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Functorium as C
import qualified Functorium.Declarations as D
import qualified Functorium.Edges as E
import Functorium.Evidence (Provision (..), WitnessName (..), catalogueIndex, searchRoot, methodCoordinates, SignatureIndex (..))
import qualified Functorium.Normal as N
import qualified Functorium.Operations as O
import Functorium.Reification (qualifiedSignature)
import Functorium.Shapes (seeds)
import qualified Functorium.Shapes as S
import Functorium.Universe (universe)
import Functorium.Ty
import qualified Language.Haskell.TH as TH
import Language.Haskell.TH.Syntax (lift)

type Edge = (C.ClassId,Text,Text,Text,Text,Map.Map Text Text)
type Coordinate = (Text,Text,Text,Text,Text)

readAtlas :: Value -> Parser ([Text],[Edge],[(Text,[Coordinate])],[C.Superclass])
readAtlas = withObject "atlas" $ \o -> do
  nodes <- o .: "operations" >>= mapM (withObject "node" (.: "id"))
  edges <- o .: "provisions" >>= mapM (withObject "provision" $ \e ->
    (,,,,,) <$> e .: "class" <*> e .: "witness" <*> e .: "basis" <*> e .: "operation" <*> e .: "signature" <*> e .: "owner")
  tables <- o .: "slices" >>= mapM (withObject "slice" $ \s -> do
    label <- s .: "id"
    (,) label <$> if label `elem` [S.sliceId S.Fixed,S.sliceId S.Distributive]
      then s .: "rows" >>= mapM (withObject "row" $ \r ->
        (,,,,) label <$> r .: "operation" <*> r .: "name" <*> r .: "direction" <*> r .: "signature")
      else pure [])
  parents <- o .: "superclasses"
  pure (nodes,edges,tables,parents)

-- Inspect actual arrow arguments. A reader may take its index before
-- the functor, or bundle the two as a product.
coordinates :: [Ty] -> Ty -> [(Text,Text,Ty)]
coordinates owners (Quant Universal bs cs body) =
  [(slice,dir,Quant Universal bs cs arrow)
  | arrow@(App (Former Fun) [x,y]) <- readings
  , (dir,u,v) <- [("lax",x,y),("oplax",y,x)]
  , slice <- classify u v]
  where
    -- A mapping argument can be specialised to identity. Require the
    -- same element and both heads in the result before checking the graph.
    exchanges = [fun (App t [App g [a]]) (App g [App t [a]])
                | App (Former Fun) [App (Former Fun) [a,App g [b]],
                      App (Former Fun) [App t [x],App h [App u [y]]]] <- [body],
                  x == a, y == b, g == h, t == u]
    readings = body : exchanges ++ case body of
      App (Former Fun) [k,App (Former Fun) [fa,a]] -> [fun fa (fun k a)]
      App (Former Fun) [App (Former (Tensor Product)) [k,fa],a] -> [fun fa (fun k a)]
      _ -> []
    owns f = App (Var f) [] `elem` owners
    classify (App (Var t) [App (Var g) [a]]) target
      | owns t && t /= g && element a && target == App (Var g) [App (Var t) [a]]
      , or [App (Var g) [] `elem` args | Class _ args <- cs] = [S.sliceId S.Distributive]
    classify source (App (Var t) [a]) | owns t && element a = [S.sliceId S.Fixed | fixed source]
      where
        fixed (Fix Least n rhs) = rhs == tensor Sum (unit Product) (tensor Product a (App (Var n) []))
        fixed (App (Former Fun) [k,b]) = b == a && index k
        fixed k = constant k
        constant (App ClassParameter{} []) = True
        constant (App (Con _) args) = null args || args == [App (Var t) []]
        constant _ = False
        index (App (Former Fun) [l,r]) = index l && index r
        index k = constant k
    classify _ _ = []
    element (App (Var a) []) = Binder a Type `elem` bs
    element _ = False
coordinates _ _ = []

expect :: (MonadFail m,Ord a,Show a) => String -> [a] -> [a] -> m ()
expect label wanted got = unless (sort wanted == sort got) $
  fail (label ++ " missing " ++ show (take 3 (wanted \\ got)) ++ ", unexpected " ++ show (take 3 (got \\ wanted)))

checkAtlas :: [Provision] -> TH.Q TH.Exp
checkAtlas witnesses = do
  -- D.declarations and the atlas share the original reading. Reify the
  -- inventory separately so that losing a whole method or a quantified
  -- parent in that reading cannot make both projections agree.
  let parentShape n args (TH.ForallT bs [] t) = parentShape (n + length bs) args t
      parentShape n args (TH.AppT t _) = parentShape n (args+1) t
      parentShape n args (TH.ConT c) = pure (c,n,args)
      parentShape _ _ t = fail ("Unexpected superclass " ++ TH.pprint t)
  methods <- fmap concat $ forM D.declarations $ \d -> do
    TH.ClassI (TH.ClassD supers _ _ _ members) _ <- TH.reify (D.classNameGHC d)
    shapes <- mapM (parentShape 0 0) supers
    let ownerLabel = show (D.classNameGHC d)
    expect ("superclasses of " ++ ownerLabel) shapes
      [(D.classNameGHC (D.declaration c),length bs,length xs) | D.Super bs c xs <- D.parents d]
    expect ("method names of " ++ ownerLabel) [m | TH.SigD m _ <- members] [m | D.MethodDecl m _ <- D.methods d]
    forM (D.methods d) $ \(D.MethodDecl m _) -> do
      TH.ClassOpI n ty owner <- TH.reify m
      let cls = D.classId d
      unless (owner == D.classNameGHC d && m == n) (fail ("wrong declaration for " ++ show m))
      Quant q bs (Class _ args : cs) body <- qualifiedSignature cls owner ty
      -- A constructor with the old printed name cannot stand in for an index.
      unless (length args == length (D.parameters d) &&
              and [arg == App (ClassParameter (D.className cls) parameter) []
                  | (Binder parameter Type,arg) <- zip (D.parameters d) args])
        (fail ("Lost rigid class parameter for " ++ show m))
      pure ((cls,n),Quant q bs cs body,args)
  expect "GHC method projections" [(m,t) | (m,t,_) <- methods]
    [(m,t) | (t,m) <- indexedMethods catalogueIndex]
  -- Reify the compiled witness, independently of the exporter's quoted
  -- declaration. Its owner need not be the first (or only) unary binder.
  constructions <- forM witnesses $ \(Provision c t (WitnessName n)) -> do
    Just name <- TH.lookupValueName (Text.unpack n)
    TH.VarI _ (TH.ForallT quantified context _) _ <- TH.reify name
    let d = D.declaration c
        local (TH.KindedTV x _ _) = x
        local (TH.PlainTV x _) = x
        bindings = zip (map local quantified) (fst (splitUniversal t))
    case ([param | Binder param _ <- D.parameters d],
          [x | TH.AppT (TH.ConT owner) (TH.VarT x) <- context, owner == D.classNameGHC d]) of
      ([param],[x]) | Just (Binder arg (Arrow _ Type Type)) <- lookup x bindings ->
        pure (c,n,t,Map.singleton (nameText param) (nameText arg))
      _ -> fail ("missing or ambiguous witness constraint for " ++ Text.unpack n)
  let graph = signatureGraph catalogueIndex
      component t = N.componentIds graph Map.! N.factorise (searchRoot t)
      label = Text.pack . TH.nameBase
      -- A route names the first public anchor of the component. Resolve
      -- candidate anchors from identities, independently of Atlas.key.
      anchors = Map.fromListWith Set.union
        [(component t,Set.singleton k) | (k,t) <-
          [("method/" <> C.conceptName (C.Class c) <> "." <> label n,t) | ((c,n),t,_) <- methods] ++
          [("shape/" <> n,t) | (_,n,_,t) <- seeds] ++
          [("cube/" <> E.operationId op <> suffix,f op)
           | op <- O.binaryOperations, (suffix,f) <- [("",O.operationTy),("/unit",O.unitTy)]]]
      route t = Set.findMin (anchors Map.! component t)
      display = renderTy . snd . splitUniversal
      parameterNames c = [nameText x | Binder x _ <- D.parameters (D.declaration c)]
      declared :: [Edge]
      declared = [(c,label n,"declared",route t,display t,Map.fromList (zip (parameterNames c) (map renderTy args)))
                 | ((c,n),t,args) <- methods]
      supplied c t = any (\((d,_),u,_) -> c == d && N.connected graph t u) methods
      derived :: [Edge]
      derived =
        [(c,n,"derived",route t,display t,args)
        | (c,n,t,args) <- constructions, not (supplied c t)]
      readings = [((t,m),(s,dir,form)) | (m,t,owners) <- methods,
                  (s,dir,form) <- coordinates owners t, N.connected graph t form]
      candidates :: [Coordinate]
      candidates = [(s,route t,label n,dir,display form)
                   | ((t,(_,n)),(s,dir,form)) <- readings]
  expect "all components have one anchor" (Set.toList (Set.fromList (Map.elems (N.componentIds graph)))) (Map.keys anchors)
  expect "method coordinates before merging rows" readings methodCoordinates
  let models = (map Set.findMin (Map.elems anchors),declared,derived,candidates)
  [| checkProjection $(lift (BL.toStrict (encode models))) |]

-- Reification still takes place at compile time. Test GHC's expected rows
-- against the actual exported edition after its articles have been loaded.
checkProjection :: BS.ByteString -> C.Atlas -> IO ()
checkProjection bytes atlas = do
  (keys,declared,derived,candidates) <- either fail pure (eitherDecodeStrict' bytes)
  (nodes,edges,tables,parents) <- either fail pure (parseEither readAtlas (toJSON atlas))
  let rows = concatMap snd tables
      ids = map fst tables
  expect "slice routes" (map S.sliceId universe) ids
  unless (Set.size (Set.fromList ids) == length ids) (fail "Duplicate slice route")
  let identity (c,_,_,k,_,_) = (c,k)
      place (s,k,_,_,_) = (s,k)
  expect "public keys" keys nodes
  let provided = [e | e@(_,_,"derived",_,_,_) <- edges]
  expect "declared edges" (declared ++ provided) edges
  expect "one checked witness per independent provision"
    (Set.toList (Set.fromList (map identity derived))) (map identity provided)
  expect "unverified witness edges" [] (provided \\ derived)
  expect "discovered coordinates" (Set.toList (Set.fromList (map place candidates))) (map place rows)
  expect "invalid coordinates" [] (rows \\ candidates)
  let direct = [(D.classId d,c,renderTy (Quant Universal locals [] (App (Var name) args)),
                 [nameText n | Binder n _ <- locals],map renderTy args)
               | d <- D.declarations, D.Super locals c args <- D.parents d,
                 Just name <- [mkName (Text.takeWhileEnd (/= '.') (D.classLabel c))]]
  expect "plain superclass paths"
    [(D.classId d,c) | d <- D.declarations, D.Super [] c args <- D.parents d,
       length [() | App (Var _) [] <- args] == length args]
    [(C.subclass e,C.superclass e) | e <- parents, C.classParent e]
  expect "direct parents" direct [(C.subclass e,C.superclass e,C.constraint e,C.binders e,C.arguments e) | e <- parents]
