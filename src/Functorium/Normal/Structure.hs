{-# LANGUAGE DataKinds, GADTs, KindSignatures, RankNTypes #-}

-- | Deterministic structural laws. Build the same representation on entry
-- and after substitution, without committing to a case split or a binder.
-- Figure numbers refer to Pistone & Tranchini, /The Yoneda Reduction of
-- Polymorphic Types/ (<https://arxiv.org/pdf/1907.03481#page=6 extended version>).
-- Axiom numbers refer to Bruce, Di Cosmo & Longo, Theorem 2.6.
module Functorium.Normal.Structure
  ( Normal (..), Power (..), Atom (..), Closed, factorise
  , one, atom, local, quantify, qualifiedBody, independentOf, fixedPoint, arrow, productOf, combine, domainCases, arrowByCases
  , isSum, splitProductResult, universalProduct
  , rename, weaken, strengthenAt, substitute, churchEncode
  ) where

import Data.Functor.Identity (Identity (..))
import Data.List (sort)
import Functorium.Name (Name (..))
import Functorium.Normal.Scope
import Functorium.Term

-- | A sorted product with multiplicities. The empty product is ().
newtype Normal (n :: Nat) = Normal [Power n] deriving (Eq, Ord, Show)

-- | No references to an enclosing scope. Named free heads may remain.
type Closed = Normal 'Z

-- | @Power input result@ represents @input -> result@, or result ^ input.
data Power n = Power (Normal n) (Atom n) deriving (Eq, Ord, Show)

data Atom n
  = ALocal (Fin n) [Normal n]
  | AApp Head [Normal n]
  | ASum [Normal n]
  | AQuant Quantifier Kind [Constraint (Normal ('S n))] (Normal ('S n))
  | AFix FixedPoint (Normal ('S n))
  deriving (Eq, Ord, Show)

one :: Normal n
one = Normal []

atom :: Atom n -> Normal n
atom a = Normal [Power one a]

local :: Fin n -> Normal n
local i = atom (ALocal i [])

-- Fig. 4a and §4.1, Lemma 4.1 (exchange and vacuity), Fig. 4b (products).
-- If the body can distribute, leave the choice of which law to use to
-- oneStep. In Def. 2.1 the witnesses form one universal block in
-- the consumer, so exchange and vacuity also apply to that block.
quantify :: Scope n => Quantifier -> Kind -> Normal ('S n) -> Normal n
quantify Universal k body
  | not (distributable body) = universalProduct k body
quantify q k body = bind q k body

universalProduct :: Scope n => Kind -> Normal ('S n) -> Normal n
universalProduct k (Normal ps) = products [bind Universal k (Normal [p]) | p <- ps]

-- Fig. 4c, row 1. Dropping an unused recursive slot also lowers every
-- outer reference. A recursive body stays folded, even for the identity.
fixedPoint :: Scope n => FixedPoint -> Normal ('S n) -> Normal n
fixedPoint fp body = case strengthenAt FZ body of
  Just constant -> constant
  Nothing -> atom (AFix fp body)

bind :: Scope n => Quantifier -> Kind -> Normal ('S n) -> Normal n
-- If the innermost slot was vacuous, carry the context on the next
-- binder in its group. This also handles a context written with no
-- binders after splitUniversal.
bind q k (Normal [Power (Normal []) (AQuant q' _ cs t)])
  | q == q', not (null cs)
  , Just ds <- traverse (walkPredicate (relabel (remove FZ))) cs
  , Just body <- strengthenAt FZ t = qualifiedBody q k ds body
bind q k t = case strengthenAt FZ t of
  Just smaller -> smaller
  Nothing -> canonical q (Push k Here) [] t

-- A context guards the body of its whole group. Exchange renames
-- predicates with the body. Never move a binder across a predicate.
qualifiedBody :: Scope n => Quantifier -> Kind -> [Constraint (Normal ('S n))] -> Normal ('S n) -> Normal n
qualifiedBody q k [] t = quantify q k t
qualifiedBody q k cs t = atom (AQuant q k (sort cs) t)

canonical :: Scope m => Quantifier -> Binders n m -> [Constraint (Normal m)] -> Normal m -> Normal n
canonical q ks [] (Normal [Power (Normal []) (AQuant q' k cs body)])
  | q == q' = canonical q (Push k ks) cs body
canonical q ks cs body = close target least
  where
    target = sorted ks
    -- Sorting preserves the kind multiset, hence at least one alignment.
    least = minimum [(sort (map (renamePredicate f) cs),rename f body) | f <- align ks target]
    close :: Binders a b -> ([Constraint (Normal b)],Normal b) -> Normal a
    close Here (_,t) = t
    close (Push k more) (ds,t) = close more ([],atom (AQuant q k ds t))

-- Axiom 3 (currying), Fig. 4a (argument exchange and quantifier movement).
-- Inputs come from outside the result binder, so weaken before crossing.
addInputs :: Scope n => Normal n -> Power n -> Normal n
addInputs u (Power (Normal []) (AQuant Universal k [] (Normal [p]))) =
  quantify Universal k (addInputs (weaken u) p)
addInputs u (Power (Normal []) (AApp (Former Fun) [v,y])) =
  arrow (products [u,v]) y
addInputs (Normal xs) (Power (Normal ys) a) = Normal [Power (productOf (xs ++ ys)) a]

-- Axioms 4, 6–7 (product results and terminal object).
-- Keep the arrow application intact when splitting its result would
-- preclude distribution. Both steps can then start from the same term.
arrow :: Scope n => Normal n -> Normal n -> Normal n
arrow (Normal []) y = y
arrow x y
  | distributable y = atom (AApp (Former Fun) [x,y])
  | otherwise = splitProductResult x y

splitProductResult :: Scope n => Normal n -> Normal n -> Normal n
splitProductResult x (Normal ys) = products (map (addInputs x) ys)

isSum :: Power n -> Bool
isSum (Power (Normal []) (ASum _)) = True
isSum _ = False

distributable :: Normal n -> Bool
distributable (Normal ps@(_:_:_)) = any isSum ps
distributable _ = False

-- Axioms 1, 2 and 5. Flatten and sort product factors. The empty list is ().
productOf :: [Power n] -> Normal n
productOf ps
  | zero `elem` ps = Normal [zero]
  | otherwise = Normal (sort ps)
  where zero = Power one (ASum [])

products :: [Normal n] -> Normal n
products ns = productOf [p | Normal ps <- ns, p <- ps]

summands :: Normal n -> [Normal n]
summands (Normal [Power (Normal []) (ASum xs)]) = xs
summands x = [x]

sumOf :: [Normal n] -> Normal n
sumOf [x] = x
sumOf xs = atom (ASum (sort xs))

-- | Flatten a family under its tensor, including its unit.
-- Products use axioms 1, 2 and 5. Sums use Fig. 4b, rows 4–5.
combine :: Tensor -> [Normal n] -> Normal n
combine Product = products
combine Sum = sumOf . concatMap summands

-- | Fig. 4b, row 6. Distribute an arrow input into its alternatives.
-- Keep multiplicities. The empty sum gives no alternatives.
domainCases :: Normal n -> [Normal n]
domainCases = map productOf . cases

cases :: Normal n -> [[Power n]]
cases (Normal ps) = concat <$> traverse split ps
  where
    split (Power (Normal []) (ASum xs)) = concatMap cases xs
    split p = [[p]]

-- Fig. 4b. A map out of a sum gives a product of maps. Void gives ().
arrowByCases :: Scope n => Normal n -> Normal n -> Normal n
arrowByCases x y = products [arrow u y | u <- domainCases x]

-- De Bruijn §6 (substitution). The finite slots and the restriction on
-- applied heads are specific to this representation.
-- An applied head must stay a slot. A bare variable can also be replaced
-- by a whole term. Lifting either action protects the nearest binder.
data Action f n m = Action
  { headAt :: Fin n -> f (Fin m)
  , valueAt :: Fin n -> f (Normal m)
  , argumentAt :: Fin n -> f Name
  }

relabel :: Functor f => (Fin n -> f (Fin m)) -> Action f n m
relabel f = Action f (fmap local . f) (fmap (Slot . index) . f)

liftAction :: (Scope m, Applicative f) => Action f n m -> Action f ('S n) ('S m)
liftAction a = Action (extend (pure FZ) (fmap FS . headAt a))
                      (extend (pure (local FZ)) (fmap weaken . valueAt a))
                      (extend (pure (Slot 0)) (fmap shift . argumentAt a))
  where
    shift (Slot i) = Slot (i+1)
    shift n = n

-- Translate a binder before descent so its whole witness group is
-- visible. Renaming and substitution keep all binders in native syntax.
walk :: (Scope n, Scope m, Applicative f) => (forall i. Scope i => Atom i -> Maybe (Normal i)) -> Action f n m -> Normal n -> f (Normal m)
walk translate action (Normal ps) = products <$> traverse factor ps
  where
    go = walk translate action
    inside = walk translate (liftAction action)
    factor (Power u a) = arrow <$> go u <*> result a
    result (ALocal i []) = valueAt action i
    result (ALocal i xs) = atom <$> (ALocal <$> headAt action i <*> traverse go xs)
    result (AApp (Former Fun) [u,y]) = arrow <$> go u <*> go y
    result (AApp h xs) = atom . AApp h <$> traverse go xs
    result (ASum xs) = combine Sum <$> traverse go xs
    result a | Just t <- translate a = go t
    result (AQuant q k cs body) =
      qualifiedBody q k <$> traverse (walkPredicate (liftAction action)) cs <*> inside body
    result (AFix fp body) = fixedPoint fp <$> inside body

-- A class argument must remain a name. A slot cannot be strengthened
-- away while a predicate refers to it. Equality operands retain nominal
-- syntax, so tensor exchange in the body cannot rewrite an equality.
walkPredicate :: (Scope n, Scope m, Applicative f)
              => Action f n m -> Constraint (Normal n) -> f (Constraint (Normal m))
walkPredicate a (Class c xs) = Class c <$> traverse move xs
  where
    move (Slot i) | Just j <- atIndex i = argumentAt a j
    move name = pure name
walkPredicate a (Equal x y) = Equal <$> rigid a x <*> rigid a y

independentOf :: Scope n => Fin ('S n) -> Constraint (Normal ('S n)) -> Bool
independentOf i c = case walkPredicate (relabel (remove i)) c of
  Nothing -> False
  Just _ -> True

renamePredicate :: (Scope n, Scope m) => (Fin n -> Fin m)
                -> Constraint (Normal n) -> Constraint (Normal m)
renamePredicate f = runIdentity . walkPredicate (relabel (Identity . f))

rigid :: (Scope n, Scope m, Applicative f) => Action f n m -> Normal n -> f (Normal m)
rigid action (Normal ps) = Normal . concat <$> traverse factor ps
  where
    go = rigid action
    inner = liftAction action
    factor (Power (Normal []) (ALocal i [])) =
      (\(Normal xs) -> xs) <$> valueAt action i
    factor (Power u a) = (\v b -> [Power v b]) <$> go u <*> result a
    result (ALocal i xs) = ALocal <$> headAt action i <*> traverse go xs
    result (AApp h xs) = AApp h <$> traverse go xs
    result (ASum xs) = ASum <$> traverse go xs
    result (AQuant q k cs body) =
      AQuant q k <$> traverse (walkPredicate inner) cs <*> rigid inner body
    result (AFix fp body) = AFix fp <$> rigid inner body

-- | Translate existential and fixed-point binders into universals.
-- Keep native sums and products. This is an explicit translation, never
-- a search step. See §2, Definition 2.1 and Fig. 13a.
churchEncode :: Scope n => Normal n -> Normal n
churchEncode = runIdentity . walk encode (relabel Identity)
  where
    encode :: Scope i => Atom i -> Maybe (Normal i)
    encode a@(AQuant Existential _ [] _) =
      Just (quantify Universal Type (arrow (consume FZ (weaken (atom a))) (local FZ)))
    -- μX.A = ∀X. (A → X) → X
    encode (AFix Least body) =
      Just (quantify Universal Type (arrow (arrow body (local FZ)) (local FZ)))
    -- νX.A = ∃X. (X, X → A)
    encode (AFix Greatest body) =
      Just (quantify Existential Type (combine Product [local FZ, arrow (local FZ) body]))
    encode _ = Nothing

    -- ∃Xs.A = ∀R. (∀Xs. A → R) → R. Insert R outside all witnesses.
    consume :: Scope i => Fin i -> Normal i -> Normal i
    consume r (Normal [Power (Normal []) (AQuant Existential k [] body)]) =
      quantify Universal k (consume (FS r) body)
    consume r body = arrow body (local r)

reindex :: (Scope n, Scope m, Applicative f) => (Fin n -> f (Fin m)) -> Normal n -> f (Normal m)
reindex f = walk (const Nothing) (relabel f)

-- | Reindex outer references, preserving the slots bound inside the term.
rename :: (Scope n, Scope m) => (Fin n -> Fin m) -> Normal n -> Normal m
rename f = runIdentity . reindex (Identity . f)

-- | Move a term under one fresh binder.
weaken :: Scope n => Normal n -> Normal ('S n)
weaken = rename FS

-- | Delete an unused slot, closing the gap in surviving indices. Fail
-- on any reference to that slot, including an applied constructor head.
strengthenAt :: Scope n => Fin ('S n) -> Normal ('S n) -> Maybe (Normal n)
strengthenAt i = reindex (remove i)

-- | Replace a Type slot and close it in the same traversal. A use as a
-- constructor head cannot accept a Type and rejects the substitution.
substitute :: Scope n => Fin ('S n) -> Normal n -> Normal ('S n) -> Maybe (Normal n)
substitute i x = walk (const Nothing) (Action (remove i) (Just . value) argument)
  where
    value = maybe x local . remove i
    argument j = case value j of
      Normal [Power (Normal []) (ALocal k [])] -> Just (Slot (index k))
      Normal [Power (Normal []) (AApp (Var name) [])] -> Just name
      _ -> Nothing

-- | Apply deterministic structural laws. Keep competing steps for search.
factorise :: Term -> Closed
factorise = normaliseIn (const Nothing)

-- De Bruijn §§4–5. Resolve bound names before sorting factors. Here the
-- nearest slot is zero and free heads keep their names.
normaliseIn :: Scope n => (Name -> Maybe (Fin n)) -> Term -> Normal n
normaliseIn = build False

-- Equality compares types nominally. Keep constructors and argument order
-- there, even for built-ins that have structural laws in a signature.
build :: Scope n => Bool -> (Name -> Maybe (Fin n)) -> Term -> Normal n
build raw env (Quant _ [] [] body) = build raw env body
build raw env (Quant q bs cs body) = case bs of
  [] -> close Type (fmap FS . env)
  [Binder n k] -> close k (introduce n env)
  Binder n k:more -> wrap k [] (build raw (introduce n env) (Quant q more cs body))
  where
    close k scope = wrap k (map predicate cs) (build raw scope body)
      where
        name x = maybe x (Slot . index) (scope x)
        predicate (Class c xs) = Class c (map name xs)
        predicate (Equal x y) = Equal (build True scope x) (build True scope y)
    wrap k ds t | raw = atom (AQuant q k ds t)
                | otherwise = qualifiedBody q k ds t
build raw env (Fix fp n body) =
  let t = build raw (introduce n env) body
  in if raw then atom (AFix fp t) else fixedPoint fp t
build raw env (App h args) = apply h (map (build raw env) args)
  where
    apply (Var n) xs | Just i <- env n = atom (ALocal i xs)
    apply head' xs | raw = atom (AApp head' xs)
    apply (Former (Unit t)) [] = combine t []
    apply (Former (Tensor t)) [x,y] = combine t [x,y]
    apply (Former Fun) [x,y] = arrow x y
    apply head' xs = atom (AApp head' xs)

introduce :: Name -> (Name -> Maybe (Fin n)) -> Name -> Maybe (Fin ('S n))
introduce n env x
  | x == n = Just FZ
  | otherwise = FS <$> env x
