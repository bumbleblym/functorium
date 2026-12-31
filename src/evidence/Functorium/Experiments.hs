{-# LANGUAGE ScopedTypeVariables, DeriveFoldable, DeriveFunctor, GeneralizedNewtypeDeriving, RankNTypes, OverloadedStrings, PackageImports #-}
-- | Finite observations beyond the class law probes. A negative observation
-- needs an actual failing input. No finite sample proves a general identity.
module Functorium.Experiments (Experiment(..), trials, validate, observation, keyedTrials) where

import Control.Comonad.Cofree (Cofree(..))
import Control.Monad (ap)
import Data.Functor.Apply (Apply(..))
import Control.Monad.Zip (mzip)
import Control.Comonad ((<@>))
import Control.Applicative (ZipList(..), (<|>))
import Data.Functor.Const (Const(..))
import Data.Crosswalk (Crosswalk(..))
import Data.Functor.Classes (Eq1,Show1)
import Data.Functor.Compose (Compose(..))
import Data.Functor.Contravariant (Comparison(..), Equivalence(..), Op(..), Predicate(..))
import "semigroupoids" Data.Functor.Contravariant.Divise (divise)
import Data.List (permutations, subsequences)
import Data.List.NonEmpty (NonEmpty(..))
import qualified Data.Map.Strict as M
import Data.Semialign (Align,align,alignWith,nil)
import Data.Semigroup (Max(..), Sum(..))
import qualified Data.Sequence as Seq
import qualified Data.Set as S
import Data.Text (Text)
import qualified Data.Text as T
import Data.These (These(..),these)
import qualified Data.Zip as Z

-- A candidate dictionary on this carrier only. Exercise its actual
-- sequencing defaults as well as its primitive and composition.
newtype Repaired a = Repaired (Cofree Maybe a) deriving (Functor,Eq)
instance Apply Repaired where
  Repaired p <.> Repaired x = Repaired (ap p x)

-- semialign supplies the Compose walk but no Crosswalk for Map.
-- At each effect position collect contributors under their original keys.
newtype Keyed a = Keyed (M.Map Char a) deriving (Functor,Foldable,Eq,Show,Eq1,Show1)
instance Crosswalk Keyed where
  crosswalk f (Keyed rows) = Keyed <$> M.foldrWithKey add nil rows
    where add k v = alignWith (these (M.singleton k) id (M.insert k)) (f v)

  -- Do not use the default (crosswalk id) as the oracle for Mapping.
  sequenceL (Keyed rows) = Keyed <$> M.foldlWithKey' append nil rows
    where append acc k = alignWith (these id (M.singleton k) (flip (M.insert k))) acc

keyedInputs :: [a] -> [Keyed a]
keyedInputs values = [Keyed (M.fromList [(k,v) | (k,Just v) <- zip "abc" vs]) |
                      vs <- sequence (replicate 3 (Nothing : map Just values))]

-- Isolate the outer layer. An empty Map contributes no effect, even to Just.
keyedTrials :: (forall f. Align f => (Bool -> f Bool) -> Keyed Bool -> f (Keyed Bool))
            -> [Experiment]
keyedTrials walk =
  [ observation "keyed-identity" ("The test checks the identity law for " <> carrier <> ".") True xs $
      \x -> walk Just x == if null x then Nothing else Just x
  ] ++ effects "maybe" "Maybe" opts ++ effects "list" "lists of length 0–2" lists
    ++ effects "map" "Map Bool" maps
  where
    bits = [False,True]
    xs = keyedInputs bits
    carrier = "Map Char Bool (all subsets of keys a, b, c)"
    opts = Nothing : map Just bits
    lists = [ys | n <- [0..2::Int], ys <- sequence (replicate n bits)]
    maps = [M.fromList [(k,v) | (k,Just v) <- zip bits vs] | vs <- sequence [opts,opts]]
    effects :: forall f. (Align f, Eq1 f, Show1 f) => Text -> Text -> [f Bool] -> [Experiment]
    effects key name fs =
      [ observation ("keyed-empty-" <> key) ("The test checks the empty law for " <> carrier <> " with results in " <> name <> ".") True xs $
          \x -> walk (const (nil :: f Bool)) x == nil
      , observation ("keyed-mapping-" <> key) ("The test checks the mapping law for " <> carrier <> " with every action returning values in " <> name <> ".")
          True [(x,l,r) | x <- xs, (l,r) <- pairs fs] $
          \(x,l,r) -> let f b = if b then r else l in walk f x == sequenceL (f <$> x)
      ]

-- Keep an empty inner row wherever the whole walk produces an effect.
-- Its replacement payload is never observed. No point or chosen value
-- is available when every effect is nil, exactly as Empty requires.
newtype Padded t u a = Padded (Compose t u a) deriving (Functor,Foldable)
instance (Crosswalk t,Crosswalk u) => Crosswalk (Padded t u) where
  -- Walk directly, independently of sequencing a pre-mapped structure.
  crosswalk f (Padded (Compose rows)) = Padded . Compose <$> crosswalk visit rows
    where
      seed = foldr (\row acc -> foldr (alignWith (these id id const) . f) acc row) nil rows
      visit row | null row = (\a -> a <$ row) <$> seed
                | otherwise = crosswalk f row
  sequenceL (Padded whole@(Compose rows)) = Padded . Compose <$> crosswalk visit rows
    where
      seed = foldr (alignWith (these id id const)) nil whole
      visit row | null row = (\a -> a <$ row) <$> seed
                | otherwise = sequenceL row

unpad :: Padded t u a -> Compose t u a
unpad (Padded x) = x

-- Hold the actions fixed while varying both layers. Compare with the
-- library even at keys missing from one or more nonempty rows.
auditCompose :: (Crosswalk t,Crosswalk u,Eq1 t,Eq1 u,Show1 t,Show1 u)
             => Text -> Text -> [Compose t u Bool] -> [Maybe Bool] -> [[Bool]] -> [M.Map Bool Bool] -> [Experiment]
auditCompose suffix carrier xs opts lists maps =
  [ observation ("compose-stock" <> suffix) ("The test checks the identity law for the library instance of " <> carrier <> ".") False xs (identityAt (crosswalk Just))
  , observation ("compose-padded" <> suffix) ("The test checks the identity law for " <> carrier <> " when empty rows are preserved.") True xs
      (identityAt (fmap unpad . crosswalk Just . Padded))
  ] ++ effects "" "a Maybe Bool" opts ++ effects "-list" "a Boolean list of length 0–2" lists ++ effects "-map" "a Map Bool Bool" maps
  where
    identityAt walk x = walk x == if null x then Nothing else Just x
    effects :: (Align f, Eq1 f, Show1 f) => Text -> Text -> [f Bool] -> [Experiment]
    effects key name fs =
      let cases = [(x,l,r) | x <- xs, (l,r) <- pairs fs]
          domain = carrier <> " with every action taking a Boolean to " <> name <> "."
          act l r b = if b then r else l
          padded g x = fmap unpad (crosswalk g (Padded x))
      in [ observation ("compose-laws" <> suffix <> key) ("Keeping empty rows, the test checks the empty and mapping laws for " <> domain) True cases $
             \(x,l,r) -> let g = act l r
                             empty = const (nil `asTypeOf` l)
                         in padded empty x == nil && padded g x == fmap unpad (sequenceL (g <$> Padded x))
         , observation ("compose-agree" <> suffix <> key) ("With no empty rows, the test compares the library and padded walks for " <> domain) True
             (filter (\(Compose rows,_,_) -> all (not . null) rows) cases) $
             \(x,l,r) -> padded (act l r) x == crosswalk (act l r) x
         ]

-- In the second column (or at key True), False has no contribution.
-- Padding keeps Nothing but drops Just False. Check both actual outputs
-- before reporting the disagreement so unrelated changes cannot pass.
sparse :: (Align f, Eq1 f, Show1 f) => Text -> Text -> (Bool -> f Bool)
       -> (forall a. a -> a -> f a) -> [Experiment]
sparse key domain action columns =
  run "" "list" (map snd) ++ run "keyed-" "Map" (Keyed . M.fromList)
  where
    run prefix carrier build =
      let rows = Compose . build
          a = ('a',Nothing)
          b = ('b',Just False)
          c = ('c',Just True)
          x = rows [a,b,c]
          stock = crosswalk action x
          padded = unpad <$> crosswalk action (Padded x)
          output = [(stock,padded)]
          label = domain <> " with " <> carrier <> " rows"
      in [ observation ("compose-columns-" <> prefix <> key) ("The test checks which rows contribute to both " <> label <> ".") True output $
             \(s,p) -> s == columns (rows [b,c]) (rows [c]) && p == columns x (rows [a,c])
         , observation ("compose-difference-" <> prefix <> key) ("The test compares the library walk with the walk preserving empty rows at both " <> label <> ".") False output (uncurry (==))
         ]

data Experiment = Experiment Text Text Int (Maybe Text) Bool deriving (Show,Eq)

observation :: Show a => Text -> Text -> Bool -> [a] -> (a -> Bool) -> Experiment
observation label inputs expect xs f = Experiment label inputs (length xs) first expect
  where first = case filter (not . f) xs of
          [] -> Nothing
          x:_ -> Just (T.pack (show x))

validate :: [Experiment] -> Bool
validate xs = not (null xs) && S.size (S.fromList keys) == length xs &&
  and [n>0 && expected == (failure==Nothing) | Experiment _ _ n failure expected <- xs]
  where keys = [k | Experiment k _ _ _ _ <- xs]

pairs :: [a] -> [(a,a)]
pairs xs = [(x,y) | x<-xs,y<-xs]

-- The offset of a CRT orbit is i-j mod g. A strided section sends a
-- residue t to (a*t,b*t). Its generators must both have order dividing g.
sections :: (Int,Int) -> Bool
sections (m,n) = length valid == g && all bijection valid
  where g=gcd m n
        valid=[(a,b) | a<-[0,m `div` g..m-1], b<-[0,n `div` g..n-1], (a-b) `mod` g == 1 `mod` g]
        bijection (a,b) = S.size (S.fromList
          [((a*t+i) `mod` m,(b*t+i) `mod` n) | t<-[0..g-1],i<-[0..lcm m n-1]])==m*n

-- Enumerate subgroups of a finite group by closure. The common refinement
-- is intersection, the common quotient is generated by both subgroups.
lattice :: Ord a => [a] -> (a -> a -> a) -> ([S.Set a], S.Set a -> S.Set a -> S.Set a)
lattice xs op = (subs,join)
  where subs = [s | ys <- drop 1 (subsequences xs),let s=S.fromList ys,
                    all (\(x,y)->S.member (op x y) s) (pairs ys)]
        join a b = foldr1 S.intersection [s | s<-subs,a `S.isSubsetOf` s,b `S.isSubsetOf` s]

-- A countermodel must actually satisfy the other equations. Use every
-- Maybe-valued Boolean function, including the constantly nil action.
independent :: ((Bool -> Maybe Bool) -> [Bool] -> Maybe [Bool]) -> Bool -> Bool -> [Bool] -> Bool
independent walk identity mapping xs =
  let sequenceNil _ = Nothing
      outputs = [Nothing,Just False,Just True]
      maps = [\b -> if b then x else y | x <- outputs, y <- outputs]
  in walk (const Nothing) xs == Nothing &&
     (walk Just xs == Just xs) == identity &&
     all (\f -> walk f xs == sequenceNil (fmap f xs)) maps == mapping

trials :: [Experiment]
trials =
  let bits = [False,True]
      ls = concat [sequence (replicate n bits) | n<-[0..3]]
      lens = [0..24] :: [Int]
      pos = drop 1 lens
      opts = Nothing:map Just bits
      maxRows = 3
      extent = "row count 0–" <> T.pack (show maxRows)
      rows ys = [xs | n <- [0..maxRows], xs <- sequence (replicate n ys)]
      keyed = map Compose (keyedInputs opts)
      short = filter ((<=2) . length) ls
      chain (a:|as) = foldr (\b rest -> b :< Just rest) (last (a:as) :< Nothing) (init (a:as))
      total a = M.fromList [(k,a) | k<-bits]
      units point v = (fst <$> Z.zip v (point ()))==v && (snd <$> Z.zip (point ()) v)==v
      maps = [M.fromList [(k,v) | (k,Just v)<-zip bits vs] | vs<-sequence [opts,opts]]
      nes = [x:|xs | x:xs<-ls]
      sample k = observation k "The test covers every Boolean list of length 0–3." True ls
      diag op x = fmap fst (op x x)==x
      success :: [(Text,Bool)]
      success = [("[]",all (diag Z.zip) ls), ("Maybe",all (diag Z.zip) opts),
        ("Map Bool",all (diag Z.zip) maps),("Seq",all (diag Z.zip . Seq.fromList) ls),
        ("NonEmpty",all (diag Z.zip) nes)]
      liftPair x y = (,) <$> x <*> y
      idem x = (x <|> x)==x
      overlay x y = getZipList (ZipList x <|> ZipList y)
      xs3 = [(x,y,z) | x<-ls,y<-ls,z<-ls]
      partial x y z = overlay x (fst <$> Z.zip y z) == (fst <$> Z.zip (overlay x y) (overlay x z))
      recon x y = overlay (uncurry These <$> Z.zip x y) (overlay (This <$> x) (That <$> y))
      periods = [(a,p) | a<-[0..3::Int],p<-[1..4]]
      (s3,generate) = lattice (permutations [0..2::Int]) (\p q -> map (p!!) q)
      (grid,join) = lattice (pairs bits) (\(a,b) (c,d)->(a/=c,b/=d))
      meet a b = S.intersection a b
      triple = [(x,y,z) | x<-grid,y<-grid,z<-grid]
      index n s = n `div` S.size s
      count n plus (a,b) = index n (meet a b)*index n (plus a b)==index n a*index n b
      gridCase k e = observation k "The test covers every triple of subgroups of the periodic grid of size 2 × 2." e triple
      contra k e f = observation k "The test covers every pair of Boolean inputs." e (pairs bits) (uncurry f)
      dup x=(x,x)
      square op x = getOp (divise dup op op) x == getOp op x
      orders = [(a,b) | a<-[LT,EQ,GT],b<-[LT,EQ,GT]]
      lexicographic (a,b) = Comparison (\x y -> if x==y then EQ else if x then a else b)
  in
  [ observation "map-unit" "For every partial map from Bool to Bool, the test inserts a value at both keys." True maps (units total)
  , observation "map-partial-unit" "For every partial map from Bool to Bool, the test inserts a value at False but leaves True unassigned." False maps (units (M.singleton False))
  , observation "cofree-old" "The test uses recursive application on every pair of nonempty Boolean chains of length up to 3." False
      (pairs nes) (\(a,b) -> let p=(,) <$> chain a; x=chain b in (p <.> x)==(p <*> x))
  , observation "cofree-repair" "The test uses ap on every triple of nonempty Boolean chains of length up to 3." True
      [(a,b,c) | a<-nes,b<-nes,c<-nes] (\(a,b,c) ->
        let p=(/=) <$> chain a; q=(==) <$> chain b; x=chain c
            u=Repaired p; v=Repaired q; w=Repaired x
        in (u <.> w)==Repaired (p <*> x) &&
           ((.) <$> u <.> v <.> w)==(u <.> (v <.> w)) &&
           (Repaired (chain a) <. w)==Repaired (chain a <* x) &&
           (u .> w)==Repaired (p *> x))
  , observation "cofree-zip-identity" "The test uses pure from the monad and pairs matching positions to apply functions." False nes
      (\a -> (pure id <.> chain a)==chain a)
  , observation "cofree-cartesian" "The test checks whether application with ap multiplies the chain lengths." False
      (pairs nes) (\(a,b) -> let Repaired out = ((,) <$> Repaired (chain a)) <.> Repaired (chain b)
                           in length out == length a * length b)
  , observation "join-lists" "The test uses nested lists with different row lengths but equal lengths after flattening." False
      [([[1],[2,3]],[[4,5],[6]]) :: ([[Int]],[[Int]])]
      (\(x,y) -> mzip (concat x) (concat y) == concat (zipWith mzip x y))
  , observation "extended-distribution" "The test covers every triple of Boolean lists of length 0–3. At a shared position, choice keeps the left value." True xs3 (\(x,y,z)->partial x y z)
  , observation "align-overlay" "The test covers every pair of Boolean lists of length 0–3." True (pairs ls) (\(x,y)->align x y==recon x y)
  , observation "right-overlay-distribution" "The test covers every triple of Boolean lists of length 0–3. At a shared position, choice keeps the right value." False xs3
      (\(x,y,z)->let op=flip overlay in op x (fst <$> Z.zip y z) == (fst <$> Z.zip (op x y) (op x z)))
  , observation "zip-append" "The test covers every triple of Boolean lists of length 0–3." False xs3
      (\(x,y,z)->Z.zip (x++y) z == Z.zip x z ++ Z.zip y z)
  , observation "overlay-side" "The test covers every triple of Boolean lists of length 0–3." True xs3 (\(x,y,_)->overlay (overlay x y) x == overlay x y)
  , observation "zip-diagonal" "The test tries Boolean lists and sequences of length up to 3, optional Booleans and maps with Boolean keys." True success snd
  , sample "ziplist-application" (diag liftPair . ZipList)
  , observation "optional-application" "The test covers every Maybe Bool." True opts (diag liftPair)
  , observation "list-application" "The test covers every Boolean list of length 0–3." False ls (diag liftPair)
  , sample "ziplist-choice" (idem . ZipList)
  , observation "optional-choice" "The test covers every Maybe Bool." True opts idem
  , observation "seq-choice" "The test covers every Boolean sequence of length 0–3." False ls (idem . Seq.fromList)
  , observation "list-choice" "The test covers every Boolean list of length 0–3." False ls idem
  , observation "projection" "The test covers every triple of Boolean lists of length 0–3." True xs3
      (\(x,y,z)->let op a _=a; extend f as=f as <$ as in
        op (op x y) z==op x (op y z) && extend length (extend reverse x)==extend (length . extend reverse) x &&
        (fmap fst (liftPair x y),fmap snd (liftPair x y))==unzip (liftPair x y))
  ] ++ keyedTrials crosswalk
    ++ auditCompose "" ("Compose [] Maybe (" <> extent <> ")") (map Compose (rows opts)) opts short maps
    ++ auditCompose "-lists" ("Compose [] [] (" <> extent <> ", lengths 0–2)") (map Compose (rows short)) opts short maps
    ++ auditCompose "-seq" ("Compose Seq Maybe (" <> extent <> ")") (map (Compose . Seq.fromList) (rows opts)) opts short maps
    ++ auditCompose "-keyed" "Compose (Map Char) Maybe (all subsets of keys a, b, c)" keyed opts short maps
    ++ sparse "list" "list positions" (\b -> if b then [True,True] else [False]) (\a b -> [a,b])
    ++ sparse "map" "Map keys" (\b -> if b then total True else M.singleton False False)
         (\a b -> M.fromList [(False,a),(True,b)])
    ++
  [ observation "nil-countermodel" "The test makes both operations return nil even on nonempty Boolean lists." True (drop 1 ls)
      (independent (\_ _ -> Nothing) False True)
  , observation "nil-sequence" "The test uses the library crosswalk but makes sequenceL return nil even on nonempty Boolean lists." True (drop 1 ls)
      (independent crosswalk True False)
  , observation "constant-shape" "The test puts each integer from 0 to 3 into Const (Sum Int)." False [0..3::Int] (\n->let c = Const (Sum n) :: Const (Sum Int) Bool in diag liftPair c)
  , observation "counts" "The test covers every pair of list lengths from 0 to 24." True (pairs lens) (\(m,n)->
       let a=[1..m]; b=[1..n] in length (Z.zip a b)+length (align a b)==m+n && gcd m n*lcm m n==m*n)
  , observation "strides" "The test tries every strided section for each ordered pair of lengths from 1 to 24." True (pairs pos) sections
  , observation "eventual" "The test pairs eventually periodic sequences with initial lengths 0–3 and periods 1–4." False (pairs periods)
      (\((a,p),(b,q))->(min a b + gcd p q)*(max a b + lcm p q)==(a+p)*(b+q))
  , observation "context-swap" "The test pairs all lists of Booleans of length 0–3 as contexts." False (pairs ls)
      (\(a,b)-> ((a,id) <@> (b,True)) == ((b,id) <@> (a,True)))
  , observation "s3-count" "The test covers every pair of subgroups of S₃." False (pairs s3) (count 6 generate)
  , observation "grid-count" "The test covers every pair of subgroups of the periodic grid of size 2 × 2." True (pairs grid) (count 4 join)
  , gridCase "grid-modular" True (\(a,b,c)->not (a `S.isSubsetOf` c) || join a (meet b c)==meet (join a b) c)
  , gridCase "grid-distributes" False (\(a,b,c)->meet a (join b c)==join (meet a b) (meet a c))
  , contra "predicate" True (\x _ ->let p=Predicate id in getPredicate (divise dup p p) x==x)
  , contra "equivalence" True (\x y->let p=Equivalence (==) in getEquivalence (divise dup p p) x y==(x==y))
  , contra "comparison" True (\x y->let p=Comparison compare in getComparison (divise dup p p) x y==compare x y)
  , contra "op-max" True (\x _->square (Op (Max . fromEnum)) x)
  , contra "op-sum" False (\x _->square (Op (Sum . fromEnum)) x)
  , observation "lexicographic" "The test tries every input for each pair of reflexive Boolean comparison tables." True (pairs orders)
      (\(a,b)->let p=lexicographic a; q=lexicographic b; ab=divise dup p q in
        all (\(x,y)->getComparison (divise dup ab p) x y==getComparison ab x y) (pairs bits))
  ]
