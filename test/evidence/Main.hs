{-# LANGUAGE TemplateHaskell #-}

-- Declared witnesses name imported class methods. Only derived witnesses
-- need local definitions for the splice to reify.
module Main where

import Check (checkProvisions)
import qualified Control.Applicative
import Control.Comonad (Comonad (..), ComonadApply (..))
import qualified Control.Monad
import qualified Control.Monad.Zip
import Data.Align (Align (..), Unalign (..))
import Data.Distributive (Distributive (..))
import Data.Functor (Functor)
import qualified Data.Functor.Alt
import qualified Data.Functor.Apply
import Data.Functor.Const (Const (..))
import Data.Functor.Contravariant (Contravariant)
import qualified Data.Functor.Contravariant.Conclude
import qualified Data.Functor.Contravariant.Decide
import qualified Data.Functor.Contravariant.Divise
import qualified Data.Functor.Contravariant.Divisible
import qualified Data.Functor.Contravariant.Rep
import qualified Data.Functor.Plus
import qualified Data.Functor.Rep
import qualified Data.Key
import Data.These (These (..))
import Data.Void (Void, absurd)
import qualified Data.Zip
import qualified Functorium.Constructions as C
import Functorium.Evidence (provisions)
import Witherable (Filterable (..))
import Prelude hiding (Functor)

zip'Representable :: Data.Functor.Rep.Representable f => f a -> f b -> f (a,b)
zip'Representable = Data.Functor.Rep.liftR2 (,)

one'Distributive :: Distributive f => f ()
one'Distributive = getConst <$> distribute (Const ())

decide'ContraRepresentable :: Data.Functor.Contravariant.Rep.Representable f =>
                             f a -> f b -> f (Either a b)
decide'ContraRepresentable x y = Data.Functor.Contravariant.Rep.tabulate $
  either (Data.Functor.Contravariant.Rep.index x) (Data.Functor.Contravariant.Rep.index y)

zero'ContraRepresentable :: Data.Functor.Contravariant.Rep.Representable f => f Void
zero'ContraRepresentable = Data.Functor.Contravariant.Rep.tabulate absurd

unzip'Functor :: Functor f => f (a,b) -> (f a,f b)
unzip'Functor = C.unapply

unalt'Filterable :: Filterable f => f (Either a b) -> (f a,f b)
unalt'Filterable x =
  (mapMaybe (either Just (const Nothing)) x, mapMaybe (either (const Nothing) Just) x)

unalt'Unalign :: Unalign f => f (Either a b) -> (f a,f b)
unalt'Unalign = unalignWith (either This That)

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

$(checkProvisions)

main :: IO ()
main = putStrLn ("Checked " ++ show (length provisions) ++ " class witnesses")
