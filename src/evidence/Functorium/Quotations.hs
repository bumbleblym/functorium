{-# LANGUAGE TemplateHaskell #-}

-- | The declaration splice resolves exports for the same quoted values
-- whose types and fixities are read by Functorium.LawNames.
module Functorium.Quotations (Quotation(..), quotedNames) where

import Data.Profunctor.Strong (first', second')
import Control.Arrow ((>>>), (***), (+++), first, second, left, right)
import Control.Monad (join, liftM, (<=<))
import Control.Applicative (WrappedMonad (..))
import Control.Comonad (liftW, (=>=))
import Data.Functor.Bind ((->-))
import Data.Coerce (coerce)
import qualified Data.Bifunctor.Assoc as These
import qualified Data.Bifunctor.Swap as These
import Data.Functor.Const (Const (..))
import Data.Bitraversable (bisequenceA)
import Data.Function (fix)
import Data.Functor.Compose (Compose (..))
import Data.Functor.Identity (Identity (..))
import Data.Key (keyed, lookupDefault)
import Data.Monoid (Dual (..), Endo (..), Sum (..), Product (..))
import Data.Semigroup (Min (..), Max (..))
import Data.These (These (..), these, undistrThesePair, distrThesePair, distrPairThese, undistrPairThese)
import Data.Traversable (fmapDefault, foldMapDefault)
import Data.Tuple (swap)
import Data.Void (absurd)
import qualified Language.Haskell.TH as TH

-- | Authored references select a quote, never a possibly ambiguous spelling.
data Quotation
  = QWrapMonad | QUnwrapMonad | QCases | QFish | QMaybe
  | QKleisli | QCokleisli | QLiftW | QLiftM | QCoerce | QSeq
  | QSum | QProduct | QGetSum | QGetProduct | QMin | QMax | QGetMin | QGetMax
  | QFalse | QTrue | QPlus | QTimes | QEq | QOr | QMaxOf | QMinOf | QGreater
  | QId | QDot | QMap | QDollar | QThen | QBoth
  | QSplit | QFirst | QFirstP | QSecondP | QSecond | QRightArrow | QCurry | QLeftArrow | QConst | QEither | QAbsurd
  | QFst | QSnd | QFix | QAppEndo | QUncurry | QGetDual
  | QFlip | QFmapDefault | QFoldMapDefault | QSwap | QKeyed | QLookupDefault
  | QIdentity | QCompose | QLeft | QRight | QJust | QEndo
  | QDual | QThese | QThat | QThis | QUnit | QPair
  | QCons | QNil | QMinus | QJoin | QGetConst | QConstCon | QSwapThese | QAssocThese | QAnd | QGetCompose | QBisequence | QNothing | QRunIdentity
  | QDistrThesePair | QUndistrThesePair | QDistrPairThese | QUndistrPairThese
  deriving (Eq, Ord, Enum, Bounded, Show)

quotedNames :: [(TH.Name,TH.Name)]
quotedNames =
  [ ('QWrapMonad,'WrapMonad), ('QUnwrapMonad,'unwrapMonad), ('QCases,'these), ('QFish,'(<=<)), ('QMaybe,'maybe)
  , ('QKleisli,'(->-)), ('QCokleisli,'(=>=)), ('QLiftM,'liftM), ('QLiftW,'liftW)
  , ('QCoerce,'coerce), ('QSeq,'seq)
  , ('QSum,'Sum), ('QProduct,'Product), ('QGetSum,'getSum), ('QGetProduct,'getProduct)
  , ('QMin,'Min), ('QMax,'Max), ('QGetMin,'getMin), ('QGetMax,'getMax)
  , ('QFalse,'False), ('QTrue,'True), ('QPlus,'(+)), ('QTimes,'(*)), ('QEq,'(==))
  , ('QOr,'(||)), ('QMinOf,'min), ('QMaxOf,'max), ('QGreater,'(>))
  , ('QNothing,'Nothing), ('QRunIdentity,'runIdentity)
  , ('QDistrThesePair,'distrThesePair), ('QUndistrThesePair,'undistrThesePair), ('QDistrPairThese,'distrPairThese)
  , ('QUndistrPairThese,'undistrPairThese)
  , ('QBisequence,'bisequenceA), ('QGetCompose,'getCompose)
  , ('QJoin,'join), ('QGetConst,'getConst), ('QConstCon,'Const), ('QAnd,'(&&))
  , ('QSwapThese,'These.swap), ('QAssocThese,'These.assoc)
  , ('QId,'id), ('QDot,'(.)), ('QMap,'(<$>))
  , ('QDollar,'($)), ('QThen,'(>>>)), ('QBoth,'(***))
  , ('QSplit,'(+++)), ('QFirst,'first), ('QFirstP,'first'), ('QSecondP,'second'), ('QSecond,'second), ('QRightArrow,'right), ('QCurry,'curry), ('QLeftArrow,'left)
  , ('QConst,'const), ('QEither,'either), ('QAbsurd,'absurd)
  , ('QFst,'fst), ('QSnd,'snd), ('QFix,'fix)
  , ('QAppEndo,'appEndo), ('QUncurry,'uncurry), ('QGetDual,'getDual)
  , ('QFlip,'flip), ('QFmapDefault,'fmapDefault), ('QFoldMapDefault,'foldMapDefault)
  , ('QSwap,'swap), ('QKeyed,'keyed), ('QLookupDefault,'lookupDefault)
  , ('QIdentity,'Identity), ('QCompose,'Compose), ('QLeft,'Left)
  , ('QRight,'Right), ('QJust,'Just), ('QEndo,'Endo)
  , ('QDual,'Dual), ('QThese,'These), ('QThat,'That)
  , ('QThis,'This), ('QUnit,'()), ('QPair,'(,))
  , ('QCons,'(:)), ('QNil,'[]), ('QMinus,'(-))
  ]
