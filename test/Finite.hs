{-# LANGUAGE DataKinds, EmptyCase, GADTs, OverloadedStrings #-}

-- Independent finite interpretations of the syntax and of each result.
module Finite (checkReductions) where

import Control.Monad (forM_, unless)
import Data.List (elemIndex)
import qualified Data.Set as Set
import qualified Data.Map.Strict as Map
import Functorium.Dual (dual)
import Checked
import Timing (timed)
import Functorium.Ty
import Functorium.Universe (universe)
import qualified Functorium.Variance as V

-- Type parameters vary over small sets. The constructor parameter is
-- held fixed at the chosen functor throughout a comparison.
data Shape = K Integer | X Int | Add Shape Shape | Mul Shape Shape | Arr Shape Shape | All Shape

-- Interpret binders directly as families of finite tables. These formulas
-- are independent of the reducer and its scope traversal (Definition 2.1,
-- Fig. 13a). The continuation result sits immediately outside the witness.
quantified :: Quantifier -> Shape -> Shape
quantified Universal t = All t
quantified Existential t = All (Arr (All (Arr (insertResult 1 t) (X 1))) (X 0))
  where
    insertResult depth s = case s of
      K _ -> s
      X i -> if i < depth then s else X (i+1)
      Add a b -> Add (go a) (go b)
      Mul a b -> Mul (go a) (go b)
      Arr a b -> Arr (go a) (go b)
      All a -> All (insertResult (depth+1) a)
      where go = insertResult depth

fixed :: FixedPoint -> Shape -> Shape
fixed Least t = All (Arr (Arr t (X 0)) (X 0))
fixed Greatest t = quantified Existential (Mul (X 0) (Arr (X 0) t))

type Model = (Integer, Integer, String, Shape -> Shape)

covariant :: [(String,Shape -> Shape)]
covariant =
  [ ("Maybe a", Add (K 1))
  , ("Either a a", \x -> Add x x)
  , ("Maybe (a, a)", \x -> Add (K 1) (Mul x x))
  ]

models :: [Model]
models = [(a,b,label,f) | a <- [0..3], b <- [0..3], (label,f) <- covariant]

-- In particular there is one function from the empty set to itself.
size :: Shape -> Integer
size (K k) = k
size (X _) = error "Unbound finite parameter"
size (Add s t) = size s + size t
size (Mul s t) = size s * size t
size (Arr s t) = size t ^ size s
size s@(All _) = toInteger (length (elements [] s))

-- Enumerate actual function tables only for small quantified probes.
data Value = Point Int | InL Value | InR Value | Pair Value Value
           | Table [(Value,Value)] | Family [Value] deriving Eq

objects :: [Int]
objects = [0..2]

elements :: [Int] -> Shape -> [Value]
elements env s = case s of
  K k -> map Point [0..fromInteger k - 1]
  X i -> map Point [0..env !! i - 1]
  Add a b -> map InL (go a) ++ map InR (go b)
  Mul a b -> [Pair x y | x <- go a, y <- go b]
  Arr a b -> map Table (traverse (\x -> [(x,y) | y <- go b]) (go a))
  All t -> [family | vs <- traverse (\n -> elements (n:env) t) objects,
                     let family = Family vs, related identities s family family]
  where
    go = elements env
    identities = [[0..n-1] | n <- env]

-- Lift the graph of a map through the type. At an arrow, related inputs
-- must have related outputs. This works for both variances.
related :: [[Int]] -> Shape -> Value -> Value -> Bool
related h s u v = case (s,u,v) of
  (K _,_,_) -> u == v
  (X k,Point i,Point j) -> h !! k !! i == j
  (Add a _,InL x,InL y) -> go a x y
  (Add _ b,InR x,InR y) -> go b x y
  (Mul a b,Pair x y,Pair z w) -> go a x z && go b y w
  (Arr a b,Table xs,Table ys) ->
    and [go b r t | (x,r) <- xs, (y,t) <- ys, go a x y]
  (All t,Family xs,Family ys) ->
    and [related (g:h) t (xs !! i) (ys !! j)
        | i <- objects, j <- objects, g <- sequence (replicate i [0..j-1])]
  _ -> False
  where go = related h

application :: Model -> Head -> [Shape] -> Shape
application (a,b,_,f) h args = case h of
  Var n -> case (nameText n,args) of
    ("a",[]) -> K a
    ("b",[]) -> K b
    ("f",[x]) -> f x
    _ -> unsupported
  Con _ -> unsupported
  ClassParameter{} -> unsupported
  Former (Unit Product) -> constant 1
  Former (Unit Sum) -> constant 0
  Former (Tensor Product) -> binary Mul
  Former (Tensor Sum) -> binary Add
  Former Fun -> binary Arr
  where
    constant n = case args of [] -> K n; _ -> unsupported
    binary op = case args of [x,y] -> op x y; _ -> unsupported
    unsupported = error ("Outside the finite model: " ++ show h)

cardinality :: Model -> Ty -> Integer
cardinality m = size . go []
  where
    go _ (Quant _ _ (_:_) _) = error "Constraints need an evidence model"
    go env (Quant q bs [] body) = foldr (const (quantified q)) (go (reverse ns ++ env) body) ns
      where ns = [n | Binder n Type <- bs]
    go env (Fix fp n body) = fixed fp (go (n:env) body)
    go env (App (Var x) []) | Just i <- elemIndex x env = X i
    go env (App h args) = application m h (map (go env) args)

-- The finite model quantifies only over Type slots. Keep the functor
-- fixed, while still counting its binder in the syntax.
type Locals n = Fin n -> (Kind,Int)

enter :: Kind -> Locals n -> Locals ('S n)
enter k _ FZ = (k,0)
enter k env (FS i) = let (l,j) = env i in (l,if k == Type then j+1 else j)

formSize :: Model -> Closed -> Integer
formSize m@(_,_,_,f) = size . normal (\i -> case i of {})
  where
    normal :: Locals n -> Normal n -> Shape
    normal env (Normal ps) = foldr (Mul . power env) (K 1) ps
    power :: Locals n -> Power n -> Shape
    power env (Power u a) = Arr (normal env u) (result env a)
    result :: Locals n -> Atom n -> Shape
    result env (ALocal i xs) = case (env i,xs) of
      ((Type,j),[]) -> X j
      ((Arrow _ Type Type,_),[x]) -> f (normal env x)
      _ -> error "Unexpected local application"
    result env (AApp h xs) = application m h (map (normal env) xs)
    result env (ASum xs) = foldr (Add . normal env) (K 0) xs
    result _ (AQuant _ _ (_:_) _) = error "Constraints need an evidence model"
    result env (AQuant q k [] body) =
      let inner = normal (enter k env) body in if k == Type then quantified q inner else inner
    result env (AFix fp body) = fixed fp (normal (enter Type env) body)

-- Closure alone accepts an unrelated terminal vertex and even a graph
-- with its root dropped. Walk from the source and compare all vertices,
-- counting duplicates before indexing. Check outgoing edges separately.
complete :: Closed -> [(Closed, Set.Set Closed)] -> Bool
complete root graph =
  length graph == Map.size rows &&
  visit Set.empty [root] == Map.keysSet rows &&
  any (Set.null . snd) graph &&
  all (\(source,targets) -> targets == Set.map snd (oneStep source)) graph
  where
    rows = Map.fromList graph
    visit seen [] = seen
    visit seen (x:xs)
      | x `Set.member` seen = visit seen xs
      | otherwise = visit (Set.insert x seen) (Set.toList (Map.findWithDefault Set.empty x rows) ++ xs)

-- Comparing the original with every reachable form checks each step,
-- including intermediate states and types that match no other sample.
verify :: [Model] -> Ty -> IO ()
verify ms t = do
  let graph = reductions t
  unless (complete (factorise t) graph) (fail ("Incomplete reduction graph for " ++ show t))
  unless (not (null ms)) (fail "No finite models")
  forM_ ms $ \m@(i,j,label,_) -> do
    let original = cardinality m t
    forM_ graph $ \(n,_) -> do
      let reduced = formSize m n
      unless (original == reduced) $
        fail ("Finite reduction mismatch for " ++ show (renderTy t) ++ " in " ++ show (i,j,label)
              ++ ": " ++ show original ++ " vs " ++ show reduced ++ " at " ++ show n)

-- The published higher-rank examples admit local comparisons only.
verifyLocal :: Model -> Ty -> IO ()
verifyLocal model t = do
  let edges = localSteps t
  unless (not (Set.null edges) && all ((== cardinality model t) . formSize model . snd) edges) $
    fail ("Incorrect local reduction of " ++ show (renderTy t))

-- The reference laws give expected answers independently of the search.
-- Reject false matches and report how many valid pairs search recognises.
-- A missed isomorphism is a coverage gap, never a negative example.
checkCoverage :: String -> [(Ty,Ty,Bool)] -> IO ()
checkCoverage label cases = timed label $ do
  let results = [(s,t,valid,matches s t) | (s,t,valid) <- cases]
      hits = length [() | (_,_,True,True) <- results]
      total = length [() | (_,_,True,_) <- results]
  unless (total > 0 && total < length cases) $
    fail (label ++ " needs both admissible and rejected examples")
  forM_ results $ \(s,t,valid,found) ->
    unless (valid || not found) $
      fail (label ++ " admitted " ++ show (renderTy s,renderTy t))
  putStrLn (label ++ " coverage: " ++ show hits ++ "/" ++ show total)

-- Fiore, Di Cosmo & Balat (2006), Lemma 2.5. Check each premise with
-- the structural laws, separately from coverage of the conclusion.
checkExchange :: IO ()
checkExchange = do
  let var n = App (Var (singletonName n)) []
      x = var 'x'
      z = var 'z'
      y = var 'y'
      u = var 'u'
      w = var 'w'
      pair = tensor Product
      choice = tensor Sum
      one = unit Product
      block s t i j = fun j (choice (fun i s) (fun i t))
      exchange s t p r i j k l =
        ((pair s r,pair p t),(pair i j,pair k l),
         (pair (block s t i j) (block p r k l),pair (block s t k l) (block p r i j)))
      -- (x × u) × w ≅ u × (x × w). Vary either premise independently.
      general r l = exchange x (pair x z) y (pair y r) u (pair l w) (pair x u) w
      martin = exchange x x y y u w w u
      pending = pair x (choice x y)
      deferred = exchange pending pending y y u w w u
      inside h (p,q,(s,t)) = (p,q,(h s,h t))
      f t = App (Var (singletonName 'f')) [t]
      hidden = quantifyTy Existential [Binder (singletonName 'x') Type]
      power t n = foldr pair one (replicate n t)
      series n t r = foldr1 choice [pair (power t (n-1-i)) (power r i) | i <- [0..n-1]]
      -- Eqs. (6), (8) and (9). Distribution establishes the first premise.
      family n t i j = exchange (choice t x) (series n t x)
        (choice (power t n) (power x n)) (series n (pair t t) (pair x x)) i j j i
      valid = [general z x,martin,inside f martin,inside hidden martin,deferred,
               family 3 one x y,family 3 one x (fun x (choice one one)),
               family 3 y u w,family 5 y u w]
      cases = [(e,(True,True)) | e <- valid] ++
              [(general u x,(False,True)),(general z y,(True,False))]
  forM_ cases $ \((p,q,_),expected) ->
    unless ((uncurry matches p,uncurry matches q) == expected) $
      fail ("Lemma 2.5 premises at " ++ show (p,q))
  checkCoverage "Fiore et al. Lemma 2.5"
    [(s,t,l && r) | ((_,_,(s,t)),(l,r)) <- cases]

-- Fiore, Di Cosmo & Balat §2.3. Calculate the four finite-set cases
-- directly on the source. Only the zero/nonzero distinction matters.
checkEmptiness :: Ty -> Ty -> IO ()
checkEmptiness a b = do
  let zero = unit Sum
      neg t = fun t zero
      small = [a,b,zero,unit Product]
      combine ts = [op x y | op <- [tensor Product,tensor Sum,fun], x <- ts, y <- ts]
      tys = small ++ combine small
      emptyAt t = [cardinality (i,j,"Identity",id) t == 0 | i <- [0,1], j <- [0,1]]
  checkCoverage "Fiore et al. Corollary 2.8"
    [(t,zero,and (emptyAt t)) | t <- combine tys]
  checkCoverage "Fiore et al. Proposition 2.7"
    [(neg x,neg y,emptyAt x == emptyAt y) | x <- tys, y <- tys, x < y]
  -- Keep representative positive and negative examples beyond the
  -- generated depths. Only require matches for implemented laws.
  let via t = tensor Product a (tensor Product (fun a b) (neg t))
      split = neg (tensor Sum a b)
      components = tensor Product (neg a) (neg b)
  unless (matches split components && matches (neg (unit Product)) zero) $
    fail "Expected sum-domain splitting and terminal-domain elimination"
  checkCoverage "Fiore et al. examples"
    [(neg (neg (neg a)),neg a,True), (neg (fun a b),tensor Product (neg (neg a)) (neg b),True),
     (tensor Product a (neg a),zero,True), (via b,zero,True), (neg (fun a a),zero,True),
     (tensor Product a (neg b),zero,False), (neg (fun a b),zero,False),
     (neg (neg a),a,False), (tensor Product a a,a,False), (tensor Sum (neg a) (neg a),neg a,False)]
  -- §2.3, including Eq. (10). Even equal cardinalities in all finite
  -- models do not license comparison of arbitrary sums and arrows.
  unless (not (matches (fun (neg (neg a)) a) (tensor Sum a (neg a))) &&
          not (matches (unit Product) (tensor Sum (neg a) (neg (neg a))))) $
    fail "Classical equalities escaped the empty and negated fragment"

checkReductions :: [Ty] -> IO ()
checkReductions tys = do
  unless (not (null tys)) (fail "No finite types")
  timed "generated finite models" (forM_ tys (verify models))
  let v c = App (Var (singletonName c)) []
      a = v 'a'
      b = v 'b'
      x = v 'x'
      f t = App (Var (singletonName 'f')) [t]
      at polarity = quantifyTy Universal [Binder (singletonName 'f') (Arrow (V.toVariance polarity) Type Type),
                                     Binder (singletonName 'x') Type]
      hom V.Positive t = fun t x
      hom V.Negative t = fun x t
      actions V.Positive = covariant
      actions V.Negative = [("Op Bool",\t -> Arr t (K 2))]
      -- Pistone & Tranchini, §2, Eqs. (1)–(2) and Fig. 3 at zero, one
      -- and two inputs. An arrow domain reverses the required action.
      probes polarity =
        [ f x
        , fun (hom polarity a) (f x)
        , fun (hom polarity a) (fun (hom polarity b) (f x))
        , fun (f x) (fun (hom (dual polarity) a) b)
        ]
  timed "Fiore exchange" checkExchange
  timed "Fiore emptiness" (checkEmptiness a b)
  forM_ universe $ \polarity ->
    forM_ (actions polarity) $ \(label,action) -> timed (show polarity ++ " " ++ label) $ do
      forM_ [0,1] $ \i -> forM_ [0,1] $ \j ->
        forM_ (probes polarity) (verify [(i,j,label,action)] . at polarity)
      verify [(2,2,label,action)] (at polarity (fun (hom polarity a) (f x)))
      verify [(1,2,label,action)] (at polarity (fun (f x) (fun (hom (dual polarity) a) b)))
  let q = quantifyTy Universal [Binder (singletonName 'x') Type]
      m = (1,2,"Maybe a",Add (K 1))
      sizeAB = cardinality (2,3,"Maybe a",Add (K 1))
  unless (sizeAB (fun a b) == 9 && sizeAB (f (f a)) == 4) $
    fail "The model must distinguish a and b and apply f recursively"
  let churchBool = q (fun x (fun x x))
  unless (cardinality m (q (fun x x)) == 1 && cardinality m churchBool == 2) $
    fail "Expected one polymorphic identity and two projections"
  -- Compare both sides of Martin's identity independently of matches.
  let block t i j = fun j (tensor Sum (fun i t) (fun i t))
      side i j = tensor Product (block a i j) (block b j i)
  forM_ models $ \model ->
    unless (cardinality model (side a b) == cardinality model (side b a)) $
      fail "Martin's identity in the finite model"
  forM_ [side a b,side b a] (verify models)
  -- The initial and final carriers of the identity have different sizes.
  let identityCarrier fp = Fix fp (singletonName 'x') x
      hidden = quantifyTy Existential [Binder (singletonName 'x') Type] x
  forM_ [(identityCarrier Least,0),(identityCarrier Greatest,1),(hidden,1)] $ \(t,wanted) -> do
    unless (cardinality m t == wanted && formSize m (factorise t) == wanted &&
            formSize m (churchEncode (factorise t)) == wanted) $
      fail ("Unexpected finite interpretation of " ++ show (renderTy t))
    verify [m] t
  forM_ [q x, q (fun x x), churchBool, q (fun a (fun x x)), q (tensor Product x (fun x x)),
         q (tensor Sum x (unit Sum)), at V.Positive (fun (fun x (fun a x)) (f x))] (verify [m])
  -- A constant fixed point has the size of its body for both binders.
  forM_ universe $ \fp -> do
    let fixX = Fix fp (singletonName 'x')
        layer = tensor Product a
        carrier = fixX (layer x)
    verify [m] (fixX a)
    -- A singleton coefficient keeps the independent table model small.
    verify [m] (layer carrier)
    unless (Set.member (FoldFixedPoint fp,factorise carrier) (oneStep (factorise (layer carrier)))) $
      fail ("missing finite folding example for " ++ show fp)
  -- Contract before or after distribution. Equal summands count twice.
  let factored = tensor Product a (tensor Sum a a)
      expanded = tensor Sum (tensor Product a a) (tensor Product a a)
      split = q (fun (fun factored x) x)
      terminals = normalise split
  unless (terminals == Set.singleton (factorise expanded)) $
    fail "Expected both orders to reach the same sum with multiplicity"
  -- A terminal-only search gives the right answer above but loses the
  -- intermediate reductions whose cardinalities we also need to verify.
  unless (not (complete (factorise split) [(n,Set.empty) | n <- Set.toList terminals])) $
    fail "Terminal forms alone passed for the whole reduction graph"
  forM_ [split, fun a factored, q (tensor Product x (tensor Sum a a))] (verify [m])
  -- ExposeRepresentingMaps uses Eqs. (1) and (2) in opposite directions.
  let combine = fun (f x) (fun (f x) (f x))
  verify [(1,2,"Identity",id)] (at V.Positive combine)
  verify [(1,2,"Op Void",\t -> Arr t (K 0))] (at V.Negative combine)
  -- CSL Fig. 5. Observe both recursive identity carriers and the
  -- local witness introduced by a polymorphic map into x.
  let endo = fun x x
      allA = quantifyTy Universal [Binder (singletonName 'a') Type]
  verify [m] (q (fun endo x))
  verify [m] (q (fun endo (fun x a)))
  verifyLocal m (q (fun (allA (fun a x)) x))
  -- The conflicting reductions of §5.2 with W empty and Z two-valued.
  let y = v 'y'
      both = quantifyTy Universal [Binder (singletonName c) Type | c <- "xy"]
      fork u = both (fun (fun u (fun y x)) (fun (fun (fun y x) (unit Sum)) b))
  forM_ [x,a] (verify [m] . fork)
  -- §5.1, Example 5.2 (Figs. 7b and 8).
  let z = v 'z'
      allZ = quantifyTy Universal [Binder (singletonName 'z') Type]
  verifyLocal m (both (fun (fun x x) (fun (allZ (fun x z)) (fun (fun y x) y))))
