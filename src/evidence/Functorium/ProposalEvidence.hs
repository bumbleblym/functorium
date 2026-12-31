{-# LANGUAGE ExistentialQuantification, DeriveFunctor, RankNTypes, OverloadedStrings, EmptyDataDeriving, EmptyCase, FlexibleContexts, ScopedTypeVariables #-}
-- | Concrete interpretations, deliberately separate from the GHC hierarchy.
module Functorium.ProposalEvidence (crosswalk1, Rows(..), ChoiceModel(..), choiceModels, Policy(..), policies, Candidate(..), contextModels, experiments, Application(..), Operation(..), applicationModels, Trial, Inputs, axis, cross, checkDomain, firstInput, domainValues, checkInputs, contrasts, counts, passed) where

import Data.Semigroup (First(..))
import Functorium.Contexts (Confirmation, separates)
import qualified Functorium.Declarations as D
import qualified Functorium.Identifiers as C
import qualified Functorium.Ty as T
import Data.Crosswalk (Crosswalk(..))
import Control.Applicative (ZipList(..), (<|>))
import Control.Arrow (first, left, loop, (***), (+++))
import Control.Comonad (Comonad,duplicate)
import Control.Comonad.Env (env, runEnv)
import Control.Comonad.Store (store, peek, pos)
import Control.Comonad.Traced (traced, runTraced)
import qualified Data.Map.Strict as Map
import qualified Data.IntMap.Strict as IntMap
import Data.Monoid (Any(..))
import Functorium.Constructions (crosswalk1)
import Data.Tree (Tree(..))
import Data.Functor.Alt (Alt(..))
import Data.Functor.Apply (Apply((<.>)))
import qualified Data.Zip as Z
import Control.Monad.Zip (mzip)
import Data.Functor.Contravariant (Contravariant(..))
import Data.Functor.Const (Const(..))
import Data.Functor.Identity (Identity(..))
import qualified Data.List as List
import qualified Data.List.NonEmpty as NE
import Data.List.NonEmpty (NonEmpty(..))
import Data.Profunctor (WrappedArrow(..), first', left', unfirst)
import Data.Profunctor.Product ((***!), (+++!))
import Data.Proxy (Proxy(..))
import Data.Text (Text)
import Functorium.Constructions (phantom)

-- NonEmpty has no Crosswalk dictionary in semialign. Give this
-- interpretation its own type, with the canonical forward traversal.
newtype Rows a = Rows (NonEmpty a) deriving (Eq,Show)
instance Functor Rows where fmap f (Rows xs) = Rows (fmap f xs)
instance Foldable Rows where foldMap f (Rows xs) = foldMap f xs
-- Use the library list instance, including its nil case. Each resulting
-- column has a contributor, so converting a column back is total for the
-- list effects under test. Never delegate the reference side to the slot.
instance Crosswalk Rows where
  crosswalk k (Rows xs) = Rows . NE.fromList <$> crosswalk k (NE.toList xs)

-- A trial dictionary lets the actual Alt laws run against a candidate
-- operation, including non-associative ones, without orphan instances.
data Candidate f a = Candidate (forall b. f b -> f b -> f b) (f a)
instance Functor f => Functor (Candidate f) where
  fmap h (Candidate op x) = Candidate op (fmap h x)
instance Functor f => Alt (Candidate f) where
  Candidate op x <!> Candidate _ y = Candidate op (op x y)
instance Apply f => Apply (Candidate f) where
  Candidate op f <.> Candidate _ x = Candidate op (f <.> x)
instance Eq (f a) => Eq (Candidate f a) where
  Candidate _ x == Candidate _ y = x == y

data ChoiceModel = forall f. (Functor f, Eq (f Bool), Show (f Bool)) =>
  ChoiceModel Text Text [f Bool] (forall a. f a -> f a -> f a) (Maybe (f Bool))

-- Tags form the free band on three generators. The Green–Rees
-- invariant recurses on the prefix before the last new letter and
-- the suffix after the last new letter scanning from the right.
data Tag = A | B | C deriving (Show,Eq,Enum,Bounded)
data WordKey = EmptyWord | Split WordKey Tag Tag WordKey deriving Eq
wordKey :: [Tag] -> WordKey
wordKey [] = EmptyWord
wordKey xs = Split (wordKey pre) l r (wordKey (reverse post))
  where
    split ys = let k = maximum [i | t <- List.nub ys, Just i <- [List.elemIndex t ys]]
               in (take k ys,ys !! k)
    (pre,l) = split xs
    (post,r) = split (reverse xs)

data Tagged a = Tagged [Tag] a deriving (Show,Functor)
instance Eq a => Eq (Tagged a) where
  Tagged u x == Tagged v y = wordKey u == wordKey v && x == y

newtype Capped a = Capped (NonEmpty a) deriving (Show,Eq,Functor)
data Span a = Span a a deriving (Show,Eq,Functor)
data Move a = Move Tag a deriving (Show,Eq,Functor)

newtype Optional a = Optional (Maybe (Move a)) deriving (Show,Eq,Functor)

-- A single key suffices to distinguish collision policies. Reuse
-- exactly the same operations for the union and choice trials.
data Policy = Policy Text (forall a. Maybe a -> Maybe a -> Maybe a)
policies :: [Policy]
policies = [ Policy "First success" (<!>), Policy "Last success" (flip (<!>))
           , Policy "Annihilating Maybe" (<*) ]

choiceModels :: [ChoiceModel]
choiceModels =
  [ChoiceModel name "The test tries every optional Boolean at a single key, with Nothing as the unit."
    options op (Just Nothing) | Policy name op <- policies] ++
  [ ChoiceModel "Lists" "The test covers the empty list and both singleton Boolean lists." ([]:map (:[]) bits) (<!>) (Just [])
  , ChoiceModel "Tagged" "The test pairs each of the 3 free-band generators with each Boolean payload."
      [Tagged [t] b | t <- tags, b <- bits] (\(Tagged xs x) (Tagged ys _) -> Tagged (xs ++ ys) x) Nothing
  , ChoiceModel "Capped" "The test covers every Boolean list of length 1–2."
      [Capped (x :| xs) | x <- bits, xs <- []:map (:[]) bits]
      (\(Capped (x :| xs)) (Capped (y :| _)) -> Capped (x :| take 1 (xs ++ [y]))) Nothing
  , ChoiceModel "Either e" "The test uses each Boolean as both an error and a success." (map Left bits ++ map Right bits) (<!>) Nothing
  , ChoiceModel "Span" "The test covers every pair of Boolean endpoints." [Span x y | x <- bits, y <- bits]
      (\(Span x _) (Span _ y) -> Span x y) Nothing
  , ChoiceModel "Map k" "The test covers every partial Boolean map on 2 keys." (map Map.fromList maps) (<!>) (Just Map.empty)
  , ChoiceModel "IntMap" "The test covers every partial Boolean map on the integer keys 0 and 1." (map IntMap.fromList maps) (<!>) (Just IntMap.empty)
  , ChoiceModel "ZipList" "The test covers every Boolean list of length 0–2."
      [ZipList xs | n <- [0..2], xs <- sequence (replicate n bits)] (<|>) (Just (ZipList []))
  , ChoiceModel "Cyclic" "The test pairs each of the 3 moves with each Boolean payload." moves wins Nothing
  , ChoiceModel "Optional cyclic" "The test pairs each of the 3 moves with each Boolean payload and includes the empty choice." (map Optional (Nothing:map Just moves))
      (\(Optional x) (Optional y) -> Optional (adjoin wins x y)) (Just (Optional Nothing))
  , ChoiceModel "Exclusive" "The test tries every optional Boolean. A pair of successes cancels out." options
      (\x y -> case (x,y) of (Just _,Just _) -> Nothing; _ -> x <!> y) (Just Nothing)
  , ChoiceModel "NOR" "The test pairs each Boolean tag with each Boolean payload." [(x,y) | x <- bits,y <- bits]
      (\(x,a) (y,_) -> (not (x || y),a)) Nothing
  ]
  where
    bits = [False,True]
    tags = [minBound..maxBound]
    options = Nothing:map Just bits
    maps = [[(k,x) | (k,Just x) <- zip [0::Int,1] [a,b]] | a <- options, b <- options]
    moves = [Move t b | t <- tags, b <- bits]
    wins x@(Move a _) y@(Move b _) | (fromEnum a+1) `mod` length tags == fromEnum b = y
                                     | otherwise = x
    adjoin _ Nothing y = y
    adjoin _ x Nothing = x
    adjoin op (Just x) (Just y) = Just (op x y)

data VoidF a deriving (Eq,Show)
instance Functor VoidF where fmap _ v = case v of {}
instance Contravariant VoidF where contramap _ v = case v of {}

roundTrip :: forall f. (Eq (f Bool), Functor f, Contravariant f) => f Bool -> Bool
roundTrip x = phantom (phantom x :: f ()) == x

-- Only this runner constructs a trial. The predicate and the contrast
-- consume the very same typed inputs, before rendering the two examples.
-- Keep the domain factored. Enumeration and the labels on its axes
-- are constructed together, including repeated and empty inputs.
data Inputs a = Inputs [[String]] [([String],a)]
data Trial = Trial [[String]] [[String]] !Int !Int

axis :: Show a => [a] -> Inputs a
axis xs = Inputs [labels] (zip (map (:[]) labels) xs)
  where labels = map show xs

cross :: Inputs a -> Inputs b -> Inputs (a,b)
cross (Inputs ds xs) (Inputs es ys) = Inputs (ds ++ es)
  [(i ++ j,(x,y)) | (i,x) <- xs, (j,y) <- ys]

firstInput :: Inputs a -> Maybe a
firstInput (Inputs _ ((_,x):_)) = Just x
firstInput _ = Nothing

domainValues :: Trial -> [[String]]
domainValues (Trial ds _ _ _) = ds

contrasts :: Trial -> [[String]]
contrasts (Trial _ xs _ _) = xs

counts :: Trial -> (Int,Int)
counts (Trial _ _ matches total) = (matches,total)

passed :: Trial -> Bool
passed t = uncurry (==) (counts t)

checkInputs :: (Eq a,Show a) => [a] -> (a -> Bool) -> Trial
checkInputs = checkDomain . axis

checkDomain :: Eq a => Inputs a -> (a -> Bool) -> Trial
checkDomain (Inputs ds xs) predicate = List.foldl' step (Trial ds examples 0 0) xs
  where
    examples = map fst (take 2 (List.nubBy (\a b -> snd a == snd b) xs))
    step (Trial d es matches total) (_,x) =
      Trial d es (if predicate x then matches + 1 else matches) (total + 1)

-- The model selects two complete dictionary shapes. The separator
-- projection joins the resulting trial by subject, model and direction.
contextModels :: [(Confirmation,Text,Trial)]
contextModels =
  [ ((pair C.Apply C.Semigroup,pair C.Applicative C.Monoid,"(,) (First Bool)"),
      "The test covers every triple of First Bool values.",
      checkDomain (axis firsts `cross` axis firsts `cross` axis firsts) $ \((x,y),z) ->
        not (separates firsts (<>) && x /= y &&
             ((x,not) <.> (y,getFirst z)) == (x <> y,not (getFirst z)))) ]
  where
    firsts = map First [minBound..maxBound] :: [First Bool]
    v = T.App (T.Var (T.singletonName 'a')) []
    pair c req = D.InstanceDecl [D.Requires [] [] (T.Class (D.className req) [v])]
      c [T.App (T.Former (T.Tensor T.Product)) [v]]

experiments :: (Text -> Text -> Text -> Trial -> a) -> [a]
experiments record =
  concat
  [ arrow "Strong" "Arrow" "pair of Booleans" pairs $ \v -> unwrapArrow (first' (WrapArrow not)) v == first not v
  , arrow "Choice" "ArrowChoice" "value of Either Bool Bool" sums $ \v -> unwrapArrow (left' (WrapArrow not)) v == left not v
  , arrow "Costrong" "ArrowLoop" "Boolean" bits $ \v -> unwrapArrow (unfirst (WrapArrow feedback)) v == loop feedback v
  , arrow "ProductProfunctor" "Arrow" "pair of Booleans" pairs $ \v ->
      unwrapArrow (WrapArrow not ***! WrapArrow id) v == (not *** id) v
  , arrow "SumProfunctor" "ArrowChoice" "value of Either Bool Bool" sums $ \v ->
      unwrapArrow (WrapArrow not +++! WrapArrow id) v == (not +++ id) v
  ] ++
  [ record ("edge/" <> D.classLabel (D.instanceClass a) <> "/" <> D.classLabel (D.instanceClass b)) m domain t
  | ((a,b,m),domain,t) <- contextModels ] ++
  [ constant "proxy" "The test uses the only value of Proxy Bool." [Proxy]
  , constant "void" "The test has no inputs because VoidF Bool has no values." ([] :: [VoidF Bool])
  , constant "const" "The test puts each Boolean in Const." (map Const bits)
  , affine "maybe" "The test covers Nothing and both Boolean values wrapped in Just." (Nothing:map Just bits)
  , affine "proxy" "The test uses the only value of Proxy Bool." [Proxy]
  , affine "const" "The test puts each Boolean in Const." (map Const bits)
  , affine "identity" "The test wraps each Boolean in Identity." (map Identity bits)
  , observe "class/SingletonShape" "identity" "The test wraps each Boolean in Identity." (map Identity bits) ((==1) . length)
  , observe "class/SingletonShape" "nothing" "The test uses Nothing at type Maybe Bool." [Nothing :: Maybe Bool] ((==1) . length)
  , observe "class/ZipRetract" "mzip" "The test pairs Boolean lists of equal length for every length from 0 to 3."
      [(a,b) | a <- lists, b <- lists, length a == length b] $ \(a,b) -> unzip (mzip a b) == (a,b)
  , observe "class/ZipRetract" "cartesian" "The test pairs the list [False, True] with itself." [bits] $ \xs ->
      unzip ((,) <$> xs <*> xs) == (xs,xs)
  , record "class/ZipAssociative" "pointwise" "The test covers every triple of Boolean lists of length 0–3."
      $ checkDomain (axis lists `cross` axis lists `cross` axis lists) $ \((a,b),c) ->
        zipper a b == mzip a b && (length a /= length b || unzip (zipper a b) == (a,b)) &&
        zipper a (zipper b c) == map (\((x,y),z) -> (x,(y,z))) (zipper (zipper a b) c)
  , observe "class/ZipIsomorphism" "zip-list" "The test covers every list of Boolean pairs of length 0–3." (samples pairs) $
      \ps -> uncurry zipper (unzip ps) == ps
  ]
  where
    observe key model domain xs predicate = record key model domain (checkInputs xs predicate)
    constant model domain xs = observe "class/Phantom" model domain xs roundTrip
    affine model domain xs = observe "class/AffineShape" model domain xs ((<=1) . length)
    arrow a b shape xs predicate =
      let trial = checkInputs xs predicate
      in [record key "wrapped-arrow" ("The test applies WrappedArrow (→) to every " <> shape <> ".") trial
         | key <- ["edge/" <> a <> "/" <> b, "restate/" <> b <> "/" <> a]]
    feedback (x,y) = (not y,x)
    bits = [False,True]
    pairs = (,) <$> bits <*> bits
    sums = map Left bits ++ map Right bits
    samples vs = concat [sequence (replicate n vs) | n <- [0..3]]
    lists = samples bits
    zipper a b = getZipList ((,) <$> ZipList a <*> ZipList b)

-- A single application is used at several types inside duplication.
newtype Application w = Application { runApplication :: forall a b. w (a -> b) -> w a -> w b }

data Operation = Declared | Zipped | Agreement deriving (Eq,Show)

-- Every available interpretation runs on the very same finite domain.
-- Env has no Zip dictionary. Store also admits a second application.
applicationModels
  :: (forall w. Comonad w => Application w -> (w (w Bool) -> w (w Bool) -> Bool)
       -> w (Bool -> Bool) -> w Bool -> Bool)
  -> (forall w. Functor w => Application w -> Application w -> (w Bool -> w Bool -> Bool)
       -> w (Bool -> Bool) -> w Bool -> Bool)
  -> [(Operation,Text,Text,Trial)]
applicationModels compatible agree = concat
  [ run "Env" "The test covers every Boolean function and argument in every pair of Any environments."
      (axis environments `cross` axis environments `cross` basic)
      (\((e,d),(f,x)) -> (env e (fun f),env d x)) sameEnv []
  , run "NonEmpty" "The test pairs every list of Boolean functions with every list of Boolean arguments for lengths 1–3."
      (axis (nonempty maps) `cross` axis (nonempty bits))
      (\(p,q) -> (fmap fun p,q)) (==) [Application (Z.zipWith ($))]
  , run "Tree" "The test puts Boolean functions and arguments in leaves, chains of up to 3 nodes and binary forks."
      (axis (trees maps) `cross` axis (trees bits))
      (\(p,q) -> (fmap fun p,q)) (==) [Application (Z.zipWith ($))]
  , run "Identity" "The test covers every Boolean function at both possible arguments." basic
      (\(f,x) -> (Identity (fun f),Identity x)) (==) [Application (Z.zipWith ($))]
  , run "Traced" "The test covers every pair of function and argument tables indexed by Any, at every pair of traces."
      (axis (pairs maps) `cross` axis maps)
      (\(p,q) -> (traced (fun . at p),traced (at q))) (sameAt runTraced) [Application traceZip]
  , [ (op,title', "The test covers every pair of Boolean tables indexed by Any and varies their foci independently.",
          checkDomain (axis (pairs maps) `cross` axis maps `cross` axis environments `cross` axis environments) $
          \(((p,q),i),j) -> compatible method sameStore (store (fun . at p) i) (store (at q) j))
    | (op,title',method) <-
        [(Declared,"Store · Applicative",Application (<*>)),
         (Declared,"Store · left focus",Application leftFocus),
         (Zipped,"Store · retracting zip",Application leftFocus)] ]
  ]
  where
    run name domain inputs make equal zips =
      [(op,name,domain,checkDomain inputs (uncurry (compatible method equal) . make))
      | (op,method) <- (Declared,Application (<.>)) : [(Zipped,z) | z <- zips]] ++
      [(Agreement,name,domain,checkDomain inputs
        (uncurry (agree (Application (<.>)) z (\a b -> equal (duplicate a) (duplicate b))) . make)) | z <- zips]
    bits = [False,True]
    environments = map Any bits
    pairs xs = (,) <$> xs <*> xs
    maps = pairs bits
    basic = axis maps `cross` axis bits
    fun (a,b) x = if x then b else a
    at p = fun p . getAny
    sameAt :: (forall a. w a -> Any -> a) -> w (w Bool) -> w (w Bool) -> Bool
    sameAt get p q = and [get (get p a) b == get (get q a) b | a <- environments,b <- environments]
    sameEnv a b = fmap runEnv (runEnv a) == fmap runEnv (runEnv b)
    sameStore a b = pos a == pos b && all (\s -> pos (peek s a) == pos (peek s b)) environments &&
      sameAt (flip peek) a b
    traceZip p q = traced (\t -> runTraced p t (runTraced q t))
    leftFocus p q = store (\s -> peek s p (peek s q)) (pos p)
    nonempty xs = [x :| ys | x <- xs, n <- [0..2], ys <- sequence (replicate n xs)]
    trees xs = let leaves = [Node x [] | x <- xs]
                   branch ts = [Node x [t] | x <- xs,t <- ts]
               in leaves ++ branch leaves ++ branch (branch leaves) ++
                  [Node x [a,b] | x <- xs,a <- leaves,b <- leaves]
