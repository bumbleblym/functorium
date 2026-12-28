{-# LANGUAGE FlexibleContexts, OverloadedStrings, RankNTypes, TemplateHaskell, TypeOperators, DataKinds #-}
-- | Finite shape enumerators. The single payload of an effect is observed
-- with its trace. A different state transition is a different shape.
module Functorium.Domains (Domain(..), Skeleton(..), View(..), domains, probeDomains, availableAt, difference) where

import Control.Applicative (ZipList(..))
import Control.Comonad.Cofree (Cofree(..))
import qualified Control.Comonad.Trans.Cofree as CF
import Control.Comonad.Trans.Traced (TracedT(..))
import Control.Monad.Trans.Except (ExceptT(..))
import Control.Monad.Trans.Identity (IdentityT(..))
import Control.Monad.Trans.Maybe (MaybeT(..))
import Control.Monad.Trans.Reader (ReaderT(..))
import qualified Control.Monad.Trans.State.Strict as S
import qualified Control.Monad.Trans.State.Lazy as L
import qualified Control.Monad.Trans.Writer.Strict as W
import qualified Control.Monad.Trans.Writer.Lazy as V
import qualified Data.Aeson.Types as A
import qualified Data.DList as DL
import qualified Data.DList.DNonEmpty as DN
import qualified Data.Semigroup as SG
import qualified Data.SOP.BasicFunctors as SOP
import qualified Data.Vinyl.Functor as Vinyl
import Data.Complex (Complex((:+)))
import Data.Foldable (toList)
import Data.Functor.Compose (Compose(..))
import Data.Functor.Identity (Identity(..))
import Data.Functor.Product (Product(..))
import Control.Exception (ErrorCall(..), try)
import Data.IORef
import System.IO.Error (tryIOError)
import Data.List (subsequences,mapAccumL)
import Data.List.NonEmpty (fromList,NonEmpty(..))
import qualified Data.Map as Map
import qualified Data.HashMap.Strict as Hash
import qualified Data.IntMap as IntMap
import qualified Data.Aeson.KeyMap as Key
import qualified Data.Monoid as M
import Data.Ord (Down(..))
import Data.Primitive.Array (Array,arrayFromList)
import Data.Primitive.SmallArray (SmallArray,smallArrayFromList)
import Data.Proxy (Proxy(..))
import qualified Data.Sequence as Seq
import qualified Data.Sequence.NonEmpty as NE
import Data.Tagged (Tagged(..))
import Data.Text (Text)
import qualified Data.Text as Text
import Data.These (These(..))
import Data.Tree (Tree(..))
import Data.Tuple (Solo(..))
import qualified Data.Vector as Vec
import qualified Data.Stream.Monadic as Stream
import qualified Data.Vector.Fusion.Bundle.Monadic as Bundle
import qualified Data.Vector.NonEmpty as NV
import qualified Data.Vector.Strict as SV
import qualified GHC.Generics as G
import qualified Language.Haskell.TH as H

data Skeleton f = Skeleton Int (forall a. [a] -> f a)
data View a = View Bool Text [a] | Thrown Text deriving (Eq,Show)
-- Nothing means the skeletons enumerate the entire finite shape space.
data Domain f = Domain (Maybe Text) [Skeleton f] (forall a. f a -> IO (View a))

-- First compare cardinalities. Shape includes keys, branching, logs,
-- final states and effects. Only then compare the origins of positions.
difference :: Eq a => View a -> View a -> Maybe Text
difference (Thrown a) (Thrown b) | a==b = Nothing
difference Thrown{} _ = Just "exception"
difference _ Thrown{} = Just "exception"
difference (View cut s xs) (View more t ys)
  | length xs /= length ys || cut /= more = Just "count"
  | s /= t = Just "shape"
  | xs /= ys = Just "positions"
  | otherwise = Nothing

shown :: Show a => a -> Text
shown = Text.pack . show

regular :: Traversable f => Maybe Text -> [f ()] -> (forall a. f a -> View a) -> IO (Domain f)
regular bound shapes obs = pure (Domain bound (map skeleton shapes) (pure . obs))
  where
    skeleton s = Skeleton (length s) (\xs -> snd (mapAccumL fill xs s))
    fill (x:xs) _ = (xs,x)
    fill [] _ = error "Missing position"

finite :: (Traversable f,Show (f ())) => [f ()] -> IO (Domain f)
finite xs = regular Nothing xs
               (\v -> View False (shown (() <$ v)) (toList v))

lengths :: [[()]]
lengths = [replicate n () | n <- [0..3]]

nonempty :: [NonEmpty ()]
nonempty = [x:|xs | x:xs <- lengths]

-- A pure ZipList, Repeat and Cofree can produce infinite outputs. Never
-- promote agreement on a prefix to agreement on the whole result.
linear :: Traversable f => [f ()] -> IO (Domain f)
linear xs = regular (Just ("lengths " <> shown (map length xs) <> ", output limit " <> shown limit)) xs
  (\v -> View (not (null (drop limit (toList v)))) "" (take limit (toList v)))
  where limit = 16

stream :: (forall a. [a] -> f a) -> (forall a. f a -> Identity [a]) -> IO (Domain f)
stream make observe = pure $ Domain (Just "lengths 0–3")
  [Skeleton n (make . take n) | n <- [0..3]] (\v -> pure (View False "" (runIdentity (observe v))))

trees :: IO (Domain Tree)
trees = regular (Just ("all ordered trees, node count 1–" <> shown nodes <>
                       ", output depth " <> shown depth <> ", degree " <> shown degree))
  [t | n <- [1..nodes],t <- tree n] $ \v ->
    let (cut,t) = prune depth v in View cut (shown (() <$ t)) (toList t)
  where
    nodes = 3
    depth = 5
    degree = 4
    tree :: Int -> [Tree ()]
    tree n = map (Node ()) (forest (n-1))
    forest 0 = [[]]
    forest n = [t:ts | i <- [1..n],t <- tree i,ts <- forest (n-i)]
    prune :: Int -> Tree a -> (Bool,Tree a)
    prune 1 (Node x ts) = (not (null ts),Node x [])
    prune n (Node x ts) = (not (null (drop degree ts)) || any fst rs,Node x (map snd rs))
      where rs = map (prune (n-1)) (take degree ts)

bits :: [Bool]
bits = [False,True]

tables :: [Bool -> Bool]
tables = [\i -> if i then b else a | a <- bits, b <- bits]

state :: (forall a. (Bool -> (a,Bool)) -> f a) -> (forall a. f a -> Bool -> (a,Bool)) -> IO (Domain f)
state make run = pure $ Domain (Just "all four transitions from both Boolean starts")
  [Skeleton 2 (\xs -> make (\i -> (xs !! fromEnum i,t i))) | t <- tables]
  (\v -> let (xs,ends) = unzip (map (run v) bits) in pure (View False (shown ends) xs))

reader :: (forall a. (Bool -> a) -> f a) -> (forall a. f a -> Bool -> a) -> IO (Domain f)
reader make run = pure $ Domain (Just "both Boolean environments")
  [Skeleton 2 (\xs -> make ((xs !!) . fromEnum))] (\v -> pure (View False "" (map (run v) bits)))

logs :: [[Bool]]
logs = []:map (:[]) bits

effects :: IO (Domain IO)
effects = do
  logRef <- newIORef []
  let action (x:_) tokens = modifyIORef' logRef (++tokens) >> pure x
      action [] _ = error "Missing IO result"
  pure $ Domain (Just "recorded IO traces over two events, length 0–1")
    [Skeleton 1 (\xs -> action xs ts) | ts <- logs]
    (\v -> do
      writeIORef logRef []
      -- Observe a thrown action on each side independently. Keep the
      -- event log and exception class, ignoring ErrorCall stack locations.
      result <- try (tryIOError v)
      ts <- readIORef logRef
      pure $ case result of
        Left (ErrorCall msg) -> Thrown (shown ts <> " ErrorCall " <> shown msg)
        Right (Left e) -> Thrown (shown ts <> " IOException " <> shown e)
        Right (Right x) -> View False (shown ts) [x])

-- One ground realisation per head. Dictionary discovery and the methods
-- tested at each realisation are independent of these input constructors.
domains :: [(Text,H.TypeQ,H.ExpQ)]
domains =
  [ ("[]",[t| [] |],[| linear lengths |])
  , ("Maybe",[t| Maybe |],[| finite [Nothing,Just ()] |])
  , ("Identity",[t| Identity |],[| finite [Identity ()] |])
  , ("NonEmpty",[t| NonEmpty |],[| linear nonempty |])
  , ("ZipList",[t| ZipList |],[| linear (map ZipList lengths) |])
  , ("Tree",[t| Tree |],[| trees |])
  , ("Map Bool",[t| Map.Map Bool |],[| finite [Map.fromList [(b,()) | b <- bs] | bs <- subsequences bits] |])
  , ("IntMap",[t| IntMap.IntMap |],[| finite [IntMap.fromList [(fromEnum b,()) | b <- bs] | bs <- subsequences bits] |])
  , ("HashMap Bool",[t| Hash.HashMap Bool |],[| finite [Hash.fromList [(b,()) | b <- bs] | bs <- subsequences bits] |])
  , ("KeyMap",[t| Key.KeyMap |],[| finite [Key.fromList [(b,()) | b <- bs] | bs <- subsequences ["x","y"]] |])
  , ("(->) Bool",[t| (->) Bool |],[| reader id id |])
  , ("ReaderT Bool Identity",[t| ReaderT Bool Identity |],[| reader (\f -> ReaderT (Identity . f)) (\v -> runIdentity . runReaderT v) |])
  , ("TracedT Any Identity",[t| TracedT M.Any Identity |],[| reader (\f -> TracedT (Identity (f . M.getAny))) (\v -> runIdentity (runTracedT v) . M.Any) |])
  , ("State Bool",[t| S.StateT Bool Identity |],[| state S.state S.runState |])
  , ("Lazy State Bool",[t| L.StateT Bool Identity |],[| state L.state L.runState |])
  , ("Writer [Bool]",[t| W.WriterT [Bool] Identity |],[| finite [W.writer ((),w) | w <- logs] |])
  , ("Lazy Writer [Bool]",[t| V.WriterT [Bool] Identity |],[| finite [V.writer ((),w) | w <- logs] |])
  , ("(,) [Bool]",[t| (,) [Bool] |],[| finite [(w,()) | w <- logs] |])
  , ("IO",[t| IO |],[| effects |])
  , ("Stream Identity",[t| Stream.Stream Identity |],[| stream Stream.fromList Stream.toList |])
  , ("Bundle Identity Vector",[t| Bundle.Bundle Identity Vec.Vector |],[| stream Bundle.fromList Bundle.toList |])
  , ("Seq",[t| Seq.Seq |],[| linear (map Seq.fromList lengths) |])
  , ("NESeq",[t| NE.NESeq |],[| linear (map NE.fromList nonempty) |])
  , ("Vector",[t| Vec.Vector |],[| linear (map Vec.fromList lengths) |])
  , ("Strict.Vector",[t| SV.Vector |],[| linear (map SV.fromList lengths) |])
  , ("NonEmptyVector",[t| NV.NonEmptyVector |],[| linear (map NV.fromNonEmpty nonempty) |])
  , ("Array",[t| Array |],[| linear (map arrayFromList lengths) |])
  , ("SmallArray",[t| SmallArray |],[| linear (map smallArrayFromList lengths) |])
  , ("Cofree Maybe",[t| Cofree Maybe |],[| linear (take 3 (iterate (\v -> () :< Just v) (() :< Nothing))) |])
  , ("CofreeT Maybe Identity",[t| CF.CofreeT Maybe Identity |],[| linear (take 3 (iterate (\v -> CF.CofreeT (Identity (() CF.:< Just v))) (CF.CofreeT (Identity (() CF.:< Nothing))))) |])
  , ("Complex",[t| Complex |],[| finite [() :+ ()] |])
  , ("Product Identity Identity",[t| Product Identity Identity |],[| finite [Pair (Identity ()) (Identity ())] |])
  , ("ExceptT Bool Identity",[t| ExceptT Bool Identity |],[| finite [ExceptT (Identity x) | x <- Right ():map Left bits] |])
  , ("IdentityT Identity",[t| IdentityT Identity |],[| finite [IdentityT (Identity ())] |])
  , ("MaybeT Identity",[t| MaybeT Identity |],[| finite [MaybeT (Identity x) | x <- [Nothing,Just ()]] |])
  , ("First",[t| M.First |],[| finite [M.First Nothing,M.First (Just ())] |])
  , ("Last",[t| M.Last |],[| finite [M.Last Nothing,M.Last (Just ())] |])
  , ("Alt Maybe",[t| M.Alt Maybe |],[| finite [M.Alt Nothing,M.Alt (Just ())] |])
  , ("Compose Maybe Maybe",[t| Compose Maybe Maybe |],[| finite (map Compose [Nothing,Just Nothing,Just (Just ())]) |])
  , ("Generic composition",[t| Maybe G.:.: Maybe |],[| finite (map G.Comp1 [Nothing,Just Nothing,Just (Just ())]) |])
  , ("Generic product",[t| Identity G.:*: Identity |],[| finite [Identity () G.:*: Identity ()] |])
  , ("U1",[t| G.U1 |],[| finite [G.U1] |])
  , ("M1",[t| G.M1 G.D ('G.MetaData "D" "M" "P" 'False) Identity |],[| finite [G.M1 (Identity ())] |])
  , ("Par1",[t| G.Par1 |],[| finite [G.Par1 ()] |])
  , ("Rec1 Identity",[t| G.Rec1 Identity |],[| finite [G.Rec1 (Identity ())] |])
  , ("Proxy",[t| Proxy |],[| finite [Proxy] |])
  , ("Dual",[t| M.Dual |],[| finite [M.Dual ()] |])
  , ("Product",[t| M.Product |],[| finite [M.Product ()] |])
  , ("Sum",[t| M.Sum |],[| finite [M.Sum ()] |])
  , ("Down",[t| Down |],[| finite [Down ()] |])
  , ("Solo",[t| Solo |],[| finite [MkSolo ()] |])
  , ("Tagged Bool",[t| Tagged Bool |],[| finite [Tagged ()] |])
  ]

-- Mixed empty and populated inner shapes expose loss of outer positions.
probeDomains :: [(Text,H.TypeQ,H.ExpQ)]
probeDomains = domains ++
  [ ("These Bool",[t| These Bool |],[| finite (That () : map This bits ++ [These b () | b <- bits]) |])
  , ("Either String",[t| Either String |],[| finite [Left "",Left "error", Right ()] |])
  , ("ExceptT String Maybe",[t| ExceptT String Maybe |],
       [| finite (map ExceptT [Nothing,Just (Left ""),Just (Left "error"),Just (Right ())]) |])
  , ("Result",[t| A.Result |],[| finite [A.Error "",A.Error "error",A.Success ()] |])
  , ("IResult",[t| A.IResult |],[| finite [A.IError [] "",A.IError [A.Index 0] "error",A.ISuccess ()] |])
  , ("DList",[t| DL.DList |],[| stream DL.fromList (Identity . toList) |])
  , ("DNonEmpty",[t| DN.DNonEmpty |],
       [| pure (Domain (Just "lengths 1–3") [Skeleton n (DN.fromNonEmpty . fromList . take n) | n <- [1..3]]
             (\v -> pure (View False "" (toList v)))) |])
  , ("Semigroup.First",[t| SG.First |],[| finite [SG.First ()] |])
  , ("Semigroup.Last",[t| SG.Last |],[| finite [SG.Last ()] |])
  , ("Max",[t| SG.Max |],[| finite [SG.Max ()] |])
  , ("Min",[t| SG.Min |],[| finite [SG.Min ()] |])
  , ("I",[t| SOP.I |],[| finite [SOP.I ()] |])
  , ("Vinyl.Identity",[t| Vinyl.Identity |],[| finite [Vinyl.Identity ()] |])
  , ("Thunk",[t| Vinyl.Thunk |],[| finite [Vinyl.Thunk ()] |])
  , ("Compose [] Maybe",[t| Compose [] Maybe |],
       [| finite [Compose xs | shape <- lengths, xs <- traverse (const [Nothing,Just ()]) shape] |])
  ]

-- isInstance only matches a head. Discharge the resulting ground
-- prerequisites too (e.g. Alternative Identity for a transformer).
availableAt :: H.Name -> [H.Type] -> H.Q Bool
availableAt cls ts = do
  ds <- H.reifyInstances cls ts
  or <$> mapM accepts ds
  where
    accepts (H.InstanceD _ context h _) = do
      let bindings = match h (foldl H.AppT (H.ConT cls) ts)
          subst (H.VarT v) = maybe (H.VarT v) id (lookup v bindings)
          subst (H.AppT a b) = H.AppT (subst a) (subst b)
          subst (H.SigT a _) = subst a
          subst a = a
          solve (H.AppT a b) acc = solve a (b:acc)
          solve (H.ConT c) acc = availableAt c acc
          solve _ _ = pure False
      and <$> mapM (\p -> solve (subst p) []) context
    accepts _ = pure False
    match (H.VarT x) t = [(x,t)]
    match (H.AppT f a) (H.AppT g b) = match f g ++ match a b
    match (H.SigT f _) t = match f t
    match _ _ = []
