{-# LANGUAGE RankNTypes, OverloadedStrings, ScopedTypeVariables, TemplateHaskell #-}
-- | Free positions for finite shapes. A Kleisli argument is a dependent
-- product, one independent inner skeleton for each point of its source.
module Functorium.Law.Shapes where

import Control.Applicative ((<|>))
import Control.Exception (ErrorCall(..), catch, evaluate)
import Control.Monad (ap,replicateM)
import Data.Aeson (ToJSON(..),FromJSON(..),object,(.=),withObject,(.:))
import Data.List (find)
import Data.Text (Text)
import qualified Data.Text as T
import Data.Typeable (Typeable)
import Functorium.Domains
import Functorium.Law
import Functorium.Law.Check (Sides(..))
import Functorium.Law.Examples (instanceFor)

-- Free function symbols retain their arguments, including order and
-- repetitions. A co-Kleisli application retains the whole observed input.
data Point = At Int | Call Int [IO (View Point)]

describe :: Point -> IO Text
describe (At i) = pure (T.pack (show i))
describe (Call i args) = do
  xs <- mapM (>>= render) args
  pure ("g" <> T.pack (show i) <> "(" <> T.intercalate "," xs <> ")")
  where
    render (Thrown msg) = pure msg
    render (View cut tag ps) = do
      xs <- mapM describe ps
      pure (tag <> "[" <> T.intercalate "," xs <> (if cut then "…]" else "]"))

plain :: Point -> IO (View Point)
plain x = pure (View False "" [x])

data Supply = Supply Int [(Int,Int)] [(Int,Int)] Int
newtype Gen a = Gen { generate :: Supply -> [(a,Supply)] }
instance Functor Gen where fmap f g = g >>= pure . f
instance Applicative Gen where
  pure x = Gen (\s -> [(x,s)])
  (<*>) = ap
instance Monad Gen where
  g >>= k = Gen (\s -> [(b,u) | (a,t) <- generate g s,(b,u) <- generate (k a) t])

fresh :: Int -> Gen Int
fresh v = Gen $ \(Supply n vs ss fuel) -> [(n,Supply (n+1) ((v,n):vs) ss fuel)]
atom :: Int -> Gen Point
atom v = At <$> fresh v
choices :: [a] -> Gen a
choices xs = Gen $ \s -> [(x,s) | x <- xs]
inside :: Domain f -> Gen a -> Gen (f a)
inside (Domain _ shapes _) g = do
  Skeleton n build <- Gen $ \(Supply k vs ss fuel) ->
    [(s,Supply k vs ((index,n):ss) (fuel-n)) |
      (index,s@(Skeleton n _)) <- zip [0..] shapes, n <= fuel]
  build <$> replicateM n g

family :: Int -> Gen a -> Gen (Point -> a)
family v g = do
  keys <- Gen $ \s@(Supply _ vs _ _) -> [(reverse [i | (w,i) <- vs,w==v],s)]
  xs <- replicateM (length keys) g
  pure $ \p -> case p of
    At n | Just x <- lookup n (zip keys xs) -> x
    _ -> error "Kleisli argument outside the generated family"

observeInput :: Domain f -> f a -> IO (View a)
observeInput (Domain _ _ see) = see

-- Leave counted English to the renderer. A finite bound is a cardinality,
-- other bounds describe which skeletons were enumerated.
data Region = Region Text (Either Int Text) Int deriving (Eq,Show)
instance ToJSON Region where
  toJSON (Region carrierName extent limit) = object
    ["carrier" .= carrierName,"bound" .= either toJSON toJSON extent,"positionLimit" .= limit]
instance FromJSON Region where
  parseJSON = withObject "shape domain" $ \o -> Region <$> o .: "carrier"
    <*> ((Left <$> o .: "bound") <|> (Right <$> o .: "bound")) <*> o .: "positionLimit"

data Run = Run LawRef [Text] Region Int Int (Maybe (Text,Observation))

data Report = Report LawRef [Text] Region Int Int (Maybe Text) (Maybe Text) deriving (Eq,Show)
instance ToJSON Report where
  toJSON (Report r h domain n cuts diff failure) = object
    ["law" .= r,"head" .= h,"domain" .= domain,"cases" .= n,"prefixes" .= cuts,
     "difference" .= diff,"failure" .= failure]
instance FromJSON Report where
  parseJSON = withObject "shape trial" $ \o -> Report <$> o .: "law" <*> o .: "head" <*> o .: "domain"
    <*> o .: "cases" <*> o .: "prefixes" <*> o .: "difference" <*> o .: "failure"

report :: Run -> Report
report (Run r h domain n cuts bad) =
  Report r h domain n cuts (fmap fst bad) (fmap (caseSupport . snd) bad)

analyse :: forall f a. Typeable f => Text -> Domain f -> (a -> IO (View Point))
        -> Gen (Sides f a) -> IO Run
analyse label (Domain bound shapes _) observe g = do
  let -- Flat products retain the full three-input domain. Bound the
      -- dependent tree by its total number of edges, not payload values.
      smallest = minimum [n | Skeleton n _ <- shapes]
      budget = maximum ((smallest + smallest*smallest + smallest*smallest*smallest):6:[3*n | Skeleton n _ <- shapes])
      inputs = generate g (Supply 0 [] [] budget)
      domain = Region label (maybe (Left (length shapes)) Right bound) budget
      inspect x = (observe x >>= force) `catch` (\(ErrorCall msg) -> pure (Thrown (T.pack msg)))
      force v@(Thrown _) = pure v
      force v@(View cut tag xs) = evaluate (length xs `seq` cut `seq` T.length tag `seq` v)
      summary (View cut tag xs) = T.unwords [tag,"positions =",shown (length xs) <> (if cut then "+" else "")]
      summary (Thrown msg) = "exception: " <> msg
      prefix (View True _ _) = True
      prefix _ = False
      labels (View cut tag xs) = View cut tag <$> mapM describe xs
      labels (Thrown msg) = pure (Thrown msg)
      output (Thrown msg) = "exception: " <> msg
      output (View cut tag xs) = T.unwords [tag,shown (length xs) <> (if cut then "+" else ""),T.intercalate " " xs]
      compareOne (Sides _ _ x y,Supply _ _ ss _) = do
        l <- inspect x
        r <- inspect y
        let initial = difference (erase l) (erase r)
            erase (View cut tag xs) = View cut tag (() <$ xs)
            erase (Thrown msg) = Thrown msg
        (d,a,b) <- case initial of
          Just k -> pure (Just k,summary l,summary r)
          Nothing -> do
            a <- labels l
            b <- labels r
            pure (difference a b,output a,output b)
        d `seq` pure (prefix l || prefix r, (\k -> (k,shown (reverse ss),a,b)) <$> d)
  case inputs of
    [] -> fail ("No generic inputs for " ++ show domain)
    (s@(Sides ref _ _ _),_):_ -> do
      key <- instanceFor s
      results <- mapM compareOne inputs `catch` (\(ErrorCall msg) -> fail (show (domain,ref,msg)))
      let bad = find (maybe False (const True) . snd) results >>= snd
          identifier = T.intercalate "/" ["positions",T.pack (show (lawOwner ref)),lawName ref,label]
          failure (k,input,a,b) = (k,Observation (LawSubject ref) key
            ("For " <> label <> ", each pair gives the shape index and the number of positions.\n" <> input) identifier a b GenericProbe)
      pure (Run ref key domain (length results) (length (filter fst results)) (failure <$> bad))
  where shown :: Show b => b -> Text
        shown = T.pack . show

optional :: Domain f -> Maybe (f a) -> IO (View a)
optional _ Nothing = pure (View False "Nothing" [])
optional d (Just x) = do
  v <- observeInput d x
  pure $ case v of
    View cut tag xs -> View cut ("Just " <> tag) xs
    Thrown msg -> Thrown msg

controls :: Bool
controls =
  let v = View False "" :: [Int] -> View Int
      lists = Domain (Just "lists") [Skeleton n id | n <- [0..2]] (pure . vList)
      vList = View False ""
      inputs = do
        xs <- inside lists (atom 0)
        k <- family 0 (inside lists (atom 1))
        h <- family 1 (inside lists (atom 2))
        pure (map (map (length . h) . k) xs)
  in difference (v [undefined]) (v []) == Just "count" &&
     difference (v [1,2]) (v [2,1]) == Just "positions" &&
     all (\x -> x `elem` map fst (generate inputs (Supply 0 [] [] 6))) [[[1],[0]],[[0],[1]],[[],[1,0]]]
