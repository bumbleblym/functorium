{-# LANGUAGE TemplateHaskell #-}

-- | The catalogue reads the constraints of the declarations that the
-- evidence suite compiles. Tests reify their checked types independently.
module Functorium.Witnesses (witnesses, witnessOwners) where

import Control.Comonad (Comonad (extract))
import Control.Monad (forM)
import qualified Data.Align
import Data.Distributive (Distributive (distribute))
import Data.Functor.Const (Const (..))
import Data.Functor.Contravariant (Contravariant)
import qualified Data.Functor.Contravariant.Rep
import qualified Data.Functor.Rep
import Data.These (These (..))
import Data.Void (Void, absurd)
import qualified Functorium.Constructions as C
import Functorium.Identifiers (classSources)
import Functorium.Reify (split)
import Language.Haskell.TH
import Language.Haskell.TH.Syntax (dataToExpQ)
import qualified Witherable

witnesses :: Q [Dec]
witnesses = [d|
  strength'Functor :: Functor f => c -> f a -> f (c,a)
  strength'Functor c = fmap (\a -> (c,a))

  strength'Applicative :: Applicative f => Either c (f a) -> f (Either c a)
  strength'Applicative = either (\c -> pure (Left c)) (fmap Right)

  strength'Distributive :: Distributive f => (c -> f a) -> f (c -> a)
  strength'Distributive = distribute

  zip'Representable :: Data.Functor.Rep.Representable f => f a -> f b -> f (a,b)
  zip'Representable = Data.Functor.Rep.liftR2 (,)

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

  |]

-- These constructions each take one unary dictionary. Read the class by
-- GHC identity and the argument by its spelling in the witness signature.
witnessOwners :: Q Exp
witnessOwners = do
  ds <- witnesses
  rows <- forM [(n,t) | SigD n t <- ds] $ \(n,t) -> case split t of
    (_, [AppT (ConT cls) (VarT arg)], _)
      | Just c <- lookup cls [(ghc,i) | (i,_,_,ghc) <- classSources] ->
          pure ((c,nameBase n),nameBase arg)
    _ -> fail ("expected a single unary owner for " ++ nameBase n ++ " in " ++ pprint t)
  dataToExpQ (const Nothing) rows
