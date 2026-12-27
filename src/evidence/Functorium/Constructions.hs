{-# LANGUAGE RankNTypes #-}
-- | Total, extensional readings. Each named example below is also displayed
-- in the guide. These functions carry operations explicitly, without orphans.
module Functorium.Constructions where

import Data.Foldable (traverse_)
import Data.Functor.Contravariant (Contravariant (contramap))
import Data.List.NonEmpty (NonEmpty)
import qualified Data.List.NonEmpty as NE
import Data.Semialign (Semialign(..))
import Data.These (These(..))
import Data.Void (Void, absurd)

-- snippet Crosswalk1
class Crosswalk1 t where
  crosswalk1 :: Semialign f => (a -> f b) -> t a -> f (t b)

instance Crosswalk1 NonEmpty where
  crosswalk1 f = foldr1 (alignWith appendRows) . fmap (fmap NE.singleton . f)
    where
      appendRows (This xs) = xs
      appendRows (That ys) = ys
      appendRows (These xs ys) = xs <> ys
-- end

-- snippet SingletonShape
singletonTraverse :: Functor g
                  => (a -> g b) -> (s,a) -> g (s,b)
singletonTraverse k (s,a) = fmap ((,) s) (k a)

duplicateSingleton :: (s,a) -> (s,(s,a))
duplicateSingleton x = x <$ x
-- end

-- snippet AffineShape
affineTraverse :: Functor g
               => (forall x. x -> g x)
               -> (a -> g b)
               -> Either s0 (s1,a) -> g (Either s0 (s1,b))
affineTraverse point k value = case value of
  Left s     -> point (Left s)
  Right pair -> Right <$> singletonTraverse k pair
-- end

-- snippet Adjoints
toReader :: ((s,a) -> b) -> a -> s -> b
toReader f a s = f (s,a)

fromReader :: (a -> s -> b) -> (s,a) -> b
fromReader g (s,a) = g a s
-- end

-- snippet Phantom
phantom :: (Functor f, Contravariant f)
        => f a -> f b
phantom = contramap (const ()) . fmap (const ())

type Getter s a = forall f.
  (Contravariant f, Functor f)
  => (a -> f a) -> s -> f s

to :: (s -> a) -> Getter s a
to get k s = phantom (k (get s))

type Fold s a = forall f.
  (Contravariant f, Applicative f)
  => (a -> f a) -> s -> f s

folded :: Foldable t => Fold (t a) a
folded k xs = phantom (traverse_ k xs)
-- end

-- snippet pairing
pairFromAp :: Functor f => (forall x y. f (x -> y) -> f x -> f y)
           -> (f a, f b) -> f (a,b)
pairFromAp ap (u,v) = ap (fmap (,) u) v

apFromPair :: Functor f => (forall x y. (f x, f y) -> f (x,y))
           -> f (a -> b) -> f a -> f b
apFromPair pair u v = fmap (uncurry ($)) (pair (u,v))
-- end

-- snippet choice
tag :: Functor f => (forall x. f x -> f x -> f x)
    -> (f a,f b) -> f (Either a b)
tag choose (u,v) = choose (Left <$> u) (Right <$> v)

merge :: Functor f => (forall x y. (f x,f y) -> f (Either x y))
      -> f a -> f a -> f a
merge branch u v = either id id <$> branch (u,v)
-- end

-- snippet split
pairFromDivise :: (forall x y z. (x -> (y,z)) -> f y -> f z -> f x)
               -> (f a,f b) -> f (a,b)
pairFromDivise split (p,q) = split id p q

diviseFromPair :: Contravariant f => (forall x y. (f x,f y) -> f (x,y))
               -> (a -> (b,c)) -> f b -> f c -> f a
diviseFromPair pair h p q = contramap h (pair (p,q))
-- end

-- snippet branch
branchFromDecide :: (forall x y z. (x -> Either y z) -> f y -> f z -> f x)
                 -> (f a,f b) -> f (Either a b)
branchFromDecide route (p,q) = route id p q

decideFromBranch :: Contravariant f => (forall x y. (f x,f y) -> f (Either x y))
                 -> (a -> Either b c) -> f b -> f c -> f a
decideFromBranch branch h p q = contramap h (branch (p,q))
-- end

-- snippet pure
oneFromPure :: (forall a. a -> f a) -> () -> f ()
oneFromPure inject = inject

pureFromOne :: Functor f => (() -> f ()) -> a -> f a
pureFromOne one a = fmap (const a) (one ())
-- end

-- snippet zero
zeroFromEmpty :: (forall a. f a) -> () -> f Void
zeroFromEmpty z () = z

emptyFromZero :: Functor f => (() -> f Void) -> f a
emptyFromZero zero = fmap absurd (zero ())
-- end

-- snippet conquer
oneFromConquer :: (forall a. f a) -> () -> f ()
oneFromConquer top () = top

conquerFromOne :: Contravariant f => (() -> f ()) -> f a
conquerFromOne one = contramap (const ()) (one ())
-- end

-- snippet conclude
zeroFromConclude :: (forall a. (a -> Void) -> f a) -> () -> f Void
zeroFromConclude lose () = lose id

concludeFromZero :: Contravariant f => (() -> f Void) -> (a -> Void) -> f a
concludeFromZero zero h = contramap h (zero ())
-- end

-- snippet coproduct
restrict :: (Either a b -> c) -> (a -> c,b -> c)
restrict h = (h . Left, h . Right)

copair :: (a -> c,b -> c) -> Either a b -> c
copair (l,r) = either l r
-- end

-- snippet projections
components :: (a -> (b,c)) -> (a -> b,a -> c)
components f = (fst . f, snd . f)

assemble :: (a -> b,a -> c) -> a -> (b,c)
assemble (l,r) a = (l a,r a)
-- end

-- snippet eliminator
type Elim a b = forall r. (a -> r) -> (b -> r) -> r

toElim :: (t -> Either a b) -> t -> Elim a b
toElim f x l r = either l r (f x)

fromElim :: (t -> Elim a b) -> t -> Either a b
fromElim k x = k x Left Right
-- end

-- snippet unapply
unapply :: Functor f => f (a,b) -> (f a,f b)
unapply p = (fst <$> p,snd <$> p)
-- end

-- snippet undecide
undecide :: Contravariant f => f (Either a b) -> (f a,f b)
undecide p = (contramap Left p,contramap Right p)
-- end

-- snippet sumAlt
sumAlt :: Functor f => Either (f a) (f b) -> f (Either a b)
sumAlt = either (fmap Left) (fmap Right)
-- end

-- snippet sumDivise
sumDivise :: Contravariant f => Either (f a) (f b) -> f (a,b)
sumDivise = either (contramap fst) (contramap snd)
-- end

-- snippet fromVoid
fromVoid :: Void -> f i
fromVoid = absurd
-- end

-- snippet discard
discard :: f i -> ()
discard _ = ()
-- end

-- snippet products
productMap :: Applicative f => (f a, f b) -> f (a,b)
productMap (u,v) = (,) <$> u <*> v

projectMap :: Functor f => f (a,b) -> (f a, f b)
projectMap = unapply

pointMap :: Applicative f => () -> f ()
pointMap = pure

discardMap :: f () -> ()
discardMap = discard
-- end
