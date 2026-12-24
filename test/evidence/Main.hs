{-# LANGUAGE PackageImports #-}
{-# LANGUAGE TemplateHaskell #-}
{-# LANGUAGE TypeFamilies #-}
{-# LANGUAGE TypeOperators #-}

-- Declared witnesses name imported class methods. Only derived witnesses
-- need local definitions for the splice to reify.
module Main where

import Check (checkProvisions)
import Timing (report, timed)
import Derivation (derivations)
import qualified Control.Applicative
import qualified Control.Arrow
import qualified Control.Category
import Control.Comonad (Comonad (..), ComonadApply (..))
import qualified Control.Comonad.Env.Class
import qualified Control.Comonad.Store.Class
import qualified Control.Comonad.Traced.Class
import qualified Control.Monad
import qualified Control.Monad.Fail
import qualified Control.Monad.Fix
import qualified Control.Monad.Zip
import qualified Data.Align
import qualified Data.Bifoldable
import qualified Data.Bifunctor
import qualified Data.Bitraversable
import qualified Data.Crosswalk
import Data.Distributive (Distributive (..))
import qualified Data.Foldable
import qualified Data.Foldable.WithIndex
import qualified Data.Foldable1
import Data.Functor (Functor)
import qualified Data.Functor.Adjunction
import qualified Data.Functor.Alt
import qualified Data.Functor.Apply
import qualified Data.Functor.Bind
import Data.Functor.Contravariant (Contravariant)
import qualified Data.Functor.Contravariant.Adjunction
import qualified "semigroupoids" Data.Functor.Contravariant.Conclude
import qualified "semigroupoids" Data.Functor.Contravariant.Decide
import qualified "semigroupoids" Data.Functor.Contravariant.Divise
import qualified Data.Functor.Contravariant.Divisible
import qualified Data.Functor.Contravariant.Rep
import qualified Data.Functor.Extend
import qualified Data.Functor.Invariant
import qualified Data.Functor.Invariant.Inplicative
import qualified Data.Functor.Invariant.Internative
import qualified Data.Functor.Plus
import qualified Data.Functor.Rep
import qualified Data.Functor.WithIndex
import qualified Data.Key
import qualified Data.Monoid
import qualified Data.Profunctor
import qualified Data.Semialign.Indexed
import qualified Data.Semigroup
import qualified Data.Semigroup.Traversable
import qualified Data.Semigroupoid
import qualified Data.Traversable
import qualified Data.Traversable.WithIndex
import qualified Data.Zip
import qualified Witherable
import Data.Functor.Const (Const (..))
import Data.These (These (..))
import Data.Void (Void, absurd)
import qualified Functorium.Constructions as C
import Functorium.Evidence (provisions)
import Functorium.Universe (universe)
import Prelude hiding (Functor)

-- Negative controls for a chosen value and a polymorphic helper hiding it.
message :: String
message = "empty"

messageFor :: a -> String
messageFor _ = message

$(derivations [d|
  zip'Representable :: Data.Functor.Rep.Representable f => f a -> f b -> f (a,b)
  zip'Representable = Data.Functor.Rep.liftR2 (,)

  zip'SamePosition :: Data.Functor.Rep.Representable f => f a -> f b -> f (a,b)
  zip'SamePosition x y = Data.Functor.Rep.tabulate $ \i ->
    (Data.Functor.Rep.index x i, Data.Functor.Rep.index y i)

  zip'DifferentPositions :: (Data.Functor.Rep.Representable f, Data.Functor.Rep.Rep f ~ Bool)
                         => f a -> f b -> f (a,b)
  zip'DifferentPositions x y = Data.Functor.Rep.tabulate $ \i ->
    (Data.Functor.Rep.index x i, Data.Functor.Rep.index y (not i))

  one'Distributive :: Distributive f => () -> f ()
  one'Distributive u = getConst <$> distribute (Const u)

  decide'ContraRepresentable :: Data.Functor.Contravariant.Rep.Representable f =>
                               f a -> f b -> f (Either a b)
  decide'ContraRepresentable x y = Data.Functor.Contravariant.Rep.tabulate $
    either (Data.Functor.Contravariant.Rep.index x) (Data.Functor.Contravariant.Rep.index y)

  zero'ContraRepresentable :: Data.Functor.Contravariant.Rep.Representable f => f Void
  zero'ContraRepresentable = Data.Functor.Contravariant.Rep.tabulate absurd

  unzip'Functor :: Functor f => f (a,b) -> (f a,f b)
  unzip'Functor = C.unapply

  unalt'Filterable :: Witherable.Filterable f => f (Either a b) -> (f a,f b)
  unalt'Filterable x =
    (Witherable.mapMaybe (either Just (const Nothing)) x
    , Witherable.mapMaybe (either (const Nothing) Just) x)

  unalt'Unalign :: Data.Align.Unalign f => f (Either a b) -> (f a,f b)
  unalt'Unalign = Data.Align.unalignWith (either This That)

  undecide'Contravariant :: Contravariant f => f (Either a b) -> (f a,f b)
  undecide'Contravariant = C.undecide

  sumAlt'Functor :: Functor f => Either (f a) (f b) -> f (Either a b)
  sumAlt'Functor = C.sumAlt

  sumDivise'Contravariant :: Contravariant f => Either (f a) (f b) -> f (a,b)
  sumDivise'Contravariant = C.sumDivise

  -- A counit at Void uses just one component of extract. In general it
  -- cannot recover the polymorphic method (consider the two projections).
  sumUnzero'Comonad :: Comonad f => f Void -> Void
  sumUnzero'Comonad = extract

  -- Negative controls. These aliases have the types of the declared methods
  -- but their constraints are stronger than necessary for local derivations.
  derivedZip :: Control.Monad.Zip.MonadZip f => f a -> f b -> f (a,b)
  derivedZip = Control.Monad.Zip.mzip

  derivedZero :: Control.Monad.MonadPlus f => f Void
  derivedZero = Control.Monad.mzero

  -- The superclass's competing construction is itself derived.
  derivedUnzip :: Applicative f => f (a,b) -> (f a,f b)
  derivedUnzip = C.unapply

  -- These have valid cell types but introduce a choice outside the inputs.
  chosenZero :: Control.Monad.Fail.MonadFail f => f Void
  chosenZero = Control.Monad.Fail.fail ""

  namedZero :: Control.Monad.Fail.MonadFail f => f Void
  namedZero = Control.Monad.Fail.fail message

  hiddenZero :: Control.Monad.Fail.MonadFail f => f Void
  hiddenZero = Control.Monad.Fail.fail (messageFor Nothing)

  unrelatedZero :: Control.Monad.Fail.MonadFail f => f Void
  unrelatedZero = Control.Monad.Fail.fail mempty
  |])

unquotedZero :: Control.Monad.MonadPlus f => f Void
unquotedZero = Control.Monad.mzero

$(pure [])

spliceTimes :: [(String,Double)]
spliceTimes = $(checkProvisions)

main :: IO ()
main = do
  -- With f = (->) Bool and identity inputs, the outputs reveal both positions.
  putStrLn "Evidence checks at compile time (last build)"
  mapM_ (uncurry report) spliceTimes
  timed "representable positions (runtime)" (mapM_ checkPosition universe)
  putStrLn ("Checked " ++ show (length provisions) ++ " class witnesses")
  where
    checkPosition i
      | zip'Representable id id i == (i,i)
      , zip'SamePosition id id i == (i,i)
      , zip'DifferentPositions id id i == (i,not i) = pure ()
      | otherwise = fail ("unexpected representable zip at " ++ show i)
