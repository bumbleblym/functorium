{-# LANGUAGE PackageImports #-}
{-# LANGUAGE TemplateHaskell #-}
{-# LANGUAGE TypeFamilies #-}
{-# LANGUAGE TypeOperators #-}
-- Run each assertion once. Avoid inlining the generated test fixtures.
{-# OPTIONS_GHC -O0 -fno-ignore-interface-pragmas #-}

-- Declared witnesses name imported class methods. Only derived witnesses
-- need local definitions for the splice to reify.
module Main where

import Check (checkProvisions)
import Prism (checkReading)
import Timing (timed)
import Derivation (derivations)
import qualified Control.Applicative
import Control.Comonad (Comonad (..), ComonadApply (..))
import qualified Control.Monad
import qualified Control.Monad.Fail
import qualified Control.Monad.Zip
import qualified Data.Align
import Data.Distributive (Distributive (distribute))
import qualified Data.Functor.Alt
import qualified Data.Functor.Apply
import qualified "semigroupoids" Data.Functor.Contravariant.Conclude
import qualified "semigroupoids" Data.Functor.Contravariant.Decide
import qualified "semigroupoids" Data.Functor.Contravariant.Divise
import qualified Data.Functor.Contravariant.Divisible
import qualified Data.Functor.Plus
import qualified Data.Functor.Rep
import qualified Data.Key
import qualified Data.Semialign.Indexed
import qualified Data.Zip
import Data.Void (Void)
import qualified Functorium.Constructions as C
import qualified Functorium as F
import Functorium.Evidence (provisions)
import Functorium.Universe (universe)
import qualified Witherable

-- Negative controls for a chosen value and a polymorphic helper hiding it.
message :: String
message = "empty"

messageFor :: a -> String
messageFor _ = message

$(derivations [d|
  zip'SamePosition :: Data.Functor.Rep.Representable f => f a -> f b -> f (a,b)
  zip'SamePosition x y = Data.Functor.Rep.tabulate $ \i ->
    (Data.Functor.Rep.index x i, Data.Functor.Rep.index y i)

  zip'DifferentPositions :: (Data.Functor.Rep.Representable f, Data.Functor.Rep.Rep f ~ Bool)
                         => f a -> f b -> f (a,b)
  zip'DifferentPositions x y = Data.Functor.Rep.tabulate $ \i ->
    (Data.Functor.Rep.index x i, Data.Functor.Rep.index y (not i))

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

  -- Alternative owns empty, but this use takes the Maybe dictionary.
  foreignEmpty :: Control.Monad.MonadPlus f => f Void
  foreignEmpty = const Control.Monad.mzero
    (either (const Control.Applicative.empty) (const Nothing) (Left Nothing))

  foreignMap :: Control.Monad.MonadPlus f => f Void
  foreignMap = const Control.Monad.mzero (Just <$> Nothing)

  foreignLift :: Control.Monad.MonadPlus f => f Void
  foreignLift = const Control.Monad.mzero (Data.Functor.Rep.liftR2 (,) Just Just)

  -- Both dictionaries refer to the very same constructor.
  ownDistribute :: Distributive f => f (a,b) -> (f a,f b)
  ownDistribute xs = const (C.unapply xs) (distribute (const xs <$> xs))

  -- The declaring dictionary is correct in both cases. Only the method's
  -- second dictionary would introduce an unrelated choice.
  foreignDistribute :: Distributive f => () -> f ()
  foreignDistribute u = const u <$> distribute Nothing

  foreignWither :: Witherable.Witherable f => f (a,b) -> (f a,f b)
  foreignWither xs = const (C.unapply xs) (Witherable.wither (const Nothing) xs)

  -- Both names belong to the class or an ancestor. fmap uses Maybe.
  wrongParameter :: Control.Monad.MonadPlus f => f Void
  wrongParameter = const Control.Monad.mzero (fmap Just Nothing)

  unrelatedZero :: Control.Monad.Fail.MonadFail f => f Void
  unrelatedZero = Control.Monad.Fail.fail mempty
  |])

unquotedZero :: Control.Monad.MonadPlus f => f Void
unquotedZero = Control.Monad.mzero

$(pure [])

checkEdition :: F.Atlas -> IO ()
checkEdition = $(checkProvisions)

main :: IO ()
main = do
  inputs <- F.load
  timed "atlas against GHC" (checkEdition (F.atlas (F.catalogue inputs)))
  timed "TH reading prism" checkReading
  -- With f = (->) Bool and identity inputs, the outputs reveal both positions.
  timed "representable positions (runtime)" (mapM_ checkPosition universe)
  putStrLn ("Checked " ++ show (length provisions) ++ " class witnesses")
  where
    checkPosition i
      | zip'Representable id id i == (i,i)
      , zip'SamePosition id id i == (i,i)
      , zip'DifferentPositions id id i == (i,not i) = pure ()
      | otherwise = fail ("unexpected representable zip at " ++ show i)
