{-# LANGUAGE TemplateHaskell #-}

-- | The index splice stores each graph vertex once. Targets and component
-- representatives refer to its position in the ascending vertex table.
module Functorium.SignatureIndex.Compile (compileIndex, searchRoot) where

import Control.Monad (replicateM, unless)
import Data.Data (Data)
import Data.Text (Text)
import Data.Binary (get, put)
import Data.Binary.Get (Get, getWord8)
import Data.Binary.Put (Put, putWord8)
import qualified Data.IntMap.Strict as IntMap
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import Functorium.Encoding (pack, unpack, readValue, writeValue)
import Functorium.Normal
import Functorium.Reification (methodReadings)
import Functorium.SignatureIndex
import Functorium.Term (Term)
import qualified Functorium.Term as T
import qualified Data.Text as Text
import Language.Haskell.TH (Exp, Q)
import Language.Haskell.TH.Syntax (lift)

-- The search proof excludes negative universals. A rank-two argument
-- is a rigid family over its outer context, never a redex. Use the
-- complete scoped syntax (including predicates and kinds) as its key.
-- Retain the original term everywhere outside graph construction.
searchRoot :: Term -> Term
searchRoot (T.Quant q bs cs body) = T.Quant q bs cs (go body)
  where
    go (T.App (T.Former T.Fun) [input,result]) = T.fun (argument input) (go result)
    go t = t
    argument t@(T.Quant T.Universal _ _ _) =
      let ks = foldr (\(T.Binder _ k) -> T.Arrow T.Invariant k) T.Type bs
          key = T.Constructor (Text.pack ("$rank2:" ++ show (bs,t))) ks (map (const T.Nominal) bs)
      in T.App (T.Con key) [T.App (T.Var n) [] | T.Binder n _ <- bs]
    argument t = t
searchRoot t = t

-- | Run the full catalogue search in one splice. Separate literals let
-- an exporter demand the matches without decoding the graph or its seeds.
compileIndex :: [Term] -> [Term]
             -> (ReductionGraph -> [Term] -> Term -> [(Text,Text,Term)]) -> Q Exp
compileIndex cells shapes classify = do
  readings <- methodReadings
  let entries = [(t,m) | (t,m,_) <- readings]
  i <- either (fail . show) pure (indexWithShapes shapes [(searchRoot t,m) | (t,m) <- entries] cells)
  let graph = signatureGraph i
      bytes = pack (putGraph graph)
      -- Project only successful coordinates. Unmatched probes must never
      -- add roots to the reduction graph or bridge unrelated methods.
      coordinates = [classify graph owner (searchRoot t) | (t,_,owner) <- readings]
      -- Reuse the existing method and cell literals. Store just a vector
      -- of component positions in seed order, including duplicates.
      positions = map (seedComponents i Map.!) (map (searchRoot . fst) entries ++ Map.keys (methodMatches i) ++ shapes)
      labels = pack (put positions)
  unless (unpack get labels == positions) (fail "component positions failed their binary round trip")
  unless (unpack getGraph bytes == graph) (fail "graph failed its binary round trip")
  [| let methods = $(literal entries)
         hits = $(literal (methodMatches i))
         roots = map fst methods ++ Map.keys hits ++ $(literal shapes)
         components = Map.fromList (zip roots (unpack get $(lift labels)))
     in (SignatureIndex methods components (unpack getGraph $(lift bytes))
           hits $(literal (cellMerges i)) $(literal (restatements i)),
         zip methods $(literal [owner | (_,_,owner) <- readings]),
         [(method,row) | (method,rows) <- zip methods $(literal coordinates), row <- rows]) |]
  where
    literal :: (Data a, Eq a) => a -> Q Exp
    literal value = do
      let bytes = pack (writeValue value)
      unless (unpack readValue bytes == value) (fail "index failed its binary round trip")
      [| unpack readValue $(lift bytes) |]

putGraph :: ReductionGraph -> Put
putGraph graph = putList row (Map.toAscList edges)
  where
    edges = graphEdges graph
    ref = put . flip Map.findIndex edges
    row (n,steps) = do
      let Measure slots size = graphMeasures graph Map.! n
      putForm n
      put (slots,size)
      ref (componentIds graph Map.! n)
      putList (\(rule,target) -> writeValue rule >> ref target) (Set.toAscList steps)

getGraph :: Get ReductionGraph
getGraph = do
  rows <- getList $ (,,,) <$> getForm [] <*> (uncurry Measure <$> get) <*> get
                         <*> getList ((,) <$> readValue <*> get)
  let vertices = IntMap.fromDistinctAscList (zip [0..] [n | (n,_,_,_) <- rows])
      vertex = (vertices IntMap.!)
      column f = Map.fromDistinctAscList [(n,f m c es) | (n,m,c,es) <- rows]
  pure (ReductionGraph
    (column (\_ _ es -> Set.fromDistinctAscList [(rule,vertex i) | (rule,i) <- es]))
    (column (\m _ _ -> m))
    (column (\_ c _ -> vertex c)))

putList :: (a -> Put) -> [a] -> Put
putList f xs = put (length xs) >> mapM_ f xs

getList :: Get a -> Get [a]
getList f = get >>= flip replicateM f

-- Fin is indexed by binder depth. Store only its position, and recover
-- it from the in-scope indices as we enter quantifiers and fixed points.
putForm :: Normal n -> Put
putForm (Normal ps) = putList power ps
  where
    power (Power u a) = putForm u >> case a of
      ALocal i xs -> putWord8 0 >> put (index i) >> putList putForm xs
      AApp h xs -> putWord8 1 >> writeValue h >> putList putForm xs
      ASum xs -> putWord8 2 >> putList putForm xs
      AQuant q k cs t -> do
        putWord8 3
        writeValue (q,k)
        putList (\c -> writeValue (() <$ c) >> mapM_ putForm c) cs
        putForm t
      AFix f t -> putWord8 4 >> writeValue f >> putForm t

getForm :: [Fin n] -> Get (Normal n)
getForm scope = Normal <$> getList (Power <$> getForm scope <*> atom)
  where
    inner = getForm (FZ : map FS scope)
    atom = getWord8 >>= \tag -> case tag of
      0 -> do
        i <- get
        case lookup i (zip [0 :: Int ..] scope) of
          Just x -> ALocal x <$> getList (getForm scope)
          Nothing -> fail "out-of-scope index"
      1 -> AApp <$> readValue <*> getList (getForm scope)
      2 -> ASum <$> getList (getForm scope)
      3 -> do
        (q,k) <- readValue
        AQuant q k <$> getList (readValue >>= traverse (\() -> inner)) <*> inner
      4 -> AFix <$> readValue <*> inner
      _ -> fail "unknown normal form tag"
