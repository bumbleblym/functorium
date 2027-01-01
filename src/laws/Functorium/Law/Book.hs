-- These declarations construct data once. Limit optimisation to sharing repeated literals.
{-# OPTIONS_GHC -O0 -ffull-laziness -fcse #-}
{-# LANGUAGE TypeFamilies, TypeOperators, FlexibleContexts, OverloadedStrings, RankNTypes, TemplateHaskell #-}

-- | The canonical reading. Signature parameters follow the owner declaration.
-- Arguments of each signature follow the ForAll
-- binders in order. The result is the common type of the conclusion.
module Functorium.Law.Book where

import Data.Coerce (Coercible)
import Data.Functor.Compose (Compose)
import Data.Functor.Const (Const)
import Data.Functor.Identity (Identity)
import Data.List.NonEmpty (NonEmpty (..))
import Data.Text (Text)
import qualified Data.Map.Strict as Map
import Data.Void (Void)
import Functorium.Identifiers
import Functorium.Law
import Functorium.Law.Author
import qualified Functorium.LawTypes as T
import Language.Haskell.TH (Name)


data Article = Article Coverage Excerpt [Spec]
data Spec = Spec Name Statement

infixl 4 `mappedOver`, <.>
infixr 5 >.>
mappedOver, (<.>), (>.>) :: Term Reference -> Term Reference -> Term Reference
f `mappedOver` x = fn QMap :@ f :@ x
u <.> v = method "<.>" :@ u :@ v
x >.> y = fn QThen :@ x :@ y

-- Non-recursive definitions shared by the laws that use them.
bothWith, routeWith, noneWith :: Text -> Premise Reference
bothWith m = Define "both" (method m :@ lam "a" (fn QPair :@ "a" :@ "a"))
routeWith m = Define "route" (method m :@ fnId)
noneWith m = Define "none" (method m :@ fnId)

pairPattern :: Pattern Reference -> Pattern Reference -> Pattern Reference
pairPattern p q = Match (Function QPair) [p,q]

assoc, unassoc, assocSum :: Premise Reference
assoc = Define "assoc" (lam (pairPattern (pairPattern "a" "b") "c")
  (fn QPair :@ "a" :@ (fn QPair :@ "b" :@ "c")))
unassoc = Define "unassoc" (lam (pairPattern "a" (pairPattern "b" "c"))
  (fn QPair :@ (fn QPair :@ "a" :@ "b") :@ "c"))
assocSum = Define "assocsum" (fn QEither :@
  (fn QEither :@ fn QLeft :@ (fn QRight .:. fn QLeft)) :@ (fn QRight .:. fn QRight))


article :: ClassId -> Article
article ExternalClass{} = error "External identifiers have no local declaration"
article Functor = lawsFunctor
article Apply = lawsApply
article Applicative = lawsApplicative
article Alt = lawsAlt
article Plus = lawsPlus
article Bind = lawsBind
article Monad = lawsMonad
article Alternative = lawsAlternative
article MonadPlus = lawsMonadPlus
article MonadFail = lawsMonadFail
article MonadFix = lawsMonadFix
article MonadZip = lawsMonadZip
article Semigroup = lawsSemigroup
article Monoid = lawsMonoid
article Foldable = lawsFoldable
article Foldable1 = lawsFoldable1
article Traversable = lawsTraversable
article Traversable1 = lawsTraversable1
article Bifunctor = lawsBifunctor
article Bifoldable = lawsBifoldable
article Bitraversable = lawsBitraversable
article Extend = lawsExtend
article Comonad = lawsComonad
article Semigroupoid = lawsSemigroupoid
article Category = lawsCategory
article Arrow = lawsArrow
article ArrowChoice = lawsArrowChoice
article ArrowApply = lawsArrowApply
article ArrowLoop = lawsArrowLoop
article ArrowZero = lawsArrowZero
article ArrowPlus = lawsArrowPlus
article Contravariant = lawsContravariant
article Divise = lawsDivise
article Divisible = lawsDivisible
article Decide = lawsDecide
article Conclude = lawsConclude
article Decidable = lawsDecidable
article Costrong = lawsCostrong
article Strong = lawsStrong
article Choice = lawsChoice
article Cochoice = lawsCochoice
article Closed = lawsClosed
article Traversing = lawsTraversing
article Mapping = lawsMapping
article ProductProfunctor = lawsProductProfunctor
article SumProfunctor = lawsSumProfunctor
article Profunctor = lawsProfunctor
article Invariant = lawsInvariant
article Inply = lawsInply
article Inplicative = lawsInplicative
article Inalt = lawsInalt
article Inplus = lawsInplus
article Internative = lawsInternative
article Unzip = lawsUnzip
article Zip = lawsZip
article Repeat = lawsRepeat
article Semialign = lawsSemialign
article Align = lawsAlign
article Unalign = lawsUnalign
article Crosswalk = lawsCrosswalk
article Keyed = lawsKeyed
article KeyZip = lawsKeyZip
article ZipWithKey = lawsZipWithKey
article Lookup = lawsLookup
article Indexable = lawsIndexable
article Adjustable = lawsAdjustable
article FoldableWithKey = lawsFoldableWithKey
article FoldableWithKey1 = lawsFoldableWithKey1
article TraversableWithKey = lawsTraversableWithKey
article TraversableWithKey1 = lawsTraversableWithKey1
article FunctorWithIndex = lawsFunctorWithIndex
article FoldableWithIndex = lawsFoldableWithIndex
article TraversableWithIndex = lawsTraversableWithIndex
article SemialignWithIndex = lawsSemialignWithIndex
article ZipWithIndex = lawsZipWithIndex
article RepeatWithIndex = lawsRepeatWithIndex
article Filterable = lawsFilterable
article Witherable = lawsWitherable
article FilterableWithIndex = lawsFilterableWithIndex
article WitherableWithIndex = lawsWitherableWithIndex
article Distributive = lawsDistributive
article Representable = lawsRepresentable
article Adjunction = lawsAdjunction
article ContraRepresentable = lawsContraRepresentable
article ContraAdjunction = lawsContraAdjunction
article ComonadApply = lawsComonadApply
article ComonadEnv = lawsComonadEnv
article ComonadStore = lawsComonadStore
article ComonadTraced = lawsComonadTraced

type Functor_Identity f = forall a. f a -> f a
type Functor_Composition f = forall a b c. (b -> c) -> (a -> b) -> f a -> f c
type Functor_ConstantMapping f = forall a b. b -> f a -> f b

lawsFunctor :: Article
lawsFunctor = Article Documented
  Editorial
  [ Spec ''Functor_Identity $
      Law "Identity" [] $
        method "fmap" :@ fnId =:= fnId
  , Spec ''Functor_Composition $
      Law "Composition" [ForAll ("f" :| ["g"])] $
        method "fmap" :@ ("f" .:. "g") =:= method "fmap" :@ "f" .:. method "fmap" :@ "g"
  , Spec ''Functor_ConstantMapping $
      Law "Constant mapping" [] $
        method "<$" =:= method "fmap" .:. fn QConst
  ]

type Apply_Composition f = forall a b c. f (b -> c) -> f (a -> b) -> f a -> f c
type Apply_MapTheArgument f = forall a b c. f (b -> c) -> (a -> b) -> f a -> f c
type Apply_MapTheResult f = forall a b c. (b -> c) -> f (a -> b) -> f a -> f c
type Apply_KeepLeft f = forall a b. f a -> f b -> f a
type Apply_KeepRight f = forall a b. f a -> f b -> f b
type Apply_BinaryLift f = forall a b c. (a -> b -> c) -> f a -> f b -> f c
type Apply_MappingAndKeepingRight f = forall a b c d. (a -> c) -> f a -> (b -> d) -> f b -> f d
type Apply_MappingAndKeepingLeft f = forall a b c d. (a -> c) -> f a -> (b -> d) -> f b -> f c

lawsApply :: Article
lawsApply = Article Documented
  (ForLaw "Composition")
  [ Spec ''Apply_Composition $
      Law "Composition" [ForAll ("u" :| ["v", "w"])] $
        fn QDot `mappedOver` "u" <.> "v" <.> "w" =:= "u" <.> ("v" <.> "w")
  , Spec ''Apply_MapTheArgument $
      Law "Map the argument" [ForAll ("x" :| ["f", "y"])] $
        "x" <.> ("f" `mappedOver` "y") =:= lam "arg" (fn QDot :@ "arg" :@ "f") `mappedOver` "x" <.> "y"
  , Spec ''Apply_MapTheResult $
      Law "Map the result" [ForAll ("f" :| ["x", "y"])] $
        "f" `mappedOver` ("x" <.> "y") =:= fn QDot :@ "f" `mappedOver` "x" <.> "y"
  , Spec ''Apply_KeepLeft $
      Law "Keep left" [ForAll ("a" :| ["b"])] $
        method "<." :@ "a" :@ "b" =:= method "<.>" :@ (fn QConst `mappedOver` "a") :@ "b"
  , Spec ''Apply_KeepRight $
      Law "Keep right" [ForAll ("a" :| ["b"])] $
        method ".>" :@ "a" :@ "b" =:= method "<.>" :@ (fn QConst :@ fnId `mappedOver` "a") :@ "b"
  , Spec ''Apply_BinaryLift $
      Law "Binary lift" [ForAll ("f" :| ["x", "y"])] $
        method "liftF2" :@ "f" :@ "x" :@ "y" =:= ("f" `mappedOver` "x") <.> "y"
  , Spec ''Apply_MappingAndKeepingRight $
      Law "Mapping and keeping right" [ForAll ("mf" :| ["m", "nf", "n"])] $
        method ".>" :@ ("mf" `mappedOver` "m") :@ ("nf" `mappedOver` "n") =:=
          "nf" `mappedOver` (method ".>" :@ "m" :@ "n")
  , Spec ''Apply_MappingAndKeepingLeft $
      Law "Mapping and keeping left" [ForAll ("mf" :| ["m", "nf", "n"])] $
        method "<." :@ ("mf" `mappedOver` "m") :@ ("nf" `mappedOver` "n") =:=
          "mf" `mappedOver` (method "<." :@ "m" :@ "n")
  ]

type Applicative_Identity f = forall a. f a -> f a
type Applicative_Composition f = forall a b c. f (b -> c) -> f (a -> b) -> f a -> f c
type Applicative_Homomorphism f = forall a b. (a -> b) -> a -> f b
type Applicative_Interchange f = forall a b. f (a -> b) -> a -> f b
type Applicative_Mapping f = forall a b. (a -> b) -> f a -> f b
type Applicative_Application f = forall a b. f (a -> b) -> f a -> f b
type Applicative_BinaryLift f = forall a b c. (a -> b -> c) -> f a -> f b -> f c
type Applicative_KeepRight f = forall a b. f a -> f b -> f b
type Applicative_LiftPure f = forall a b c. (a -> b -> c) -> a -> f b -> f c
type Applicative_KeepLeft f = forall a b. f a -> f b -> f a
type Applicative_GeneralisedInterchange t = forall a b c d e r. (c -> d -> r) -> (a -> b -> c) -> (a -> e -> r) -> (b -> d -> e) -> t a -> t b -> t d -> t r

type Applicative_ProjectPair f = forall a b. f a -> f b -> (f a,f b)
type Applicative_PairProjections f = forall a b. f (a,b) -> f (a,b)
type Applicative_DiscardUnit f = () -> ()
type Applicative_RebuildUnit f = f () -> f ()

lawsApplicative :: Article
lawsApplicative = Article Documented
  Editorial
  [ Spec ''Applicative_Identity $
      Law "Identity" [ForAll ("v" :| [])] $
        method "<*>" :@ (method "pure" :@ fnId) :@ "v" =:= "v"
  , Spec ''Applicative_Composition $
      Law "Composition" [ForAll ("u" :| ["v", "w"])] $
        method "<*>" :@ (method "<*>" :@ (method "<*>" :@ (method "pure" :@ fn QDot) :@ "u") :@ "v") :@ "w" =:=
          method "<*>" :@ "u" :@ (method "<*>" :@ "v" :@ "w")
  , Spec ''Applicative_Homomorphism $
      Law "Homomorphism" [ForAll ("f" :| ["x"])] $
        method "<*>" :@ (method "pure" :@ "f") :@ (method "pure" :@ "x") =:= method "pure" :@ ("f" :@ "x")
  , Spec ''Applicative_Interchange $
      Law "Interchange" [ForAll ("u" :| ["y"])] $
        method "<*>" :@ "u" :@ (method "pure" :@ "y") =:=
          method "<*>" :@ (method "pure" :@ lam "arg" (fn QDollar :@ "arg" :@ "y")) :@ "u"
  , Spec ''Applicative_Mapping $
      Law "Mapping" [ForAll ("f" :| ["x"])] $
        method "fmap" :@ "f" :@ "x" =:= method "<*>" :@ (method "pure" :@ "f") :@ "x"
  , Spec ''Applicative_Application $
      Law "Application" [] $
        method "<*>" =:= method "liftA2" :@ fnId
  , Spec ''Applicative_BinaryLift $
      Law "Binary lift" [ForAll ("f" :| ["x", "y"])] $
        method "liftA2" :@ "f" :@ "x" :@ "y" =:= method "<*>" :@ ("f" `mappedOver` "x") :@ "y"
  , Spec ''Applicative_KeepRight $
      Law "Keep right" [ForAll ("u" :| ["v"])] $
        method "*>" :@ "u" :@ "v" =:= method "<*>" :@ (method "<$" :@ fnId :@ "u") :@ "v"
  , Spec ''Applicative_LiftPure $
      Law "Lift a pure first argument" [ForAll ("f" :| ["x","ys"])] $
        method "liftA2" :@ "f" :@ (method "pure" :@ "x") :@ "ys" =:= method "fmap" :@ ("f" :@ "x") :@ "ys"
  , Spec ''Applicative_KeepLeft $
      Law "Keep left" [ForAll ("u" :| ["v"])] $
        method "<*" :@ "u" :@ "v" =:= method "liftA2" :@ fn QConst :@ "u" :@ "v"
  , Spec ''Applicative_GeneralisedInterchange $
      Law "Generalised interchange" [ForAll ("p" :| ["q","f","g","u","v"]),
        Assuming (Lambda ("x" :| ["y"]) ("p" :@ ("q" :@ "x" :@ "y")))
                 (Lambda ("x" :| ["y"]) (("f" :@ "x") .:. ("g" :@ "y")))] $
        method "liftA2" :@ "p" :@ (method "liftA2" :@ "q" :@ "u" :@ "v") =:=
          (method "liftA2" :@ "f" :@ "u") .:. (method "liftA2" :@ "g" :@ "v")
  , Spec ''Applicative_ProjectPair $
      Law "Project after pairing" [ForAll ("x" :| ["y"]),
        Define "p" (method "liftA2" :@ fn QPair :@ "x" :@ "y")] $
          fn QPair :@ (fn QFst `mappedOver` Ref (LocalName "p")) :@ (fn QSnd `mappedOver` Ref (LocalName "p"))
            =:= fn QPair :@ "x" :@ "y"
  , Spec ''Applicative_PairProjections $
      Law "Pair after projection" [ForAll ("p" :| [])] $
        method "liftA2" :@ fn QPair :@ (fn QFst `mappedOver` "p") :@ (fn QSnd `mappedOver` "p") =:= "p"
  , Spec ''Applicative_DiscardUnit $
      Law "Discard after injection" [ForAll ("u" :| [])] $
        fn QConst :@ fn QUnit :@ (method "pure" :@ "u") =:= "u"
  , Spec ''Applicative_RebuildUnit $
      Law "Inject after discard" [ForAll ("u" :| [])] $
        method "pure" :@ (fn QConst :@ fn QUnit :@ "u") =:= "u"
  ]

type Alt_Associativity f = forall a. f a -> f a -> f a -> f a
type Alt_MappingPreservesChoice f = forall a b. (a -> b) -> f a -> f a -> f b
type Alt_AgreementWithAlternative f = forall a. (T.Alt f, T.Alternative f) => f a -> f a -> f a
type Alt_Invariant f = forall a. (T.Alt f, T.Inalt f) => f a -> f a -> f a
type Alt_Some f = forall a. T.Applicative f => f a -> f [a]
type Alt_Many f = forall a. T.Applicative f => f a -> f [a]
type Alt_RightDistributionWithApply t = forall a b. T.Apply t => t (a -> b) -> t (a -> b) -> t a -> t b
type Alt_LeftCatch t = forall a. T.Applicative t => a -> t a -> t a
type Alt_RightDistributionWithBind t = forall a b. T.Bind t => t a -> t a -> (a -> t b) -> t b
type Alt_RightDistributionWithMonad t = forall a b. T.Monad t => t a -> t a -> (a -> t b) -> t b

type Alt_ArgumentChoice t = forall a b. T.Apply t => t (a -> b) -> t a -> t a -> t b

lawsAlt :: Article
lawsAlt = Article Documented
  Editorial
  [ Spec ''Alt_Associativity $
      Law "Associativity" [ForAll ("a" :| ["b", "c"])] $
        method "<!>" :@ (method "<!>" :@ "a" :@ "b") :@ "c" =:=
          method "<!>" :@ "a" :@ (method "<!>" :@ "b" :@ "c")
  , Spec ''Alt_MappingPreservesChoice $
      Law "Mapping preserves choice" [ForAll ("f" :| ["a", "b"])] $
        "f" `mappedOver` method "<!>" :@ "a" :@ "b" =:=
          method "<!>" :@ ("f" `mappedOver` "a") :@ ("f" `mappedOver` "b")
  , Spec ''Alt_Some $
      Law "Some repetitions" [ForAll ("v" :| [])] $
        method "some" :@ "v" =:= at "f" Applicative "<*>" :@ (fn QCons `mappedOver` "v") :@ (method "many" :@ "v")
  , Spec ''Alt_Many $
      Law "Many repetitions" [ForAll ("v" :| [])] $
        method "many" :@ "v" =:= method "<!>" :@ (method "some" :@ "v") :@ (at "f" Applicative "pure" :@ fn QNil)
  , Spec ''Alt_RightDistributionWithApply $
      Law "Left distribution (Apply)" [ForAll ("a" :| ["b", "c"])] $
        at "t" Apply "<.>" :@ (method "<!>" :@ "a" :@ "b") :@ "c" =:=
          method "<!>" :@ (at "t" Apply "<.>" :@ "a" :@ "c") :@ (at "t" Apply "<.>" :@ "b" :@ "c")
  , Spec ''Alt_LeftCatch $
      Law "Left catch" [ForAll ("a" :| ["b"])] $
        method "<!>" :@ (at "t" Applicative "pure" :@ "a") :@ "b" =:= at "t" Applicative "pure" :@ "a"
  , Spec ''Alt_RightDistributionWithBind $
      Law "Right distribution with Bind" [ForAll ("m" :| ["n", "f"])] $
        at "t" Bind ">>-" :@ (method "<!>" :@ "m" :@ "n") :@ "f" =:=
          method "<!>" :@ (at "t" Bind ">>-" :@ "m" :@ "f") :@ (at "t" Bind ">>-" :@ "n" :@ "f")
  , Spec ''Alt_RightDistributionWithMonad $
      Law "Right distribution with Monad" [ForAll ("m" :| ["n", "f"])] $
        at "t" Monad ">>=" :@ (method "<!>" :@ "m" :@ "n") :@ "f" =:=
          method "<!>" :@ (at "t" Monad ">>=" :@ "m" :@ "f") :@ (at "t" Monad ">>=" :@ "n" :@ "f")
  , Spec ''Alt_ArgumentChoice $
      Law "Distribution over argument choice" [ForAll ("f" :| ["x","y"])] $
        at "t" Apply "<.>" :@ "f" :@ (method "<!>" :@ "x" :@ "y") =:=
          method "<!>" :@ (at "t" Apply "<.>" :@ "f" :@ "x") :@ (at "t" Apply "<.>" :@ "f" :@ "y")
  ]

type Plus_Invariant f = forall a. (T.Plus f, T.Inplus f) => f a
type Plus_LeftIdentity f = forall a. f a -> f a
type Plus_RightIdentity f = forall a. f a -> f a
type Plus_AgreementWithAlternative f = forall a. (T.Plus f, T.Alternative f) => f a

lawsPlus :: Article
lawsPlus = Article Documented
  Editorial
  [ Spec ''Plus_LeftIdentity $
      Law "Left identity" [ForAll ("m" :| [])] $
        method "<!>" :@ method "zero" :@ "m" =:= "m"
  , Spec ''Plus_RightIdentity $
      Law "Right identity" [ForAll ("m" :| [])] $
        method "<!>" :@ "m" :@ method "zero" =:= "m"
  ]

type Bind_Associativity m = forall a b c. m a -> (a -> m b) -> (b -> m c) -> m c
type Bind_Flattening m = forall a. m (m (m a)) -> m a
type Bind_AgreementWithApply m = forall a b. m (a -> b) -> m a -> m b
type Bind_AgreementWithJoin m = forall a b. m a -> (a -> m b) -> m b
type Bind_JoinFromBind m = forall a. m (m a) -> m a
type Bind_KleisliAssociativity m = forall a b c d. (a -> m b) -> (b -> m c) -> (c -> m d) -> a -> m d

lawsBind :: Article
lawsBind = Article Documented
  Editorial
  [ Spec ''Bind_Associativity $
      Law "Associativity" [ForAll ("m" :| ["f", "g"])] $
        method ">>-" :@ (method ">>-" :@ "m" :@ "f") :@ "g" =:=
          method ">>-" :@ "m" :@ lam "x" (method ">>-" :@ ("f" :@ "x") :@ "g")
  , Spec ''Bind_Flattening $
      Law "Flattening" [] $
        method "join" .:. method "join" =:= method "join" .:. method "fmap" :@ method "join"
  , Spec ''Bind_AgreementWithApply $
      Law "Agreement with Apply" [ForAll ("f" :| ["x"])] $
        "f" <.> "x" =:= method ">>-" :@ "f" :@ lam "g" (fn QMap :@ "g" :@ "x")
  , Spec ''Bind_AgreementWithJoin $
      Law "Agreement with join" [ForAll ("m" :| ["f"])] $
        method ">>-" :@ "m" :@ "f" =:= method "join" :@ (method "fmap" :@ "f" :@ "m")
  , Spec ''Bind_JoinFromBind $
      Law "Join from bind" [] $
        method "join" =:= lam "x" (method ">>-" :@ "x" :@ fnId)
  , Spec ''Bind_KleisliAssociativity $
      Law "Kleisli associativity" [ForAll ("f" :| ["g", "h"])] $
        fn QKleisli :@ (fn QKleisli :@ "f" :@ "g") :@ "h" =:=
          fn QKleisli :@ "f" :@ (fn QKleisli :@ "g" :@ "h")
  ]

type Monad_LeftIdentity m = forall a b. a -> (a -> m b) -> m b
type Monad_RightIdentity m = forall a. m a -> m a
type Monad_Associativity m = forall a b c. m a -> (a -> m b) -> (b -> m c) -> m c
type Monad_ApplicativeCoherence m = forall a b. m (a -> b) -> m a -> m b
type Monad_Injection m = forall a. a -> m a
type Monad_Sequencing m = forall a b. m a -> m b -> m b
type Monad_Mapping m = forall a b. (a -> b) -> m a -> m b
type Monad_SequencingFromApplicative m = forall a b. m a -> m b -> m b
type Monad_FlattenAfterMapping m = forall a b. m a -> (a -> m b) -> m b
type Monad_DiscardingAResult m = forall a b. m a -> m b -> m b

lawsMonad :: Article
lawsMonad = Article Documented
  FullPassage
  [ Spec ''Monad_LeftIdentity $
      Law "Left identity" [ForAll ("a" :| ["k"])] $
        method ">>=" :@ (method "return" :@ "a") :@ "k" =:= "k" :@ "a"
  , Spec ''Monad_RightIdentity $
      Law "Right identity" [ForAll ("m" :| [])] $
        method ">>=" :@ "m" :@ method "return" =:= "m"
  , Spec ''Monad_Associativity $
      Law "Associativity" [ForAll ("m" :| ["k", "h"])] $
        method ">>=" :@ "m" :@ lam "x" (method ">>=" :@ ("k" :@ "x") :@ "h") =:=
          method ">>=" :@ (method ">>=" :@ "m" :@ "k") :@ "h"
  , Spec ''Monad_ApplicativeCoherence $
      Law "Applicative coherence" [ForAll ("m1" :| ["m2"])] $
        method "<*>" :@ "m1" :@ "m2" =:= method ">>=" :@ "m1" :@ lam "x1"
          (method ">>=" :@ "m2" :@ lam "x2" (method "return" :@ ("x1" :@ "x2")))
  , Spec ''Monad_Injection $
      Law "Injection" [] $
        method "pure" =:= method "return"
  , Spec ''Monad_Sequencing $
      Law "Sequencing" [] $
        method ">>" =:= method "*>"
  , Spec ''Monad_Mapping $
      Law "Mapping" [ForAll ("f" :| ["xs"])] $
        method "fmap" :@ "f" :@ "xs" =:= method ">>=" :@ "xs" :@ (method "return" .:. "f")
  , Spec ''Monad_SequencingFromApplicative $
      Law "Sequencing from Applicative" [] $
        method "*>" =:= method ">>"
  , Spec ''Monad_FlattenAfterMapping $
      Law "Flatten after mapping" [] $
        method ">>=" =:= Lambda ("x" :| ["f"]) (fn QJoin :@ (method "fmap" :@ "f" :@ "x"))
  , Spec ''Monad_DiscardingAResult $
      Law "Discarding a result" [ForAll ("as" :| ["bs"])] $
        method ">>" :@ "as" :@ "bs" =:= method ">>=" :@ "as" :@ (fn QConst :@ "bs")
  ]

type Alternative_Associativity f = forall a. f a -> f a -> f a -> f a
type Alternative_LeftIdentity f = forall a. f a -> f a
type Alternative_RightIdentity f = forall a. f a -> f a
type Alternative_RepetitionLeastSolutionsSome f = forall a. f a -> f [a]
type Alternative_RepetitionLeastSolutionsMany f = forall a. f a -> f [a]

lawsAlternative :: Article
lawsAlternative = Article Documented
  Editorial
  [ Spec ''Alternative_Associativity $
      Law "Associativity" [ForAll ("x" :| ["y", "z"])] $
        method "<|>" :@ (method "<|>" :@ "x" :@ "y") :@ "z" =:=
          method "<|>" :@ "x" :@ (method "<|>" :@ "y" :@ "z")
  , Spec ''Alternative_LeftIdentity $
      Law "Left identity" [ForAll ("a" :| [])] $
        method "<|>" :@ method "empty" :@ "a" =:= "a"
  , Spec ''Alternative_RightIdentity $
      Law "Right identity" [ForAll ("a" :| [])] $
        method "<|>" :@ "a" :@ method "empty" =:= "a"
  , Spec ''Alternative_RepetitionLeastSolutionsSome $
      Law "Repetition (least solutions) · some" [ForAll ("v" :| [])] $
        method "some" :@ "v" =:= method "<*>" :@ (fn QCons `mappedOver` "v") :@ (method "many" :@ "v")
  , Spec ''Alternative_RepetitionLeastSolutionsMany $
      Law "Repetition (least solutions) · many" [ForAll ("v" :| [])] $
        method "many" :@ "v" =:= method "<|>" :@ (method "some" :@ "v") :@ (method "pure" :@ fn QNil)
  ]

type MonadPlus_LeftZero m = forall a b. (a -> m b) -> m b
type MonadPlus_RightZeroDocumentedExpectation m = forall a b. m a -> m b
type MonadPlus_MonoidIdentity m = forall a. m a -> m a
type MonadPlus_Associativity m = forall a. m a -> m a -> m a -> m a
type MonadPlus_Empty m = forall a. m a
type MonadPlus_Choice m = forall a. m a -> m a -> m a

lawsMonadPlus :: Article
lawsMonadPlus = Article Documented
  Editorial
  [ Spec ''MonadPlus_LeftZero $
      Law "Left zero" [ForAll ("f" :| [])] $
        method ">>=" :@ method "mzero" :@ "f" =:= method "mzero"
  , Spec ''MonadPlus_RightZeroDocumentedExpectation $
      Law "Right zero (documented expectation)" [ForAll ("v" :| [])] $
        method ">>" :@ "v" :@ method "mzero" =:= method "mzero"
  , Spec ''MonadPlus_MonoidIdentity $
      Law "Monoid identity" [ForAll ("m" :| [])] $
        Conclusion (method "mplus" :@ method "mzero" :@ "m") "m" [method "mplus" :@ "m" :@ method "mzero"]
  , Spec ''MonadPlus_Associativity $
      Law "Associativity" [ForAll ("x" :| ["y", "z"])] $
        method "mplus" :@ (method "mplus" :@ "x" :@ "y") :@ "z" =:=
          method "mplus" :@ "x" :@ (method "mplus" :@ "y" :@ "z")
  , Spec ''MonadPlus_Empty $
      Law "Empty" [] $
        method "mzero" =:= method "empty"
  , Spec ''MonadPlus_Choice $
      Law "Choice" [] $
        method "mplus" =:= method "<|>"
  ]

type MonadFail_LeftZero m = forall a b. String -> (a -> m b) -> m b
type MonadFail_FailureAsZero m = forall a. T.MonadPlus m => String -> m a

lawsMonadFail :: Article
lawsMonadFail = Article Documented
  Editorial
  [ Spec ''MonadFail_LeftZero $
      Law "Left zero" [ForAll ("s" :| ["f"])] $
        method ">>=" :@ (method "fail" :@ "s") :@ "f" =:= method "fail" :@ "s"
  , Spec ''MonadFail_FailureAsZero $
      Law "Failure as zero" [] $
        method "fail" =:= lam Wildcard (at "m" MonadPlus "mzero")
  ]

type MonadFix_Purity m = forall a. (a -> a) -> m a
type MonadFix_LeftShrinking m = forall a b. m b -> (a -> b -> m a) -> m a
type MonadFix_SlidingStrictH m = forall a b. (a -> b) -> (b -> m a) -> m b
type MonadFix_Nesting m = forall a. (a -> a -> m a) -> m a

lawsMonadFix :: Article
lawsMonadFix = Article Documented
  Editorial
  [ Spec ''MonadFix_Purity $
      Law "Purity" [ForAll ("h" :| [])] $
        method "mfix" :@ (method "return" .:. "h") =:= method "return" :@ (fn QFix :@ "h")
  , Spec ''MonadFix_LeftShrinking $
      Law "Left shrinking" [ForAll ("a" :| ["f"])] $
        method "mfix" :@ lam "x" (method ">>=" :@ "a" :@ lam "y" ("f" :@ "x" :@ "y")) =:=
          method ">>=" :@ "a" :@ lam "y" (method "mfix" :@ lam "x" ("f" :@ "x" :@ "y"))
  , Spec ''MonadFix_SlidingStrictH $
      Law "Sliding (strict h)" [ForAll ("h" :| ["f"]), Strict "h"] $
        method "mfix" :@ (fn QLiftM :@ "h" .:. "f") =:=
          fn QLiftM :@ "h" :@ (method "mfix" :@ ("f" .:. "h"))
  , Spec ''MonadFix_Nesting $
      Law "Nesting" [ForAll ("f" :| [])] $
        method "mfix" :@ lam "x" (method "mfix" :@ lam "y" ("f" :@ "x" :@ "y")) =:=
          method "mfix" :@ lam "x" ("f" :@ "x" :@ "x")
  ]

type MonadZip_Naturality m = forall a b c d. (a -> c) -> (b -> d) -> m a -> m b -> m (c,d)
type MonadZip_InformationPreservation m = forall a b. m a -> m b -> (m a,m b)
type MonadZip_Pairing m = forall a b. m a -> m b -> m (a,b)
type MonadZip_Combination m = forall a b c. (a -> b -> c) -> m a -> m b -> m c
type MonadZip_Projections m = forall a b. m (a,b) -> (m a,m b)

type MonadZip_ApplyPair m = forall a b. T.Apply m => m a -> m b -> m (a,b)

lawsMonadZip :: Article
lawsMonadZip = Article Documented
  (ForLaw "Naturality")
  [ Spec ''MonadZip_Naturality $
      Law "Naturality" [ForAll ("f" :| ["g", "ma", "mb"])] $
        fn QLiftM :@ (fn QBoth :@ "f" :@ "g") :@ (method "mzip" :@ "ma" :@ "mb") =:=
          method "mzip" :@ (fn QLiftM :@ "f" :@ "ma") :@ (fn QLiftM :@ "g" :@ "mb")
  , Spec ''MonadZip_InformationPreservation $
      Law "Information preservation" [ForAll ("ma" :| ["mb"]), Assuming (fn QLiftM :@ (fn QConst :@ fn QUnit) :@ "ma") (fn QLiftM :@ (fn QConst :@ fn QUnit) :@ "mb")] $
        method "munzip" :@ (method "mzip" :@ "ma" :@ "mb") =:= fn QPair :@ "ma" :@ "mb"
  , Spec ''MonadZip_Pairing $
      Law "Pairing" [] $
        method "mzip" =:= method "mzipWith" :@ fn QPair
  , Spec ''MonadZip_Combination $
      Law "Combination" [ForAll ("f" :| ["x", "y"])] $
        method "mzipWith" :@ "f" :@ "x" :@ "y" =:= (fn QUncurry :@ "f" `mappedOver` (method "mzip" :@ "x" :@ "y"))
  , Spec ''MonadZip_Projections $
      Law "Projections" [ForAll ("p" :| [])] $
        method "munzip" :@ "p" =:= fn QPair :@ (fn QFst `mappedOver` "p") :@ (fn QSnd `mappedOver` "p")
  , Spec ''MonadZip_ApplyPair $
      Law "Agreement with Apply pairing" [ForAll ("x" :| ["y"])] $
        method "mzip" :@ "x" :@ "y" =:= at "m" Apply "liftF2" :@ fn QPair :@ "x" :@ "y"
  ]

type Semigroup_Header a = a -> a -> a -> a
type Semigroup_Associativity a = a -> a -> a -> a
type Semigroup_Singleton a = a -> a
type Semigroup_Multiplication a = NonEmpty (NonEmpty a) -> a
type Semigroup_OneRepetition a = Integer -> a -> a
type Semigroup_Repetition a = Integer -> a -> a

lawsSemigroup :: Article
lawsSemigroup = Article Documented
  Editorial
  [ Spec ''Semigroup_Header $
      Law "Associativity in the module header" [ForAll ("a" :| ["b","c"])] $
        method "<>" :@ (method "<>" :@ "a" :@ "b") :@ "c" =:=
          method "<>" :@ "a" :@ (method "<>" :@ "b" :@ "c")
  , Spec ''Semigroup_Associativity $
      Law "Associativity" [ForAll ("x" :| ["y", "z"])] $
        method "<>" :@ "x" :@ (method "<>" :@ "y" :@ "z") =:= method "<>" :@ (method "<>" :@ "x" :@ "y") :@ "z"
  , Spec ''Semigroup_Singleton $
      Law "Singleton" [ForAll ("x" :| [])] $
        method "sconcat" :@ (at (Fixed ''NonEmpty) Applicative "pure" :@ "x") =:= "x"
  , Spec ''Semigroup_Multiplication $
      Law "Multiplication" [ForAll ("xss" :| [])] $
        method "sconcat" :@ (fn QJoin :@ "xss") =:= method "sconcat" :@ (at (Fixed ''NonEmpty) Functor "fmap" :@ method "sconcat" :@ "xss")
  , Spec ''Semigroup_OneRepetition $
      Law "One repetition" [ForAll ("n" :| ["x"]), Assuming "n" (Natural 1)] $
        method "stimes" :@ "n" :@ "x" =:= "x"
  , Spec ''Semigroup_Repetition $
      Law "Positive repetition" [ForAll ("n" :| ["x"]), Assuming (fn QGreater :@ "n" :@ Natural 0) (fn QTrue)] $
        method "stimes" :@ (fn QPlus :@ "n" :@ Natural 1) :@ "x" =:=
          method "<>" :@ "x" :@ (method "stimes" :@ "n" :@ "x")
  ]

type Monoid_Header a = a -> a
type Monoid_LeftIdentity a = a -> a
type Monoid_RightIdentity a = a -> a
type Monoid_Concatenation a = [a] -> a
type Monoid_Singleton a = a -> a
type Monoid_Multiplication a = [[a]] -> a
type Monoid_Append a = a -> a -> a
type Monoid_NonEmptyConcatenation a = NonEmpty a -> a
type Monoid_IdentityOfMappend a = a -> a
type Monoid_AssociativityOfMappend a = a -> a -> a -> a

lawsMonoid :: Article
lawsMonoid = Article Documented
  Editorial
  [ Spec ''Monoid_Header $
      Law "Neutral element" [ForAll ("a" :| [])] $
        Conclusion (method "<>" :@ "a" :@ method "mempty") (method "<>" :@ method "mempty" :@ "a") ["a"]
  , Spec ''Monoid_LeftIdentity $
      Law "Left identity" [ForAll ("x" :| [])] $
        method "<>" :@ method "mempty" :@ "x" =:= "x"
  , Spec ''Monoid_RightIdentity $
      Law "Right identity" [ForAll ("x" :| [])] $
        method "<>" :@ "x" :@ method "mempty" =:= "x"
  , Spec ''Monoid_Concatenation $
      Law "Concatenation" [] $
        method "mconcat" =:= at (Fixed ''[]) Foldable "foldr" :@ method "<>" :@ method "mempty"
  , Spec ''Monoid_Singleton $
      Law "Singleton" [ForAll ("x" :| [])] $
        method "mconcat" :@ (at (Fixed ''[]) Applicative "pure" :@ "x") =:= "x"
  , Spec ''Monoid_Multiplication $
      Law "Multiplication" [ForAll ("xss" :| [])] $
        method "mconcat" :@ (fn QJoin :@ "xss") =:= method "mconcat" :@ (at (Fixed ''[]) Functor "fmap" :@ method "mconcat" :@ "xss")
  , Spec ''Monoid_Append $
      Law "Append" [] $
        method "mappend" =:= method "<>"
  , Spec ''Monoid_NonEmptyConcatenation $
      Law "Non-empty concatenation" [ForAll ("xs" :| [])] $
        method "mconcat" :@ (at (Fixed ''NonEmpty) Foldable "toList" :@ "xs") =:= method "sconcat" :@ "xs"
  , Spec ''Monoid_IdentityOfMappend $
      Law "Identity of mappend" [ForAll ("x" :| [])] $
        Conclusion (method "mappend" :@ method "mempty" :@ "x") "x" [method "mappend" :@ "x" :@ method "mempty"]
  , Spec ''Monoid_AssociativityOfMappend $
      Law "Associativity of mappend" [ForAll ("x" :| ["y", "z"])] $
        method "mappend" :@ (method "mappend" :@ "x" :@ "y") :@ "z" =:=
          method "mappend" :@ "x" :@ (method "mappend" :@ "y" :@ "z")
  ]

type Foldable_RightFold t = forall a b. (a -> b -> b) -> b -> t a -> b
type Foldable_LeftFold t = forall a b. (b -> a -> b) -> b -> t a -> b
type Foldable_Consistency t = forall a. T.Monoid a => t a -> a
type Foldable_ListOrder t = forall a. t a -> [a]
type Foldable_Mapping t = forall a b m. (T.Functor t, T.Monoid m) => (b -> m) -> (a -> b) -> t a -> m
type Foldable_Length t = forall a. t a -> Int
type Foldable_Sum t = forall a. Num a => t a -> a
type Foldable_Product t = forall a. Num a => t a -> a
type Foldable_Maximum t = forall a. Ord a => t a -> Maybe a
type Foldable_Minimum t = forall a. Ord a => t a -> Maybe a
type Foldable_FoldAfterMap t = forall a m. (T.Functor t, T.Monoid m) => (a -> m) -> t a -> m
type Foldable_Emptiness t = forall a. t a -> Bool
type Foldable_Membership t = forall a. Eq a => a -> t a -> Bool
type Foldable_StrictRight t = forall a b. (a -> b -> b) -> b -> t a -> b
type Foldable_SumByLeftFold t = forall a. Num a => t a -> a
type Foldable_ProductByLeftFold t = forall a. Num a => t a -> a
type Foldable_RightFoldViaList t = forall a b. (a -> b -> b) -> b -> t a -> b
type Foldable_LeftFoldViaList t = forall a b. (b -> a -> b) -> b -> t a -> b
type Foldable_StrictLeftFoldViaList t = forall a b. (b -> a -> b) -> b -> t a -> b
type Foldable_NonemptyLeftFoldViaList t = forall a. (a -> a -> a) -> t a -> a
type Foldable_MaximumByRightFold t = forall a. Ord a => t a -> a
type Foldable_MinimumByRightFold t = forall a. Ord a => t a -> a

lawsFoldable :: Article
lawsFoldable = Article Documented
  Editorial
  [ Spec ''Foldable_RightFold $
      Law "Right fold" [ForAll ("f" :| ["z", "t"])] $
        method "foldr" :@ "f" :@ "z" :@ "t" =:=
          fn QAppEndo :@ (method "foldMap" :@ (fn QEndo .:. "f") :@ "t") :@ "z"
  , Spec ''Foldable_LeftFold $
      Law "Left fold" [ForAll ("f" :| ["z", "t"])] $
        method "foldl" :@ "f" :@ "z" :@ "t" =:=
          fn QAppEndo :@ (fn QGetDual :@ (method "foldMap" :@ (fn QDual .:. fn QEndo .:. fn QFlip :@ "f") :@ "t")) :@ "z"
  , Spec ''Foldable_Consistency $
      Law "Consistency" [] $
        method "fold" =:= method "foldMap" :@ fnId
  , Spec ''Foldable_ListOrder $
      Law "List order" [] $
        method "toList" =:= method "foldr" :@ fn QCons :@ fn QNil
  , Spec ''Foldable_Mapping $
      Law "Mapping" [ForAll ("f" :| ["g"])] $
        method "foldMap" :@ "f" .:. at "t" Functor "fmap" :@ "g" =:= method "foldMap" :@ ("f" .:. "g")
  , Spec ''Foldable_Length $
      Law "Length" [] $
        method "length" =:= fn QGetSum .:. method "foldMap" :@ (fn QSum .:. fn QConst :@ Natural 1)
  , Spec ''Foldable_Sum $
      Law "Sum" [] $
        method "sum" =:= fn QGetSum .:. method "foldMap'" :@ fn QSum
  , Spec ''Foldable_Product $
      Law "Product" [] $
        method "product" =:= fn QGetProduct .:. method "foldMap'" :@ fn QProduct
  , Spec ''Foldable_Maximum $
      Law "Maximum on nonempty inputs" [ForAll ("t" :| []), Assuming (method "null" :@ "t") (fn QFalse)] $
        Conclusion (fn QJust :@ (method "maximum" :@ "t"))
          (at (Fixed ''Maybe) Functor "fmap" :@ fn QGetMax :@ (method "foldMap'" :@ (fn QJust .:. fn QMax) :@ "t")) []
  , Spec ''Foldable_Minimum $
      Law "Minimum on nonempty inputs" [ForAll ("t" :| []), Assuming (method "null" :@ "t") (fn QFalse)] $
        Conclusion (fn QJust :@ (method "minimum" :@ "t"))
          (at (Fixed ''Maybe) Functor "fmap" :@ fn QGetMin :@ (method "foldMap'" :@ (fn QJust .:. fn QMin) :@ "t")) []
  , Spec ''Foldable_FoldAfterMap $
      Law "Folding after mapping" [ForAll ("f" :| [])] $
        method "foldMap" :@ "f" =:= method "fold" .:. at "t" Functor "fmap" :@ "f"
  , Spec ''Foldable_Emptiness $
      Law "Emptiness" [] $
        method "null" =:= method "foldr" :@ (fn QConst :@ (fn QConst :@ fn QFalse)) :@ fn QTrue
  , Spec ''Foldable_Membership $
      Law "Membership" [ForAll ("x" :| [])] $
        method "elem" :@ "x" =:= method "foldr" :@ (fn QOr .:. fn QEq :@ "x") :@ fn QFalse
  , Spec ''Foldable_StrictRight $
      Law "Strict right fold" [ForAll ("f" :| ["z"])] $
        method "foldr'" :@ "f" :@ "z" =:= at (Fixed ''[]) Foldable "foldr'" :@ "f" :@ "z" .:. method "toList"
  , Spec ''Foldable_SumByLeftFold $
      Law "Sum by left fold" [] $
        method "sum" =:= method "foldl'" :@ fn QPlus :@ Natural 0
  , Spec ''Foldable_ProductByLeftFold $
      Law "Product by left fold" [] $
        method "product" =:= method "foldl'" :@ fn QTimes :@ Natural 1
  , Spec ''Foldable_RightFoldViaList $
      Law "Right fold via list" [ForAll ("f" :| ["z"])] $
        method "foldr" :@ "f" :@ "z" =:= at (Fixed ''[]) Foldable "foldr" :@ "f" :@ "z" .:. method "toList"
  , Spec ''Foldable_LeftFoldViaList $
      Law "Left fold via list" [ForAll ("f" :| ["z"])] $
        method "foldl" :@ "f" :@ "z" =:= at (Fixed ''[]) Foldable "foldl" :@ "f" :@ "z" .:. method "toList"
  , Spec ''Foldable_StrictLeftFoldViaList $
      Law "Strict left fold via list" [ForAll ("f" :| ["z"])] $
        method "foldl'" :@ "f" :@ "z" =:= at (Fixed ''[]) Foldable "foldl'" :@ "f" :@ "z" .:. method "toList"
  , Spec ''Foldable_NonemptyLeftFoldViaList $
      Law "Nonempty left fold via list" [ForAll ("f" :| [])] $
        method "foldl1" :@ "f" =:= at (Fixed ''[]) Foldable "foldl1" :@ "f" .:. method "toList"
  , Spec ''Foldable_MaximumByRightFold $
      Law "Maximum by right fold" [] $
        method "maximum" =:= method "foldr1" :@ fn QMaxOf
  , Spec ''Foldable_MinimumByRightFold $
      Law "Minimum by right fold" [] $
        method "minimum" =:= method "foldr1" :@ fn QMinOf
  ]

type Foldable1_ConsistencyForMonoids t = forall a b. T.Monoid b => (a -> b) -> t a -> b
type Foldable1_Reduction t = forall a. T.Semigroup a => t a -> a
type Foldable1_Order t = forall a b. T.Semigroup b => (a -> b) -> t a -> b
type Foldable1_NonEmptyOrder t = forall a. t a -> [a]
type Foldable1_Max t = forall a. Ord a => t a -> a
type Foldable1_Min t = forall a. Ord a => t a -> a
type Foldable1_Head t = forall a. t a -> a
type Foldable1_Last t = forall a. t a -> a
type Foldable1_Left t = forall a b. (a -> b) -> (b -> a -> b) -> t a -> b
type Foldable1_StrictLeft t = forall a b. (a -> b) -> (b -> a -> b) -> t a -> b
type Foldable1_Right t = forall a b. (a -> b) -> (a -> b -> b) -> t a -> b
type Foldable1_StrictRight t = forall a b. (a -> b) -> (a -> b -> b) -> t a -> b
type Foldable1_StrictMap t = forall a b. T.Semigroup b => (a -> b) -> t a -> b

lawsFoldable1 :: Article
lawsFoldable1 = Article Descriptive
  Editorial
  [ Spec ''Foldable1_ConsistencyForMonoids $
      Law "Consistency for monoids" [ForAll ("f" :| ["t"])] $
        method "foldMap1" :@ "f" :@ "t" =:= method "foldMap" :@ "f" :@ "t"
  , Spec ''Foldable1_Reduction $
      Law "Reduction" [ForAll ("t" :| [])] $
        method "fold1" :@ "t" =:= method "foldMap1" :@ fnId :@ "t"
  , Spec ''Foldable1_Order $
      Law "Order" [ForAll ("f" :| ["t"])] $
        method "foldMap1" :@ "f" :@ "t" =:=
          at "b" Semigroup "sconcat" :@ (at (Fixed ''NonEmpty) Functor "fmap" :@ "f" :@ (method "toNonEmpty" :@ "t"))
  , Spec ''Foldable1_NonEmptyOrder $
      Law "Non-empty order" [] $
        at (Fixed ''NonEmpty) Foldable "toList" .:. method "toNonEmpty" =:= method "toList"
  , Spec ''Foldable1_Max $
      Law "Maximum" [] $
        method "maximum" =:= method "foldr1" :@ fn QMaxOf
  , Spec ''Foldable1_Min $
      Law "Minimum" [] $
        method "minimum" =:= method "foldr1" :@ fn QMinOf
  , Spec ''Foldable1_Head $
      Law "Head" [] $
        method "head" =:= method "foldr1" :@ fn QConst
  , Spec ''Foldable1_Last $
      Law "Last" [] $
        method "last" =:= method "foldl1" :@ (fn QFlip :@ fn QConst)
  , Spec ''Foldable1_Left $
      Law "Left reduction" [ForAll ("f" :| ["g"])] $
        method "foldlMap1" :@ "f" :@ "g" =:=
          at (Fixed ''NonEmpty) Foldable1 "foldlMap1" :@ "f" :@ "g" .:. method "toNonEmpty"
  , Spec ''Foldable1_StrictLeft $
      Law "Strict left reduction" [ForAll ("f" :| ["z"])] $
        method "foldlMap1'" :@ "f" :@ "z" =:=
          at (Fixed ''NonEmpty) Foldable1 "foldlMap1'" :@ "f" :@ "z" .:. method "toNonEmpty"
  , Spec ''Foldable1_Right $
      Law "Right reduction" [ForAll ("f" :| ["g"])] $
        method "foldrMap1" :@ "f" :@ "g" =:=
          at (Fixed ''NonEmpty) Foldable1 "foldrMap1" :@ "f" :@ "g" .:. method "toNonEmpty"
  , Spec ''Foldable1_StrictRight $
      Law "Strict right reduction" [ForAll ("f" :| ["g"])] $
        method "foldrMap1'" :@ "f" :@ "g" =:=
          at (Fixed ''NonEmpty) Foldable1 "foldrMap1'" :@ "f" :@ "g" .:. method "toNonEmpty"
  , Spec ''Foldable1_StrictMap $
      Law "Strict mapping" [ForAll ("f" :| [])] $
        method "foldMap1'" :@ "f" =:= method "foldlMap1'" :@ "f" :@ lam "z" (at "b" Semigroup "<>" :@ "z" .:. "f")
  ]

type Traversable_Identity t = forall a. t a -> Identity (t a)
type Traversable_Composition t = forall a b c f g. (T.Applicative f, T.Applicative g) => (b -> g c) -> (a -> f b) -> t a -> Compose f g (t c)
type Traversable_Naturality t = forall a b f g. (T.Applicative f, T.Applicative g) => (forall x. f x -> g x) -> (a -> f b) -> t a -> g (t b)
type Traversable_CoherenceFmap t = forall a b. (a -> b) -> t a -> t b
type Traversable_CoherenceFoldMap t = forall a b. T.Monoid b => (a -> b) -> t a -> b
type Traversable_Sequencing t = forall a f. T.Applicative f => t (f a) -> f (t a)
type Traversable_TraversalFromSequencing t = forall a b f. T.Applicative f => (a -> f b) -> t a -> f (t b)
type Traversable_MonadicTraversal t = forall a b m. T.Monad m => (a -> m b) -> t a -> m (t b)
type Traversable_MonadicSequencing t = forall a m. T.Monad m => t (m a) -> m (t a)
type Traversable_SequenceIdentity t = forall a. t a -> Identity (t a)
type Traversable_SequenceComposition t = forall a f g. (T.Applicative f, T.Applicative g) => t (f (g a)) -> Compose f g (t a)
type Traversable_SequenceNaturality t = forall a f g. (T.Applicative f, T.Applicative g) => (forall x. f x -> g x) -> t (f a) -> g (t a)
type Traversable_Empty t = forall a f. T.Applicative f => t a -> (a -> f a) -> f (t a)
type Traversable_ListCount t = forall a b. (a -> [b]) -> t a -> Int
type Traversable_ConstEmpty t = forall a m. T.Monoid m => t a -> (a -> Const m ()) -> Const m (t ())
type Traversable_Purity t = forall a f. T.Applicative f => t a -> f (t a)

lawsTraversable :: Article
lawsTraversable = Article Documented
  (ForLaw "Naturality")
  [ Spec ''Traversable_Identity $
      Law "Identity" [] $ method "traverse" :@ fn QIdentity =:= fn QIdentity
  , Spec ''Traversable_Composition $
      Law "Composition" [ForAll ("g" :| ["f"])] $
        method "traverse" :@ (fn QCompose .:. at "f" Functor "fmap" :@ "g" .:. "f") =:=
          fn QCompose .:. at "f" Functor "fmap" :@ (method "traverse" :@ "g") .:. method "traverse" :@ "f"
  , Spec ''Traversable_Naturality $
      Law "Naturality" [ForAll ("t" :| ["f"]), Transformation ApplicativeTransformation "t"] $
        "t" .:. method "traverse" :@ "f" =:= method "traverse" :@ ("t" .:. "f")
  , Spec ''Traversable_CoherenceFmap $
      Law "Coherence · fmap" [] $ method "fmap" =:= fn QFmapDefault
  , Spec ''Traversable_CoherenceFoldMap $
      Law "Coherence · foldMap" [] $ method "foldMap" =:= fn QFoldMapDefault
  , Spec ''Traversable_Sequencing $
      Law "Sequencing" [] $
        method "sequenceA" =:= method "traverse" :@ fnId
  , Spec ''Traversable_TraversalFromSequencing $
      Law "Traversal from sequencing" [ForAll ("f" :| [])] $
        method "traverse" :@ "f" =:= method "sequenceA" .:. method "fmap" :@ "f"
  , Spec ''Traversable_MonadicTraversal $
      Law "Monadic traversal" [] $
        method "mapM" =:= method "traverse"
  , Spec ''Traversable_MonadicSequencing $
      Law "Monadic sequencing" [] $
        method "sequence" =:= method "sequenceA"
  , Spec ''Traversable_SequenceIdentity $
      Law "Sequence identity" [] $
        method "sequenceA" .:. method "fmap" :@ fn QIdentity =:= fn QIdentity
  , Spec ''Traversable_SequenceComposition $
      Law "Sequence composition" [] $
        method "sequenceA" .:. method "fmap" :@ fn QCompose =:=
          fn QCompose .:. at "f" Functor "fmap" :@ method "sequenceA" .:. method "sequenceA"
  , Spec ''Traversable_SequenceNaturality $
      Law "Sequence naturality" [ForAll ("t" :| []), Transformation ApplicativeTransformation "t"] $
        "t" .:. method "sequenceA" =:= method "sequenceA" .:. method "fmap" :@ "t"
  , Spec ''Traversable_Empty $
      Law "Empty input" [ForAll ("ts" :| ["g"]), Assuming (method "null" :@ "ts") (fn QTrue)] $
        method "traverse" :@ "g" :@ "ts" =:= at "f" Applicative "pure" :@ "ts"
  , Spec ''Traversable_ListCount $
      Law "List multiplicity" [ForAll ("g" :| ["ts"])] $
        at (Fixed ''[]) Foldable "length" :@ (method "mapM" :@ "g" :@ "ts") =:=
          method "product" :@ (method "fmap" :@ (at (Fixed ''[]) Foldable "length" .:. "g") :@ "ts")
  , Spec ''Traversable_ConstEmpty $
      Law "Empty constant traversal" [ForAll ("ts" :| ["g"]), Assuming (method "null" :@ "ts") (fn QTrue)] $
        method "traverse" :@ "g" :@ "ts" =:= fn QConstCon :@ at "m" Monoid "mempty"
  , Spec ''Traversable_Purity $
      Law "Purity" [] $
        method "traverse" :@ at "f" Applicative "pure" =:= at "f" Applicative "pure"
  ]

type Traversable1_Identity t = forall a. t a -> Identity (t a)
type Traversable1_NaturalityForApplyTransformations t = forall a b f g. (T.Apply f, T.Apply g) => (forall x. f x -> g x) -> (a -> f b) -> t a -> g (t b)
type Traversable1_AgreementForCompatibleEffects t = forall a b f. (T.Apply f, T.Applicative f) => (a -> f b) -> t a -> f (t b)
type Traversable1_Composition t = forall a b c f g. (T.Apply f, T.Apply g) => (b -> g c) -> (a -> f b) -> t a -> Compose f g (t c)
type Traversable1_Sequencing t = forall a f. T.Apply f => t (f a) -> f (t a)
type Traversable1_TraversalFromSequencing t = forall a b f. T.Apply f => (a -> f b) -> t a -> f (t b)

lawsTraversable1 :: Article
lawsTraversable1 = Article Unspecified
  Editorial
  [ Spec ''Traversable1_Identity $
      Law "Identity" [] $ method "traverse1" :@ fn QIdentity =:= fn QIdentity
  , Spec ''Traversable1_NaturalityForApplyTransformations $
      Law "Naturality for Apply transformations" [ForAll ("t" :| ["f"]), Transformation ApplyTransformation "t"] $
        "t" .:. method "traverse1" :@ "f" =:= method "traverse1" :@ ("t" .:. "f")
  , Spec ''Traversable1_AgreementForCompatibleEffects $
      Law "Agreement for compatible effects" [ForAll ("f" :| ["t"])] $
        method "traverse1" :@ "f" :@ "t" =:= method "traverse" :@ "f" :@ "t"
  , Spec ''Traversable1_Composition $
      Law "Composition" [ForAll ("g" :| ["f"])] $
        method "traverse1" :@ (fn QCompose .:. at "f" Functor "fmap" :@ "g" .:. "f") =:=
          fn QCompose .:. at "f" Functor "fmap" :@ (method "traverse1" :@ "g") .:. method "traverse1" :@ "f"
  , Spec ''Traversable1_Sequencing $
      Law "Sequencing" [] $
        method "sequence1" =:= method "traverse1" :@ fnId
  , Spec ''Traversable1_TraversalFromSequencing $
      Law "Traversal from sequencing" [ForAll ("f" :| [])] $
        method "traverse1" :@ "f" =:= method "sequence1" .:. method "fmap" :@ "f"
  ]

type Bifunctor_Identity p = forall a b. p a b -> p a b
type Bifunctor_Composition p = forall a b c d e f. (b -> c) -> (a -> b) -> (e -> f) -> (d -> e) -> p a d -> p c f
type Bifunctor_SuperclassCoherence p = forall a b c. (a -> b) -> p c a -> p c b
type Bifunctor_BothArguments p = forall a b c d. (a -> b) -> (c -> d) -> p a c -> p b d
type Bifunctor_FirstViaBimap p = forall a b c. (a -> b) -> p a c -> p b c
type Bifunctor_FirstIdentity p = forall a b. p a b -> p a b
type Bifunctor_SecondViaBimap p = forall a b c. (a -> b) -> p c a -> p c b
type Bifunctor_SecondIdentity p = forall a b. p a b -> p a b
type Bifunctor_FirstComposition p = forall a b c d. (b -> c) -> (a -> b) -> p a d -> p c d
type Bifunctor_SecondComposition p = forall a b c d. (b -> c) -> (a -> b) -> p d a -> p d c

lawsBifunctor :: Article
lawsBifunctor = Article Documented
  Editorial
  [ Spec ''Bifunctor_Identity $
      Law "Identity" [] $ method "bimap" :@ fnId :@ fnId =:= fnId
  , Spec ''Bifunctor_Composition $
      Law "Composition" [ForAll ("f" :| ["g", "h", "i"])] $
        method "bimap" :@ ("f" .:. "g") :@ ("h" .:. "i") =:=
          method "bimap" :@ "f" :@ "h" .:. method "bimap" :@ "g" :@ "i"
  , Spec ''Bifunctor_SuperclassCoherence $
      Law "Superclass coherence" [] $ method "second" =:= at ("p" :$ "c") Functor "fmap"
  , Spec ''Bifunctor_BothArguments $
      Law "Both arguments" [ForAll ("f" :| ["g"])] $
        method "bimap" :@ "f" :@ "g" =:= method "first" :@ "f" .:. method "second" :@ "g"
  , Spec ''Bifunctor_FirstViaBimap $
      Law "first via bimap" [ForAll ("f" :| [])] $
        method "first" :@ "f" =:= method "bimap" :@ "f" :@ fnId
  , Spec ''Bifunctor_FirstIdentity $
      Law "first identity" [] $
        method "first" :@ fnId =:= fnId
  , Spec ''Bifunctor_SecondViaBimap $
      Law "second via bimap" [] $
        method "second" =:= method "bimap" :@ fnId
  , Spec ''Bifunctor_SecondIdentity $
      Law "second identity" [] $
        method "second" :@ fnId =:= fnId
  , Spec ''Bifunctor_FirstComposition $
      Law "First composition" [ForAll ("f" :| ["g"])] $
        method "first" :@ ("f" .:. "g") =:= method "first" :@ "f" .:. method "first" :@ "g"
  , Spec ''Bifunctor_SecondComposition $
      Law "Second composition" [ForAll ("f" :| ["g"])] $
        method "second" :@ ("f" .:. "g") =:= method "second" :@ "f" .:. method "second" :@ "g"
  ]

type Bifoldable_Reduction p = forall m. T.Monoid m => p m m -> m
type Bifoldable_RightFold p = forall a b m. T.Monoid m => (a -> m) -> (b -> m) -> p a b -> m
type Bifoldable_WithBifunctor p = forall a b m. (T.Monoid m, T.Bifunctor p) => (a -> m) -> (b -> m) -> p a b -> m
type Bifoldable_RightFoldViaEndo p = forall a b c. (a -> c -> c) -> (b -> c -> c) -> c -> p a b -> c
type Bifoldable_LeftFoldWithFoldable p = forall a b c. (T.Foldable (p a)) => (c -> b -> c) -> c -> p a b -> c
type Bifoldable_RightFoldWithFoldable p = forall a b c. (T.Foldable (p a)) => (b -> c -> c) -> c -> p a b -> c
type Bifoldable_ReductionWithFoldable p = forall a b m. (T.Monoid m, T.Foldable (p a)) => (b -> m) -> p a b -> m
type Bifoldable_MappingBeforeFolding p = forall a b c d m. (T.Monoid m, T.Bifunctor p) => (c -> m) -> (d -> m) -> (a -> c) -> (b -> d) -> p a b -> m
type Bifoldable_RightFoldViaEither p = forall a b c. (a -> c -> c) -> (b -> c -> c) -> c -> p a b -> c
type Bifoldable_LeftFoldViaEither p = forall a b c. (c -> a -> c) -> (c -> b -> c) -> c -> p a b -> c

lawsBifoldable :: Article
lawsBifoldable = Article Documented
  (ForLaw "Reduction")
  [ Spec ''Bifoldable_Reduction $
      Law "Reduction" [] $ method "bifold" =:= method "bifoldMap" :@ fnId :@ fnId
  , Spec ''Bifoldable_RightFold $
      Law "Right fold" [ForAll ("f" :| ["g"])] $
        method "bifoldMap" :@ "f" :@ "g" =:=
          method "bifoldr" :@ (at "m" Monoid "mappend" .:. "f") :@ (at "m" Monoid "mappend" .:. "g") :@ at "m" Monoid "mempty"
  , Spec ''Bifoldable_WithBifunctor $
      Law "With Bifunctor" [ForAll ("f" :| ["g"])] $
        method "bifoldMap" :@ "f" :@ "g" =:=
          method "bifold" .:. at "p" Bifunctor "bimap" :@ "f" :@ "g"
  , Spec ''Bifoldable_RightFoldViaEndo $
      Law "Right fold via Endo" [ForAll ("f" :| ["g", "z", "t"])] $
        method "bifoldr" :@ "f" :@ "g" :@ "z" :@ "t" =:=
          fn QAppEndo :@ (method "bifoldMap" :@ (fn QEndo .:. "f") :@ (fn QEndo .:. "g") :@ "t") :@ "z"
  , Spec ''Bifoldable_LeftFoldWithFoldable $
      Law "Left fold with Foldable" [] $
        method "bifoldl" :@ fn QConst =:= at ("p" :$ "a") Foldable "foldl"
  , Spec ''Bifoldable_RightFoldWithFoldable $
      Law "Right fold with Foldable" [] $
        method "bifoldr" :@ (fn QFlip :@ fn QConst) =:= at ("p" :$ "a") Foldable "foldr"
  , Spec ''Bifoldable_ReductionWithFoldable $
      Law "Reduction with Foldable" [] $
        method "bifoldMap" :@ (fn QConst :@ at "m" Monoid "mempty") =:= at ("p" :$ "a") Foldable "foldMap"
  , Spec ''Bifoldable_MappingBeforeFolding $
      Law "Mapping before folding" [ForAll ("f" :| ["g", "h", "i"])] $
        method "bifoldMap" :@ "f" :@ "g" .:. at "p" Bifunctor "bimap" :@ "h" :@ "i" =:=
          method "bifoldMap" :@ ("f" .:. "h") :@ ("g" .:. "i")
  , Spec ''Bifoldable_RightFoldViaEither $
      Law "Right fold via Either" [ForAll ("f" :| ["g","z"]),
        Define "toEitherList" (method "bifoldMap" :@ (at (Fixed ''[]) Applicative "pure" .:. fn QLeft) :@ (at (Fixed ''[]) Applicative "pure" .:. fn QRight))] $
        method "bifoldr" :@ "f" :@ "g" :@ "z" =:=
          at (Fixed ''[]) Foldable "foldr" :@ (fn QEither :@ "f" :@ "g") :@ "z" .:. Ref (LocalName "toEitherList")
  , Spec ''Bifoldable_LeftFoldViaEither $
      Law "Left fold via Either" [ForAll ("f" :| ["g","z"]),
        Define "toEitherList" (method "bifoldMap" :@ (at (Fixed ''[]) Applicative "pure" .:. fn QLeft) :@ (at (Fixed ''[]) Applicative "pure" .:. fn QRight))] $
        method "bifoldl" :@ "f" :@ "g" :@ "z" =:=
          at (Fixed ''[]) Foldable "foldl" :@ (lam "acc" (fn QEither :@ ("f" :@ "acc") :@ ("g" :@ "acc"))) :@ "z" .:. Ref (LocalName "toEitherList")
  ]

type Bitraversable_Identity t = forall a b. t a b -> Identity (t a b)
type Bitraversable_NaturalityForApplicativeTransformations t = forall a b c d f g. (T.Applicative f, T.Applicative g) => (forall x. f x -> g x) -> (a -> f c) -> (b -> f d) -> t a b -> g (t c d)
type Bitraversable_Composition t = forall a b c d e f g h. (T.Applicative f, T.Applicative g) => (c -> g e) -> (a -> f c) -> (d -> g h) -> (b -> f d) -> t a b -> Compose f g (t e h)
type Bitraversable_Sequencing t = forall a b f. T.Applicative f => t (f a) (f b) -> f (t a b)
type Bitraversable_TraversalFromSequencing t = forall a b c d f. T.Applicative f => (a -> f c) -> (b -> f d) -> t a b -> f (t c d)
type Bitraversable_Mapping t = forall a b c d. (a -> c) -> (b -> d) -> t a b -> t c d
type Bitraversable_Folding t = forall a b m. T.Monoid m => (a -> m) -> (b -> m) -> t a b -> m
type Bitraversable_WithTraversable t = forall a b c f. (T.Traversable (t a), T.Applicative f) => (b -> f c) -> t a b -> f (t a c)

lawsBitraversable :: Article
lawsBitraversable = Article Documented
  (ForLaw "With Traversable")
  [ Spec ''Bitraversable_Identity $
      Law "Identity" [] $
        method "bitraverse" :@ fn QIdentity :@ fn QIdentity =:= fn QIdentity
  , Spec ''Bitraversable_NaturalityForApplicativeTransformations $
      Law "Naturality for applicative transformations" [ForAll ("t" :| ["f","g"]), Transformation ApplicativeTransformation "t"] $
        method "bitraverse" :@ ("t" .:. "f") :@ ("t" .:. "g") =:= "t" .:. method "bitraverse" :@ "f" :@ "g"
  , Spec ''Bitraversable_Composition $
      Law "Composition" [ForAll ("g1" :| ["f1", "g2", "f2"])] $
        fn QCompose .:. at "f" Functor "fmap" :@ (method "bitraverse" :@ "g1" :@ "g2") .:. method "bitraverse" :@ "f1" :@ "f2" =:=
          method "bitraverse" :@ (fn QCompose .:. at "f" Functor "fmap" :@ "g1" .:. "f1") :@ (fn QCompose .:. at "f" Functor "fmap" :@ "g2" .:. "f2")
  , Spec ''Bitraversable_Sequencing $
      Law "Sequencing" [] $
        fn QBisequence =:= method "bitraverse" :@ fnId :@ fnId
  , Spec ''Bitraversable_TraversalFromSequencing $
      Law "Traversal from sequencing" [ForAll ("f" :| ["g"])] $
        method "bitraverse" :@ "f" :@ "g" =:= fn QBisequence .:. method "bimap" :@ "f" :@ "g"
  , Spec ''Bitraversable_Mapping $
      Law "Mapping" [ForAll ("f" :| ["g"])] $
        method "bimap" :@ "f" :@ "g" =:= fn QRunIdentity .:. method "bitraverse" :@ (fn QIdentity .:. "f") :@ (fn QIdentity .:. "g")
  , Spec ''Bitraversable_Folding $
      Law "Folding" [ForAll ("f" :| ["g"])] $
        method "bifoldMap" :@ "f" :@ "g" =:= fn QGetConst .:. method "bitraverse" :@ (fn QConstCon .:. "f") :@ (fn QConstCon .:. "g")
  , Spec ''Bitraversable_WithTraversable $
      Law "With Traversable" [] $
        at ("t" :$ "a") Traversable "traverse" =:= method "bitraverse" :@ at "f" Applicative "pure"
  ]

type Extend_Coassociativity w = forall a. w a -> w (w (w a))
type Extend_Extension w = forall a b c. (w b -> c) -> (w a -> b) -> w a -> w c
type Extend_CoherenceExtended w = forall a b. (w a -> b) -> w a -> w b
type Extend_CoherenceDuplicated w = forall a. w a -> w (w a)
type Extend_NaturalityOfDuplication w = forall a b. (a -> b) -> w a -> w (w b)

lawsExtend :: Article
lawsExtend = Article Documented
  (ForLaw "Coherence · duplicated")
  [ Spec ''Extend_Coassociativity $
      Law "Coassociativity" [] $
        method "duplicated" .:. method "duplicated" =:=
          method "fmap" :@ method "duplicated" .:. method "duplicated"
  , Spec ''Extend_Extension $
      Law "Extension" [ForAll ("f" :| ["g"])] $
        method "extended" :@ "f" .:. method "extended" :@ "g" =:=
          method "extended" :@ ("f" .:. method "extended" :@ "g")
  , Spec ''Extend_CoherenceExtended $
      Law "Coherence · extended" [ForAll ("f" :| [])] $
        method "extended" :@ "f" =:= method "fmap" :@ "f" .:. method "duplicated"
  , Spec ''Extend_CoherenceDuplicated $
      Law "Coherence · duplicated" [] $ method "duplicated" =:= method "extended" :@ fnId
  , Spec ''Extend_NaturalityOfDuplication $
      Law "Naturality of duplication" [ForAll ("f" :| [])] $
        method "fmap" :@ (method "fmap" :@ "f") .:. method "duplicated" =:= method "duplicated" .:. method "fmap" :@ "f"
  ]

type SingletonShape_Duplication w = forall a. w a -> w (w a)
type Comonad_LeftCounit w = forall a. w a -> w a
type Comonad_RightCounit w = forall a. w a -> w a
type Comonad_Coassociativity w = forall a. w a -> w (w (w a))
type Comonad_Coherence w = forall a b. (w a -> b) -> w a -> w b
type Comonad_NaturalityOfDuplication w = forall a b. (a -> b) -> w a -> w (w b)
type Comonad_Duplication w = forall a. w a -> w (w a)
type Comonad_Mapping w = forall a b. (a -> b) -> w a -> w b
type Comonad_LeftIdentity w = forall a. w a -> w a
type Comonad_RightIdentity w = forall a b. (w a -> b) -> w a -> b
type Comonad_Associativity w = forall a b c. (w b -> c) -> (w a -> b) -> w a -> w c
type Comonad_NaturalityOfExtraction w = forall a b. (a -> b) -> w a -> b
type Comonad_Lifting w = forall a b. (a -> b) -> w a -> w b
type Comonad_CokleisliLeftUnit w = forall a b. (w a -> b) -> w a -> b
type Comonad_CokleisliRightUnit w = forall a b. (w a -> b) -> w a -> b
type Comonad_CokleisliAssociativity w = forall a b c d. (w a -> b) -> (w b -> c) -> (w c -> d) -> w a -> d

lawsComonad :: Article
lawsComonad = Article Documented
  Editorial
  [ Spec ''Comonad_LeftCounit $
      Law "Left counit" [] $ method "extract" .:. method "duplicate" =:= fnId
  , Spec ''Comonad_RightCounit $
      Law "Right counit" [] $
        method "fmap" :@ method "extract" .:. method "duplicate" =:= fnId
  , Spec ''Comonad_Coassociativity $
      Law "Coassociativity" [] $
        method "duplicate" .:. method "duplicate" =:=
          method "fmap" :@ method "duplicate" .:. method "duplicate"
  , Spec ''Comonad_Coherence $
      Law "Coherence" [ForAll ("f" :| [])] $
        method "extend" :@ "f" =:= method "fmap" :@ "f" .:. method "duplicate"
  , Spec ''Comonad_NaturalityOfDuplication $
      Law "Naturality of duplication" [ForAll ("f" :| [])] $
        method "fmap" :@ (method "fmap" :@ "f") .:. method "duplicate" =:= method "duplicate" .:. method "fmap" :@ "f"
  , Spec ''Comonad_Duplication $
      Law "Duplication" [] $
        method "duplicate" =:= method "extend" :@ fnId
  , Spec ''Comonad_Mapping $
      Law "Mapping" [ForAll ("f" :| [])] $
        method "fmap" :@ "f" =:= method "extend" :@ ("f" .:. method "extract")
  , Spec ''Comonad_LeftIdentity $
      Law "Left identity" [] $
        method "extend" :@ method "extract" =:= fnId
  , Spec ''Comonad_RightIdentity $
      Law "Right identity" [ForAll ("f" :| [])] $
        method "extract" .:. method "extend" :@ "f" =:= "f"
  , Spec ''Comonad_Associativity $
      Law "Associativity" [ForAll ("f" :| ["g"])] $
        method "extend" :@ "f" .:. method "extend" :@ "g" =:= method "extend" :@ ("f" .:. method "extend" :@ "g")
  , Spec ''Comonad_NaturalityOfExtraction $
      Law "Naturality of extraction" [ForAll ("f" :| [])] $
        method "extract" .:. method "fmap" :@ "f" =:= "f" .:. method "extract"
  , Spec ''Comonad_Lifting $
      Law "Lifting" [] $
        method "fmap" =:= fn QLiftW
  , Spec ''Comonad_CokleisliLeftUnit $
      Law "Cokleisli left unit" [ForAll ("f" :| [])] $
        fn QCokleisli :@ method "extract" :@ "f" =:= "f"
  , Spec ''Comonad_CokleisliRightUnit $
      Law "Cokleisli right unit" [ForAll ("f" :| [])] $
        fn QCokleisli :@ "f" :@ method "extract" =:= "f"
  , Spec ''Comonad_CokleisliAssociativity $
      Law "Cokleisli associativity" [ForAll ("f" :| ["g", "h"])] $
        fn QCokleisli :@ (fn QCokleisli :@ "f" :@ "g") :@ "h" =:=
          fn QCokleisli :@ "f" :@ (fn QCokleisli :@ "g" :@ "h")
  ]

type Semigroupoid_Associativity p = forall a b c d. p c d -> p b c -> p a b -> p a d

lawsSemigroupoid :: Article
lawsSemigroupoid = Article Descriptive
  (ForLaw "Associativity")
  [ Spec ''Semigroupoid_Associativity $
      Law "Associativity" [ForAll ("h" :| ["g", "f"])] $
        method "o" :@ "h" :@ (method "o" :@ "g" :@ "f") =:=
          method "o" :@ (method "o" :@ "h" :@ "g") :@ "f"
  ]

type Category_Associativity p = forall a b c d. p c d -> p b c -> p a b -> p a d
type Category_LeftIdentity p = forall a b. p a b -> p a b
type Category_RightIdentity p = forall a b. p a b -> p a b

lawsCategory :: Article
lawsCategory = Article Documented
  Editorial
  [ Spec ''Category_Associativity $
      Law "Associativity" [ForAll ("f" :| ["g", "h"])] $
        method "." :@ "f" :@ (method "." :@ "g" :@ "h") =:=
          method "." :@ (method "." :@ "f" :@ "g") :@ "h"
  , Spec ''Category_LeftIdentity $
      Law "Left identity" [ForAll ("f" :| [])] $ method "." :@ method "id" :@ "f" =:= "f"
  , Spec ''Category_RightIdentity $
      Law "Right identity" [ForAll ("f" :| [])] $ method "." :@ "f" :@ method "id" =:= "f"
  ]

type Arrow_Identity p = forall a. p a a
type Arrow_Composition p = forall a b c. (a -> b) -> (b -> c) -> p a c
type Arrow_Lifting p = forall a b c. (a -> b) -> p (a,c) (b,c)
type Arrow_Sequencing p = forall a b c d. p a b -> p b c -> p (a,d) (c,d)
type Arrow_Projection p = forall a b c. p a b -> p (a,c) b
type Arrow_Independence p = forall a b c d. p a b -> (c -> d) -> p (a,c) (b,d)
type Arrow_Reassociation p = forall a b c d. p a b -> p ((a,c),d) (b,(c,d))
type Arrow_Second p = forall a b c. p a b -> p (c,a) (c,b)
type Arrow_ParallelComposition p = forall a b c d. p a b -> p c d -> p (a,c) (b,d)
type Arrow_Fanout p = forall a b c. p a b -> p a c -> p a (b,c)

lawsArrow :: Article
lawsArrow = Article Documented
  FullPassage
  [ Spec ''Arrow_Identity $
      Law "Identity" [] $ method "arr" :@ fnId =:= method "id"
  , Spec ''Arrow_Composition $
      Law "Composition" [ForAll ("f" :| ["g"])] $
        method "arr" :@ ("f" >.> "g") =:= method "arr" :@ "f" >.> method "arr" :@ "g"
  , Spec ''Arrow_Lifting $
      Law "Lifting" [ForAll ("f" :| [])] $
        method "first" :@ (method "arr" :@ "f") =:= method "arr" :@ (fn QFirst :@ "f")
  , Spec ''Arrow_Sequencing $
      Law "Sequencing" [ForAll ("f" :| ["g"])] $
        method "first" :@ ("f" >.> "g") =:= method "first" :@ "f" >.> method "first" :@ "g"
  , Spec ''Arrow_Projection $
      Law "Projection" [ForAll ("f" :| [])] $
        method "first" :@ "f" >.> method "arr" :@ fn QFst =:= method "arr" :@ fn QFst >.> "f"
  , Spec ''Arrow_Independence $
      Law "Independence" [ForAll ("f" :| ["g"])] $
        method "first" :@ "f" >.> method "arr" :@ (fn QBoth :@ fnId :@ "g") =:=
          method "arr" :@ (fn QBoth :@ fnId :@ "g") >.> method "first" :@ "f"
  , Spec ''Arrow_Reassociation $
      Law "Reassociation" [ForAll ("f" :| []), assoc] $
        method "first" :@ (method "first" :@ "f") >.> method "arr" :@ Ref (LocalName "assoc") =:=
          method "arr" :@ Ref (LocalName "assoc") >.> method "first" :@ "f"
  , Spec ''Arrow_Second $
      Law "Second" [ForAll ("f" :| [])] $
        method "second" :@ "f" =:= method "arr" :@ fn QSwap >.> method "first" :@ "f" >.> method "arr" :@ fn QSwap
  , Spec ''Arrow_ParallelComposition $
      Law "Parallel composition" [ForAll ("f" :| ["g"])] $
        method "***" :@ "f" :@ "g" =:= method "first" :@ "f" >.> method "second" :@ "g"
  , Spec ''Arrow_Fanout $
      Law "Fanout" [ForAll ("f" :| ["g"])] $
        method "&&&" :@ "f" :@ "g" =:= method "arr" :@ lam "x" (fn QPair :@ "x" :@ "x") >.> method "***" :@ "f" :@ "g"
  ]

type ArrowChoice_Lifting p = forall a b c. (a -> b) -> p (Either a c) (Either b c)
type ArrowChoice_Sequencing p = forall a b c d. p a b -> p b c -> p (Either a d) (Either c d)
type ArrowChoice_Injection p = forall a b c. p a b -> p a (Either b c)
type ArrowChoice_Independence p = forall a b c d. p a b -> (c -> d) -> p (Either a c) (Either b d)
type ArrowChoice_Reassociation p = forall a b c d. p a b -> p (Either (Either a c) d) (Either b (Either c d))
type ArrowChoice_Right p = forall a b c. p a b -> p (Either c a) (Either c b)
type ArrowChoice_Split p = forall a b c d. p a b -> p c d -> p (Either a c) (Either b d)
type ArrowChoice_Fanin p = forall a b c. p a c -> p b c -> p (Either a b) c

lawsArrowChoice :: Article
lawsArrowChoice = Article Documented
  (ForLaw "Lifting")
  [ Spec ''ArrowChoice_Lifting $
      Law "Lifting" [ForAll ("f" :| [])] $
        method "left" :@ (method "arr" :@ "f") =:= method "arr" :@ (fn QLeftArrow :@ "f")
  , Spec ''ArrowChoice_Sequencing $
      Law "Sequencing" [ForAll ("f" :| ["g"])] $
        method "left" :@ ("f" >.> "g") =:= method "left" :@ "f" >.> method "left" :@ "g"
  , Spec ''ArrowChoice_Injection $
      Law "Injection" [ForAll ("f" :| [])] $
        "f" >.> method "arr" :@ fn QLeft =:= method "arr" :@ fn QLeft >.> method "left" :@ "f"
  , Spec ''ArrowChoice_Independence $
      Law "Independence" [ForAll ("f" :| ["g"])] $
        method "left" :@ "f" >.> method "arr" :@ (fn QSplit :@ fnId :@ "g") =:=
          method "arr" :@ (fn QSplit :@ fnId :@ "g") >.> method "left" :@ "f"
  , Spec ''ArrowChoice_Reassociation $
      Law "Reassociation" [ForAll ("f" :| []), assocSum] $
        method "left" :@ (method "left" :@ "f") >.> method "arr" :@ Ref (LocalName "assocsum") =:=
          method "arr" :@ Ref (LocalName "assocsum") >.> method "left" :@ "f"
  , Spec ''ArrowChoice_Right $
      Law "Right" [ForAll ("f" :| []), Define "swap" (method "arr" :@ (fn QEither :@ fn QRight :@ fn QLeft))] $
        method "right" :@ "f" =:= Ref (LocalName "swap") >.> method "left" :@ "f" >.> Ref (LocalName "swap")
  , Spec ''ArrowChoice_Split $
      Law "Split" [ForAll ("f" :| ["g"])] $
        method "+++" :@ "f" :@ "g" =:= method "left" :@ "f" >.> method "right" :@ "g"
  , Spec ''ArrowChoice_Fanin $
      Law "Fanin" [ForAll ("f" :| ["g"])] $
        method "|||" :@ "f" :@ "g" =:= method "+++" :@ "f" :@ "g" >.> method "arr" :@ (fn QEither :@ fnId :@ fnId)
  ]

type ArrowApply_Evaluation p = forall a b. p (a,b) (a,b)
type ArrowApply_InputComposition p = forall a b c. p a b -> p (p b c,a) c
type ArrowApply_OutputComposition p = forall a b c. p b c -> p (p a b,a) c

lawsArrowApply :: Article
lawsArrowApply = Article Documented
  (ForLaw "Input composition")
  [ Spec ''ArrowApply_Evaluation $
      Law "Evaluation" [] $
        method "first" :@ (method "arr" :@ lam "x" (method "arr" :@ lam "y" (fn QPair :@ "x" :@ "y"))) >.> method "app" =:=
          method "id"
  , Spec ''ArrowApply_InputComposition $
      Law "Input composition" [ForAll ("g" :| [])] $
        method "first" :@ (method "arr" :@ (fn QThen :@ "g")) >.> method "app" =:=
          method "second" :@ "g" >.> method "app"
  , Spec ''ArrowApply_OutputComposition $
      Law "Output composition" [ForAll ("h" :| [])] $
        method "first" :@ (method "arr" :@ lam "arg" (fn QThen :@ "arg" :@ "h")) >.> method "app" =:=
          method "app" >.> "h"
  ]

type ArrowLoop_Extension p = forall a b d. ((a,d) -> (b,d)) -> p a b
type ArrowLoop_LeftTightening p = forall a b c d. p a b -> p (b,d) (c,d) -> p a c
type ArrowLoop_RightTightening p = forall a b c d. p (a,d) (b,d) -> p b c -> p a c
type ArrowLoop_Sliding p = forall a b d e. p (a,d) (b,e) -> (e -> d) -> p a b
type ArrowLoop_Vanishing p = forall a b c d. p ((a,c),d) ((b,c),d) -> p a b
type ArrowLoop_Superposing p = forall a b c d. p (a,d) (b,d) -> p (c,a) (c,b)

lawsArrowLoop :: Article
lawsArrowLoop = Article Documented
  Editorial
  [ Spec ''ArrowLoop_Extension $
      Law "Extension" [ForAll ("f" :| [])] $
        method "loop" :@ (method "arr" :@ "f") =:=
          method "arr" :@ lam "b" (fn QFst :@ (fn QFix :@ lam (Lazy (pairPattern Wildcard "d")) ("f" :@ (fn QPair :@ "b" :@ "d"))))
  , Spec ''ArrowLoop_LeftTightening $
      Law "Left tightening" [ForAll ("h" :| ["f"])] $
        method "loop" :@ (method "first" :@ "h" >.> "f") =:= "h" >.> method "loop" :@ "f"
  , Spec ''ArrowLoop_RightTightening $
      Law "Right tightening" [ForAll ("f" :| ["h"])] $
        method "loop" :@ ("f" >.> method "first" :@ "h") =:= method "loop" :@ "f" >.> "h"
  , Spec ''ArrowLoop_Sliding $
      Law "Sliding" [ForAll ("f" :| ["k"])] $
        method "loop" :@ ("f" >.> method "arr" :@ (fn QBoth :@ fnId :@ "k")) =:=
          method "loop" :@ (method "arr" :@ (fn QBoth :@ fnId :@ "k") >.> "f")
  , Spec ''ArrowLoop_Vanishing $
      Law "Vanishing" [ForAll ("f" :| []), unassoc, assoc] $
        method "loop" :@ (method "loop" :@ "f") =:=
          method "loop" :@ (method "arr" :@ Ref (LocalName "unassoc") >.> "f" >.> method "arr" :@ Ref (LocalName "assoc"))
  , Spec ''ArrowLoop_Superposing $
      Law "Superposing" [ForAll ("f" :| []), assoc, unassoc] $
        method "second" :@ (method "loop" :@ "f") =:=
          method "loop" :@ (method "arr" :@ Ref (LocalName "assoc") >.> method "second" :@ "f" >.> method "arr" :@ Ref (LocalName "unassoc"))
  ]

type ArrowZero_WhenArrowPlusIsPresentLeft p = forall a b. T.ArrowPlus p => p a b -> p a b
type ArrowZero_WhenArrowPlusIsPresentRight p = forall a b. T.ArrowPlus p => p a b -> p a b

lawsArrowZero :: Article
lawsArrowZero = Article Unspecified
  Editorial
  [ Spec ''ArrowZero_WhenArrowPlusIsPresentLeft $
      Law "When ArrowPlus is present · left" [ForAll ("f" :| [])] $
        at "p" ArrowPlus "<+>" :@ method "zeroArrow" :@ "f" =:= "f"
  , Spec ''ArrowZero_WhenArrowPlusIsPresentRight $
      Law "When ArrowPlus is present · right" [ForAll ("f" :| [])] $
        at "p" ArrowPlus "<+>" :@ "f" :@ method "zeroArrow" =:= "f"
  ]

type ArrowPlus_Associativity p = forall a b. p a b -> p a b -> p a b -> p a b
type ArrowPlus_Identity p = forall a b. p a b -> p a b

lawsArrowPlus :: Article
lawsArrowPlus = Article Descriptive
  (ForLaw "Associativity")
  [ Spec ''ArrowPlus_Associativity $
      Law "Associativity" [ForAll ("f" :| ["g", "h"])] $
        method "<+>" :@ (method "<+>" :@ "f" :@ "g") :@ "h" =:=
          method "<+>" :@ "f" :@ (method "<+>" :@ "g" :@ "h")
  , Spec ''ArrowPlus_Identity $
      Law "Identity" [ForAll ("f" :| [])] $
        Conclusion (method "<+>" :@ method "zeroArrow" :@ "f") "f" [method "<+>" :@ "f" :@ method "zeroArrow"]
  ]

type Contravariant_Identity f = forall a. f a -> f a
type Contravariant_Composition f = forall a b c. (b -> c) -> (a -> b) -> f c -> f a
type Contravariant_ConstantInput f = forall a b. b -> f b -> f a

lawsContravariant :: Article
lawsContravariant = Article Documented
  Editorial
  [ Spec ''Contravariant_Identity $
      Law "Identity" [] $ method "contramap" :@ fnId =:= fnId
  , Spec ''Contravariant_Composition $
      Law "Composition" [ForAll ("g" :| ["f"])] $
        method "contramap" :@ ("g" .:. "f") =:= method "contramap" :@ "f" .:. method "contramap" :@ "g"
  , Spec ''Contravariant_ConstantInput $
      Law "Constant input" [] $
        method ">$" =:= method "contramap" .:. fn QConst
  ]

type Divise_AssociativityOfSplitting f = forall a. f a -> f a -> f a -> f a
type Divise_WithCompatibleDivisible f = forall a b c. T.Divisible f => (a -> (b,c)) -> f b -> f c -> f a

lawsDivise :: Article
lawsDivise = Article Documented
  (ForLaw "With compatible Divisible")
  [ Spec ''Divise_AssociativityOfSplitting $
      Law "Associativity of splitting" [ForAll ("x" :| ["y", "z"]), bothWith "divise"] $
        Ref (LocalName "both") :@ (Ref (LocalName "both") :@ "x" :@ "y") :@ "z" =:=
          Ref (LocalName "both") :@ "x" :@ (Ref (LocalName "both") :@ "y" :@ "z")
  , Spec ''Divise_WithCompatibleDivisible $
      Law "With compatible Divisible" [] $
        method "divise" =:= at "f" Divisible "divide"
  ]

delta :: Premise Reference
delta = Define "delta" (lam "a" (fn QPair :@ "a" :@ "a"))

splitWith :: AuthoredTerm -> AuthoredTerm -> AuthoredTerm
splitWith x y = method "divide" :@ Ref (LocalName "delta") :@ x :@ y

type Divisible_AssociativityOfSplitting f = forall a. f a -> f a -> f a -> f a
type Divisible_DiagonalLeft f = forall a. f a -> f a
type Divisible_DiagonalRight f = forall a. f a -> f a
type Divisible_First f = forall a b c. (a -> (b,c)) -> f b -> f a
type Divisible_Second f = forall a b c. (a -> (b,c)) -> f c -> f a
type Divisible_Reassociate f = forall a b c d e. (a -> (b,c)) -> (b -> (d,e)) -> f d -> f e -> f c -> f a
type Divisible_LeftUnit f = forall a. f a -> f a
type Divisible_RightUnit f = forall a. f a -> f a
type Divisible_Mapping f = forall a b. (a -> b) -> f b -> f a

lawsDivisible :: Article
lawsDivisible = Article Documented
  Editorial
  [ Spec ''Divisible_DiagonalRight $
      Law "Right identity on the diagonal" [ForAll ("m" :| []), delta] $
        splitWith "m" (method "conquer") =:= "m"
  , Spec ''Divisible_DiagonalLeft $
      Law "Left identity on the diagonal" [ForAll ("m" :| []), delta] $
        splitWith (method "conquer") "m" =:= "m"
  , Spec ''Divisible_AssociativityOfSplitting $
      Law "Associativity of splitting" [ForAll ("m" :| ["n","o"]), delta] $
        splitWith (splitWith "m" "n") "o" =:= splitWith "m" (splitWith "n" "o")
  , Spec ''Divisible_First $
      Law "First projection" [ForAll ("f" :| ["m"])] $
        method "divide" :@ "f" :@ "m" :@ method "conquer" =:= method "contramap" :@ (fn QFst .:. "f") :@ "m"
  , Spec ''Divisible_Second $
      Law "Second projection" [ForAll ("f" :| ["m"])] $
        method "divide" :@ "f" :@ method "conquer" :@ "m" =:= method "contramap" :@ (fn QSnd .:. "f") :@ "m"
  , Spec ''Divisible_Reassociate $
      Law "Reassociation" [ForAll ("f" :| ["g","m","n","o"]),
        Define "f'" (lam "a" (fn QPair :@ (fn QFst :@ ("g" :@ (fn QFst :@ ("f" :@ "a")))) :@
          (fn QPair :@ (fn QSnd :@ ("g" :@ (fn QFst :@ ("f" :@ "a")))) :@ (fn QSnd :@ ("f" :@ "a")))))] $
        method "divide" :@ "f" :@ (method "divide" :@ "g" :@ "m" :@ "n") :@ "o" =:=
          method "divide" :@ Ref (LocalName "f'") :@ "m" :@ (method "divide" :@ fnId :@ "n" :@ "o")
  , Spec ''Divisible_LeftUnit $
      Law "Left unit" [ForAll ("x" :| []), bothWith "divide"] $
        Ref (LocalName "both") :@ method "conquer" :@ "x" =:= "x"
  , Spec ''Divisible_RightUnit $
      Law "Right unit" [ForAll ("x" :| []), bothWith "divide"] $
        Ref (LocalName "both") :@ "x" :@ method "conquer" =:= "x"
  , Spec ''Divisible_Mapping $
      Law "Mapping" [ForAll ("f" :| ["x"])] $
        method "contramap" :@ "f" :@ "x" =:= method "divide" :@ lam "a" (fn QPair :@ ("f" :@ "a") :@ fn QUnit) :@ "x" :@ method "conquer"
  ]

type Decide_Reassociation f = forall a b c. f a -> f b -> f c -> f (Either (Either a b) c)
type Decide_WithCompatibleDecidable f = forall a b c. T.Decidable f => (a -> Either b c) -> f b -> f c -> f a

lawsDecide :: Article
lawsDecide = Article Descriptive
  Editorial
  [ Spec ''Decide_Reassociation $
      Law "Reassociation" [ForAll ("x" :| ["y", "z"]), routeWith "decide", assocSum] $
        Ref (LocalName "route") :@ (Ref (LocalName "route") :@ "x" :@ "y") :@ "z" =:=
          method "contramap" :@ Ref (LocalName "assocsum") :@ (Ref (LocalName "route") :@ "x" :@ (Ref (LocalName "route") :@ "y" :@ "z"))
  , Spec ''Decide_WithCompatibleDecidable $
      Law "With compatible Decidable" [] $
        method "decide" =:= at "f" Decidable "choose"
  ]

type Conclude_LeftUnit f = forall a. f a -> f (Either Void a)
type Conclude_RightUnit f = forall a. f a -> f (Either a Void)
type Conclude_AgreementWithDecidable f = forall a. T.Decidable f => (a -> Void) -> f a
type Conclude_RightIdentityOnTheLiveBranch t = forall a b. (a -> Either a b) -> t a -> (b -> Void) -> t a
type Conclude_LeftIdentityOnTheLiveBranch t = forall a b. (a -> Either b a) -> t a -> (b -> Void) -> t a

lawsConclude :: Article
lawsConclude = Article Descriptive
  Editorial
  [ Spec ''Conclude_LeftUnit $
      Law "Left unit" [ForAll ("x" :| []), routeWith "decide", noneWith "conclude"] $
        Ref (LocalName "route") :@ Ref (LocalName "none") :@ "x" =:=
          method "contramap" :@ (fn QEither :@ fn QAbsurd :@ fnId) :@ "x"
  , Spec ''Conclude_RightUnit $
      Law "Right unit" [ForAll ("x" :| []), routeWith "decide", noneWith "conclude"] $
        Ref (LocalName "route") :@ "x" :@ Ref (LocalName "none") =:=
          method "contramap" :@ (fn QEither :@ fnId :@ fn QAbsurd) :@ "x"
  , Spec ''Conclude_AgreementWithDecidable $
      Law "Agreement with Decidable" [] $
        method "conclude" =:= at "f" Decidable "lose"
  , Spec ''Conclude_RightIdentityOnTheLiveBranch $
      Law "Right identity on the live branch" [ForAll ("f" :| ["x","q"]), Assuming "f" (fn QLeft)] $
        method "decide" :@ "f" :@ "x" :@ (method "conclude" :@ "q") =:= "x"
  , Spec ''Conclude_LeftIdentityOnTheLiveBranch $
      Law "Left identity on the live branch" [ForAll ("g" :| ["y","r"]), Assuming "g" (fn QRight)] $
        method "decide" :@ "g" :@ (method "conclude" :@ "r") :@ "y" =:= "y"
  ]

type Decidable_ChooseLeft f = forall a b. f a -> (b -> Void) -> f a
type Decidable_ChooseRight f = forall a b. (b -> Void) -> f a -> f a
type Decidable_Split f = forall a b c d e. (a -> Either b c) -> (b -> Either d e) -> f d -> f e -> f c -> f a
type Decidable_Reassociation f = forall a b c. f a -> f b -> f c -> f (Either (Either a b) c)
type Decidable_LeftUnit f = forall a. f a -> f (Either Void a)
type Decidable_RightUnit f = forall a. f a -> f (Either a Void)

lawsDecidable :: Article
lawsDecidable = Article Documented
  Editorial
  [ Spec ''Decidable_ChooseLeft $
      Law "Choose left" [ForAll ("m" :| ["f"])] $
        method "choose" :@ fn QLeft :@ "m" :@ (method "lose" :@ "f") =:= "m"
  , Spec ''Decidable_ChooseRight $
      Law "Choose right" [ForAll ("f" :| ["m"])] $
        method "choose" :@ fn QRight :@ (method "lose" :@ "f") :@ "m" =:= "m"
  , Spec ''Decidable_Split $
      Law "Reassociate choices" [ForAll ("f" :| ["g","m","n","o"]),
        Define "f'" (fn QEither :@ (fn QEither :@ fn QLeft :@ (fn QRight .:. fn QLeft) .:. "g") :@
          (fn QRight .:. fn QRight) .:. "f")] $
        method "choose" :@ "f" :@ (method "choose" :@ "g" :@ "m" :@ "n") :@ "o" =:=
          method "choose" :@ Ref (LocalName "f'") :@ "m" :@ (method "choose" :@ fnId :@ "n" :@ "o")
  , Spec ''Decidable_Reassociation $
      Law "Reassociation" [ForAll ("x" :| ["y", "z"]), routeWith "choose", assocSum] $
        Ref (LocalName "route") :@ (Ref (LocalName "route") :@ "x" :@ "y") :@ "z" =:=
          method "contramap" :@ Ref (LocalName "assocsum") :@ (Ref (LocalName "route") :@ "x" :@ (Ref (LocalName "route") :@ "y" :@ "z"))
  , Spec ''Decidable_LeftUnit $
      Law "Left unit" [ForAll ("x" :| []), routeWith "choose", noneWith "lose"] $
        Ref (LocalName "route") :@ Ref (LocalName "none") :@ "x" =:=
          method "contramap" :@ (fn QEither :@ fn QAbsurd :@ fnId) :@ "x"
  , Spec ''Decidable_RightUnit $
      Law "Right unit" [ForAll ("x" :| []), routeWith "choose", noneWith "lose"] $
        Ref (LocalName "route") :@ "x" :@ Ref (LocalName "none") =:=
          method "contramap" :@ (fn QEither :@ fnId :@ fn QAbsurd) :@ "x"
  ]

type Profunctor_Identity p = forall a b. p a b -> p a b
type Profunctor_Composition p = forall a b c d e f. (b -> c) -> (a -> b) -> (e -> f) -> (d -> e) -> p c d -> p a f
type Profunctor_Coherence p = forall a b c d. (a -> b) -> (c -> d) -> p b c -> p a d
type Profunctor_LmapViaDimap p = forall a b c. (a -> b) -> p b c -> p a c
type Profunctor_LmapIdentity p = forall a b. p a b -> p a b
type Profunctor_RmapViaDimap p = forall a b c. (a -> b) -> p c a -> p c b
type Profunctor_RmapIdentity p = forall a b. p a b -> p a b
type Profunctor_CovariantCast p = forall a b c q. Coercible c b => q b c -> p a b -> p a c
type Profunctor_ContravariantCast p = forall a b c q. Coercible b a => p b c -> q a b -> p a c
type Profunctor_LmapComposition p = forall a b c d. (b -> c) -> (a -> b) -> p c d -> p a d
type Profunctor_RmapComposition p = forall a b c d. (b -> c) -> (a -> b) -> p d a -> p d c

lawsProfunctor :: Article
lawsProfunctor = Article Documented
  (ForLaw "Coherence")
  [ Spec ''Profunctor_Identity $
      Law "Identity" [] $ method "dimap" :@ fnId :@ fnId =:= fnId
  , Spec ''Profunctor_Composition $
      Law "Composition" [ForAll ("f" :| ["g", "h", "i"])] $
        method "dimap" :@ ("f" .:. "g") :@ ("h" .:. "i") =:=
          method "dimap" :@ "g" :@ "h" .:. method "dimap" :@ "f" :@ "i"
  , Spec ''Profunctor_Coherence $
      Law "Coherence" [ForAll ("f" :| ["g"])] $
        method "dimap" :@ "f" :@ "g" =:= method "lmap" :@ "f" .:. method "rmap" :@ "g"
  , Spec ''Profunctor_LmapViaDimap $
      Law "lmap via dimap" [ForAll ("f" :| [])] $
        method "lmap" :@ "f" =:= method "dimap" :@ "f" :@ fnId
  , Spec ''Profunctor_LmapIdentity $
      Law "lmap identity" [] $
        method "lmap" :@ fnId =:= fnId
  , Spec ''Profunctor_RmapViaDimap $
      Law "rmap via dimap" [] $
        method "rmap" =:= method "dimap" :@ fnId
  , Spec ''Profunctor_RmapIdentity $
      Law "rmap identity" [] $
        method "rmap" :@ fnId =:= fnId
  , Spec ''Profunctor_CovariantCast $
      Law "Covariant cast" [] $
        method "#." =:= lam Wildcard (lam "p" (fn QSeq :@ "p" :@ (method "rmap" :@ fn QCoerce :@ "p")))
  , Spec ''Profunctor_ContravariantCast $
      Law "Contravariant cast" [] $
        method ".#" =:= lam "p" (fn QSeq :@ "p" :@ lam Wildcard (method "lmap" :@ fn QCoerce :@ "p"))
  , Spec ''Profunctor_LmapComposition $
      Law "lmap composition" [ForAll ("f" :| ["g"])] $
        method "lmap" :@ ("f" .:. "g") =:= method "lmap" :@ "g" .:. method "lmap" :@ "f"
  , Spec ''Profunctor_RmapComposition $
      Law "rmap composition" [ForAll ("f" :| ["g"])] $
        method "rmap" :@ ("f" .:. "g") =:= method "rmap" :@ "f" .:. method "rmap" :@ "g"
  ]

type Invariant_Identity f = forall a. f a -> f a
type Invariant_Composition f = forall a b c. (b -> c) -> (c -> b) -> (a -> b) -> (b -> a) -> f a -> f c
type Invariant_WithFunctor f = forall a b. T.Functor f => (a -> b) -> (b -> a) -> f a -> f b
type Invariant_WithContravariant f = forall a b. T.Contravariant f => (a -> b) -> (b -> a) -> f a -> f b

lawsInvariant :: Article
lawsInvariant = Article Documented
  (ForLaw "Identity")
  [ Spec ''Invariant_Identity $
      Law "Identity" [] $ method "invmap" :@ fnId :@ fnId =:= fnId
  , Spec ''Invariant_Composition $
      Law "Composition" [ForAll ("f2" :| ["f2'", "f1", "f1'"])] $
        method "invmap" :@ "f2" :@ "f2'" .:. method "invmap" :@ "f1" :@ "f1'" =:=
          method "invmap" :@ ("f2" .:. "f1") :@ ("f1'" .:. "f2'")
  , Spec ''Invariant_WithFunctor $
      Law "With Functor" [ForAll ("g" :| ["h"])] $
        method "invmap" :@ "g" :@ "h" =:= at "f" Functor "fmap" :@ "g"
  , Spec ''Invariant_WithContravariant $
      Law "With Contravariant" [ForAll ("g" :| ["h"])] $
        method "invmap" :@ "g" :@ "h" =:= at "f" Contravariant "contramap" :@ "h"
  ]

type Inply_Pairing f = forall a b. f a -> f b -> f (a,b)
type Inply_Reshaping f = forall a b c. (a -> b -> c) -> (c -> (a,b)) -> f a -> f b -> f c

lawsInply :: Article
lawsInply = Article Descriptive
  Editorial
  [ Spec ''Inply_Pairing $
      Law "Pairing" [] $ method "gathered" =:= method "gather" :@ fn QPair :@ fnId
  , Spec ''Inply_Reshaping $
      Law "Reshaping" [ForAll ("f" :| ["g", "x", "y"])] $
        method "gather" :@ "f" :@ "g" :@ "x" :@ "y" =:=
          method "invmap" :@ (fn QUncurry :@ "f") :@ "g" :@ (method "gathered" :@ "x" :@ "y")
  ]

type Inplicative_LeftUnit f = forall a. f a -> f a
type Inplicative_RightUnit f = forall a. f a -> f a

lawsInplicative :: Article
lawsInplicative = Article Descriptive
  Editorial
  [ Spec ''Inplicative_LeftUnit $
      Law "Left unit" [ForAll ("x" :| [])] $
        method "invmap" :@ fn QSnd :@ (fn QPair :@ fn QUnit) :@ (method "gathered" :@ (method "knot" :@ fn QUnit) :@ "x") =:=
          "x"
  , Spec ''Inplicative_RightUnit $
      Law "Right unit" [ForAll ("x" :| [])] $
        method "invmap" :@ fn QFst :@ lam "a" (fn QPair :@ "a" :@ fn QUnit) :@ (method "gathered" :@ "x" :@ (method "knot" :@ fn QUnit)) =:=
          "x"
  ]

type Inalt_TaggedChoice f = forall a b. f a -> f b -> f (Either a b)
type Inalt_Reshaping f = forall a b c. (a -> c) -> (b -> c) -> (c -> Either a b) -> f a -> f b -> f c

lawsInalt :: Article
lawsInalt = Article Descriptive
  Editorial
  [ Spec ''Inalt_TaggedChoice $
      Law "Tagged choice" [] $
        method "swerved" =:= method "swerve" :@ fn QLeft :@ fn QRight :@ fnId
  , Spec ''Inalt_Reshaping $
      Law "Reshaping" [ForAll ("l" :| ["r", "split", "x", "y"])] $
        method "swerve" :@ "l" :@ "r" :@ "split" :@ "x" :@ "y" =:=
          method "invmap" :@ (fn QEither :@ "l" :@ "r") :@ "split" :@ (method "swerved" :@ "x" :@ "y")
  ]

type Inplus_LeftUnit f = forall a. f a -> f a
type Inplus_RightUnit f = forall a. f a -> f a

lawsInplus :: Article
lawsInplus = Article Descriptive
  Editorial
  [ Spec ''Inplus_LeftUnit $
      Law "Left unit" [ForAll ("x" :| [])] $
        method "invmap" :@ (fn QEither :@ fn QAbsurd :@ fnId) :@ fn QRight :@ (method "swerved" :@ (method "reject" :@ fnId) :@ "x") =:=
          "x"
  , Spec ''Inplus_RightUnit $
      Law "Right unit" [ForAll ("x" :| [])] $
        method "invmap" :@ (fn QEither :@ fnId :@ fn QAbsurd) :@ fn QLeft :@ (method "swerved" :@ "x" :@ (method "reject" :@ fnId)) =:= "x"
  ]

type Internative_InheritedChoice f = forall a b. f a -> f b -> f (Either a b)
type Internative_InheritedProduct f = forall a b. f a -> f b -> f (a,b)

lawsInternative :: Article
lawsInternative = Article Descriptive
  Editorial
  [ Spec ''Internative_InheritedChoice $
      Law "Inherited choice" [] $
        method "swerved" =:= method "swerve" :@ fn QLeft :@ fn QRight :@ fnId
  , Spec ''Internative_InheritedProduct $
      Law "Inherited product" [] $ method "gathered" =:= method "gather" :@ fn QPair :@ fnId
  ]

type Unzip_Projections f = forall a b. f (a,b) -> (f a,f b)
type Unzip_Reconstruction f = forall a b. f (a,b) -> f (a,b)
type Unzip_Diagonal f = forall a. f a -> (f a,f a)
type Unzip_Mapping f = forall a b c. (a -> (b,c)) -> f a -> (f b,f c)

lawsUnzip :: Article
lawsUnzip = Article Documented
  (ForLaw "Reconstruction")
  [ Spec ''Unzip_Projections $
      Law "Projections" [ForAll ("p" :| [])] $
        method "unzip" :@ "p" =:=
          fn QPair :@ (method "fmap" :@ fn QFst :@ "p") :@ (method "fmap" :@ fn QSnd :@ "p")
  , Spec ''Unzip_Reconstruction $
      Law "Reconstruction" [ForAll ("xs" :| [])] $
        fn QUncurry :@ method "zip" :@ (method "unzip" :@ "xs") =:= "xs"
  , Spec ''Unzip_Diagonal $
      Law "Diagonal" [ForAll ("xs" :| [])] $
        method "unzip" :@ (method "zip" :@ "xs" :@ "xs") =:= fn QPair :@ "xs" :@ "xs"
  , Spec ''Unzip_Mapping $
      Law "Mapped splitting" [ForAll ("f" :| [])] $
        method "unzipWith" :@ "f" =:= method "unzip" .:. method "fmap" :@ "f"
  ]

type Zip_Converse f = forall a b c. f a -> f b -> f c -> f (T.These a c,T.These b c)
type Zip_Idempotence f = forall a. f a -> f (a,a)
type Zip_Symmetry f = forall a b. f a -> f b -> f (a,b)
type Zip_LeftProjection f = forall a. f a -> f a
type Zip_RightProjection f = forall a. f a -> f a
type Zip_Reconstruction f = forall a b. f (a,b) -> f (a,b)
type Zip_Associativity f = forall a b c. f a -> f b -> f c -> f (a,(b,c))
type Zip_Combining f = forall a b c. (a -> b -> c) -> f a -> f b -> f c
type Zip_Absorption f = forall a b. f a -> f b -> f a
type Zip_Functoriality f = forall a b c d. (a -> c) -> (b -> d) -> f a -> f b -> f (c,d)
type Zip_UnionOfAnIntersection f = forall a b c. f a -> f b -> f c -> f (T.These (a,b) c)
type Zip_IntersectionOfAUnion f = forall a b c. f a -> f b -> f c -> f (T.These (a,c) (b,c))
type Zip_RebuildIntersection f = forall a b c. f a -> f b -> f c -> f (T.These a b,c)
type Zip_AbsorptionByUnion f = forall a b. f a -> f b -> f (T.These a (a,b))

lawsZip :: Article
lawsZip = Article Documented
  Editorial
  [ Spec ''Zip_Converse $
      Law "Converse distribution" [ForAll ("xs" :| ["ys","zs"])] $
        fn QDistrThesePair `mappedOver` (method "align" :@ (method "zip" :@ "xs" :@ "ys") :@ "zs") =:=
          method "zip" :@ (method "align" :@ "xs" :@ "zs") :@ (method "align" :@ "ys" :@ "zs")
  , Spec ''Zip_Idempotence $
      Law "Idempotence" [] $
        fn QJoin :@ method "zip" =:= method "fmap" :@ (fn QJoin :@ fn QPair)
  , Spec ''Zip_Symmetry $
      Law "Symmetry" [ForAll ("x" :| ["y"])] $
        method "zip" :@ "x" :@ "y" =:= fn QSwap `mappedOver` (method "zip" :@ "y" :@ "x")
  , Spec ''Zip_LeftProjection $
      Law "Left projection" [ForAll ("x" :| [])] $
        method "fmap" :@ fn QFst :@ (method "zip" :@ "x" :@ "x") =:= "x"
  , Spec ''Zip_RightProjection $
      Law "Right projection" [ForAll ("x" :| [])] $
        method "fmap" :@ fn QSnd :@ (method "zip" :@ "x" :@ "x") =:= "x"
  , Spec ''Zip_Reconstruction $
      Law "Reconstruction" [ForAll ("x" :| [])] $
        method "zip" :@ (method "fmap" :@ fn QFst :@ "x") :@ (method "fmap" :@ fn QSnd :@ "x") =:= "x"
  , Spec ''Zip_Associativity $
      Law "Associativity" [ForAll ("x" :| ["y", "z"])] $
        method "zip" :@ "x" :@ (method "zip" :@ "y" :@ "z") =:= fn QAssocThese `mappedOver` (method "zip" :@ (method "zip" :@ "x" :@ "y") :@ "z")
  , Spec ''Zip_Combining $
      Law "Combining" [ForAll ("f" :| ["a", "b"])] $
        method "zipWith" :@ "f" :@ "a" :@ "b" =:= fn QUncurry :@ "f" `mappedOver` (method "zip" :@ "a" :@ "b")
  , Spec ''Zip_Absorption $
      Law "Absorption" [ForAll ("xs" :| ["ys"])] $
        fn QFst `mappedOver` (method "zip" :@ "xs" :@ (method "align" :@ "xs" :@ "ys")) =:= "xs"
  , Spec ''Zip_Functoriality $
      Law "Functoriality" [ForAll ("f" :| ["g", "x", "y"])] $
        method "zip" :@ ("f" `mappedOver` "x") :@ ("g" `mappedOver` "y") =:= at (Fixed ''(,)) Bifunctor "bimap" :@ "f" :@ "g" `mappedOver` (method "zip" :@ "x" :@ "y")
  , Spec ''Zip_UnionOfAnIntersection $
      Law "Union of an intersection" [ForAll ("xs" :| ["ys", "zs"])] $
        method "align" :@ (method "zip" :@ "xs" :@ "ys") :@ "zs" =:=
          fn QUndistrThesePair `mappedOver` (method "zip" :@ (method "align" :@ "xs" :@ "zs") :@ (method "align" :@ "ys" :@ "zs"))
  , Spec ''Zip_IntersectionOfAUnion $
      Law "Intersection of a union" [ForAll ("xs" :| ["ys", "zs"])] $
        fn QDistrPairThese `mappedOver` (method "zip" :@ (method "align" :@ "xs" :@ "ys") :@ "zs") =:=
          method "align" :@ (method "zip" :@ "xs" :@ "zs") :@ (method "zip" :@ "ys" :@ "zs")
  , Spec ''Zip_RebuildIntersection $
      Law "Rebuild intersection" [ForAll ("xs" :| ["ys", "zs"])] $
        method "zip" :@ (method "align" :@ "xs" :@ "ys") :@ "zs" =:=
          fn QUndistrPairThese `mappedOver` (method "align" :@ (method "zip" :@ "xs" :@ "zs") :@ (method "zip" :@ "ys" :@ "zs"))
  , Spec ''Zip_AbsorptionByUnion $
      Law "Absorption by union" [ForAll ("xs" :| ["ys"]),
        Define "toThis" (fn QCases :@ fn QThis :@ fn QThat :@ lam "a" (lam Wildcard (fn QThis :@ "a")))] $
        Ref (LocalName "toThis") `mappedOver` (method "align" :@ "xs" :@ (method "zip" :@ "xs" :@ "ys")) =:=
          fn QThis `mappedOver` "xs"
  ]

type Repeat_LeftUnit f = forall a b. a -> f b -> f (a,b)
type Repeat_RightUnit f = forall a b. f a -> b -> f (a,b)
type Repeat_LeftProjection f = forall a b. f a -> b -> f a
type Repeat_RightProjection f = forall a b. a -> f b -> f b

lawsRepeat :: Article
lawsRepeat = Article Documented
  (ForLaw "Left projection")
  [ Spec ''Repeat_LeftUnit $
      Law "Left unit" [ForAll ("a" :| ["ys"])] $
        method "zip" :@ (method "repeat" :@ "a") :@ "ys" =:= method "fmap" :@ (fn QPair :@ "a") :@ "ys"
  , Spec ''Repeat_RightUnit $
      Law "Right unit" [ForAll ("xs" :| ["b"])] $
        method "zip" :@ "xs" :@ (method "repeat" :@ "b") =:=
          method "fmap" :@ lam "x" (fn QPair :@ "x" :@ "b") :@ "xs"
  , Spec ''Repeat_LeftProjection $
      Law "Left projection" [ForAll ("xs" :| ["y"])] $
        fn QFst `mappedOver` (method "zip" :@ "xs" :@ (method "repeat" :@ "y")) =:= "xs"
  , Spec ''Repeat_RightProjection $
      Law "Right projection" [ForAll ("x" :| ["ys"])] $
        fn QSnd `mappedOver` (method "zip" :@ (method "repeat" :@ "x") :@ "ys") =:= "ys"
  ]

type Semialign_Idempotence f = forall a. f a -> f (T.These a a)
type Semialign_Mapping f = forall a b c. (T.These a b -> c) -> f a -> f b -> f c
type Semialign_Functoriality f = forall a b c d. (a -> c) -> (b -> d) -> f a -> f b -> f (T.These c d)
type Semialign_Symmetry f = forall a b. f a -> f b -> f (T.These a b)
type Semialign_Associativity f = forall a b c. f a -> f b -> f c -> f (T.These a (T.These b c))
type Semialign_Alignedness f = forall a b. T.Foldable f => f a -> f b -> [a]

lawsSemialign :: Article
lawsSemialign = Article Documented
  Editorial
  [ Spec ''Semialign_Idempotence $
      Law "Idempotence" [] $
        fn QJoin :@ method "align" =:= method "fmap" :@ (fn QJoin :@ fn QThese)
  , Spec ''Semialign_Mapping $
      Law "Mapping" [ForAll ("f" :| ["a", "b"])] $
        method "alignWith" :@ "f" :@ "a" :@ "b" =:= "f" `mappedOver` (method "align" :@ "a" :@ "b")
  , Spec ''Semialign_Functoriality $
      Law "Functoriality" [ForAll ("f" :| ["g", "x", "y"])] $
        method "align" :@ ("f" `mappedOver` "x") :@ ("g" `mappedOver` "y") =:= at (Fixed ''T.These) Bifunctor "bimap" :@ "f" :@ "g" `mappedOver` (method "align" :@ "x" :@ "y")
  , Spec ''Semialign_Symmetry $
      Law "Symmetry" [ForAll ("x" :| ["y"])] $
        method "align" :@ "x" :@ "y" =:= fn QSwapThese `mappedOver` (method "align" :@ "y" :@ "x")
  , Spec ''Semialign_Associativity $
      Law "Associativity" [ForAll ("x" :| ["y", "z"])] $
        method "align" :@ "x" :@ (method "align" :@ "y" :@ "z") =:= fn QAssocThese `mappedOver` (method "align" :@ (method "align" :@ "x" :@ "y") :@ "z")
  , Spec ''Semialign_Alignedness $
      Law "Alignedness" [ForAll ("x" :| ["y"]),
        Define "justHere" (fn QCases :@ fn QJust :@ (fn QConst :@ fn QNothing) :@ lam "a" (lam Wildcard (fn QJust :@ "a"))),
        Define "folded" (at "f" Foldable "foldMap"),
        Define "here" (lam "k" (fn QMaybe :@ fn QNil :@ "k" .:. Ref (LocalName "justHere"))),
        Define "toListOf" (lam "optic" ("optic" :@ at (Fixed ''[]) Applicative "pure"))] $
        Conclusion (at "f" Foldable "toList" :@ "x")
          (Ref (LocalName "toListOf") :@ (Ref (LocalName "folded") .:. Ref (LocalName "here")) :@ (method "align" :@ "x" :@ "y"))
          [at (Fixed ''[]) Filterable "mapMaybe" :@ Ref (LocalName "justHere") :@ (at "f" Foldable "toList" :@ (method "align" :@ "x" :@ "y"))]
  ]

type Align_LeftUnit f = forall a b. f b -> f (T.These a b)
type Align_RightUnit f = forall a b. f a -> f (T.These a b)

lawsAlign :: Article
lawsAlign = Article Documented
  Editorial
  [ Spec ''Align_LeftUnit $
      Law "Left unit" [] $
        method "align" :@ method "nil" =:= method "fmap" :@ fn QThat
  , Spec ''Align_RightUnit $
      Law "Right unit" [] $
        lam "x" (method "align" :@ "x" :@ method "nil") =:= method "fmap" :@ fn QThis
  ]

type Unalign_Recovery f = forall a b. f a -> f b -> (f a,f b)
type Unalign_Reconstruction f = forall a b. f (T.These a b) -> f (T.These a b)
type Unalign_Mapping f = forall a b c. (a -> T.These b c) -> f a -> (f b,f c)

lawsUnalign :: Article
lawsUnalign = Article Documented
  (ForLaw "Reconstruction")
  [ Spec ''Unalign_Recovery $
      Law "Recovery" [ForAll ("xs" :| ["ys"])] $
        method "unalign" :@ (method "align" :@ "xs" :@ "ys") =:= fn QPair :@ "xs" :@ "ys"
  , Spec ''Unalign_Reconstruction $
      Law "Reconstruction" [ForAll ("xs" :| [])] $
        fn QUncurry :@ method "align" :@ (method "unalign" :@ "xs") =:= "xs"
  , Spec ''Unalign_Mapping $
      Law "Mapped splitting" [ForAll ("f" :| [])] $
        method "unalignWith" :@ "f" =:= method "unalign" .:. method "fmap" :@ "f"
  ]

type Crosswalk_Identity t = forall a. t a -> Maybe (t a)
type Crosswalk_Sequencing t = forall a f. T.Align f => t (f a) -> f (t a)
type Crosswalk_Mapping t = forall a b f. T.Align f => (a -> f b) -> t a -> f (t b)
type Crosswalk_Empty t = forall a b f. T.Align f => t a -> f (t b)

lawsCrosswalk :: Article
lawsCrosswalk = Article Documented
  Editorial
  [ Spec ''Crosswalk_Identity $
      Law "Identity" [ForAll ("xs" :| [])] $
        method "crosswalk" :@ fn QJust :@ "xs" =:=
          method "foldr" :@ lam Wildcard (lam Wildcard (fn QJust :@ "xs")) :@ fn QNothing :@ "xs"
  , Spec ''Crosswalk_Sequencing $
      Law "Sequencing" [] $ method "sequenceL" =:= method "crosswalk" :@ fnId
  , Spec ''Crosswalk_Mapping $
      Law "Mapping" [ForAll ("f" :| [])] $
        method "crosswalk" :@ "f" =:= method "sequenceL" .:. method "fmap" :@ "f"
  , Spec ''Crosswalk_Empty $
      Law "Empty" [] $
        method "crosswalk" :@ (fn QConst :@ at "f" Align "nil") =:= fn QConst :@ at "f" Align "nil"
  ]

type Keyed_ForgetTheKey f = forall a b. (a -> b) -> f a -> f b
type Keyed_Identity f = forall a. f a -> f a
type Keyed_Composition f = forall a b c. (T.Key f -> b -> c) -> (T.Key f -> a -> b) -> f a -> f c

lawsKeyed :: Article
lawsKeyed = Article Unspecified
  Editorial
  [ Spec ''Keyed_ForgetTheKey $
      Law "Forget the key" [ForAll ("f" :| [])] $
        method "mapWithKey" :@ (fn QConst :@ "f") =:= method "fmap" :@ "f"
  , Spec ''Keyed_Identity $
      Law "Identity" [] $ method "mapWithKey" :@ (fn QConst :@ fnId) =:= fnId
  , Spec ''Keyed_Composition $
      Law "Composition" [ForAll ("f" :| ["g"])] $
        method "mapWithKey" :@ "f" .:. method "mapWithKey" :@ "g" =:= method "mapWithKey" :@ lam "k" ("f" :@ "k" .:. "g" :@ "k")
  ]

type KeyZip_Pairing f = forall a b. f a -> f b -> f (a,b)
type KeyZip_Mapping f = forall a b c. (a -> b -> c) -> f a -> f b -> f c
type KeyZip_LeftProjection f = forall a. f a -> f a
type KeyZip_RightProjection f = forall a. f a -> f a
type KeyZip_Reconstruction f = forall a b. f (a,b) -> f (a,b)
type KeyZip_Symmetry f = forall a b. f a -> f b -> f (b,a)
type KeyZip_Application f = forall a b. f (a -> b) -> f a -> f b

lawsKeyZip :: Article
lawsKeyZip = Article Documented
  (ForLaw "Symmetry")
  [ Spec ''KeyZip_Pairing $
      Law "Pairing" [] $ method "zip" =:= method "zipWith" :@ fn QPair
  , Spec ''KeyZip_Mapping $
      Law "Mapping" [ForAll ("f" :| ["xs", "ys"])] $
        method "zipWith" :@ "f" :@ "xs" :@ "ys" =:=
          method "fmap" :@ (fn QUncurry :@ "f") :@ (method "zip" :@ "xs" :@ "ys")
  , Spec ''KeyZip_LeftProjection $
      Law "Left projection" [ForAll ("u" :| [])] $
        method "fmap" :@ fn QFst :@ (method "zip" :@ "u" :@ "u") =:= "u"
  , Spec ''KeyZip_RightProjection $
      Law "Right projection" [ForAll ("u" :| [])] $
        method "fmap" :@ fn QSnd :@ (method "zip" :@ "u" :@ "u") =:= "u"
  , Spec ''KeyZip_Reconstruction $
      Law "Reconstruction" [ForAll ("u" :| [])] $
        method "zip" :@ (method "fmap" :@ fn QFst :@ "u") :@ (method "fmap" :@ fn QSnd :@ "u") =:= "u"
  , Spec ''KeyZip_Symmetry $
      Law "Symmetry" [ForAll ("x" :| ["y"])] $
        method "zipWith" :@ (fn QFlip :@ fn QPair) :@ "x" :@ "y" =:= method "zip" :@ "y" :@ "x"
  , Spec ''KeyZip_Application $
      Law "Zipped application" [] $
        method "zap" =:= method "zipWith" :@ fn QDollar
  ]

type ZipWithKey_IgnoreKeys f = forall a b c. (a -> b -> c) -> f a -> f b -> f c
type ZipWithKey_KeyedPairing f = forall a b. f a -> f b -> f (T.Key f,(a,b))
type ZipWithKey_Application f = forall a b. f (T.Key f -> a -> b) -> f a -> f b

lawsZipWithKey :: Article
lawsZipWithKey = Article Unspecified
  Editorial
  [ Spec ''ZipWithKey_IgnoreKeys $
      Law "Ignore keys" [ForAll ("f" :| [])] $
        method "zipWithKey" :@ (fn QConst :@ "f") =:= method "zipWith" :@ "f"
  , Spec ''ZipWithKey_KeyedPairing $
      Law "Keyed pairing" [ForAll ("xs" :| ["ys"])] $
        method "zipWithKey" :@ Lambda ("k" :| ["a", "b"]) (fn QPair :@ "k" :@ (fn QPair :@ "a" :@ "b")) :@ "xs" :@ "ys" =:=
          fn QKeyed :@ (method "zip" :@ "xs" :@ "ys")
  , Spec ''ZipWithKey_Application $
      Law "Keyed application" [] $
        method "zapWithKey" =:= method "zipWithKey" :@ (fn QFlip :@ fn QDollar)
  ]

type Lookup_DefaultForTotalIndexing f = forall a. T.Indexable f => T.Key f -> f a -> Maybe a
type Lookup_Agreement f = forall a. T.Indexable f => T.Key f -> f a -> a -> Maybe a

lawsLookup :: Article
lawsLookup = Article Unspecified
  Editorial
  [ Spec ''Lookup_DefaultForTotalIndexing $
      Law "Default for total indexing" [ForAll ("k" :| ["xs"])] $
        fn QLookupDefault :@ "k" :@ "xs" =:=
          fn QJust :@ (at "f" Indexable "index" :@ "xs" :@ "k")
  , Spec ''Lookup_Agreement $
      Law "Agreement on present keys" [ForAll ("k" :| ["xs","a"]), Assuming (method "lookup" :@ "k" :@ "xs") (fn QJust :@ "a")] $
        method "lookup" :@ "k" :@ "xs" =:= fn QLookupDefault :@ "k" :@ "xs"
  ]

type Indexable_PresentKeys f = forall a. T.Key f -> f a -> a -> a

lawsIndexable :: Article
lawsIndexable = Article Unspecified
  Editorial
  [ Spec ''Indexable_PresentKeys $
      Law "Present keys" [ForAll ("k" :| ["xs", "a"]), Assuming (method "lookup" :@ "k" :@ "xs") (fn QJust :@ "a")] $
        method "index" :@ "xs" :@ "k" =:= "a"
  ]

type Adjustable_Identity f = forall a. T.Key f -> f a -> f a
type Adjustable_Replace f = forall a. T.Key f -> a -> f a -> f a

lawsAdjustable :: Article
lawsAdjustable = Article Unspecified
  Editorial
  [ Spec ''Adjustable_Identity $
      Law "Identity" [ForAll ("k" :| [])] $ method "adjust" :@ fnId :@ "k" =:= fnId
  , Spec ''Adjustable_Replace $
      Law "Replace" [ForAll ("k" :| ["a"])] $
        method "replace" :@ "k" :@ "a" =:= method "adjust" :@ (fn QConst :@ "a") :@ "k"
  ]

type FoldableWithKey_ForgetKeys t = forall a b. T.Monoid b => (a -> b) -> t a -> b
type FoldableWithKey_List t = forall a. t a -> [(T.Key t,a)]
type FoldableWithKey_Foldl t = forall a b. (b -> a -> b) -> b -> t a -> b
type FoldableWithKey_Foldr t = forall a b. (a -> b -> b) -> b -> t a -> b

lawsFoldableWithKey :: Article
lawsFoldableWithKey = Article Unspecified
  Editorial
  [ Spec ''FoldableWithKey_ForgetKeys $
      Law "Forget keys" [ForAll ("f" :| [])] $
        method "foldMapWithKey" :@ (fn QConst :@ "f") =:= method "foldMap" :@ "f"
  , Spec ''FoldableWithKey_List $
      Law "Keyed list order" [] $
        method "toKeyedList" =:= method "foldrWithKey" :@ Lambda ("k" :| ["a"]) (fn QCons :@ (fn QPair :@ "k" :@ "a")) :@ fn QNil
  , Spec ''FoldableWithKey_Foldl $
      Law "Forget keys in foldl" [ForAll ("f" :| [])] $
        method "foldlWithKey" :@ (fn QConst .:. "f") =:= method "foldl" :@ "f"
  , Spec ''FoldableWithKey_Foldr $
      Law "Forget keys in foldr" [ForAll ("f" :| [])] $
        method "foldrWithKey" :@ (fn QConst :@ "f") =:= method "foldr" :@ "f"
  ]

type FoldableWithKey1_ForgetKeys t = forall a b. T.Semigroup b => (a -> b) -> t a -> b

lawsFoldableWithKey1 :: Article
lawsFoldableWithKey1 = Article Unspecified
  Editorial
  [ Spec ''FoldableWithKey1_ForgetKeys $
      Law "Forget keys" [ForAll ("f" :| [])] $
        method "foldMapWithKey1" :@ (fn QConst :@ "f") =:= method "foldMap1" :@ "f"
  ]

type TraversableWithKey_ForgetKeys t = forall a b f. T.Applicative f => (a -> f b) -> t a -> f (t b)
type TraversableWithKey_Mapping t = forall a b. (T.Key t -> a -> b) -> t a -> Identity (t b)
type TraversableWithKey_Folding t = forall a b. T.Monoid b => (T.Key t -> a -> b) -> t a -> b
type TraversableWithKey_Monadic t = forall a b m. T.Monad m => (T.Key t -> a -> m b) -> t a -> m (t b)

lawsTraversableWithKey :: Article
lawsTraversableWithKey = Article Unspecified
  Editorial
  [ Spec ''TraversableWithKey_ForgetKeys $
      Law "Forget keys" [ForAll ("f" :| [])] $
        method "traverseWithKey" :@ (fn QConst :@ "f") =:= method "traverse" :@ "f"
  , Spec ''TraversableWithKey_Mapping $
      Law "Mapping" [ForAll ("f" :| [])] $
        method "traverseWithKey" :@ lam "k" (fn QIdentity .:. "f" :@ "k") =:= fn QIdentity .:. method "mapWithKey" :@ "f"
  , Spec ''TraversableWithKey_Folding $
      Law "Folding" [ForAll ("f" :| [])] $
        fn QGetConst .:. method "traverseWithKey" :@ lam "k" (fn QConstCon .:. "f" :@ "k") =:= method "foldMapWithKey" :@ "f"
  , Spec ''TraversableWithKey_Monadic $
      Law "Monadic traversal" [] $
        method "mapWithKeyM" =:= method "traverseWithKey"
  ]

type TraversableWithKey1_ForgetKeys t = forall a b f. T.Apply f => (a -> f b) -> t a -> f (t b)

lawsTraversableWithKey1 :: Article
lawsTraversableWithKey1 = Article Unspecified
  Editorial
  [ Spec ''TraversableWithKey1_ForgetKeys $
      Law "Forget keys" [ForAll ("f" :| [])] $
        method "traverseWithKey1" :@ (fn QConst :@ "f") =:= method "traverse1" :@ "f"
  ]

type FunctorWithIndex_ForgetIndices i f = forall a b. (a -> b) -> f a -> f b
type FunctorWithIndex_Identity i f = forall a. f a -> f a
type FunctorWithIndex_Composition i f = forall a b c. (i -> b -> c) -> (i -> a -> b) -> f a -> f c

lawsFunctorWithIndex :: Article
lawsFunctorWithIndex = Article Documented
  (ForLaw "Composition")
  [ Spec ''FunctorWithIndex_ForgetIndices $
      Law "Forget indices" [ForAll ("f" :| [])] $
        method "imap" :@ (fn QConst :@ "f") =:= method "fmap" :@ "f"
  , Spec ''FunctorWithIndex_Identity $
      Law "Identity" [] $
        method "imap" :@ Lambda (Wildcard :| ["a"]) "a" =:= fnId
  , Spec ''FunctorWithIndex_Composition $
      Law "Composition" [ForAll ("f" :| ["g"])] $
        method "imap" :@ "f" .:. method "imap" :@ "g" =:= method "imap" :@ lam "i" ("f" :@ "i" .:. "g" :@ "i")
  ]

type FoldableWithIndex_ForgetIndices i t = forall a b. T.Monoid b => (a -> b) -> t a -> b
type FoldableWithIndex_Foldl i t = forall a b. (b -> a -> b) -> b -> t a -> b
type FoldableWithIndex_FoldlStrict i t = forall a b. (b -> a -> b) -> b -> t a -> b
type FoldableWithIndex_Foldr i t = forall a b. (a -> b -> b) -> b -> t a -> b
type FoldableWithIndex_FoldrStrict i t = forall a b. (a -> b -> b) -> b -> t a -> b
type FoldableWithIndex_FoldmapStrict i t = forall a b. T.Monoid b => (a -> b) -> t a -> b

lawsFoldableWithIndex :: Article
lawsFoldableWithIndex = Article Documented
  (ForLaw "Forget indices in foldl'")
  [ Spec ''FoldableWithIndex_ForgetIndices $
      Law "Forget indices" [] $
        method "foldMap" =:= method "ifoldMap" .:. fn QConst
  , Spec ''FoldableWithIndex_Foldl $
      Law "Forget indices in foldl" [] $
        method "foldl" =:= method "ifoldl" .:. fn QConst
  , Spec ''FoldableWithIndex_FoldlStrict $
      Law "Forget indices in foldl'" [] $
        method "foldl'" =:= method "ifoldl'" .:. fn QConst
  , Spec ''FoldableWithIndex_Foldr $
      Law "Forget indices in foldr" [] $
        method "foldr" =:= method "ifoldr" .:. fn QConst
  , Spec ''FoldableWithIndex_FoldrStrict $
      Law "Forget indices in foldr'" [] $
        method "foldr'" =:= method "ifoldr'" .:. fn QConst
  , Spec ''FoldableWithIndex_FoldmapStrict $
      Law "Forget indices in foldMap'" [] $
        method "foldMap'" =:= method "ifoldMap'" .:. fn QConst
  ]

type TraversableWithIndex_ForgetIndices i t = forall a b f. T.Applicative f => (a -> f b) -> t a -> f (t b)
type TraversableWithIndex_Identity i t = forall a. t a -> Identity (t a)
type TraversableWithIndex_Composition i t = forall a b c f g. (T.Applicative f, T.Applicative g) => (i -> b -> g c) -> (i -> a -> f b) -> t a -> f (g (t c))
type TraversableWithIndex_Mapping i t = forall a b. (i -> a -> b) -> t a -> Identity (t b)
type TraversableWithIndex_Folding i t = forall a b. T.Monoid b => (i -> a -> b) -> t a -> b
type TraversableWithIndex_IndexedTraversalOptic i t = forall a b f. T.Applicative f => (i -> a -> f b) -> t a -> f (t b)

lawsTraversableWithIndex :: Article
lawsTraversableWithIndex = Article Documented
  (ForLaw "Identity")
  [ Spec ''TraversableWithIndex_ForgetIndices $
      Law "Forget indices" [ForAll ("f" :| [])] $
        method "itraverse" :@ (fn QConst :@ "f") =:= method "traverse" :@ "f"
  , Spec ''TraversableWithIndex_Identity $
      Law "Identity" [] $
        method "itraverse" :@ (fn QConst :@ fn QIdentity) =:= fn QIdentity
  , Spec ''TraversableWithIndex_Composition $
      Law "Composition" [ForAll ("f" :| ["g"])] $
        at "f" Functor "fmap" :@ (method "itraverse" :@ "f") .:. method "itraverse" :@ "g" =:=
          fn QGetCompose .:. method "itraverse" :@ lam "i" (fn QCompose .:. at "f" Functor "fmap" :@ ("f" :@ "i") .:. "g" :@ "i")
  , Spec ''TraversableWithIndex_Mapping $
      Law "Mapping" [ForAll ("f" :| [])] $
        method "itraverse" :@ lam "i" (fn QIdentity .:. "f" :@ "i") =:= fn QIdentity .:. method "imap" :@ "f"
  , Spec ''TraversableWithIndex_Folding $
      Law "Folding" [ForAll ("f" :| [])] $
        fn QGetConst .:. method "itraverse" :@ lam "i" (fn QConstCon .:. "f" :@ "i") =:= method "ifoldMap" :@ "f"
  , Spec ''TraversableWithIndex_IndexedTraversalOptic $
      Law "Indexed traversal optic" [Define "itraversed" (lam "k" (method "traverse" :@ "k" .:. method "imap" :@ fn QPair)),
        Define "itraverseOf" (lam "optic" (lam "k" ("optic" :@ (fn QUncurry :@ "k"))))] $
        method "itraverse" =:= Ref (LocalName "itraverseOf") :@ Ref (LocalName "itraversed")
  ]

type SemialignWithIndex_IndexAfterAligning i f = forall a b c. (i -> T.These a b -> c) -> f a -> f b -> f c

lawsSemialignWithIndex :: Article
lawsSemialignWithIndex = Article Descriptive
  Editorial
  [ Spec ''SemialignWithIndex_IndexAfterAligning $
      Law "Index after aligning" [ForAll ("f" :| ["xs", "ys"])] $
        method "ialignWith" :@ "f" :@ "xs" :@ "ys" =:=
          method "imap" :@ "f" :@ (method "align" :@ "xs" :@ "ys")
  ]

type ZipWithIndex_ForgetIndices i f = forall a b c. (a -> b -> c) -> f a -> f b -> f c
type ZipWithIndex_IndexAfterZipping i f = forall a b c. (i -> a -> b -> c) -> f a -> f b -> f c

lawsZipWithIndex :: Article
lawsZipWithIndex = Article Descriptive
  Editorial
  [ Spec ''ZipWithIndex_ForgetIndices $
      Law "Forget indices" [ForAll ("f" :| [])] $
        method "izipWith" :@ (fn QConst :@ "f") =:= method "zipWith" :@ "f"
  , Spec ''ZipWithIndex_IndexAfterZipping $
      Law "Index after zipping" [ForAll ("f" :| ["x", "y"])] $
        method "izipWith" :@ "f" :@ "x" :@ "y" =:= method "imap" :@ lam "i" (fn QUncurry :@ ("f" :@ "i")) :@ (method "zip" :@ "x" :@ "y")
  ]

type RepeatWithIndex_Constant i f = forall a. a -> f a
type RepeatWithIndex_WithRepresentable i f = forall a. (T.Representable f, i ~ T.Rep f) => (i -> a) -> f a

lawsRepeatWithIndex :: Article
lawsRepeatWithIndex = Article Descriptive
  (ForLaw "With Representable")
  [ Spec ''RepeatWithIndex_Constant $
      Law "Constant" [ForAll ("a" :| [])] $
        method "irepeat" :@ (fn QConst :@ "a") =:= method "repeat" :@ "a"
  , Spec ''RepeatWithIndex_WithRepresentable $
      Law "With Representable" [] $
        method "irepeat" =:= at "f" Representable "tabulate"
  ]

type Filterable_Identity f = forall a. f a -> f a
type Filterable_Composition f = forall a b c. (b -> Maybe c) -> (a -> Maybe b) -> f a -> f c
type Filterable_Conservation f = forall a b. (a -> b) -> f a -> f b
type Filterable_RemoveAbsentValues f = forall a. f (Maybe a) -> f a
type Filterable_Filtering f = forall a. (a -> Bool) -> (a -> Bool) -> f a -> f a
type Filterable_Drain f = forall a b. f a -> f b

lawsFilterable :: Article
lawsFilterable = Article Documented
  Editorial
  [ Spec ''Filterable_Identity $
      Law "Identity" [] $ method "mapMaybe" :@ fn QJust =:= fnId
  , Spec ''Filterable_Composition $
      Law "Composition" [ForAll ("f" :| ["g"])] $
        method "mapMaybe" :@ "f" .:. method "mapMaybe" :@ "g" =:= method "mapMaybe" :@ (fn QFish :@ "f" :@ "g")
  , Spec ''Filterable_Conservation $
      Law "Conservation" [ForAll ("f" :| [])] $
        method "mapMaybe" :@ (fn QJust .:. "f") =:= method "fmap" :@ "f"
  , Spec ''Filterable_RemoveAbsentValues $
      Law "Remove absent values" [] $
        method "catMaybes" =:= method "mapMaybe" :@ fnId
  , Spec ''Filterable_Filtering $
      Law "Filtering" [ForAll ("f" :| ["g"])] $
        method "filter" :@ "f" .:. method "filter" :@ "g" =:= method "filter" :@ (at (Fixed ''(->) :$ "a") Applicative "liftA2" :@ fn QAnd :@ "g" :@ "f")
  , Spec ''Filterable_Drain $
      Law "Drain" [] $
        method "drain" =:= method "mapMaybe" :@ (fn QConst :@ fn QNothing)
  ]

type Witherable_Distributivity t = forall a b f. T.Applicative f => (a -> f b) -> t (Maybe a) -> f (t b)
type Witherable_Traversal t = forall a b f. T.Applicative f => (a -> f (Maybe b)) -> t a -> f (t b)
type Witherable_Identity t = forall a f. T.Applicative f => t a -> f (t a)
type Witherable_Conservation t = forall a b f. T.Applicative f => (a -> f b) -> t a -> f (t b)
type Witherable_PureFiltering t = forall a b f. T.Applicative f => (a -> Maybe b) -> t a -> f (t b)
type Witherable_Naturality t = forall a b f g. (T.Applicative f, T.Applicative g) => (forall x. f x -> g x) -> (a -> f (Maybe b)) -> t a -> g (t b)
type Witherable_Composition t = forall a b c f g. (T.Applicative f, T.Applicative g) => (b -> g (Maybe c)) -> (a -> f (Maybe b)) -> t a -> Compose f g (t c)
type Witherable_IdentityViaIdentity t = forall a. t a -> Identity (t a)
type Witherable_Monadic t = forall a b m. T.Monad m => (a -> m (Maybe b)) -> t a -> m (t b)
type Witherable_Filtering t = forall a f. T.Applicative f => (a -> Bool) -> t a -> f (t a)
type Witherable_Result t = forall a b c f. T.Applicative f => (t b -> c) -> (a -> f (Maybe b)) -> t a -> f c
type Witherable_PureFilterViaIdentity t = forall a b. (a -> Maybe b) -> t a -> Identity (t b)

lawsWitherable :: Article
lawsWitherable = Article Documented
  Editorial
  [ Spec ''Witherable_Traversal $
      Law "Traversal" [ForAll ("f" :| [])] $
        method "wither" :@ "f" =:= at "f" Functor "fmap" :@ method "catMaybes" .:. method "traverse" :@ "f"
  , Spec ''Witherable_Distributivity $
      Law "Distributivity" [ForAll ("f" :| [])] $
        method "traverse" :@ "f" .:. method "catMaybes" =:=
          at "f" Functor "fmap" :@ method "catMaybes" .:.
            method "traverse" :@ (at (Fixed ''Maybe) Traversable "traverse" :@ "f")
  , Spec ''Witherable_Identity $
      Law "Identity" [] $
        method "wither" :@ (at "f" Applicative "pure" .:. fn QJust) =:=
          at "f" Applicative "pure"
  , Spec ''Witherable_Conservation $
      Law "Conservation" [ForAll ("f" :| [])] $
        method "wither" :@ (at "f" Functor "fmap" :@ fn QJust .:. "f") =:= method "traverse" :@ "f"
  , Spec ''Witherable_PureFiltering $
      Law "Pure filtering" [ForAll ("f" :| [])] $
        method "wither" :@ (at "f" Applicative "pure" .:. "f") =:= at "f" Applicative "pure" .:. method "mapMaybe" :@ "f"
  , Spec ''Witherable_Naturality $
      Law "Naturality" [ForAll ("t" :| ["f"]), Transformation ApplicativeTransformation "t"] $
        "t" .:. method "wither" :@ "f" =:= method "wither" :@ ("t" .:. "f")
  , Spec ''Witherable_Composition $
      Law "Composition" [ForAll ("f" :| ["g"])] $
        fn QCompose .:. at "f" Functor "fmap" :@ (method "wither" :@ "f") .:. method "wither" :@ "g" =:=
          method "wither" :@ (fn QCompose .:. at "f" Functor "fmap" :@ (at (Fixed ''Maybe) Witherable "wither" :@ "f") .:. "g")
  , Spec ''Witherable_IdentityViaIdentity $
      Law "Identity via Identity" [] $
        method "wither" :@ (fn QIdentity .:. fn QJust) =:= fn QIdentity
  , Spec ''Witherable_Monadic $
      Law "Monadic filtering" [] $
        method "witherM" =:= method "wither"
  , Spec ''Witherable_Filtering $
      Law "Pure predicate" [ForAll ("p" :| [])] $
        method "filterA" :@ (at "f" Applicative "pure" .:. "p") =:= at "f" Applicative "pure" .:. method "filter" :@ "p"
  , Spec ''Witherable_Result $
      Law "Map the filtered result" [ForAll ("h" :| ["f"])] $
        method "witherMap" :@ "h" :@ "f" =:= at "f" Functor "fmap" :@ "h" .:. method "wither" :@ "f"
  , Spec ''Witherable_PureFilterViaIdentity $
      Law "Pure filter via Identity" [ForAll ("f" :| [])] $
        method "wither" :@ (fn QIdentity .:. "f") =:= fn QIdentity .:. method "mapMaybe" :@ "f"
  ]

type FilterableWithIndex_ForgetIndices i t = forall a b. (a -> Maybe b) -> t a -> t b
type FilterableWithIndex_Filtering i t = forall a. (a -> Bool) -> (i -> a -> Bool) -> t a -> t a

lawsFilterableWithIndex :: Article
lawsFilterableWithIndex = Article Documented
  (ForLaw "Filtering")
  [ Spec ''FilterableWithIndex_ForgetIndices $
      Law "Forget indices" [ForAll ("f" :| [])] $
        method "imapMaybe" :@ (fn QConst :@ "f") =:= method "mapMaybe" :@ "f"
  , Spec ''FilterableWithIndex_Filtering $
      Law "Filtering" [ForAll ("f" :| ["g"])] $
        method "filter" :@ "f" .:. method "ifilter" :@ "g" =:=
          method "ifilter" :@ Lambda ("i" :| ["x"]) (fn QAnd :@ ("f" :@ "x") :@ ("g" :@ "i" :@ "x"))
  ]

type WitherableWithIndex_Traversal i t = forall a b f. T.Applicative f => (i -> a -> f (Maybe b)) -> t a -> f (t b)
type WitherableWithIndex_PureFiltering i t = forall a b f. T.Applicative f => (i -> a -> Maybe b) -> t a -> f (t b)
type WitherableWithIndex_ForgetIndices i t = forall a b f. T.Applicative f => (a -> f (Maybe b)) -> t a -> f (t b)
type WitherableWithIndex_Monadic i t = forall a b m. T.Monad m => (i -> a -> m (Maybe b)) -> t a -> m (t b)
type WitherableWithIndex_Filtering i t = forall a f. T.Applicative f => (i -> a -> Bool) -> t a -> f (t a)

lawsWitherableWithIndex :: Article
lawsWitherableWithIndex = Article Documented
  Editorial
  [ Spec ''WitherableWithIndex_Traversal $
      Law "Traversal" [ForAll ("f" :| [])] $
        method "iwither" :@ "f" =:= at "f" Functor "fmap" :@ method "catMaybes" .:. method "itraverse" :@ "f"
  , Spec ''WitherableWithIndex_PureFiltering $
      Law "Pure filtering" [ForAll ("f" :| [])] $
        method "iwither" :@ lam "i" (at "f" Applicative "pure" .:. "f" :@ "i") =:=
          at "f" Applicative "pure" .:. method "imapMaybe" :@ "f"
  , Spec ''WitherableWithIndex_ForgetIndices $
      Law "Forget indices" [ForAll ("f" :| [])] $
        method "iwither" :@ (fn QConst :@ "f") =:= method "wither" :@ "f"
  , Spec ''WitherableWithIndex_Monadic $
      Law "Monadic filtering" [] $
        method "iwitherM" =:= method "iwither"
  , Spec ''WitherableWithIndex_Filtering $
      Law "Pure predicate" [ForAll ("p" :| [])] $
        method "ifilterA" :@ lam "i" (at "f" Applicative "pure" .:. "p" :@ "i") =:= at "f" Applicative "pure" .:. method "ifilter" :@ "p"
  ]

type Distributive_Identity g = forall a. g a -> g (Identity a)
type Distributive_Collection g = forall a b f. T.Functor f => (a -> g b) -> f a -> g (f b)
type Distributive_Distribution g = forall a f. T.Functor f => f (g a) -> g (f a)
type Distributive_Involution g = forall a f. T.Distributive f => f (g a) -> f (g a)
type Distributive_Composition g = forall a b f h. (T.Functor f, T.Distributive h) => (a -> g (h b)) -> f a -> g (h (f b))
type Distributive_CollectionThroughIdentity g = forall a b. (a -> b) -> g a -> g b
type Distributive_MonadicDistribution g = forall a m. T.Monad m => m (g a) -> g (m a)
type Distributive_MonadicCollection g = forall a b m. T.Monad m => (a -> g b) -> m a -> g (m b)

lawsDistributive :: Article
lawsDistributive = Article Documented
  Editorial
  [ Spec ''Distributive_Identity $
      Law "Identity" [] $
        method "distribute" .:. fn QIdentity =:= method "fmap" :@ fn QIdentity
  , Spec ''Distributive_Collection $
      Law "Collection" [ForAll ("f" :| [])] $
        method "collect" :@ "f" =:= method "distribute" .:. at "f" Functor "fmap" :@ "f"
  , Spec ''Distributive_Distribution $
      Law "Distribution" [] $
        method "distribute" =:= method "collect" :@ fnId
  , Spec ''Distributive_Involution $
      Law "Involution" [] $
        at "f" Distributive "distribute" .:. method "distribute" =:= fnId
  , Spec ''Distributive_Composition $
      Law "Composition" [ForAll ("f" :| [])] $
        method "fmap" :@ at "h" Distributive "distribute" .:. method "collect" :@ "f" =:= fn QGetCompose .:. at (Fixed ''Compose :$ "g" :$ "h") Distributive "collect" :@ (fn QCompose .:. "f")
  , Spec ''Distributive_CollectionThroughIdentity $
      Law "Collection through Identity" [ForAll ("f" :| [])] $
        method "fmap" :@ "f" =:= fn QRunIdentity .:. at (Fixed ''Identity) Distributive "collect" :@ (fn QIdentity .:. "f")
  , Spec ''Distributive_MonadicDistribution $
      Law "Monadic distribution" [] $
        method "distributeM" =:= method "fmap" :@ fn QUnwrapMonad .:. method "distribute" .:. fn QWrapMonad
  , Spec ''Distributive_MonadicCollection $
      Law "Monadic collection" [ForAll ("f" :| [])] $
        method "collectM" :@ "f" =:= method "distributeM" .:. fn QLiftM :@ "f"
  ]

type Representable_Tabulation f = forall a. f a -> f a
type Representable_Indexing f = forall a. (T.Rep f -> a) -> T.Rep f -> a
type Representable_Mapping f = forall a b. (a -> b) -> (T.Rep f -> a) -> f b
type Representable_Injection f = forall a. T.Monad f => a -> f a

lawsRepresentable :: Article
lawsRepresentable = Article Documented
  Editorial
  [ Spec ''Representable_Tabulation $
      Law "Tabulation" [] $ method "tabulate" .:. method "index" =:= fnId
  , Spec ''Representable_Indexing $
      Law "Indexing" [] $ method "index" .:. method "tabulate" =:= fnId
  , Spec ''Representable_Mapping $
      Law "Mapping" [ForAll ("f" :| [])] $
        method "fmap" :@ "f" .:. method "tabulate" =:= method "tabulate" .:. at (Fixed ''(->) :$ (Fixed ''T.Rep :$ "f")) Functor "fmap" :@ "f"
  , Spec ''Representable_Injection $
      Law "Injection" [] $
        method "tabulate" .:. at (Fixed ''(->) :$ (Fixed ''T.Rep :$ "f")) Monad "return" =:= at "f" Monad "return"
  ]

type Adjunction_LeftTriangle f u = forall a. f a -> f a
type Adjunction_RightTriangle f u = forall a. u a -> u a
type Adjunction_Unit f u = forall a. a -> u (f a)
type Adjunction_Counit f u = forall a. f (u a) -> a
type Adjunction_LeftAdjunct f u = forall a b. (f a -> b) -> a -> u b
type Adjunction_RightAdjunct f u = forall a b. (a -> u b) -> f a -> b
type Adjunction_RoundTrip f u = forall a b. (f a -> b) -> f a -> b
type Adjunction_ReverseRoundTrip f u = forall a b. (a -> u b) -> a -> u b
type Adjunction_RightAdjunctOfUnit f u = forall a. f a -> f a
type Adjunction_LeftAdjunctOfCounit f u = forall a. u a -> u a

lawsAdjunction :: Article
lawsAdjunction = Article Documented
  Editorial
  [ Spec ''Adjunction_LeftTriangle $
      Law "Left triangle" [] $ method "counit" .:. at "f" Functor "fmap" :@ method "unit" =:= fnId
  , Spec ''Adjunction_RightTriangle $
      Law "Right triangle" [] $ at "u" Functor "fmap" :@ method "counit" .:. method "unit" =:= fnId
  , Spec ''Adjunction_Unit $
      Law "Unit" [] $
        method "unit" =:= method "leftAdjunct" :@ fnId
  , Spec ''Adjunction_Counit $
      Law "Counit" [] $
        method "counit" =:= method "rightAdjunct" :@ fnId
  , Spec ''Adjunction_LeftAdjunct $
      Law "Left adjunct" [ForAll ("f" :| [])] $
        method "leftAdjunct" :@ "f" =:= at "u" Functor "fmap" :@ "f" .:. method "unit"
  , Spec ''Adjunction_RightAdjunct $
      Law "Right adjunct" [ForAll ("f" :| [])] $
        method "rightAdjunct" :@ "f" =:= method "counit" .:. at "f" Functor "fmap" :@ "f"
  , Spec ''Adjunction_RoundTrip $
      Law "Round trip" [] $
        method "rightAdjunct" .:. method "leftAdjunct" =:= fnId
  , Spec ''Adjunction_ReverseRoundTrip $
      Law "Reverse round trip" [] $
        method "leftAdjunct" .:. method "rightAdjunct" =:= fnId
  , Spec ''Adjunction_RightAdjunctOfUnit $
      Law "Right adjunct of unit" [] $
        method "rightAdjunct" :@ method "unit" =:= fnId
  , Spec ''Adjunction_LeftAdjunctOfCounit $
      Law "Left adjunct of counit" [] $
        method "leftAdjunct" :@ method "counit" =:= fnId
  ]

type ContraRepresentable_Tabulation f = forall a. f a -> f a
type ContraRepresentable_Indexing f = forall a. (a -> T.ContraRep f) -> a -> T.ContraRep f
type ContraRepresentable_Mapping f = forall a b. (a -> b) -> (b -> T.ContraRep f) -> f a
type ContraRepresentable_MappingWithRep f = forall a b. (a -> Either b (T.ContraRep f)) -> f b -> f a

lawsContraRepresentable :: Article
lawsContraRepresentable = Article Documented
  (ForLaw "Mapping with a representation")
  [ Spec ''ContraRepresentable_Tabulation $
      Law "Tabulation" [] $ method "tabulate" .:. method "index" =:= fnId
  , Spec ''ContraRepresentable_Indexing $
      Law "Indexing" [] $ method "index" .:. method "tabulate" =:= fnId
  , Spec ''ContraRepresentable_Mapping $
      Law "Mapping" [ForAll ("f" :| ["g"])] $
        method "contramap" :@ "f" :@ (method "tabulate" :@ "g") =:= method "tabulate" :@ ("g" .:. "f")
  , Spec ''ContraRepresentable_MappingWithRep $
      Law "Mapping with a representation" [ForAll ("f" :| ["p"])] $
        method "contramapWithRep" :@ "f" :@ "p" =:= fn QDollar :@ method "tabulate" :@ (fn QEither :@ (method "index" :@ "p") :@ fnId .:. "f")
  ]

type ContraAdjunction_RoundTrip f g = forall a b. (b -> f a) -> b -> f a
type ContraAdjunction_ReverseRoundTrip f g = forall a b. (a -> g b) -> a -> g b
type ContraAdjunction_Unit f g = forall a. a -> g (f a)
type ContraAdjunction_Counit f g = forall a. a -> f (g a)
type ContraAdjunction_FirstTriangle f g = forall a. f a -> f a
type ContraAdjunction_SecondTriangle f g = forall a. g a -> g a

lawsContraAdjunction :: Article
lawsContraAdjunction = Article Documented
  Editorial
  [ Spec ''ContraAdjunction_RoundTrip $
      Law "Round trip" [] $ method "rightAdjunct" .:. method "leftAdjunct" =:= fnId
  , Spec ''ContraAdjunction_ReverseRoundTrip $
      Law "Reverse round trip" [] $ method "leftAdjunct" .:. method "rightAdjunct" =:= fnId
  , Spec ''ContraAdjunction_Unit $
      Law "Unit" [] $
        method "unit" =:= method "leftAdjunct" :@ fnId
  , Spec ''ContraAdjunction_Counit $
      Law "Counit" [] $
        method "counit" =:= method "rightAdjunct" :@ fnId
  , Spec ''ContraAdjunction_FirstTriangle $
      Law "First triangle" [] $
        method "rightAdjunct" :@ method "unit" =:= fnId
  , Spec ''ContraAdjunction_SecondTriangle $
      Law "Second triangle" [] $
        method "leftAdjunct" :@ method "counit" =:= fnId
  ]

type ComonadApply_Extraction w = forall a b. w (a -> b) -> w a -> b
type ComonadApply_KeepLeft w = forall a b. w a -> w b -> w a
type ComonadApply_KeepRight w = forall a b. w a -> w b -> w b
type ComonadApply_Composition w = forall a b c. w (b -> c) -> w (a -> b) -> w a -> w c
type ComonadApply_Duplication w = forall a b. w (a -> b) -> w a -> w (w b)
type ComonadApply_AgreementWithApplicative w = forall a b. T.Applicative w => w (a -> b) -> w a -> w b

lawsComonadApply :: Article
lawsComonadApply = Article Documented
  (ForLaw "Duplication")
  [ Spec ''ComonadApply_Extraction $
      Law "Extraction" [ForAll ("p" :| ["q"])] $
        method "extract" :@ (method "<@>" :@ "p" :@ "q") =:=
          method "extract" :@ "p" :@ (method "extract" :@ "q")
  , Spec ''ComonadApply_KeepLeft $
      Law "Keep left" [ForAll ("a" :| ["b"])] $
        method "<@" :@ "a" :@ "b" =:= method "<@>" :@ (fn QConst `mappedOver` "a") :@ "b"
  , Spec ''ComonadApply_KeepRight $
      Law "Keep right" [ForAll ("a" :| ["b"])] $
        method "@>" :@ "a" :@ "b" =:= method "<@>" :@ (fn QConst :@ fnId `mappedOver` "a") :@ "b"
  , Spec ''ComonadApply_Composition $
      Law "Composition" [ForAll ("u" :| ["v", "w"])] $
        method "<@>" :@ (method "<@>" :@ (fn QDot `mappedOver` "u") :@ "v") :@ "w" =:= method "<@>" :@ "u" :@ (method "<@>" :@ "v" :@ "w")
  , Spec ''ComonadApply_Duplication $
      Law "Duplication" [ForAll ("p" :| ["q"])] $
        method "duplicate" :@ (method "<@>" :@ "p" :@ "q") =:=
          method "<@>" :@ (method "<@>" `mappedOver` (method "duplicate" :@ "p")) :@ (method "duplicate" :@ "q")
  , Spec ''ComonadApply_AgreementWithApplicative $
      Law "Agreement with Applicative" [] $
        at "w" Applicative "<*>" =:= method "<@>"
  ]

type ComonadEnv_StableEnvironment e w = forall a b. (a -> b) -> w a -> e
type ComonadEnv_Extension e w = forall a b. (w a -> b) -> w a -> e

lawsComonadEnv :: Article
lawsComonadEnv = Article Unspecified
  Editorial
  [ Spec ''ComonadEnv_StableEnvironment $
      Law "Stable environment" [ForAll ("f" :| ["w"])] $
        method "ask" :@ (method "fmap" :@ "f" :@ "w") =:= method "ask" :@ "w"
  , Spec ''ComonadEnv_Extension $
      Law "Extension" [ForAll ("f" :| ["w"])] $
        method "ask" :@ (method "extend" :@ "f" :@ "w") =:= method "ask" :@ "w"
  ]

type ComonadStore_CurrentPosition s w = forall a. w a -> a
type ComonadStore_AfterMoving s w = forall a. s -> w a -> s
type ComonadStore_ObservationAfterMoving s w = forall a. s -> w a -> a
type ComonadStore_LastMoveWins s w = forall a. s -> s -> w a -> w a
type ComonadStore_StayPut s w = forall a. w a -> w a
type ComonadStore_Peeks s w = forall a. (s -> s) -> w a -> a
type ComonadStore_Seeks s w = forall a. (s -> s) -> w a -> w a
type ComonadStore_Experiment s w = forall a f. T.Functor f => (s -> f s) -> w a -> f a

lawsComonadStore :: Article
lawsComonadStore = Article Unspecified
  Editorial
  [ Spec ''ComonadStore_CurrentPosition $
      Law "Current position" [ForAll ("w" :| [])] $
        method "peek" :@ (method "pos" :@ "w") :@ "w" =:= method "extract" :@ "w"
  , Spec ''ComonadStore_AfterMoving $
      Law "After moving" [ForAll ("s" :| ["w"])] $
        method "pos" :@ (method "seek" :@ "s" :@ "w") =:= "s"
  , Spec ''ComonadStore_ObservationAfterMoving $
      Law "Observation after moving" [ForAll ("s" :| ["w"])] $
        method "extract" :@ (method "seek" :@ "s" :@ "w") =:= method "peek" :@ "s" :@ "w"
  , Spec ''ComonadStore_LastMoveWins $
      Law "Last move wins" [ForAll ("s" :| ["t"])] $
        method "seek" :@ "s" .:. method "seek" :@ "t" =:= method "seek" :@ "s"
  , Spec ''ComonadStore_StayPut $
      Law "Stay put" [ForAll ("w" :| [])] $
        method "seek" :@ (method "pos" :@ "w") :@ "w" =:= "w"
  , Spec ''ComonadStore_Peeks $
      Law "Relative peek" [ForAll ("f" :| ["w"])] $
        method "peeks" :@ "f" :@ "w" =:= method "peek" :@ ("f" :@ (method "pos" :@ "w")) :@ "w"
  , Spec ''ComonadStore_Seeks $
      Law "Relative seek" [ForAll ("f" :| ["w"])] $
        method "seeks" :@ "f" :@ "w" =:= method "seek" :@ ("f" :@ (method "pos" :@ "w")) :@ "w"
  , Spec ''ComonadStore_Experiment $
      Law "Observe nearby positions" [ForAll ("f" :| ["w"])] $
        method "experiment" :@ "f" :@ "w" =:= at "f" Functor "fmap" :@ (fn QFlip :@ method "peek" :@ "w") :@ ("f" :@ (method "pos" :@ "w"))
  ]

type ComonadTraced_ZeroDisplacementForAMonoid m w = forall a. T.Monoid m => w a -> a

lawsComonadTraced :: Article
lawsComonadTraced = Article Unspecified
  Editorial
  [ Spec ''ComonadTraced_ZeroDisplacementForAMonoid $
      Law "Zero displacement for a monoid" [ForAll ("w" :| [])] $
        method "trace" :@ at "m" Monoid "mempty" :@ "w" =:= method "extract" :@ "w"
  ]

formOwner :: PresentationId -> ClassId
formOwner ExternalForm{} = error "External identifiers have no local declaration"
formOwner Semigroupal = Apply
formOwner Monoidal = Applicative
formOwner SumPairing = Alt
formOwner SumUnit = Plus
formOwner Join = Bind
formOwner UnitAndJoin = Monad

localSpecs :: PresentationId -> [Spec]
localSpecs ExternalForm{} = error "External identifiers have no local declaration"
localSpecs Semigroupal = lawsSemigroupal
localSpecs Monoidal = lawsMonoidal
localSpecs SumPairing = lawsSumPairing
localSpecs SumUnit = lawsSumUnit
localSpecs Join = lawsJoin
localSpecs UnitAndJoin = lawsUnitAndJoin

type Semigroupal_Naturality f = forall a b c d. (a -> c) -> (b -> d) -> f a -> f b -> f (c,d)
type Semigroupal_Associativity f = forall a b c. f a -> f b -> f c -> f (a,(b,c))

lawsSemigroupal :: [Spec]
lawsSemigroupal =
  [ Spec ''Semigroupal_Naturality $
      Law "Naturality" [ForAll ("f" :| ["g", "x", "y"])] $
          method "fmap" :@ (fn QBoth :@ "f" :@ "g") :@ (Ref (Presented "pair") :@ "x" :@ "y") =:=
            Ref (Presented "pair") :@ (method "fmap" :@ "f" :@ "x") :@ (method "fmap" :@ "g" :@ "y")
  , Spec ''Semigroupal_Associativity $
      Law "Associativity" [ForAll ("x" :| ["y", "z"]), assoc] $
          method "fmap" :@ Ref (LocalName "assoc") :@ (Ref (Presented "pair") :@ (Ref (Presented "pair") :@ "x" :@ "y") :@ "z") =:=
            Ref (Presented "pair") :@ "x" :@ (Ref (Presented "pair") :@ "y" :@ "z")
  ]

type Monoidal_Naturality f = forall a b c d. (a -> c) -> (b -> d) -> f a -> f b -> f (c,d)
type Monoidal_Associativity f = forall a b c. f a -> f b -> f c -> f ((a,b),c)
type Monoidal_LeftUnit f = forall a. f a -> f a
type Monoidal_RightUnit f = forall a. f a -> f a

lawsMonoidal :: [Spec]
lawsMonoidal =
  [ Spec ''Monoidal_Naturality $
      Law "Naturality" [ForAll ("f" :| ["g", "u", "v"])] $
          method "fmap" :@ (fn QBoth :@ "f" :@ "g") :@ (Ref (Presented "pair") :@ "u" :@ "v") =:=
            Ref (Presented "pair") :@ (method "fmap" :@ "f" :@ "u") :@ (method "fmap" :@ "g" :@ "v")
  , Spec ''Monoidal_Associativity $
      Law "Associativity" [ForAll ("u" :| ["v", "w"]),
        Define "assoc" (lam (pairPattern "a" (pairPattern "b" "c"))
          (fn QPair :@ (fn QPair :@ "a" :@ "b") :@ "c"))] $
          method "fmap" :@ Ref (LocalName "assoc") :@ (Ref (Presented "pair") :@ "u" :@ (Ref (Presented "pair") :@ "v" :@ "w")) =:=
            Ref (Presented "pair") :@ (Ref (Presented "pair") :@ "u" :@ "v") :@ "w"
  , Spec ''Monoidal_LeftUnit $
      Law "Left unit" [ForAll ("v" :| [])] $
        method "fmap" :@ fn QSnd :@ (Ref (Presented "pair") :@ Ref (Presented "unit") :@ "v") =:= "v"
  , Spec ''Monoidal_RightUnit $
      Law "Right unit" [ForAll ("u" :| [])] $
        method "fmap" :@ fn QFst :@ (Ref (Presented "pair") :@ "u" :@ Ref (Presented "unit")) =:= "u"
  ]

type SumPairing_Associativity f = forall a b c. f a -> f b -> f c -> f (Either a (Either b c))
type SumPairing_Naturality f = forall a b c d. (a -> c) -> (b -> d) -> f a -> f b -> f (Either c d)

lawsSumPairing :: [Spec]
lawsSumPairing =
  [ Spec ''SumPairing_Associativity $
      Law "Associativity" [ForAll ("u" :| ["v","w"]),assocSum] $
        method "fmap" :@ Ref (LocalName "assocsum") :@ (branch :@ (branch :@ "u" :@ "v") :@ "w") =:=
          branch :@ "u" :@ (branch :@ "v" :@ "w")
  , Spec ''SumPairing_Naturality $
      Law "Naturality" [ForAll ("f" :| ["g","u","v"])] $
        method "fmap" :@ (fn QSplit :@ "f" :@ "g") :@ (branch :@ "u" :@ "v") =:=
          branch :@ ("f" `mappedOver` "u") :@ ("g" `mappedOver` "v")
  ]
  where branch = Ref (Presented "branch")

type SumUnit_LeftUnit f = forall a. f a -> f a
type SumUnit_RightUnit f = forall a. f a -> f a

lawsSumUnit :: [Spec]
lawsSumUnit =
  [ Spec ''SumUnit_LeftUnit $
      Law "Left unit" [ForAll ("v" :| [])] $
        method "fmap" :@ (fn QEither :@ fn QAbsurd :@ fnId) :@ (Ref (Presented "branch") :@ Ref (Presented "none") :@ "v") =:=
          "v"
  , Spec ''SumUnit_RightUnit $
      Law "Right unit" [ForAll ("v" :| [])] $
        method "fmap" :@ (fn QEither :@ fnId :@ fn QAbsurd) :@ (Ref (Presented "branch") :@ "v" :@ Ref (Presented "none")) =:=
          "v"
  ]

type Join_Associativity m = forall a. m (m (m a)) -> m a
type Join_Naturality m = forall a b. (a -> b) -> m (m a) -> m b

lawsJoin :: [Spec]
lawsJoin =
  [ Spec ''Join_Associativity $
      Law "Associativity" [] $
        Ref (Presented "join") .:. Ref (Presented "join") =:= Ref (Presented "join") .:. method "fmap" :@ Ref (Presented "join")
  , Spec ''Join_Naturality $
      Law "Naturality" [ForAll ("f" :| [])] $
        method "fmap" :@ "f" .:. Ref (Presented "join") =:=
          Ref (Presented "join") .:. method "fmap" :@ (method "fmap" :@ "f")
  ]

type UnitAndJoin_LeftUnit m = forall a. m a -> m a
type UnitAndJoin_RightUnit m = forall a. m a -> m a

lawsUnitAndJoin :: [Spec]
lawsUnitAndJoin =
  [ Spec ''UnitAndJoin_LeftUnit $
      Law "Left unit" [] $ Ref (Presented "join") .:. method "pure" =:= fnId
  , Spec ''UnitAndJoin_RightUnit $
      Law "Right unit" [] $
        Ref (Presented "join") .:. method "fmap" :@ method "pure" =:= fnId
  ]

type ApplyTransformation_Naturality f g = forall a b. (forall x. f x -> g x) -> (a -> b) -> f a -> g b
type ApplyTransformation_Application f g = forall a b. (forall x. f x -> g x) -> f (a -> b) -> f a -> g b
type ApplicativeTransformation_Naturality f g = forall a b. (forall x. f x -> g x) -> (a -> b) -> f a -> g b
type ApplicativeTransformation_Application f g = forall a b. (forall x. f x -> g x) -> f (a -> b) -> f a -> g b
type ApplicativeTransformation_PreservesPure f g = forall a. (forall x. f x -> g x) -> a -> g a

-- A proposal owns its equations. The context is the existing
-- dictionary required to elaborate its methods, never the law's owner.
type Crosswalk1_Identity t = forall a. ((a -> Maybe a) -> t a -> Maybe (t a)) -> t a -> Maybe (t a)
type Crosswalk1_Agreement t = forall a b f. T.Align f =>
  ((a -> f b) -> t a -> f (t b)) -> (a -> f b) -> t a -> f (t b)
type Crosswalk1_Sequencing t = forall a f. T.Semialign f =>
  ((f a -> f a) -> t (f a) -> f (t a)) -> (t (f a) -> f (t a)) -> t (f a) -> f (t a)
type Crosswalk1_Mapping t = forall a b f. T.Semialign f =>
  ((a -> f b) -> t a -> f (t b)) -> (t (f b) -> f (t b)) -> (a -> f b) -> t a -> f (t b)

type Bind_Application m = forall a b c. (a -> b -> c) -> m (m a) -> m (m b) -> m c
type Bind_Pairing m = forall a b. (forall x y. m x -> m y -> m (x,y)) -> m (m a) -> m (m b) -> m (a,b)

type Zero_Naturality f = forall a b. (forall x. f x) -> (a -> b) -> f b
type Pair_Unit f = forall a b. (forall x y. f x -> f y -> f (x,y)) -> (forall x. x -> f x) -> a -> b -> f (a,b)
type Pair_RightUnit f = forall a b. (forall x y. f x -> f y -> f (x,y)) -> (forall x. x -> f x) -> f a -> b -> f a
type Pair_LeftUnit f = forall a b. (forall x y. f x -> f y -> f (x,y)) -> (forall x. x -> f x) -> a -> f b -> f b
type Pair_Extraction f = forall a b. (forall x y. f x -> f y -> f (x,y)) -> f a -> f b -> (a,b)
type Pair_Duplication f = forall a b. (forall x y. f x -> f y -> f (x,y)) -> f a -> f b -> f (f (a,b))
type Apply_AgreementWithApplicative f = forall a b. (T.Apply f, T.Applicative f) => f (a -> b) -> f a -> f b
type Pair_Agreement f = forall a b. (forall x y. f (x -> y) -> f x -> f y) ->
  (forall x y. f (x -> y) -> f x -> f y) -> f (a -> b) -> f a -> f b
type Point_Naturality f = forall a b. (forall x. x -> f x) -> (a -> b) -> a -> f b
type Product_Naturality f = forall a b c d. (forall x y. f x -> f y -> f (x,y)) -> (a -> c) -> (b -> d) -> f a -> f b -> f (c,d)
type ZipPair_Diagonal f = forall a. (forall x y. f x -> f y -> f (x,y)) -> f a -> f a
type Sum_Naturality f = forall a b. (forall x. f x -> f x -> f x) -> (a -> b) -> f a -> f a -> f b
type Sum_Idempotence f = forall a. (f a -> f a -> f a) -> f a -> f a
type Sum_LeftUnit f = forall a. (f a -> f a -> f a) -> f a -> f a -> f a
type Sum_RightUnit f = forall a. (f a -> f a -> f a) -> f a -> f a -> f a
type Regular_Choice f = forall a. f a -> f a -> f a -> f a
type LeftSided_Choice f = forall a. f a -> f a -> f a

choices :: NonEmpty AuthoredTerm -> AuthoredTerm
choices (x :| xs) = foldl (\a b -> method "<!>" :@ a :@ b) x xs

proposalSpecs :: [(LawSetId,ClassId,NonEmpty Spec)]
proposalSpecs =
  [ (ExternalSet "SingletonShape", Comonad,
     Spec ''SingletonShape_Duplication
       (Law "Singleton shape" [ForAll ("x" :| [])] $
          method "duplicate" :@ "x" =:= method "<$" :@ "x" :@ "x") :| [])
  , (ExternalSet "One", Functor, Spec ''Point_Naturality
      (Law "Naturality" [ForAll ("point" :| ["g","x"])] $
         "g" `mappedOver` ("point" :@ "x") =:= "point" :@ ("g" :@ "x")) :| [])
  , (ExternalSet "Zero", Functor, Spec ''Zero_Naturality (
          Law "Zero naturality" [ForAll ("zero" :| ["g"])] $
            "g" `mappedOver` "zero" =:= "zero") :|
      [ Spec ''Plus_Invariant $
          Law "Invariant zero" [] $
            at "f" Plus "zero" =:= fn QAbsurd `mappedOver` (at "f" Inplus "reject" :@ fnId)
      , Spec ''Plus_AgreementWithAlternative $
          Law "Agreement with Alternative" [] $
            at "f" Plus "zero" =:= at "f" Alternative "empty" ])
  , (ExternalSet "Product", Functor, Spec ''Product_Naturality
      (Law "Naturality" [ForAll ("pair" :| ["f","g","x","y"])] $
        method "fmap" :@ (fn QBoth :@ "f" :@ "g") :@ ("pair" :@ "x" :@ "y") =:=
          "pair" :@ (method "fmap" :@ "f" :@ "x") :@ (method "fmap" :@ "g" :@ "y")) :|
      [Spec ''Apply_AgreementWithApplicative $
         Law "Agreement with Applicative" [ForAll ("p" :| ["x"])] $
           at "f" Apply "<.>" :@ "p" :@ "x" =:= at "f" Applicative "<*>" :@ "p" :@ "x"
      ,Spec ''Pair_Unit $
         Law "Unit preservation" [ForAll ("pair" :| ["point","a","b"])] $
           "pair" :@ ("point" :@ "a") :@ ("point" :@ "b") =:= "point" :@ (fn QPair :@ "a" :@ "b")
      ,Spec ''Pair_RightUnit $
         Law "Right unit" [ForAll ("pair" :| ["point","x","b"])] $
           fn QFst `mappedOver` ("pair" :@ "x" :@ ("point" :@ "b")) =:= "x"
      ,Spec ''Pair_LeftUnit $
         Law "Left unit" [ForAll ("pair" :| ["point","a","y"])] $
           fn QSnd `mappedOver` ("pair" :@ ("point" :@ "a") :@ "y") =:= "y"
      ,Spec ''Pair_Agreement $
         Law "Agreement of compatible pairings" [ForAll ("apply" :| ["zipApply","p","q"])] $
           "apply" :@ "p" :@ "q" =:= "zipApply" :@ "p" :@ "q"])
  , (ExternalSet "ZipPair", Functor, Spec ''ZipPair_Diagonal
      (Law "Diagonal" [ForAll ("pair" :| ["x"])] $
        fn QFst `mappedOver` ("pair" :@ "x" :@ "x") =:= "x") :| [])
  , (ExternalSet "Sum", Functor, Spec ''Sum_Naturality
      (Law "Naturality" [ForAll ("choose" :| ["f","x","y"])] $
        method "fmap" :@ "f" :@ ("choose" :@ "x" :@ "y") =:=
          "choose" :@ (method "fmap" :@ "f" :@ "x") :@ (method "fmap" :@ "f" :@ "y")) :|
      [ Spec ''Alt_Invariant $
          Law "Invariant choice" [ForAll ("x" :| ["y"])] $
            at "f" Alt "<!>" :@ "x" :@ "y" =:=
              (fn QEither :@ fnId :@ fnId) `mappedOver` (at "f" Inalt "swerved" :@ "x" :@ "y")
      , Spec ''Alt_AgreementWithAlternative $
          Law "Agreement with Alternative" [] $
            at "f" Alt "<!>" =:= at "f" Alternative "<|>" ])
  , (ExternalSet "IdempotentSum", Functor, Spec ''Sum_Idempotence
      (Law "Idempotence" [ForAll ("choose" :| ["x"])] $
        "choose" :@ "x" :@ "x" =:= "x") :| [])
  , (ExternalSet "UnitalSum", Functor, Spec ''Sum_LeftUnit
      (Law "Left unit" [ForAll ("choose" :| ["zero","x"])] $
        "choose" :@ "zero" :@ "x" =:= "x") :|
      [Spec ''Sum_RightUnit
       (Law "Right unit" [ForAll ("choose" :| ["zero","x"])] $
        "choose" :@ "x" :@ "zero" =:= "x")])
  , (ExternalSet "Regular", Alt, Spec ''Regular_Choice
      (Law "Regularity" [ForAll ("x" :| ["y","z"])] $
        choices ("x" :| ["y","x","z","x"]) =:= choices ("x" :| ["y","z","x"])) :| [])
  , (ExternalSet "LeftSidedBand", Alt, Spec ''LeftSided_Choice
      (Law "Left absorption" [ForAll ("x" :| ["y"])] $
        choices ("x" :| ["y","x"]) =:= choices ("x" :| ["y"])) :| [])
  , (ExternalSet "Bind × Apply", Bind, Spec ''Bind_Application
      (Law "Join preserves application" [ForAll ("g" :| ["mma","mmb"])] $
        method "join" :@ (method "liftF2" :@ (method "liftF2" :@ "g") :@ "mma" :@ "mmb") =:=
        method "liftF2" :@ "g" :@ (method "join" :@ "mma") :@ (method "join" :@ "mmb")) :| [])
  , (ExternalSet "ComonadPair", Comonad, Spec ''Pair_Extraction
      (Law "Extraction" [ForAll ("pair" :| ["x","y"])] $
        method "extract" :@ ("pair" :@ "x" :@ "y") =:=
          fn QPair :@ (method "extract" :@ "x") :@ (method "extract" :@ "y")) :|
      [Spec ''Pair_Duplication $
         Law "Duplication" [ForAll ("pair" :| ["x","y"])] $
           method "duplicate" :@ ("pair" :@ "x" :@ "y") =:=
           method "fmap" :@ (fn QUncurry :@ "pair") :@ ("pair" :@ (method "duplicate" :@ "x") :@ (method "duplicate" :@ "y"))])
  , (ExternalSet "BindPair", Bind, Spec ''Bind_Pairing
      (Law "Join preserves pairing" [ForAll ("zip" :| ["mma","mmb"])] $
        method "join" :@ (method "fmap" :@ (fn QUncurry :@ "zip") :@ ("zip" :@ "mma" :@ "mmb")) =:=
        "zip" :@ (method "join" :@ "mma") :@ (method "join" :@ "mmb")) :| [])
  , (ExternalSet "Crosswalk1", Crosswalk,
      Spec ''Crosswalk1_Sequencing
       (Law "Sequencing" [ForAll ("crosswalk1" :| ["sequenceL1"])] $
         "sequenceL1" =:= "crosswalk1" :@ fnId) :|
      [Spec ''Crosswalk1_Identity
       (Law "Identity" [ForAll ("crosswalk1" :| [])] $
         "crosswalk1" :@ fn QJust =:= fn QJust),
       Spec ''Crosswalk1_Agreement
       (Law "Agreement with Crosswalk" [ForAll ("crosswalk1" :| ["f","xs"])] $
         "crosswalk1" :@ "f" :@ "xs" =:= method "crosswalk" :@ "f" :@ "xs"),
       Spec ''Crosswalk1_Mapping
       (Law "Mapping" [ForAll ("crosswalk1" :| ["sequenceL1","f"])] $
         "crosswalk1" :@ "f" =:= "sequenceL1" .:. method "fmap" :@ "f")])
  ]

transformationSpecs :: LawSetId -> (ClassId, NonEmpty Spec)
transformationSpecs ExternalSet{} = error "External identifiers have no local declaration"
transformationSpecs ApplicativeTransformation =
  (Applicative, Spec ''ApplicativeTransformation_Naturality (naturality)
    :| [Spec ''ApplicativeTransformation_Application (application Applicative "<*>"),
        Spec ''ApplicativeTransformation_PreservesPure (preservesPure)])
transformationSpecs ApplyTransformation =
  (Apply, Spec ''ApplyTransformation_Naturality (naturality)
    :| [Spec ''ApplyTransformation_Application (application Apply "<.>")])

naturality, preservesPure :: Statement
application :: ClassId -> Text -> Statement
naturality = Law "Naturality" [ForAll ("t" :| ["f","x"])] $
  "t" :@ (method "fmap" :@ "f" :@ "x") =:= at "g" Functor "fmap" :@ "f" :@ ("t" :@ "x")
application c op = Law "Preserves application" [ForAll ("t" :| ["f","x"])] $
  "t" :@ (method op :@ "f" :@ "x") =:= at "g" c op :@ ("t" :@ "f") :@ ("t" :@ "x")
preservesPure = Law "Preserves pure" [ForAll ("t" :| ["x"])] $
  "t" :@ (method "pure" :@ "x") =:= at "g" Applicative "pure" :@ "x"

lawlessMethods :: ClassId -> Map.Map Text Text
lawlessMethods _ = Map.empty

-- Profunctor strengths
swapE, assocE, unassocE :: Premise Reference
swapE = Define "swapE" (fn QEither :@ fn QRight :@ fn QLeft)
assocE = Define "assocE" (fn QEither :@
  (fn QEither :@ fn QLeft :@ (fn QRight .:. fn QLeft)) :@ (fn QRight .:. fn QRight))
unassocE = Define "unassocE" (fn QEither :@ (fn QLeft .:. fn QLeft) :@
  (fn QEither :@ (fn QLeft .:. fn QRight) :@ fn QRight))

type Costrong_UnfirstSymmetry p = forall a b c. p (a,c) (b,c) -> p a b
type Costrong_UnfirstUnit p = forall a b. p (a,()) b -> p a b
type Costrong_UnfirstSliding p = forall a b c d. (c -> d) -> p (a,d) (b,c) -> p a b
type Costrong_UnfirstReassociation p = forall a b c d. p ((a,c),d) ((b,c),d) -> p a b
type Costrong_UnsecondSymmetry p = forall a b c. p (c,a) (c,b) -> p a b
type Costrong_UnsecondUnit p = forall a b. p ((),a) b -> p a b
type Costrong_UnsecondSliding p = forall a b c d. (c -> d) -> p (d,a) (c,b) -> p a b
type Costrong_UnsecondReassociation p = forall a b c d. p (d,(c,a)) (d,(c,b)) -> p a b

lawsCostrong :: Article
lawsCostrong = Article Documented FullPassage
  [ Spec ''Costrong_UnfirstSymmetry $
      Law "unfirst · symmetry" [] $
        method "unfirst" =:= method "unsecond" .:. method "dimap" :@ fn QSwap :@ fn QSwap
  , Spec ''Costrong_UnfirstUnit $
      Law "unfirst · unit" [] $
        method "lmap" :@ (lam "a" (fn QPair :@ "a" :@ fn QUnit)) =:= method "unfirst" .:. method "rmap" :@ (lam "a" (fn QPair :@ "a" :@ fn QUnit))
  , Spec ''Costrong_UnfirstSliding $
      Law "unfirst · sliding" [ForAll ("f" :| [])] $
        method "unfirst" .:. method "lmap" :@ (fn QSecond :@ "f") =:= method "unfirst" .:. method "rmap" :@ (fn QSecond :@ "f")
  , Spec ''Costrong_UnfirstReassociation $
      Law "unfirst · reassociation" [assoc, unassoc] $
        method "unfirst" .:. method "unfirst" =:= method "unfirst" .:. method "dimap" :@ Ref (LocalName "unassoc") :@ Ref (LocalName "assoc")
  , Spec ''Costrong_UnsecondSymmetry $
      Law "unsecond · symmetry" [] $
        method "unsecond" =:= method "unfirst" .:. method "dimap" :@ fn QSwap :@ fn QSwap
  , Spec ''Costrong_UnsecondUnit $
      Law "unsecond · unit" [] $
        method "lmap" :@ (lam "a" (fn QPair :@ fn QUnit :@ "a")) =:= method "unsecond" .:. method "rmap" :@ (lam "a" (fn QPair :@ fn QUnit :@ "a"))
  , Spec ''Costrong_UnsecondSliding $
      Law "unsecond · sliding" [ForAll ("f" :| [])] $
        method "unsecond" .:. method "lmap" :@ (fn QFirst :@ "f") =:= method "unsecond" .:. method "rmap" :@ (fn QFirst :@ "f")
  , Spec ''Costrong_UnsecondReassociation $
      Law "unsecond · reassociation" [assoc, unassoc] $
        method "unsecond" .:. method "unsecond" =:= method "unsecond" .:. method "dimap" :@ Ref (LocalName "assoc") :@ Ref (LocalName "unassoc")
  ]

type Strong_FirstSymmetry p = forall a b c. p a b -> p (a,c) (b,c)
type Strong_FirstUnit p = forall a b c. p a b -> p (a,c) b
type Strong_FirstSliding p = forall a b c d. (c -> d) -> p a b -> p (a,c) (b,d)
type Strong_FirstReassociation p = forall a b c d. p a b -> p ((a,c),d) ((b,c),d)
type Strong_SecondSymmetry p = forall a b c. p a b -> p (c,a) (c,b)
type Strong_SecondUnit p = forall a b c. p a b -> p (c,a) b
type Strong_SecondSliding p = forall a b c d. (c -> d) -> p a b -> p (c,a) (d,b)
type Strong_SecondReassociation p = forall a b c d. p a b -> p (d,(c,a)) (d,(c,b))

lawsStrong :: Article
lawsStrong = Article Documented FullPassage
  [ Spec ''Strong_FirstSymmetry $
      Law "first' · symmetry" [] $
        method "first'" =:= method "dimap" :@ fn QSwap :@ fn QSwap .:. method "second'"
  , Spec ''Strong_FirstUnit $
      Law "first' · unit" [] $
        method "lmap" :@ fn QFst =:= method "rmap" :@ fn QFst .:. method "first'"
  , Spec ''Strong_FirstSliding $
      Law "first' · sliding" [ForAll ("f" :| [])] $
        method "lmap" :@ (fn QSecondP :@ "f") .:. method "first'" =:= method "rmap" :@ (fn QSecondP :@ "f") .:. method "first'"
  , Spec ''Strong_FirstReassociation $
      Law "first' · reassociation" [assoc, unassoc] $
        method "first'" .:. method "first'" =:= method "dimap" :@ Ref (LocalName "assoc") :@ Ref (LocalName "unassoc") .:. method "first'"
  , Spec ''Strong_SecondSymmetry $
      Law "second' · symmetry" [] $
        method "second'" =:= method "dimap" :@ fn QSwap :@ fn QSwap .:. method "first'"
  , Spec ''Strong_SecondUnit $
      Law "second' · unit" [] $
        method "lmap" :@ fn QSnd =:= method "rmap" :@ fn QSnd .:. method "second'"
  , Spec ''Strong_SecondSliding $
      Law "second' · sliding" [ForAll ("f" :| [])] $
        method "lmap" :@ (fn QFirstP :@ "f") .:. method "second'" =:= method "rmap" :@ (fn QFirstP :@ "f") .:. method "second'"
  , Spec ''Strong_SecondReassociation $
      Law "second' · reassociation" [assoc, unassoc] $
        method "second'" .:. method "second'" =:= method "dimap" :@ Ref (LocalName "unassoc") :@ Ref (LocalName "assoc") .:. method "second'"
  ]

type Choice_LeftSymmetry p = forall a b c. p a b -> p (Either a c) (Either b c)
type Choice_LeftUnit p = forall a b c. p a b -> p a (Either b c)
type Choice_LeftSliding p = forall a b c d. (c -> d) -> p a b -> p (Either a c) (Either b d)
type Choice_LeftReassociation p = forall a b c d. p a b -> p (Either (Either a c) d) (Either (Either b c) d)
type Choice_RightSymmetry p = forall a b c. p a b -> p (Either c a) (Either c b)
type Choice_RightUnit p = forall a b c. p a b -> p a (Either c b)
type Choice_RightSliding p = forall a b c d. (c -> d) -> p a b -> p (Either c a) (Either d b)
type Choice_RightReassociation p = forall a b c d. p a b -> p (Either d (Either c a)) (Either d (Either c b))

lawsChoice :: Article
lawsChoice = Article Documented FullPassage
  [ Spec ''Choice_LeftSymmetry $
      Law "left' · symmetry" [swapE] $
        method "left'" =:= method "dimap" :@ Ref (LocalName "swapE") :@ Ref (LocalName "swapE") .:. method "right'"
  , Spec ''Choice_LeftUnit $
      Law "left' · unit" [] $
        method "rmap" :@ fn QLeft =:= method "lmap" :@ fn QLeft .:. method "left'"
  , Spec ''Choice_LeftSliding $
      Law "left' · sliding" [ForAll ("f" :| [])] $
        method "lmap" :@ (fn QRightArrow :@ "f") .:. method "left'" =:= method "rmap" :@ (fn QRightArrow :@ "f") .:. method "left'"
  , Spec ''Choice_LeftReassociation $
      Law "left' · reassociation" [assocE, unassocE] $
        method "left'" .:. method "left'" =:= method "dimap" :@ Ref (LocalName "assocE") :@ Ref (LocalName "unassocE") .:. method "left'"
  , Spec ''Choice_RightSymmetry $
      Law "right' · symmetry" [swapE] $
        method "right'" =:= method "dimap" :@ Ref (LocalName "swapE") :@ Ref (LocalName "swapE") .:. method "left'"
  , Spec ''Choice_RightUnit $
      Law "right' · unit" [] $
        method "rmap" :@ fn QRight =:= method "lmap" :@ fn QRight .:. method "right'"
  , Spec ''Choice_RightSliding $
      Law "right' · sliding" [ForAll ("f" :| [])] $
        method "lmap" :@ (fn QLeftArrow :@ "f") .:. method "right'" =:= method "rmap" :@ (fn QLeftArrow :@ "f") .:. method "right'"
  , Spec ''Choice_RightReassociation $
      Law "right' · reassociation" [assocE, unassocE] $
        method "right'" .:. method "right'" =:= method "dimap" :@ Ref (LocalName "unassocE") :@ Ref (LocalName "assocE") .:. method "right'"
  ]

type Cochoice_UnleftSymmetry p = forall a b c. p (Either a c) (Either b c) -> p a b
type Cochoice_UnleftUnit p = forall a b. p a (Either b Void) -> p a b
type Cochoice_UnleftSliding p = forall a b c d. (c -> d) -> p (Either a d) (Either b c) -> p a b
type Cochoice_UnleftReassociation p = forall a b c d. p (Either (Either a c) d) (Either (Either b c) d) -> p a b
type Cochoice_UnrightSymmetry p = forall a b c. p (Either c a) (Either c b) -> p a b
type Cochoice_UnrightUnit p = forall a b. p a (Either Void b) -> p a b
type Cochoice_UnrightSliding p = forall a b c d. (c -> d) -> p (Either d a) (Either c b) -> p a b
type Cochoice_UnrightReassociation p = forall a b c d. p (Either d (Either c a)) (Either d (Either c b)) -> p a b

lawsCochoice :: Article
lawsCochoice = Article Documented FullPassage
  [ Spec ''Cochoice_UnleftSymmetry $
      Law "unleft · symmetry" [swapE] $
        method "unleft" =:= method "unright" .:. method "dimap" :@ Ref (LocalName "swapE") :@ Ref (LocalName "swapE")
  , Spec ''Cochoice_UnleftUnit $
      Law "unleft · unit" [] $
        method "rmap" :@ (fn QEither :@ fnId :@ fn QAbsurd) =:= method "unleft" .:. method "lmap" :@ (fn QEither :@ fnId :@ fn QAbsurd)
  , Spec ''Cochoice_UnleftSliding $
      Law "unleft · sliding" [ForAll ("f" :| [])] $
        method "unleft" .:. method "rmap" :@ (fn QRightArrow :@ "f") =:= method "unleft" .:. method "lmap" :@ (fn QRightArrow :@ "f")
  , Spec ''Cochoice_UnleftReassociation $
      Law "unleft · reassociation" [assocE, unassocE] $
        method "unleft" .:. method "unleft" =:= method "unleft" .:. method "dimap" :@ Ref (LocalName "unassocE") :@ Ref (LocalName "assocE")
  , Spec ''Cochoice_UnrightSymmetry $
      Law "unright · symmetry" [swapE] $
        method "unright" =:= method "unleft" .:. method "dimap" :@ Ref (LocalName "swapE") :@ Ref (LocalName "swapE")
  , Spec ''Cochoice_UnrightUnit $
      Law "unright · unit" [] $
        method "rmap" :@ (fn QEither :@ fn QAbsurd :@ fnId) =:= method "unright" .:. method "lmap" :@ (fn QEither :@ fn QAbsurd :@ fnId)
  , Spec ''Cochoice_UnrightSliding $
      Law "unright · sliding" [ForAll ("f" :| [])] $
        method "unright" .:. method "rmap" :@ (fn QLeftArrow :@ "f") =:= method "unright" .:. method "lmap" :@ (fn QLeftArrow :@ "f")
  , Spec ''Cochoice_UnrightReassociation $
      Law "unright · reassociation" [assocE, unassocE] $
        method "unright" .:. method "unright" =:= method "unright" .:. method "dimap" :@ Ref (LocalName "assocE") :@ Ref (LocalName "unassocE")
  ]

type Closed_Sliding p = forall a b c d. (c -> d) -> p a b -> p (d -> a) (c -> b)
type Closed_Currying p = forall a b c d. p a b -> p (c -> d -> a) (c -> d -> b)
type Closed_Unit p = forall a b. p a b -> p a b

lawsClosed :: Article
lawsClosed = Article Documented FullPassage
  [ Spec ''Closed_Sliding $
      Law "Sliding" [ForAll ("f" :| [])] $
        method "lmap" :@ lam "x" ("x" .:. "f") .:. method "closed" =:= method "rmap" :@ lam "x" ("x" .:. "f") .:. method "closed"
  , Spec ''Closed_Currying $
      Law "Currying" [] $
        method "closed" .:. method "closed" =:= method "dimap" :@ fn QUncurry :@ fn QCurry .:. method "closed"
  , Spec ''Closed_Unit $
      Law "Unit" [] $
        method "dimap" :@ fn QConst :@ lam "x" (fn QDollar :@ "x" :@ fn QUnit) .:. method "closed" =:= fnId
  ]

type Traversing_Lifting p = forall a b t. T.Traversable t => p a b -> p (t a) (t b)
type Traversing_Naturality p = forall a b c t. T.Traversable t => (b -> c) -> p a b -> p (t a) (t c)
type Traversing_Composition p = forall a b t u. (T.Traversable t, T.Traversable u) => p a b -> p (t (u a)) (t (u b))
type Traversing_Identity p = forall a b. p a b -> p a b

lawsTraversing :: Article
lawsTraversing = Article Documented FullPassage
  [ Spec ''Traversing_Lifting $
      Law "Lifting" [] $
        method "traverse'" =:= method "wander" :@ at "t" Traversable "traverse"
  , Spec ''Traversing_Naturality $
      Law "Naturality" [ForAll ("f" :| [])] $
        method "traverse'" .:. method "rmap" :@ "f" =:= method "rmap" :@ (at "t" Functor "fmap" :@ "f") .:. method "traverse'"
  , Spec ''Traversing_Composition $
      Law "Composition" [] $
        method "traverse'" .:. method "traverse'" =:= method "dimap" :@ fn QCompose :@ fn QGetCompose .:. method "traverse'"
  , Spec ''Traversing_Identity $
      Law "Identity" [] $
        method "dimap" :@ fn QIdentity :@ fn QRunIdentity .:. method "traverse'" =:= fnId
  ]

type Mapping_Lifting p = forall a b t. T.Functor t => p a b -> p (t a) (t b)
type Mapping_Naturality p = forall a b c t. T.Functor t => (b -> c) -> p a b -> p (t a) (t c)
type Mapping_Composition p = forall a b t u. (T.Functor t, T.Functor u) => p a b -> p (t (u a)) (t (u b))
type Mapping_Identity p = forall a b. p a b -> p a b

lawsMapping :: Article
lawsMapping = Article Documented FullPassage
  [ Spec ''Mapping_Lifting $
      Law "Lifting" [] $
        method "map'" =:= method "roam" :@ at "t" Functor "fmap"
  , Spec ''Mapping_Naturality $
      Law "Naturality" [ForAll ("f" :| [])] $
        method "map'" .:. method "rmap" :@ "f" =:= method "rmap" :@ (at "t" Functor "fmap" :@ "f") .:. method "map'"
  , Spec ''Mapping_Composition $
      Law "Composition" [] $
        method "map'" .:. method "map'" =:= method "dimap" :@ fn QCompose :@ fn QGetCompose .:. method "map'"
  , Spec ''Mapping_Identity $
      Law "Identity" [] $
        method "dimap" :@ fn QIdentity :@ fn QRunIdentity .:. method "map'" =:= fnId
  ]

type ProductProfunctor_Unit p = p () ()
type ProductProfunctor_Application p = forall a b c. p a (b -> c) -> p a b -> p a c

lawsProductProfunctor :: Article
lawsProductProfunctor = Article Unspecified Editorial
  [ Spec ''ProductProfunctor_Unit $
      Law "Unit" [] $
        method "empty" =:= method "purePP" :@ fn QUnit
  , Spec ''ProductProfunctor_Application $
      Law "Application" [ForAll ("f" :| ["x"])] $
        method "****" :@ "f" :@ "x" =:= method "dimap" :@ lam "a" (fn QPair :@ "a" :@ "a") :@ (fn QUncurry :@ fn QDollar) :@ (method "***!" :@ "f" :@ "x")
  ]

type SumProfunctor_Symmetry p = forall a b c d. p a b -> p c d -> p (Either a c) (Either b d)

lawsSumProfunctor :: Article
lawsSumProfunctor = Article Unspecified Editorial
  [ Spec ''SumProfunctor_Symmetry $
      Law "Symmetry" [ForAll ("f" :| ["g"]), swapE] $
        method "+++!" :@ "f" :@ "g" =:= method "dimap" :@ Ref (LocalName "swapE") :@ Ref (LocalName "swapE") :@ (method "+++!" :@ "g" :@ "f")
  ]
