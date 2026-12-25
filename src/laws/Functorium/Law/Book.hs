{-# OPTIONS_GHC -O0 #-}
{-# LANGUAGE TypeFamilies, TypeOperators, FlexibleContexts, OverloadedStrings, RankNTypes, TemplateHaskell #-}

-- | The canonical reading. Arguments of each signature follow the ForAll
-- binders in order. The result is the common type of the conclusion.
module Functorium.Law.Book where

import Data.Functor.Compose (Compose)
import Data.Functor.Identity (Identity)
import Data.List.NonEmpty (NonEmpty (..))
import Data.Text (Text)
import Data.Void (Void)
import Functorium.Identifiers
import Functorium.Law
import Functorium.Law.Author
import qualified Functorium.LawTypes as T
import Language.Haskell.TH (Name)

data Article = Article Coverage Text [Text] [Spec]
data Spec = Spec Status Name Statement

infixl 4 `mappedOver`, <.>
infixr 5 >.>
mappedOver, (<.>), (>.>) :: Expr Reference -> Expr Reference -> Expr Reference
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
assocSum = Define "assocSum" (fn QEither :@
  (fn QEither :@ fn QLeft :@ (fn QRight .:. fn QLeft)) :@ (fn QRight .:. fn QRight))


article :: ClassId -> Article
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

type Functor_Identity = forall a f. T.Functor f => f a -> f a
type Functor_Composition = forall a b c f. T.Functor f => (b -> c) -> (a -> b) -> f a -> f c
type Functor_ConstantMapping = forall a b f. T.Functor f => b -> f a -> f b

lawsFunctor :: Article
lawsFunctor = Article Documented
  "Identity fmap id == id Composition fmap (f . g) == fmap f . fmap g"
  ["Identity implies composition by parametricity. The equations do not encode that argument."]
  [ Spec Stated ''Functor_Identity $
      Law "Identity" [ForAll ("x" :| [])] $ method "fmap" :@ fnId :@ "x" =:= "x"
  , Spec Stated ''Functor_Composition $
      Law "Composition" [ForAll ("g" :| ["f", "x"])] $
        method "fmap" :@ ("g" .:. "f") :@ "x" =:= method "fmap" :@ "g" :@ (method "fmap" :@ "f" :@ "x")
  , Spec Coherence ''Functor_ConstantMapping $
      Law "Constant mapping" [ForAll ("b" :| [])] $
        method "<$" :@ "b" =:= method "fmap" :@ (fn QConst :@ "b")
  ]

type Apply_Composition = forall a b c f. T.Apply f => f (b -> c) -> f (a -> b) -> f a -> f c
type Apply_MapTheArgument = forall a b c f. T.Apply f => f (b -> c) -> (a -> b) -> f a -> f c
type Apply_MapTheResult = forall a b c f. T.Apply f => (b -> c) -> f (a -> b) -> f a -> f c
type Apply_KeepLeft = forall a b f. T.Apply f => f a -> f b -> f a
type Apply_KeepRight = forall a b f. T.Apply f => f a -> f b -> f b
type Apply_BinaryLift = forall a b c f. T.Apply f => (a -> b -> c) -> f a -> f b -> f c

lawsApply :: Article
lawsApply = Article Documented
  "A strong lax semi-monoidal endofunctor."
  []
  [ Spec Stated ''Apply_Composition $
      Law "Composition" [ForAll ("u" :| ["v", "w"])] $
        fn QDot `mappedOver` "u" <.> "v" <.> "w" =:= "u" <.> ("v" <.> "w")
  , Spec Stated ''Apply_MapTheArgument $
      Law "Map the argument" [ForAll ("x" :| ["f", "y"])] $
        "x" <.> ("f" `mappedOver` "y") =:= lam "arg" (fn QDot :@ "arg" :@ "f") `mappedOver` "x" <.> "y"
  , Spec Stated ''Apply_MapTheResult $
      Law "Map the result" [ForAll ("f" :| ["x", "y"])] $
        "f" `mappedOver` ("x" <.> "y") =:= fn QDot :@ "f" `mappedOver` "x" <.> "y"
  , Spec Coherence ''Apply_KeepLeft $
      Law "Keep left" [ForAll ("x" :| ["y"])] $
        method "<." :@ "x" :@ "y" =:= method "<.>" :@ (fn QConst `mappedOver` "x") :@ "y"
  , Spec Coherence ''Apply_KeepRight $
      Law "Keep right" [ForAll ("x" :| ["y"])] $
        method ".>" :@ "x" :@ "y" =:= method "<.>" :@ (fn QConst :@ fnId `mappedOver` "x") :@ "y"
  , Spec Coherence ''Apply_BinaryLift $
      Law "Binary lift" [ForAll ("f" :| ["x", "y"])] $
        method "liftF2" :@ "f" :@ "x" :@ "y" =:= ("f" `mappedOver` "x") <.> "y"
  ]

type Applicative_Identity = forall a f. T.Applicative f => f a -> f a
type Applicative_Composition = forall a b c f. T.Applicative f => f (b -> c) -> f (a -> b) -> f a -> f c
type Applicative_Homomorphism = forall a b f. T.Applicative f => (a -> b) -> a -> f b
type Applicative_Interchange = forall a b f. T.Applicative f => f (a -> b) -> a -> f b
type Applicative_Mapping = forall a b f. T.Applicative f => (a -> b) -> f a -> f b
type Applicative_Application = forall a b f. T.Applicative f => f (a -> b) -> f a -> f b
type Applicative_BinaryLift = forall a b c f. T.Applicative f => (a -> b -> c) -> f a -> f b -> f c
type Applicative_KeepRight = forall a b f. T.Applicative f => f a -> f b -> f b
type Applicative_KeepLeft = forall a b f. T.Applicative f => f a -> f b -> f a

lawsApplicative :: Article
lawsApplicative = Article Documented
  "Interchange u <*> pure y = pure ($ y) <*> u"
  ["The liftA2 interchange generalisation has a universally quantified side condition. We give the ordinary interchange law."]
  [ Spec Stated ''Applicative_Identity $
      Law "Identity" [ForAll ("v" :| [])] $
        method "<*>" :@ (method "pure" :@ fnId) :@ "v" =:= "v"
  , Spec Stated ''Applicative_Composition $
      Law "Composition" [ForAll ("u" :| ["v", "w"])] $
        method "<*>" :@ (method "<*>" :@ (method "<*>" :@ (method "pure" :@ fn QDot) :@ "u") :@ "v") :@ "w" =:=
          method "<*>" :@ "u" :@ (method "<*>" :@ "v" :@ "w")
  , Spec Stated ''Applicative_Homomorphism $
      Law "Homomorphism" [ForAll ("f" :| ["x"])] $
        method "<*>" :@ (method "pure" :@ "f") :@ (method "pure" :@ "x") =:= method "pure" :@ ("f" :@ "x")
  , Spec Stated ''Applicative_Interchange $
      Law "Interchange" [ForAll ("u" :| ["y"])] $
        method "<*>" :@ "u" :@ (method "pure" :@ "y") =:=
          method "<*>" :@ (method "pure" :@ lam "arg" (fn QDollar :@ "arg" :@ "y")) :@ "u"
  , Spec Coherence ''Applicative_Mapping $
      Law "Mapping" [ForAll ("f" :| [])] $
        method "fmap" :@ "f" =:= method "<*>" :@ (method "pure" :@ "f")
  , Spec Coherence ''Applicative_Application $
      Law "Application" [] $
        method "<*>" =:= method "liftA2" :@ fnId
  , Spec Coherence ''Applicative_BinaryLift $
      Law "Binary lift" [ForAll ("f" :| ["x", "y"])] $
        method "liftA2" :@ "f" :@ "x" :@ "y" =:= method "<*>" :@ ("f" `mappedOver` "x") :@ "y"
  , Spec Coherence ''Applicative_KeepRight $
      Law "Keep right" [ForAll ("x" :| [])] $
        method "*>" :@ "x" =:= method "<*>" :@ (method "<$" :@ fnId :@ "x")
  , Spec Coherence ''Applicative_KeepLeft $
      Law "Keep left" [] $
        method "<*" =:= method "liftA2" :@ fn QConst
  ]

type Alt_Associativity = forall a f. T.Alt f => f a -> f a -> f a -> f a
type Alt_MappingPreservesChoice = forall a b f. T.Alt f => (a -> b) -> f a -> f a -> f b
type Alt_AgreementWithAlternative = forall a f. (T.Alt f, T.Alternative f) => f a -> f a -> f a

lawsAlt :: Article
lawsAlt = Article Documented
  "If extended to an Alternative then <!> should equal <|>."
  ["Distribution and left catch are separate conventions. In the optional bind distribution examples the last branch must use n, where the Haddock repeats m."]
  [ Spec Stated ''Alt_Associativity $
      Law "Associativity" [ForAll ("x" :| ["y", "z"])] $
        method "<!>" :@ (method "<!>" :@ "x" :@ "y") :@ "z" =:=
          method "<!>" :@ "x" :@ (method "<!>" :@ "y" :@ "z")
  , Spec Stated ''Alt_MappingPreservesChoice $
      Law "Mapping preserves choice" [ForAll ("f" :| ["x", "y"])] $
        "f" `mappedOver` method "<!>" :@ "x" :@ "y" =:=
          method "<!>" :@ ("f" `mappedOver` "x") :@ ("f" `mappedOver` "y")
  , Spec Coherence ''Alt_AgreementWithAlternative $
      Law "Agreement with Alternative" [] $
        method "<!>" =:= Ref (Qualified Alternative "<|>")
  ]

type Plus_LeftIdentity = forall a f. T.Plus f => f a -> f a
type Plus_RightIdentity = forall a f. T.Plus f => f a -> f a
type Plus_AgreementWithAlternative = forall a f. (T.Plus f, T.Alternative f) => f a

lawsPlus :: Article
lawsPlus = Article Documented
  "If extended to an Alternative then zero should equal empty."
  []
  [ Spec Stated ''Plus_LeftIdentity $
      Law "Left identity" [ForAll ("x" :| [])] $
        method "<!>" :@ method "zero" :@ "x" =:= "x"
  , Spec Stated ''Plus_RightIdentity $
      Law "Right identity" [ForAll ("x" :| [])] $
        method "<!>" :@ "x" :@ method "zero" =:= "x"
  , Spec Coherence ''Plus_AgreementWithAlternative $
      Law "Agreement with Alternative" [] $
        method "zero" =:= Ref (Qualified Alternative "empty")
  ]

type Bind_Associativity = forall a b c m. T.Bind m => m a -> (a -> m b) -> (b -> m c) -> m c
type Bind_Flattening = forall a m. T.Bind m => m (m (m a)) -> m a
type Bind_AgreementWithApply = forall a b m. T.Bind m => m (a -> b) -> m a -> m b
type Bind_AgreementWithJoin = forall a b m. T.Bind m => m a -> (a -> m b) -> m b
type Bind_JoinFromBind = forall a m. T.Bind m => m (m a) -> m a

lawsBind :: Article
lawsBind = Article Documented
  "join = (>>- id) m >>- f = join (fmap f m)"
  []
  [ Spec Stated ''Bind_Associativity $
      Law "Associativity" [ForAll ("m" :| ["f", "g"])] $
        method ">>-" :@ (method ">>-" :@ "m" :@ "f") :@ "g" =:=
          method ">>-" :@ "m" :@ lam "x" (method ">>-" :@ ("f" :@ "x") :@ "g")
  , Spec Stated ''Bind_Flattening $
      Law "Flattening" [] $
        method "join" .:. method "join" =:= method "join" .:. method "fmap" :@ method "join"
  , Spec Stated ''Bind_AgreementWithApply $
      Law "Agreement with Apply" [ForAll ("u" :| ["v"])] $
        "u" <.> "v" =:= method ">>-" :@ "u" :@ lam "f" (method "fmap" :@ "f" :@ "v")
  , Spec Stated ''Bind_AgreementWithJoin $
      Law "Agreement with join" [ForAll ("m" :| ["f"])] $
        method ">>-" :@ "m" :@ "f" =:= method "join" :@ (method "fmap" :@ "f" :@ "m")
  , Spec Coherence ''Bind_JoinFromBind $
      Law "Join from bind" [] $
        method "join" =:= lam "x" (method ">>-" :@ "x" :@ fnId)
  ]

type Monad_LeftIdentity = forall a b m. T.Monad m => a -> (a -> m b) -> m b
type Monad_RightIdentity = forall a m. T.Monad m => m a -> m a
type Monad_Associativity = forall a b c m. T.Monad m => m a -> (a -> m b) -> (b -> m c) -> m c
type Monad_ApplicativeCoherence = forall a b m. T.Monad m => m (a -> b) -> m a -> m b
type Monad_Injection = forall a m. T.Monad m => a -> m a
type Monad_Sequencing = forall a b m. T.Monad m => m a -> m b -> m b
type Monad_Mapping = forall a b m. T.Monad m => (a -> b) -> m a -> m b

lawsMonad :: Article
lawsMonad = Article Documented
  "pure = return"
  ["Identity uses pure via the documented agreement with return."]
  [ Spec Stated ''Monad_LeftIdentity $
      Law "Left identity" [ForAll ("a" :| ["k"])] $
        method ">>=" :@ (method "pure" :@ "a") :@ "k" =:= "k" :@ "a"
  , Spec Stated ''Monad_RightIdentity $
      Law "Right identity" [ForAll ("m" :| [])] $
        method ">>=" :@ "m" :@ method "pure" =:= "m"
  , Spec Stated ''Monad_Associativity $
      Law "Associativity" [ForAll ("m" :| ["f", "g"])] $
        method ">>=" :@ (method ">>=" :@ "m" :@ "f") :@ "g" =:=
          method ">>=" :@ "m" :@ lam "x" (method ">>=" :@ ("f" :@ "x") :@ "g")
  , Spec Coherence ''Monad_ApplicativeCoherence $
      Law "Applicative coherence" [ForAll ("u" :| ["v"])] $
        method "<*>" :@ "u" :@ "v" =:= method ">>=" :@ "u" :@ lam "f" (method "fmap" :@ "f" :@ "v")
  , Spec Coherence ''Monad_Injection $
      Law "Injection" [] $
        method "pure" =:= method "return"
  , Spec Coherence ''Monad_Sequencing $
      Law "Sequencing" [] $
        method ">>" =:= method "*>"
  , Spec Coherence ''Monad_Mapping $
      Law "Mapping" [ForAll ("f" :| ["x"])] $
        method "fmap" :@ "f" :@ "x" =:= method ">>=" :@ "x" :@ (method "return" .:. "f")
  ]

type Alternative_Associativity = forall a f. T.Alternative f => f a -> f a -> f a -> f a
type Alternative_LeftIdentity = forall a f. T.Alternative f => f a -> f a
type Alternative_RightIdentity = forall a f. T.Alternative f => f a -> f a
type Alternative_RepetitionLeastSolutionsSome = forall a f. T.Alternative f => f a -> f [a]
type Alternative_RepetitionLeastSolutionsMany = forall a f. T.Alternative f => f a -> f [a]

lawsAlternative :: Article
lawsAlternative = Article Documented
  "If defined, some and many should be the least solutions of the equations:"
  ["The two recursion equations specify fixed points. Leastness also requires an order on computations."]
  [ Spec Derived ''Alternative_Associativity $
      Law "Associativity" [ForAll ("x" :| ["y", "z"])] $
        method "<|>" :@ (method "<|>" :@ "x" :@ "y") :@ "z" =:=
          method "<|>" :@ "x" :@ (method "<|>" :@ "y" :@ "z")
  , Spec Derived ''Alternative_LeftIdentity $
      Law "Left identity" [ForAll ("x" :| [])] $
        method "<|>" :@ method "empty" :@ "x" =:= "x"
  , Spec Derived ''Alternative_RightIdentity $
      Law "Right identity" [ForAll ("x" :| [])] $
        method "<|>" :@ "x" :@ method "empty" =:= "x"
  , Spec Stated ''Alternative_RepetitionLeastSolutionsSome $
      Law "Repetition (least solutions) · some" [ForAll ("v" :| [])] $
        method "some" :@ "v" =:= method "<*>" :@ (fn QCons `mappedOver` "v") :@ (method "many" :@ "v")
  , Spec Stated ''Alternative_RepetitionLeastSolutionsMany $
      Law "Repetition (least solutions) · many" [ForAll ("v" :| [])] $
        method "many" :@ "v" =:= method "<|>" :@ (method "some" :@ "v") :@ (method "pure" :@ fn QNil)
  ]

type MonadPlus_LeftZero = forall a b m. T.MonadPlus m => (a -> m b) -> m b
type MonadPlus_RightZeroDocumentedExpectation = forall a b m. T.MonadPlus m => m a -> m b
type MonadPlus_MonoidIdentity = forall a m. T.MonadPlus m => m a -> m a
type MonadPlus_Associativity = forall a m. T.MonadPlus m => m a -> m a -> m a -> m a
type MonadPlus_Empty = forall a m. T.MonadPlus m => m a
type MonadPlus_Choice = forall a m. T.MonadPlus m => m a -> m a -> m a

lawsMonadPlus :: Article
lawsMonadPlus = Article Documented
  "mzero >>= f = mzero v >> mzero = mzero"
  ["Right zero is a documented expectation. An effect before failure can remain observable, for example in IO."]
  [ Spec Stated ''MonadPlus_LeftZero $
      Law "Left zero" [ForAll ("k" :| [])] $
        method ">>=" :@ method "mzero" :@ "k" =:= method "mzero"
  , Spec Stated ''MonadPlus_RightZeroDocumentedExpectation $
      Law "Right zero (documented expectation)" [ForAll ("v" :| [])] $
        method ">>" :@ "v" :@ method "mzero" =:= method "mzero"
  , Spec Derived ''MonadPlus_MonoidIdentity $
      Law "Monoid identity" [ForAll ("m" :| [])] $
        Conclusion (method "mplus" :@ method "mzero" :@ "m") "m" [method "mplus" :@ "m" :@ method "mzero"]
  , Spec Derived ''MonadPlus_Associativity $
      Law "Associativity" [ForAll ("x" :| ["y", "z"])] $
        method "mplus" :@ (method "mplus" :@ "x" :@ "y") :@ "z" =:=
          method "mplus" :@ "x" :@ (method "mplus" :@ "y" :@ "z")
  , Spec Coherence ''MonadPlus_Empty $
      Law "Empty" [] $
        method "mzero" =:= method "empty"
  , Spec Coherence ''MonadPlus_Choice $
      Law "Choice" [] $
        method "mplus" =:= method "<|>"
  ]

type MonadFail_LeftZero = forall a b m. T.MonadFail m => String -> (a -> m b) -> m b

lawsMonadFail :: Article
lawsMonadFail = Article Documented
  "fail s >>= f = fail s"
  ["An equation cannot enforce the guidance on raising exceptions or using error."]
  [ Spec Stated ''MonadFail_LeftZero $
      Law "Left zero" [ForAll ("msg" :| ["k"])] $
        method ">>=" :@ (method "fail" :@ "msg") :@ "k" =:= method "fail" :@ "msg"
  ]

type MonadFix_Purity = forall a m. T.MonadFix m => (a -> a) -> m a
type MonadFix_LeftShrinking = forall a b m. T.MonadFix m => m b -> (a -> b -> m a) -> m a
type MonadFix_SlidingStrictH = forall a b m. T.MonadFix m => (a -> b) -> (b -> m a) -> m b
type MonadFix_Nesting = forall a m. T.MonadFix m => (a -> a -> m a) -> m a

lawsMonadFix :: Article
lawsMonadFix = Article Documented
  "Monads having fixed points with a 'knot-tying' semantics."
  ["Sliding assumes a strict function. The checker verifies the types, leaving strictness as a premise."]
  [ Spec Stated ''MonadFix_Purity $
      Law "Purity" [ForAll ("h" :| [])] $
        method "mfix" :@ (method "pure" .:. "h") =:= method "pure" :@ (fn QFix :@ "h")
  , Spec Stated ''MonadFix_LeftShrinking $
      Law "Left shrinking" [ForAll ("a" :| ["f"])] $
        method "mfix" :@ lam "x" (method ">>=" :@ "a" :@ lam "y" ("f" :@ "x" :@ "y")) =:=
          method ">>=" :@ "a" :@ lam "y" (method "mfix" :@ lam "x" ("f" :@ "x" :@ "y"))
  , Spec Stated ''MonadFix_SlidingStrictH $
      Law "Sliding (strict h)" [ForAll ("h" :| ["f"]), Strict "h"] $
        method "mfix" :@ (method "fmap" :@ "h" .:. "f") =:=
          method "fmap" :@ "h" :@ (method "mfix" :@ ("f" .:. "h"))
  , Spec Stated ''MonadFix_Nesting $
      Law "Nesting" [ForAll ("f" :| [])] $
        method "mfix" :@ lam "x" (method "mfix" :@ lam "y" ("f" :@ "x" :@ "y")) =:=
          method "mfix" :@ lam "x" ("f" :@ "x" :@ "x")
  ]

type MonadZip_Naturality = forall a b c d m. T.MonadZip m => (a -> c) -> (b -> d) -> m a -> m b -> m (c,d)
type MonadZip_InformationPreservation = forall a b m. T.MonadZip m => m a -> m b -> (m a,m b)
type MonadZip_Pairing = forall a b m. T.MonadZip m => m a -> m b -> m (a,b)
type MonadZip_Combination = forall a b c m. T.MonadZip m => (a -> b -> c) -> m a -> m b -> m c
type MonadZip_Projections = forall a b m. T.MonadZip m => m (a,b) -> (m a,m b)

lawsMonadZip :: Article
lawsMonadZip = Article Documented
  "Naturality liftM (f *** g) (mzip ma mb) = mzip (liftM f ma) (liftM g mb)"
  ["Here fmap stands for liftM. Recovery requires identical shapes, tested by replacing the elements with ()."]
  [ Spec Stated ''MonadZip_Naturality $
      Law "Naturality" [ForAll ("f" :| ["g", "x", "y"])] $
        method "fmap" :@ (fn QBoth :@ "f" :@ "g") :@ (method "mzip" :@ "x" :@ "y") =:=
          method "mzip" :@ (method "fmap" :@ "f" :@ "x") :@ (method "fmap" :@ "g" :@ "y")
  , Spec Stated ''MonadZip_InformationPreservation $
      Law "Information preservation" [ForAll ("x" :| ["y"]), Assuming (method "<$" :@ fn QUnit :@ "x") (method "<$" :@ fn QUnit :@ "y")] $
        method "munzip" :@ (method "mzip" :@ "x" :@ "y") =:= fn QPair :@ "x" :@ "y"
  , Spec Coherence ''MonadZip_Pairing $
      Law "Pairing" [] $
        method "mzip" =:= method "mzipWith" :@ fn QPair
  , Spec Coherence ''MonadZip_Combination $
      Law "Combination" [ForAll ("f" :| ["x", "y"])] $
        method "mzipWith" :@ "f" :@ "x" :@ "y" =:= (fn QUncurry :@ "f" `mappedOver` (method "mzip" :@ "x" :@ "y"))
  , Spec Coherence ''MonadZip_Projections $
      Law "Projections" [ForAll ("p" :| [])] $
        method "munzip" :@ "p" =:= fn QPair :@ (fn QFst `mappedOver` "p") :@ (fn QSnd `mappedOver` "p")
  ]

type Semigroup_Associativity = forall a. T.Semigroup a => a -> a -> a -> a
type Semigroup_Singleton = forall a. T.Semigroup a => a -> a
type Semigroup_Multiplication = forall a. T.Semigroup a => NonEmpty (NonEmpty a) -> a

lawsSemigroup :: Article
lawsSemigroup = Article Documented
  "Associativity x <> (y <> z) = (x <> y) <> z"
  ["The positive multiplier restriction on stimes needs an ordered numeric premise."]
  [ Spec Stated ''Semigroup_Associativity $
      Law "Associativity" [ForAll ("x" :| ["y", "z"])] $
        method "<>" :@ (method "<>" :@ "x" :@ "y") :@ "z" =:=
          method "<>" :@ "x" :@ (method "<>" :@ "y" :@ "z")
  , Spec Stated ''Semigroup_Singleton $
      Law "Singleton" [] $
        method "sconcat" .:. Ref (Qualified Applicative "pure") =:= fnId
  , Spec Stated ''Semigroup_Multiplication $
      Law "Multiplication" [] $
        method "sconcat" .:. fn QJoin =:= method "sconcat" .:. Ref (Qualified Functor "fmap") :@ method "sconcat"
  ]

type Monoid_LeftIdentity = forall a. T.Monoid a => a -> a
type Monoid_RightIdentity = forall a. T.Monoid a => a -> a
type Monoid_Concatenation = forall a. T.Monoid a => [a] -> a
type Monoid_Singleton = forall a. T.Monoid a => a -> a
type Monoid_Multiplication = forall a. T.Monoid a => [[a]] -> a
type Monoid_Append = forall a. T.Monoid a => a -> a -> a
type Monoid_NonEmptyConcatenation = forall a. T.Monoid a => NonEmpty a -> a

lawsMonoid :: Article
lawsMonoid = Article Documented
  "mappend = (<>)"
  ["Associativity is inherited from Semigroup."]
  [ Spec Stated ''Monoid_LeftIdentity $
      Law "Left identity" [ForAll ("x" :| [])] $
        method "<>" :@ method "mempty" :@ "x" =:= "x"
  , Spec Stated ''Monoid_RightIdentity $
      Law "Right identity" [ForAll ("x" :| [])] $
        method "<>" :@ "x" :@ method "mempty" =:= "x"
  , Spec Stated ''Monoid_Concatenation $
      Law "Concatenation" [ForAll ("xs" :| [])] $
        method "mconcat" :@ "xs" =:=
          Ref (Qualified Foldable "foldr") :@ method "<>" :@ method "mempty" :@ "xs"
  , Spec Stated ''Monoid_Singleton $
      Law "Singleton" [] $
        method "mconcat" .:. Ref (Qualified Applicative "pure") =:= fnId
  , Spec Stated ''Monoid_Multiplication $
      Law "Multiplication" [] $
        method "mconcat" .:. fn QJoin =:= method "mconcat" .:. Ref (Qualified Functor "fmap") :@ method "mconcat"
  , Spec Coherence ''Monoid_Append $
      Law "Append" [] $
        method "mappend" =:= method "<>"
  , Spec Coherence ''Monoid_NonEmptyConcatenation $
      Law "Non-empty concatenation" [] $
        method "mconcat" .:. Ref (Qualified Foldable "toList") =:= method "sconcat"
  ]

type Foldable_RightFold = forall a b t. T.Foldable t => (a -> b -> b) -> b -> t a -> b
type Foldable_LeftFold = forall a b t. T.Foldable t => (b -> a -> b) -> b -> t a -> b
type Foldable_Consistency = forall a t. (T.Foldable t, T.Monoid a) => t a -> a
type Foldable_ListOrder = forall a t. T.Foldable t => t a -> [a]
type Foldable_Mapping = forall a b m t. (T.Foldable t, T.Functor t, T.Monoid m) => (b -> m) -> (a -> b) -> t a -> m

lawsFoldable :: Article
lawsFoldable = Article Documented
  "The Foldable class represents data structures that can be reduced to a summary value one element at a time."
  ["Agreement includes evaluation order and strictness. Equality alone does not check productivity on infinite structures."]
  [ Spec Stated ''Foldable_RightFold $
      Law "Right fold" [ForAll ("f" :| ["z", "t"])] $
        method "foldr" :@ "f" :@ "z" :@ "t" =:=
          fn QAppEndo :@ (method "foldMap" :@ (fn QEndo .:. "f") :@ "t") :@ "z"
  , Spec Stated ''Foldable_LeftFold $
      Law "Left fold" [ForAll ("f" :| ["z", "t"])] $
        method "foldl" :@ "f" :@ "z" :@ "t" =:=
          fn QAppEndo :@ (fn QGetDual :@ (method "foldMap" :@ (fn QDual .:. fn QEndo .:. fn QFlip :@ "f") :@ "t")) :@ "z"
  , Spec Stated ''Foldable_Consistency $
      Law "Consistency" [ForAll ("t" :| [])] $
        method "fold" :@ "t" =:= method "foldMap" :@ fnId :@ "t"
  , Spec Coherence ''Foldable_ListOrder $
      Law "List order" [] $
        method "toList" =:= method "foldr" :@ fn QCons :@ fn QNil
  , Spec Coherence ''Foldable_Mapping $
      Law "Mapping" [ForAll ("f" :| ["g"])] $
        method "foldMap" :@ "f" .:. Ref (Qualified Functor "fmap") :@ "g" =:= method "foldMap" :@ ("f" .:. "g")
  ]

type Foldable1_ConsistencyForMonoids = forall a b t. (T.Foldable1 t, T.Monoid b) => (a -> b) -> t a -> b
type Foldable1_Reduction = forall a t. (T.Foldable1 t, T.Semigroup a) => t a -> a
type Foldable1_Order = forall a b t. (T.Foldable1 t, T.Semigroup b) => (a -> b) -> t a -> b
type Foldable1_NonEmptyOrder = forall a t. T.Foldable1 t => t a -> [a]

lawsFoldable1 :: Article
lawsFoldable1 = Article Descriptive
  "Non-empty data structures that can be folded."
  ["The consistency with foldMap needs a Monoid. The non-empty reductions need only a Semigroup."]
  [ Spec Coherence ''Foldable1_ConsistencyForMonoids $
      Law "Consistency for monoids" [ForAll ("f" :| ["t"])] $
        method "foldMap1" :@ "f" :@ "t" =:= method "foldMap" :@ "f" :@ "t"
  , Spec Coherence ''Foldable1_Reduction $
      Law "Reduction" [ForAll ("t" :| [])] $
        method "fold1" :@ "t" =:= method "foldMap1" :@ fnId :@ "t"
  , Spec Coherence ''Foldable1_Order $
      Law "Order" [ForAll ("f" :| ["t"])] $
        method "foldMap1" :@ "f" :@ "t" =:=
          Ref (Qualified Semigroup "sconcat") :@ (Ref (Qualified Functor "fmap") :@ "f" :@ (method "toNonEmpty" :@ "t"))
  , Spec Coherence ''Foldable1_NonEmptyOrder $
      Law "Non-empty order" [] $
        method "toList" .:. method "toNonEmpty" =:= method "toList"
  ]

type Traversable_Identity = forall a t. T.Traversable t => t a -> Identity (t a)
type Traversable_Composition = forall a b c f g t. (T.Traversable t, T.Applicative f, T.Applicative g) => (b -> g c) -> (a -> f b) -> t a -> Compose f g (t c)
type Traversable_Naturality = forall a b f g t. (T.Traversable t, T.Applicative f, T.Applicative g) => (forall x. f x -> g x) -> (a -> f b) -> t a -> g (t b)
type Traversable_CoherenceFmap = forall a b t. T.Traversable t => (a -> b) -> t a -> t b
type Traversable_CoherenceFoldMap = forall a b t. (T.Traversable t, T.Monoid b) => (a -> b) -> t a -> b
type Traversable_Sequencing = forall a f t. (T.Traversable t, T.Applicative f) => t (f a) -> f (t a)
type Traversable_TraversalFromSequencing = forall a b f t. (T.Traversable t, T.Applicative f) => (a -> f b) -> t a -> f (t b)
type Traversable_MonadicTraversal = forall a b m t. (T.Traversable t, T.Monad m) => (a -> m b) -> t a -> m (t b)
type Traversable_MonadicSequencing = forall a m t. (T.Traversable t, T.Monad m) => t (m a) -> m (t a)
type Traversable_SequenceIdentity = forall a t. T.Traversable t => t (Identity a) -> Identity (t a)
type Traversable_SequenceComposition = forall a f g t. (T.Traversable t, T.Applicative f, T.Applicative g) => t (f (g a)) -> Compose f g (t a)

lawsTraversable :: Article
lawsTraversable = Article Documented
  "For the class laws see the Laws section of Data.Traversable."
  ["The order of effects must agree with the fold. The applicative laws also give the sequenceA formulation."]
  [ Spec Stated ''Traversable_Identity $
      Law "Identity" [] $ method "traverse" :@ fn QIdentity =:= fn QIdentity
  , Spec Stated ''Traversable_Composition $
      Law "Composition" [ForAll ("g" :| ["f"])] $
        method "traverse" :@ (fn QCompose .:. method "fmap" :@ "g" .:. "f") =:=
          fn QCompose .:. method "fmap" :@ (method "traverse" :@ "g") .:. method "traverse" :@ "f"
  , Spec Stated ''Traversable_Naturality $
      Law "Naturality" [ForAll ("h" :| ["f"]), Transformation ApplicativeTransformation "h"] $
        "h" .:. method "traverse" :@ "f" =:= method "traverse" :@ ("h" .:. "f")
  , Spec Coherence ''Traversable_CoherenceFmap $
      Law "Coherence · fmap" [] $ method "fmap" =:= fn QFmapDefault
  , Spec Coherence ''Traversable_CoherenceFoldMap $
      Law "Coherence · foldMap" [] $ method "foldMap" =:= fn QFoldMapDefault
  , Spec Coherence ''Traversable_Sequencing $
      Law "Sequencing" [] $
        method "sequenceA" =:= method "traverse" :@ fnId
  , Spec Coherence ''Traversable_TraversalFromSequencing $
      Law "Traversal from sequencing" [ForAll ("f" :| [])] $
        method "traverse" :@ "f" =:= method "sequenceA" .:. method "fmap" :@ "f"
  , Spec Coherence ''Traversable_MonadicTraversal $
      Law "Monadic traversal" [] $
        method "mapM" =:= method "traverse"
  , Spec Coherence ''Traversable_MonadicSequencing $
      Law "Monadic sequencing" [] $
        method "sequence" =:= method "sequenceA"
  , Spec Stated ''Traversable_SequenceIdentity $
      Law "Sequence identity" [] $
        method "sequenceA" =:= fn QIdentity .:. method "fmap" :@ fn QRunIdentity
  , Spec Stated ''Traversable_SequenceComposition $
      Law "Sequence composition" [] $
        method "sequenceA" .:. method "fmap" :@ fn QCompose =:=
          fn QCompose .:. method "fmap" :@ method "sequenceA" .:. method "sequenceA"
  ]

type Traversable1_Identity = forall a t. T.Traversable1 t => t a -> Identity (t a)
type Traversable1_NaturalityForApplyTransformations = forall a b f g t. (T.Traversable1 t, T.Apply f, T.Apply g) => (forall x. f x -> g x) -> (a -> f b) -> t a -> g (t b)
type Traversable1_AgreementForCompatibleEffects = forall a b f t. (T.Traversable1 t, T.Apply f, T.Applicative f) => (a -> f b) -> t a -> f (t b)
type Traversable1_Composition = forall a b c f g t. (T.Traversable1 t, T.Apply f, T.Apply g) => (b -> g c) -> (a -> f b) -> t a -> Compose f g (t c)
type Traversable1_Sequencing = forall a f t. (T.Traversable1 t, T.Apply f) => t (f a) -> f (t a)
type Traversable1_TraversalFromSequencing = forall a b f t. (T.Traversable1 t, T.Apply f) => (a -> f b) -> t a -> f (t b)

lawsTraversable1 :: Article
lawsTraversable1 = Article Unspecified
  "class (Foldable1 t, Traversable t) => Traversable1 (t :: Type -> Type) where"
  ["These are the Traversable laws restricted to non-empty structures and Apply. Agreement assumes compatible application operations."]
  [ Spec Proposed ''Traversable1_Identity $
      Law "Identity" [] $ method "traverse1" :@ fn QIdentity =:= fn QIdentity
  , Spec Proposed ''Traversable1_NaturalityForApplyTransformations $
      Law "Naturality for Apply transformations" [ForAll ("h" :| ["f"]), Transformation ApplyTransformation "h"] $
        "h" .:. method "traverse1" :@ "f" =:= method "traverse1" :@ ("h" .:. "f")
  , Spec Coherence ''Traversable1_AgreementForCompatibleEffects $
      Law "Agreement for compatible effects" [ForAll ("f" :| ["t"])] $
        method "traverse1" :@ "f" :@ "t" =:= method "traverse" :@ "f" :@ "t"
  , Spec Proposed ''Traversable1_Composition $
      Law "Composition" [ForAll ("g" :| ["f"])] $
        method "traverse1" :@ (fn QCompose .:. method "fmap" :@ "g" .:. "f") =:=
          fn QCompose .:. method "fmap" :@ (method "traverse1" :@ "g") .:. method "traverse1" :@ "f"
  , Spec Coherence ''Traversable1_Sequencing $
      Law "Sequencing" [] $
        method "sequence1" =:= method "traverse1" :@ fnId
  , Spec Coherence ''Traversable1_TraversalFromSequencing $
      Law "Traversal from sequencing" [ForAll ("f" :| [])] $
        method "traverse1" :@ "f" =:= method "sequence1" .:. method "fmap" :@ "f"
  ]

type Bifunctor_Identity = forall a b p. T.Bifunctor p => p a b -> p a b
type Bifunctor_Composition = forall a b c d e f p. T.Bifunctor p => (b -> c) -> (a -> b) -> (e -> f) -> (d -> e) -> p a d -> p c f
type Bifunctor_SuperclassCoherence = forall a b c p. T.Bifunctor p => (a -> b) -> p c a -> p c b
type Bifunctor_BothArguments = forall a b c d p. T.Bifunctor p => (a -> b) -> (c -> d) -> p a c -> p b d
type Bifunctor_FirstViaBimap = forall a b c p. T.Bifunctor p => (a -> b) -> p a c -> p b c
type Bifunctor_FirstIdentity = forall a b p. T.Bifunctor p => p a b -> p a b
type Bifunctor_SecondViaBimap = forall a b c p. T.Bifunctor p => (a -> b) -> p c a -> p c b
type Bifunctor_SecondIdentity = forall a b p. T.Bifunctor p => p a b -> p a b

lawsBifunctor :: Article
lawsBifunctor = Article Documented
  "The second method must agree with fmap: second ≡ fmap"
  []
  [ Spec Stated ''Bifunctor_Identity $
      Law "Identity" [] $ method "bimap" :@ fnId :@ fnId =:= fnId
  , Spec Derived ''Bifunctor_Composition $
      Law "Composition" [ForAll ("f" :| ["g", "h", "i"])] $
        method "bimap" :@ ("f" .:. "g") :@ ("h" .:. "i") =:=
          method "bimap" :@ "f" :@ "h" .:. method "bimap" :@ "g" :@ "i"
  , Spec Coherence ''Bifunctor_SuperclassCoherence $
      Law "Superclass coherence" [] $ method "second" =:= Ref (Qualified Functor "fmap")
  , Spec Coherence ''Bifunctor_BothArguments $
      Law "Both arguments" [ForAll ("f" :| ["g"])] $
        method "bimap" :@ "f" :@ "g" =:= method "first" :@ "f" .:. method "second" :@ "g"
  , Spec Coherence ''Bifunctor_FirstViaBimap $
      Law "first via bimap" [ForAll ("f" :| [])] $
        method "first" :@ "f" =:= method "bimap" :@ "f" :@ fnId
  , Spec Stated ''Bifunctor_FirstIdentity $
      Law "first identity" [] $
        method "first" :@ fnId =:= fnId
  , Spec Coherence ''Bifunctor_SecondViaBimap $
      Law "second via bimap" [ForAll ("f" :| [])] $
        method "second" :@ "f" =:= method "bimap" :@ fnId :@ "f"
  , Spec Stated ''Bifunctor_SecondIdentity $
      Law "second identity" [] $
        method "second" :@ fnId =:= fnId
  ]

type Bifoldable_Reduction = forall m p. (T.Bifoldable p, T.Monoid m) => p m m -> m
type Bifoldable_RightFold = forall a b m p. (T.Bifoldable p, T.Monoid m) => (a -> m) -> (b -> m) -> p a b -> m
type Bifoldable_WithBifunctor = forall a b m p. (T.Bifoldable p, T.Monoid m, T.Bifunctor p) => (a -> m) -> (b -> m) -> p a b -> m
type Bifoldable_RightFoldViaEndo = forall a b c p. T.Bifoldable p => (a -> c -> c) -> (b -> c -> c) -> c -> p a b -> c
type Bifoldable_LeftFoldWithFoldable = forall a b c p. (T.Bifoldable p, T.Foldable (p a)) => (c -> b -> c) -> c -> p a b -> c
type Bifoldable_RightFoldWithFoldable = forall a b c p. (T.Bifoldable p, T.Foldable (p a)) => (b -> c -> c) -> c -> p a b -> c
type Bifoldable_ReductionWithFoldable = forall a b m p. (T.Bifoldable p, T.Monoid m, T.Foldable (p a)) => (b -> m) -> p a b -> m

lawsBifoldable :: Article
lawsBifoldable = Article Documented
  "bifold ≡ bifoldMap id id"
  ["The fold with bimap assumes both instances. Use (<>) for mappend. Agreements with Foldable are up to laziness."]
  [ Spec Stated ''Bifoldable_Reduction $
      Law "Reduction" [] $ method "bifold" =:= method "bifoldMap" :@ fnId :@ fnId
  , Spec Stated ''Bifoldable_RightFold $
      Law "Right fold" [ForAll ("f" :| ["g"])] $
        method "bifoldMap" :@ "f" :@ "g" =:=
          method "bifoldr" :@ (Ref (Qualified Semigroup "<>") .:. "f") :@ (Ref (Qualified Semigroup "<>") .:. "g") :@ Ref (Qualified Monoid "mempty")
  , Spec Coherence ''Bifoldable_WithBifunctor $
      Law "With Bifunctor" [ForAll ("f" :| ["g"])] $
        method "bifoldMap" :@ "f" :@ "g" =:=
          method "bifold" .:. Ref (Qualified Bifunctor "bimap") :@ "f" :@ "g"
  , Spec Stated ''Bifoldable_RightFoldViaEndo $
      Law "Right fold via Endo" [ForAll ("f" :| ["g", "z", "t"])] $
        method "bifoldr" :@ "f" :@ "g" :@ "z" :@ "t" =:=
          fn QAppEndo :@ (method "bifoldMap" :@ (fn QEndo .:. "f") :@ (fn QEndo .:. "g") :@ "t") :@ "z"
  , Spec Coherence ''Bifoldable_LeftFoldWithFoldable $
      Law "Left fold with Foldable" [] $
        method "bifoldl" :@ fn QConst =:= Ref (Qualified Foldable "foldl")
  , Spec Coherence ''Bifoldable_RightFoldWithFoldable $
      Law "Right fold with Foldable" [] $
        method "bifoldr" :@ (fn QFlip :@ fn QConst) =:= Ref (Qualified Foldable "foldr")
  , Spec Coherence ''Bifoldable_ReductionWithFoldable $
      Law "Reduction with Foldable" [] $
        method "bifoldMap" :@ (fn QConst :@ Ref (Qualified Monoid "mempty")) =:= Ref (Qualified Foldable "foldMap")
  ]

type Bitraversable_Identity = forall a b t. T.Bitraversable t => t a b -> Identity (t a b)
type Bitraversable_NaturalityForApplicativeTransformations = forall a b c d f g t. (T.Bitraversable t, T.Applicative f, T.Applicative g) => (forall x. f x -> g x) -> (a -> f c) -> (b -> f d) -> t a b -> g (t c d)
type Bitraversable_Composition = forall a b c d e f g h t. (T.Bitraversable t, T.Applicative f, T.Applicative g) => (c -> g e) -> (a -> f c) -> (d -> g h) -> (b -> f d) -> t a b -> Compose f g (t e h)
type Bitraversable_Sequencing = forall a b f t. (T.Bitraversable t, T.Applicative f) => t (f a) (f b) -> f (t a b)
type Bitraversable_TraversalFromSequencing = forall a b c d f t. (T.Bitraversable t, T.Applicative f) => (a -> f c) -> (b -> f d) -> t a b -> f (t c d)
type Bitraversable_Mapping = forall a b c d t. T.Bitraversable t => (a -> c) -> (b -> d) -> t a b -> Identity (t c d)
type Bitraversable_Folding = forall a b m t. (T.Bitraversable t, T.Monoid m) => (a -> m) -> (b -> m) -> t a b -> m
type Bitraversable_WithTraversable = forall a b c f t. (T.Bitraversable t, T.Traversable (t a), T.Applicative f) => (b -> f c) -> t a b -> f (t a c)

lawsBitraversable :: Article
lawsBitraversable = Article Documented
  "traverse ≡ bitraverse pure"
  ["Agreement with Traversable assumes an instance for the partially applied type and holds up to laziness."]
  [ Spec Stated ''Bitraversable_Identity $
      Law "Identity" [] $
        method "bitraverse" :@ fn QIdentity :@ fn QIdentity =:= fn QIdentity
  , Spec Stated ''Bitraversable_NaturalityForApplicativeTransformations $
      Law "Naturality for applicative transformations" [ForAll ("h" :| ["f", "g"]), Transformation ApplicativeTransformation "h"] $
        "h" .:. method "bitraverse" :@ "f" :@ "g" =:=
          method "bitraverse" :@ ("h" .:. "f") :@ ("h" .:. "g")
  , Spec Stated ''Bitraversable_Composition $
      Law "Composition" [ForAll ("h" :| ["f", "k", "g"])] $
        method "bitraverse" :@ (fn QCompose .:. Ref (Qualified Functor "fmap") :@ "h" .:. "f") :@ (fn QCompose .:. Ref (Qualified Functor "fmap") :@ "k" .:. "g") =:=
          fn QCompose .:. Ref (Qualified Functor "fmap") :@ (method "bitraverse" :@ "h" :@ "k") .:. method "bitraverse" :@ "f" :@ "g"
  , Spec Coherence ''Bitraversable_Sequencing $
      Law "Sequencing" [] $
        fn QBisequence =:= method "bitraverse" :@ fnId :@ fnId
  , Spec Coherence ''Bitraversable_TraversalFromSequencing $
      Law "Traversal from sequencing" [ForAll ("f" :| ["g"])] $
        method "bitraverse" :@ "f" :@ "g" =:= fn QBisequence .:. method "bimap" :@ "f" :@ "g"
  , Spec Coherence ''Bitraversable_Mapping $
      Law "Mapping" [ForAll ("f" :| ["g"])] $
        fn QIdentity .:. method "bimap" :@ "f" :@ "g" =:= method "bitraverse" :@ (fn QIdentity .:. "f") :@ (fn QIdentity .:. "g")
  , Spec Coherence ''Bitraversable_Folding $
      Law "Folding" [ForAll ("f" :| ["g"])] $
        method "bifoldMap" :@ "f" :@ "g" =:= fn QGetConst .:. method "bitraverse" :@ (fn QConstCon .:. "f") :@ (fn QConstCon .:. "g")
  , Spec Coherence ''Bitraversable_WithTraversable $
      Law "With Traversable" [] $
        Ref (Qualified Traversable "traverse") =:= method "bitraverse" :@ Ref (Qualified Applicative "pure")
  ]

type Extend_Coassociativity = forall a w. T.Extend w => w a -> w (w (w a))
type Extend_Extension = forall a b c w. T.Extend w => (w b -> c) -> (w a -> b) -> w a -> w c
type Extend_CoherenceExtended = forall a b w. T.Extend w => (w a -> b) -> w a -> w b
type Extend_CoherenceDuplicated = forall a w. T.Extend w => w a -> w (w a)
type Extend_NaturalityOfDuplication = forall a b w. T.Extend w => (a -> b) -> w a -> w (w b)

lawsExtend :: Article
lawsExtend = Article Documented
  "duplicated = extended id"
  []
  [ Spec Derived ''Extend_Coassociativity $
      Law "Coassociativity" [] $
        method "duplicated" .:. method "duplicated" =:=
          method "fmap" :@ method "duplicated" .:. method "duplicated"
  , Spec Derived ''Extend_Extension $
      Law "Extension" [ForAll ("f" :| ["g"])] $
        method "extended" :@ "f" .:. method "extended" :@ "g" =:=
          method "extended" :@ ("f" .:. method "extended" :@ "g")
  , Spec Stated ''Extend_CoherenceExtended $
      Law "Coherence · extended" [ForAll ("f" :| [])] $
        method "extended" :@ "f" =:= method "fmap" :@ "f" .:. method "duplicated"
  , Spec Stated ''Extend_CoherenceDuplicated $
      Law "Coherence · duplicated" [] $ method "duplicated" =:= method "extended" :@ fnId
  , Spec Stated ''Extend_NaturalityOfDuplication $
      Law "Naturality of duplication" [ForAll ("f" :| [])] $
        method "fmap" :@ (method "fmap" :@ "f") .:. method "duplicated" =:= method "duplicated" .:. method "fmap" :@ "f"
  ]

type Comonad_LeftCounit = forall a w. T.Comonad w => w a -> w a
type Comonad_RightCounit = forall a w. T.Comonad w => w a -> w a
type Comonad_Coassociativity = forall a w. T.Comonad w => w a -> w (w (w a))
type Comonad_Coherence = forall a b w. T.Comonad w => (w a -> b) -> w a -> w b
type Comonad_NaturalityOfDuplication = forall a b w. T.Comonad w => (a -> b) -> w a -> w (w b)
type Comonad_Duplication = forall a w. T.Comonad w => w a -> w (w a)
type Comonad_Mapping = forall a b w. T.Comonad w => (a -> b) -> w a -> w b
type Comonad_LeftIdentity = forall a w. T.Comonad w => w a -> w a
type Comonad_RightIdentity = forall a b w. T.Comonad w => (w a -> b) -> w a -> b
type Comonad_Associativity = forall a b c w. T.Comonad w => (w b -> c) -> (w a -> b) -> w a -> w c
type Comonad_NaturalityOfExtraction = forall a b w. T.Comonad w => (a -> b) -> w a -> b

lawsComonad :: Article
lawsComonad = Article Documented
  "extend f = fmap f . duplicate duplicate = extend id fmap f = extend (f . extract)"
  []
  [ Spec Stated ''Comonad_LeftCounit $
      Law "Left counit" [] $ method "extract" .:. method "duplicate" =:= fnId
  , Spec Stated ''Comonad_RightCounit $
      Law "Right counit" [] $
        method "fmap" :@ method "extract" .:. method "duplicate" =:= fnId
  , Spec Stated ''Comonad_Coassociativity $
      Law "Coassociativity" [] $
        method "duplicate" .:. method "duplicate" =:=
          method "fmap" :@ method "duplicate" .:. method "duplicate"
  , Spec Coherence ''Comonad_Coherence $
      Law "Coherence" [ForAll ("f" :| [])] $
        method "extend" :@ "f" =:= method "fmap" :@ "f" .:. method "duplicate"
  , Spec Stated ''Comonad_NaturalityOfDuplication $
      Law "Naturality of duplication" [ForAll ("f" :| [])] $
        method "fmap" :@ (method "fmap" :@ "f") .:. method "duplicate" =:= method "duplicate" .:. method "fmap" :@ "f"
  , Spec Coherence ''Comonad_Duplication $
      Law "Duplication" [] $
        method "duplicate" =:= method "extend" :@ fnId
  , Spec Coherence ''Comonad_Mapping $
      Law "Mapping" [ForAll ("f" :| [])] $
        method "fmap" :@ "f" =:= method "extend" :@ ("f" .:. method "extract")
  , Spec Stated ''Comonad_LeftIdentity $
      Law "Left identity" [] $
        method "extend" :@ method "extract" =:= fnId
  , Spec Stated ''Comonad_RightIdentity $
      Law "Right identity" [ForAll ("f" :| [])] $
        method "extract" .:. method "extend" :@ "f" =:= "f"
  , Spec Stated ''Comonad_Associativity $
      Law "Associativity" [ForAll ("f" :| ["g"])] $
        method "extend" :@ "f" .:. method "extend" :@ "g" =:= method "extend" :@ ("f" .:. method "extend" :@ "g")
  , Spec Stated ''Comonad_NaturalityOfExtraction $
      Law "Naturality of extraction" [ForAll ("f" :| [])] $
        method "extract" .:. method "fmap" :@ "f" =:= "f" .:. method "extract"
  ]

type Semigroupoid_Associativity = forall a b c d p. T.Semigroupoid p => p c d -> p b c -> p a b -> p a d

lawsSemigroupoid :: Article
lawsSemigroupoid = Article Descriptive
  "Category sans id"
  []
  [ Spec Derived ''Semigroupoid_Associativity $
      Law "Associativity" [ForAll ("h" :| ["g", "f"])] $
        method "o" :@ "h" :@ (method "o" :@ "g" :@ "f") =:=
          method "o" :@ (method "o" :@ "h" :@ "g") :@ "f"
  ]

type Category_Associativity = forall a b c d p. T.Category p => p c d -> p b c -> p a b -> p a d
type Category_LeftIdentity = forall a b p. T.Category p => p a b -> p a b
type Category_RightIdentity = forall a b p. T.Category p => p a b -> p a b

lawsCategory :: Article
lawsCategory = Article Documented
  "Associativity f . (g . h) = (f . g) . h"
  []
  [ Spec Stated ''Category_Associativity $
      Law "Associativity" [ForAll ("h" :| ["g", "f"])] $
        method "." :@ "h" :@ (method "." :@ "g" :@ "f") =:=
          method "." :@ (method "." :@ "h" :@ "g") :@ "f"
  , Spec Stated ''Category_LeftIdentity $
      Law "Left identity" [ForAll ("f" :| [])] $ method "." :@ method "id" :@ "f" =:= "f"
  , Spec Stated ''Category_RightIdentity $
      Law "Right identity" [ForAll ("f" :| [])] $ method "." :@ "f" :@ method "id" =:= "f"
  ]

type Arrow_Identity = forall a p. T.Arrow p => p a a
type Arrow_Composition = forall a b c p. T.Arrow p => (a -> b) -> (b -> c) -> p a c
type Arrow_Lifting = forall a b c p. T.Arrow p => (a -> b) -> p (a,c) (b,c)
type Arrow_Sequencing = forall a b c d p. T.Arrow p => p a b -> p b c -> p (a,d) (c,d)
type Arrow_Projection = forall a b c p. T.Arrow p => p a b -> p (a,c) b
type Arrow_Independence = forall a b c d p. T.Arrow p => p a b -> (c -> d) -> p (a,c) (b,d)
type Arrow_Reassociation = forall a b c d p. T.Arrow p => p a b -> p ((a,c),d) (b,(c,d))
type Arrow_Second = forall a b c p. T.Arrow p => p a b -> p (c,a) (c,b)
type Arrow_ParallelComposition = forall a b c d p. T.Arrow p => p a b -> p c d -> p (a,c) (b,d)
type Arrow_Fanout = forall a b c p. T.Arrow p => p a b -> p a c -> p a (b,c)

lawsArrow :: Article
lawsArrow = Article Documented
  "arr id = id arr (f >>> g) = arr f >>> arr g"
  ["Inside arr, id and the arrow combinators act on functions. The outer identity is Category.id."]
  [ Spec Stated ''Arrow_Identity $
      Law "Identity" [] $ method "arr" :@ fnId =:= method "id"
  , Spec Stated ''Arrow_Composition $
      Law "Composition" [ForAll ("f" :| ["g"])] $
        method "arr" :@ ("f" >.> "g") =:= method "arr" :@ "f" >.> method "arr" :@ "g"
  , Spec Stated ''Arrow_Lifting $
      Law "Lifting" [ForAll ("f" :| [])] $
        method "first" :@ (method "arr" :@ "f") =:= method "arr" :@ (fn QFirst :@ "f")
  , Spec Stated ''Arrow_Sequencing $
      Law "Sequencing" [ForAll ("f" :| ["g"])] $
        method "first" :@ ("f" >.> "g") =:= method "first" :@ "f" >.> method "first" :@ "g"
  , Spec Stated ''Arrow_Projection $
      Law "Projection" [ForAll ("f" :| [])] $
        method "first" :@ "f" >.> method "arr" :@ fn QFst =:= method "arr" :@ fn QFst >.> "f"
  , Spec Stated ''Arrow_Independence $
      Law "Independence" [ForAll ("f" :| ["g"])] $
        method "first" :@ "f" >.> method "arr" :@ (fn QBoth :@ fnId :@ "g") =:=
          method "arr" :@ (fn QBoth :@ fnId :@ "g") >.> method "first" :@ "f"
  , Spec Stated ''Arrow_Reassociation $
      Law "Reassociation" [ForAll ("f" :| []), assoc] $
        method "first" :@ (method "first" :@ "f") >.> method "arr" :@ Ref (LocalName "assoc") =:=
          method "arr" :@ Ref (LocalName "assoc") >.> method "first" :@ "f"
  , Spec Coherence ''Arrow_Second $
      Law "Second" [ForAll ("f" :| [])] $
        method "second" :@ "f" =:= method "arr" :@ fn QSwap >.> method "first" :@ "f" >.> method "arr" :@ fn QSwap
  , Spec Coherence ''Arrow_ParallelComposition $
      Law "Parallel composition" [ForAll ("f" :| ["g"])] $
        method "***" :@ "f" :@ "g" =:= method "first" :@ "f" >.> method "second" :@ "g"
  , Spec Coherence ''Arrow_Fanout $
      Law "Fanout" [ForAll ("f" :| ["g"])] $
        method "&&&" :@ "f" :@ "g" =:= method "arr" :@ lam "x" (fn QPair :@ "x" :@ "x") >.> method "***" :@ "f" :@ "g"
  ]

type ArrowChoice_Lifting = forall a b c p. T.ArrowChoice p => (a -> b) -> p (Either a c) (Either b c)
type ArrowChoice_Sequencing = forall a b c d p. T.ArrowChoice p => p a b -> p b c -> p (Either a d) (Either c d)
type ArrowChoice_Injection = forall a b c p. T.ArrowChoice p => p a b -> p a (Either b c)
type ArrowChoice_Independence = forall a b c d p. T.ArrowChoice p => p a b -> (c -> d) -> p (Either a c) (Either b d)
type ArrowChoice_Reassociation = forall a b c d p. T.ArrowChoice p => p a b -> p (Either (Either a c) d) (Either b (Either c d))
type ArrowChoice_Right = forall a b c p. T.ArrowChoice p => p a b -> p (Either c a) (Either c b)
type ArrowChoice_Split = forall a b c d p. T.ArrowChoice p => p a b -> p c d -> p (Either a c) (Either b d)
type ArrowChoice_Fanin = forall a b c p. T.ArrowChoice p => p a c -> p b c -> p (Either a b) c

lawsArrowChoice :: Article
lawsArrowChoice = Article Documented
  "left (arr f) = arr (left f)"
  []
  [ Spec Stated ''ArrowChoice_Lifting $
      Law "Lifting" [ForAll ("f" :| [])] $
        method "left" :@ (method "arr" :@ "f") =:= method "arr" :@ (fn QLeftArrow :@ "f")
  , Spec Stated ''ArrowChoice_Sequencing $
      Law "Sequencing" [ForAll ("f" :| ["g"])] $
        method "left" :@ ("f" >.> "g") =:= method "left" :@ "f" >.> method "left" :@ "g"
  , Spec Stated ''ArrowChoice_Injection $
      Law "Injection" [ForAll ("f" :| [])] $
        "f" >.> method "arr" :@ fn QLeft =:= method "arr" :@ fn QLeft >.> method "left" :@ "f"
  , Spec Stated ''ArrowChoice_Independence $
      Law "Independence" [ForAll ("f" :| ["g"])] $
        method "left" :@ "f" >.> method "arr" :@ (fn QSplit :@ fnId :@ "g") =:=
          method "arr" :@ (fn QSplit :@ fnId :@ "g") >.> method "left" :@ "f"
  , Spec Stated ''ArrowChoice_Reassociation $
      Law "Reassociation" [ForAll ("f" :| []), assocSum] $
        method "left" :@ (method "left" :@ "f") >.> method "arr" :@ Ref (LocalName "assocSum") =:=
          method "arr" :@ Ref (LocalName "assocSum") >.> method "left" :@ "f"
  , Spec Coherence ''ArrowChoice_Right $
      Law "Right" [ForAll ("f" :| []), Define "swap" (method "arr" :@ (fn QEither :@ fn QRight :@ fn QLeft))] $
        method "right" :@ "f" =:= Ref (LocalName "swap") >.> method "left" :@ "f" >.> Ref (LocalName "swap")
  , Spec Coherence ''ArrowChoice_Split $
      Law "Split" [ForAll ("f" :| ["g"])] $
        method "+++" :@ "f" :@ "g" =:= method "left" :@ "f" >.> method "right" :@ "g"
  , Spec Coherence ''ArrowChoice_Fanin $
      Law "Fanin" [ForAll ("f" :| ["g"])] $
        method "|||" :@ "f" :@ "g" =:= method "+++" :@ "f" :@ "g" >.> method "arr" :@ (fn QEither :@ fnId :@ fnId)
  ]

type ArrowApply_Evaluation = forall a b p. T.ArrowApply p => p (a,b) (a,b)
type ArrowApply_InputComposition = forall a b c p. T.ArrowApply p => p a b -> p (p b c,a) c
type ArrowApply_OutputComposition = forall a b c p. T.ArrowApply p => p b c -> p (p a b,a) c

lawsArrowApply :: Article
lawsArrowApply = Article Documented
  "first (arr (g >>>)) >>> app = second g >>> app"
  []
  [ Spec Stated ''ArrowApply_Evaluation $
      Law "Evaluation" [] $
        method "first" :@ (method "arr" :@ lam "x" (method "arr" :@ lam "y" (fn QPair :@ "x" :@ "y"))) >.> method "app" =:=
          method "id"
  , Spec Stated ''ArrowApply_InputComposition $
      Law "Input composition" [ForAll ("g" :| [])] $
        method "first" :@ (method "arr" :@ (fn QThen :@ "g")) >.> method "app" =:=
          method "second" :@ "g" >.> method "app"
  , Spec Stated ''ArrowApply_OutputComposition $
      Law "Output composition" [ForAll ("h" :| [])] $
        method "first" :@ (method "arr" :@ lam "arg" (fn QThen :@ "arg" :@ "h")) >.> method "app" =:=
          method "app" >.> "h"
  ]

type ArrowLoop_Extension = forall a b d p. T.ArrowLoop p => ((a,d) -> (b,d)) -> p a b
type ArrowLoop_LeftTightening = forall a b c d p. T.ArrowLoop p => p a b -> p (b,d) (c,d) -> p a c
type ArrowLoop_RightTightening = forall a b c d p. T.ArrowLoop p => p (a,d) (b,d) -> p b c -> p a c
type ArrowLoop_Sliding = forall a b d e p. T.ArrowLoop p => p (a,d) (b,e) -> (e -> d) -> p a b
type ArrowLoop_Vanishing = forall a b c d p. T.ArrowLoop p => p ((a,c),d) ((b,c),d) -> p a b
type ArrowLoop_Superposing = forall a b c d p. T.ArrowLoop p => p (a,d) (b,d) -> p (c,a) (c,b)

lawsArrowLoop :: Article
lawsArrowLoop = Article Documented
  "extension loop (arr f) = arr (\\b -> fst (fix (\\(c,d) -> f (b,d))))"
  ["The feedback tuple uses a lazy pattern. The printed strict match forces the very pair being tied, even for constant output."]
  [ Spec Corrected ''ArrowLoop_Extension $
      Law "Extension" [ForAll ("f" :| [])] $
        method "loop" :@ (method "arr" :@ "f") =:=
          method "arr" :@ lam "b" (fn QFst :@ (fn QFix :@ lam (Lazy (pairPattern Wildcard "d")) ("f" :@ (fn QPair :@ "b" :@ "d"))))
  , Spec Stated ''ArrowLoop_LeftTightening $
      Law "Left tightening" [ForAll ("h" :| ["f"])] $
        method "loop" :@ (method "first" :@ "h" >.> "f") =:= "h" >.> method "loop" :@ "f"
  , Spec Stated ''ArrowLoop_RightTightening $
      Law "Right tightening" [ForAll ("f" :| ["h"])] $
        method "loop" :@ ("f" >.> method "first" :@ "h") =:= method "loop" :@ "f" >.> "h"
  , Spec Stated ''ArrowLoop_Sliding $
      Law "Sliding" [ForAll ("f" :| ["k"])] $
        method "loop" :@ ("f" >.> method "arr" :@ (fn QBoth :@ fnId :@ "k")) =:=
          method "loop" :@ (method "arr" :@ (fn QBoth :@ fnId :@ "k") >.> "f")
  , Spec Stated ''ArrowLoop_Vanishing $
      Law "Vanishing" [ForAll ("f" :| []), unassoc, assoc] $
        method "loop" :@ (method "loop" :@ "f") =:=
          method "loop" :@ (method "arr" :@ Ref (LocalName "unassoc") >.> "f" >.> method "arr" :@ Ref (LocalName "assoc"))
  , Spec Stated ''ArrowLoop_Superposing $
      Law "Superposing" [ForAll ("f" :| []), assoc, unassoc] $
        method "second" :@ (method "loop" :@ "f") =:=
          method "loop" :@ (method "arr" :@ Ref (LocalName "assoc") >.> method "second" :@ "f" >.> method "arr" :@ Ref (LocalName "unassoc"))
  ]

type ArrowZero_WhenArrowPlusIsPresentLeft = forall a b p. T.ArrowPlus p => p a b -> p a b
type ArrowZero_WhenArrowPlusIsPresentRight = forall a b p. T.ArrowPlus p => p a b -> p a b

lawsArrowZero :: Article
lawsArrowZero = Article Unspecified
  "class Arrow a => ArrowZero (a :: Type -> Type -> Type) where"
  ["ArrowZero alone states no equation. These two identities require ArrowPlus."]
  [ Spec Derived ''ArrowZero_WhenArrowPlusIsPresentLeft $
      Law "When ArrowPlus is present · left" [ForAll ("f" :| [])] $
        Ref (Qualified ArrowPlus "<+>") :@ method "zeroArrow" :@ "f" =:= "f"
  , Spec Derived ''ArrowZero_WhenArrowPlusIsPresentRight $
      Law "When ArrowPlus is present · right" [ForAll ("f" :| [])] $
        Ref (Qualified ArrowPlus "<+>") :@ "f" :@ method "zeroArrow" =:= "f"
  ]

type ArrowPlus_Associativity = forall a b p. T.ArrowPlus p => p a b -> p a b -> p a b -> p a b
type ArrowPlus_Identity = forall a b p. T.ArrowPlus p => p a b -> p a b

lawsArrowPlus :: Article
lawsArrowPlus = Article Descriptive
  "An associative operation with identity zeroArrow."
  []
  [ Spec Derived ''ArrowPlus_Associativity $
      Law "Associativity" [ForAll ("f" :| ["g", "h"])] $
        method "<+>" :@ (method "<+>" :@ "f" :@ "g") :@ "h" =:=
          method "<+>" :@ "f" :@ (method "<+>" :@ "g" :@ "h")
  , Spec Derived ''ArrowPlus_Identity $
      Law "Identity" [ForAll ("f" :| [])] $
        Conclusion (method "<+>" :@ method "zeroArrow" :@ "f") "f" [method "<+>" :@ "f" :@ method "zeroArrow"]
  ]

type Contravariant_Identity = forall a f. T.Contravariant f => f a -> f a
type Contravariant_Composition = forall a b c f. T.Contravariant f => (b -> c) -> (a -> b) -> f c -> f a
type Contravariant_ConstantInput = forall a b f. T.Contravariant f => b -> f b -> f a

lawsContravariant :: Article
lawsContravariant = Article Documented
  "Identity contramap id = id Composition contramap (g . f) = contramap f . contramap g"
  []
  [ Spec Stated ''Contravariant_Identity $
      Law "Identity" [] $ method "contramap" :@ fnId =:= fnId
  , Spec Stated ''Contravariant_Composition $
      Law "Composition" [ForAll ("g" :| ["f"])] $
        method "contramap" :@ ("g" .:. "f") =:= method "contramap" :@ "f" .:. method "contramap" :@ "g"
  , Spec Coherence ''Contravariant_ConstantInput $
      Law "Constant input" [ForAll ("b" :| [])] $
        method ">$" :@ "b" =:= method "contramap" :@ (fn QConst :@ "b")
  ]

type Divise_AssociativityOfSplitting = forall a f. T.Divise f => f a -> f a -> f a -> f a
type Divise_WithCompatibleDivisible = forall a b c f. (T.Divise f, T.Divisible f) => (a -> (b,c)) -> f b -> f c -> f a

lawsDivise :: Article
lawsDivise = Article Documented
  "All instances of Divisible should be instances of Divise with divise = divide."
  ["Splitting duplicates the same input. This specialises the more general Day convolution associativity."]
  [ Spec Derived ''Divise_AssociativityOfSplitting $
      Law "Associativity of splitting" [ForAll ("x" :| ["y", "z"]), bothWith "divise"] $
        Ref (LocalName "both") :@ (Ref (LocalName "both") :@ "x" :@ "y") :@ "z" =:=
          Ref (LocalName "both") :@ "x" :@ (Ref (LocalName "both") :@ "y" :@ "z")
  , Spec Stated ''Divise_WithCompatibleDivisible $
      Law "With compatible Divisible" [] $
        method "divise" =:= Ref (Qualified Divisible "divide")
  ]

type Divisible_AssociativityOfSplitting = forall a f. T.Divisible f => f a -> f a -> f a -> f a
type Divisible_LeftUnit = forall a f. T.Divisible f => f a -> f a
type Divisible_RightUnit = forall a f. T.Divisible f => f a -> f a
type Divisible_Mapping = forall a b f. T.Divisible f => (a -> b) -> f b -> f a

lawsDivisible :: Article
lawsDivisible = Article Descriptive
  "Conquer acts as an identity for combining Divisible functors."
  ["Associativity here is for the monoid induced on consumers of a common input."]
  [ Spec Proposed ''Divisible_AssociativityOfSplitting $
      Law "Associativity of splitting" [ForAll ("x" :| ["y", "z"]), bothWith "divide"] $
        Ref (LocalName "both") :@ (Ref (LocalName "both") :@ "x" :@ "y") :@ "z" =:=
          Ref (LocalName "both") :@ "x" :@ (Ref (LocalName "both") :@ "y" :@ "z")
  , Spec Derived ''Divisible_LeftUnit $
      Law "Left unit" [ForAll ("x" :| []), bothWith "divide"] $
        Ref (LocalName "both") :@ method "conquer" :@ "x" =:= "x"
  , Spec Derived ''Divisible_RightUnit $
      Law "Right unit" [ForAll ("x" :| []), bothWith "divide"] $
        Ref (LocalName "both") :@ "x" :@ method "conquer" =:= "x"
  , Spec Coherence ''Divisible_Mapping $
      Law "Mapping" [ForAll ("f" :| ["x"])] $
        method "contramap" :@ "f" :@ "x" =:= method "divide" :@ lam "a" (fn QPair :@ ("f" :@ "a") :@ fn QUnit) :@ "x" :@ method "conquer"
  ]

type Decide_Reassociation = forall a b c f. T.Decide f => f a -> f b -> f c -> f (Either (Either a b) c)
type Decide_WithCompatibleDecidable = forall a b c f. (T.Decide f, T.Decidable f) => (a -> Either b c) -> f b -> f c -> f a

lawsDecide :: Article
lawsDecide = Article Descriptive
  "The contravariant analogue of Alt."
  ["The comparison with choose requires a compatible Decidable instance."]
  [ Spec Derived ''Decide_Reassociation $
      Law "Reassociation" [ForAll ("x" :| ["y", "z"]), routeWith "decide", assocSum] $
        Ref (LocalName "route") :@ (Ref (LocalName "route") :@ "x" :@ "y") :@ "z" =:=
          method "contramap" :@ Ref (LocalName "assocSum") :@ (Ref (LocalName "route") :@ "x" :@ (Ref (LocalName "route") :@ "y" :@ "z"))
  , Spec Coherence ''Decide_WithCompatibleDecidable $
      Law "With compatible Decidable" [] $
        method "decide" =:= Ref (Qualified Decidable "choose")
  ]

type Conclude_LeftUnit = forall a f. T.Conclude f => f a -> f (Either Void a)
type Conclude_RightUnit = forall a f. T.Conclude f => f a -> f (Either a Void)
type Conclude_AgreementWithDecidable = forall a f. (T.Conclude f, T.Decidable f) => (a -> Void) -> f a

lawsConclude :: Article
lawsConclude = Article Descriptive
  "Conclude acts as an identity with decide"
  ["The informal identities omit the change of input type. The Void branch is eliminated by contramap."]
  [ Spec Corrected ''Conclude_LeftUnit $
      Law "Left unit" [ForAll ("x" :| []), routeWith "decide", noneWith "conclude"] $
        Ref (LocalName "route") :@ Ref (LocalName "none") :@ "x" =:=
          method "contramap" :@ (fn QEither :@ fn QAbsurd :@ fnId) :@ "x"
  , Spec Corrected ''Conclude_RightUnit $
      Law "Right unit" [ForAll ("x" :| []), routeWith "decide", noneWith "conclude"] $
        Ref (LocalName "route") :@ "x" :@ Ref (LocalName "none") =:=
          method "contramap" :@ (fn QEither :@ fnId :@ fn QAbsurd) :@ "x"
  , Spec Coherence ''Conclude_AgreementWithDecidable $
      Law "Agreement with Decidable" [] $
        method "conclude" =:= Ref (Qualified Decidable "lose")
  ]

type Decidable_Reassociation = forall a b c f. T.Decidable f => f a -> f b -> f c -> f (Either (Either a b) c)
type Decidable_LeftUnit = forall a f. T.Decidable f => f a -> f (Either Void a)
type Decidable_RightUnit = forall a f. T.Decidable f => f a -> f (Either a Void)

lawsDecidable :: Article
lawsDecidable = Article Descriptive
  "Acts as identity to choose."
  ["Reassociation transports the nested Either input along its canonical isomorphism."]
  [ Spec Proposed ''Decidable_Reassociation $
      Law "Reassociation" [ForAll ("x" :| ["y", "z"]), routeWith "choose", assocSum] $
        Ref (LocalName "route") :@ (Ref (LocalName "route") :@ "x" :@ "y") :@ "z" =:=
          method "contramap" :@ Ref (LocalName "assocSum") :@ (Ref (LocalName "route") :@ "x" :@ (Ref (LocalName "route") :@ "y" :@ "z"))
  , Spec Derived ''Decidable_LeftUnit $
      Law "Left unit" [ForAll ("x" :| []), routeWith "choose", noneWith "lose"] $
        Ref (LocalName "route") :@ Ref (LocalName "none") :@ "x" =:=
          method "contramap" :@ (fn QEither :@ fn QAbsurd :@ fnId) :@ "x"
  , Spec Derived ''Decidable_RightUnit $
      Law "Right unit" [ForAll ("x" :| []), routeWith "choose", noneWith "lose"] $
        Ref (LocalName "route") :@ "x" :@ Ref (LocalName "none") =:=
          method "contramap" :@ (fn QEither :@ fnId :@ fn QAbsurd) :@ "x"
  ]

type Profunctor_Identity = forall a b p. T.Profunctor p => p a b -> p a b
type Profunctor_Composition = forall a b c d e f p. T.Profunctor p => (b -> c) -> (a -> b) -> (e -> f) -> (d -> e) -> p c d -> p a f
type Profunctor_Coherence = forall a b c d p. T.Profunctor p => (a -> b) -> (c -> d) -> p b c -> p a d
type Profunctor_LmapViaDimap = forall a b c p. T.Profunctor p => (a -> b) -> p b c -> p a c
type Profunctor_LmapIdentity = forall a b p. T.Profunctor p => p a b -> p a b
type Profunctor_RmapViaDimap = forall a b c p. T.Profunctor p => (a -> b) -> p c a -> p c b
type Profunctor_RmapIdentity = forall a b p. T.Profunctor p => p a b -> p a b

lawsProfunctor :: Article
lawsProfunctor = Article Documented
  "dimap f g ≡ lmap f . rmap g"
  []
  [ Spec Stated ''Profunctor_Identity $
      Law "Identity" [] $ method "dimap" :@ fnId :@ fnId =:= fnId
  , Spec Derived ''Profunctor_Composition $
      Law "Composition" [ForAll ("f" :| ["g", "h", "i"])] $
        method "dimap" :@ ("f" .:. "g") :@ ("h" .:. "i") =:=
          method "dimap" :@ "g" :@ "h" .:. method "dimap" :@ "f" :@ "i"
  , Spec Coherence ''Profunctor_Coherence $
      Law "Coherence" [ForAll ("f" :| ["g"])] $
        method "dimap" :@ "f" :@ "g" =:= method "lmap" :@ "f" .:. method "rmap" :@ "g"
  , Spec Coherence ''Profunctor_LmapViaDimap $
      Law "lmap via dimap" [ForAll ("f" :| [])] $
        method "lmap" :@ "f" =:= method "dimap" :@ "f" :@ fnId
  , Spec Stated ''Profunctor_LmapIdentity $
      Law "lmap identity" [] $
        method "lmap" :@ fnId =:= fnId
  , Spec Coherence ''Profunctor_RmapViaDimap $
      Law "rmap via dimap" [ForAll ("f" :| [])] $
        method "rmap" :@ "f" =:= method "dimap" :@ fnId :@ "f"
  , Spec Stated ''Profunctor_RmapIdentity $
      Law "rmap identity" [] $
        method "rmap" :@ fnId =:= fnId
  ]

type Invariant_Identity = forall a f. T.Invariant f => f a -> f a
type Invariant_Composition = forall a b c f. T.Invariant f => (b -> c) -> (c -> b) -> (a -> b) -> (b -> a) -> f a -> f c
type Invariant_WithFunctor = forall a b f. (T.Invariant f, T.Functor f) => (a -> b) -> (b -> a) -> f a -> f b
type Invariant_WithContravariant = forall a b f. (T.Invariant f, T.Contravariant f) => (a -> b) -> (b -> a) -> f a -> f b

lawsInvariant :: Article
lawsInvariant = Article Documented
  "invmap id id = id"
  ["Agreement with fmap or contramap applies to the corresponding induced instance."]
  [ Spec Stated ''Invariant_Identity $
      Law "Identity" [] $ method "invmap" :@ fnId :@ fnId =:= fnId
  , Spec Stated ''Invariant_Composition $
      Law "Composition" [ForAll ("g" :| ["g'", "f", "f'"])] $
        method "invmap" :@ "g" :@ "g'" .:. method "invmap" :@ "f" :@ "f'" =:=
          method "invmap" :@ ("g" .:. "f") :@ ("f'" .:. "g'")
  , Spec Coherence ''Invariant_WithFunctor $
      Law "With Functor" [ForAll ("g" :| ["h"])] $
        method "invmap" :@ "g" :@ "h" =:= Ref (Qualified Functor "fmap") :@ "g"
  , Spec Coherence ''Invariant_WithContravariant $
      Law "With Contravariant" [ForAll ("g" :| ["h"])] $
        method "invmap" :@ "g" :@ "h" =:= Ref (Qualified Contravariant "contramap") :@ "h"
  ]

type Inply_Pairing = forall a b f. T.Inply f => f a -> f b -> f (a,b)
type Inply_Reshaping = forall a b c f. T.Inply f => (a -> b -> c) -> (c -> (a,b)) -> f a -> f b -> f c

lawsInply :: Article
lawsInply = Article Descriptive
  "A simplified version of gather that combines into a tuple."
  ["The class description says both components are used and also says “exactly one”. Pairing uses both components. The equations do not specify how often either is evaluated."]
  [ Spec Coherence ''Inply_Pairing $
      Law "Pairing" [] $ method "gathered" =:= method "gather" :@ fn QPair :@ fnId
  , Spec Coherence ''Inply_Reshaping $
      Law "Reshaping" [ForAll ("f" :| ["g", "x", "y"])] $
        method "gather" :@ "f" :@ "g" :@ "x" :@ "y" =:=
          method "invmap" :@ (fn QUncurry :@ "f") :@ "g" :@ (method "gathered" :@ "x" :@ "y")
  ]

type Inplicative_LeftUnit = forall a f. T.Inplicative f => f a -> f a
type Inplicative_RightUnit = forall a f. T.Inplicative f => f a -> f a

lawsInplicative :: Article
lawsInplicative = Article Descriptive
  "The invariant counterpart of Applicative and Divisible."
  []
  [ Spec Derived ''Inplicative_LeftUnit $
      Law "Left unit" [ForAll ("x" :| [])] $
        method "invmap" :@ fn QSnd :@ (fn QPair :@ fn QUnit) :@ (method "gathered" :@ (method "knot" :@ fn QUnit) :@ "x") =:=
          "x"
  , Spec Derived ''Inplicative_RightUnit $
      Law "Right unit" [ForAll ("x" :| [])] $
        method "invmap" :@ fn QFst :@ lam "a" (fn QPair :@ "a" :@ fn QUnit) :@ (method "gathered" :@ "x" :@ (method "knot" :@ fn QUnit)) =:=
          "x"
  ]

type Inalt_TaggedChoice = forall a b f. T.Inalt f => f a -> f b -> f (Either a b)
type Inalt_Reshaping = forall a b c f. T.Inalt f => (a -> c) -> (b -> c) -> (c -> Either a b) -> f a -> f b -> f c

lawsInalt :: Article
lawsInalt = Article Descriptive
  "it will only ever use exactly one of the options given in order to fulfil its job."
  ["The equations relate the two operations. They do not count evaluations of the branches."]
  [ Spec Coherence ''Inalt_TaggedChoice $
      Law "Tagged choice" [] $
        method "swerved" =:= method "swerve" :@ fn QLeft :@ fn QRight :@ fnId
  , Spec Coherence ''Inalt_Reshaping $
      Law "Reshaping" [ForAll ("l" :| ["r", "split", "x", "y"])] $
        method "swerve" :@ "l" :@ "r" :@ "split" :@ "x" :@ "y" =:=
          method "invmap" :@ (fn QEither :@ "l" :@ "r") :@ "split" :@ (method "swerved" :@ "x" :@ "y")
  ]

type Inplus_LeftUnit = forall a f. T.Inplus f => f a -> f a
type Inplus_RightUnit = forall a f. T.Inplus f => f a -> f a

lawsInplus :: Article
lawsInplus = Article Descriptive
  "The invariant counterpart of Alt and Conclude."
  ["The passage calls this an Alt analogue. The added empty choice corresponds to Plus."]
  [ Spec Derived ''Inplus_LeftUnit $
      Law "Left unit" [ForAll ("x" :| [])] $
        method "invmap" :@ (fn QEither :@ fn QAbsurd :@ fnId) :@ fn QRight :@ (method "swerved" :@ (method "reject" :@ fnId) :@ "x") =:=
          "x"
  , Spec Derived ''Inplus_RightUnit $
      Law "Right unit" [ForAll ("x" :| [])] $
        method "invmap" :@ (fn QEither :@ fnId :@ fn QAbsurd) :@ fn QLeft :@ (method "swerved" :@ "x" :@ (method "reject" :@ fnId)) =:= "x"
  ]

type Internative_InheritedChoice = forall a b f. T.Internative f => f a -> f b -> f (Either a b)
type Internative_InheritedProduct = forall a b f. T.Internative f => f a -> f b -> f (a,b)

lawsInternative :: Article
lawsInternative = Article Descriptive
  "The invariant counterpart to Alternative and Decidable: represents a combination of both Applicative and Alt, or Divisible and Conclude."
  ["These are inherited agreements. The class adds no methods."]
  [ Spec Coherence ''Internative_InheritedChoice $
      Law "Inherited choice" [] $
        method "swerved" =:= method "swerve" :@ fn QLeft :@ fn QRight :@ fnId
  , Spec Coherence ''Internative_InheritedProduct $
      Law "Inherited product" [] $ method "gathered" =:= method "gather" :@ fn QPair :@ fnId
  ]

type Unzip_Projections = forall a b f. T.Unzip f => f (a,b) -> (f a,f b)
type Unzip_Reconstruction = forall a b f. T.Unzip f => f (a,b) -> f (a,b)
type Unzip_Diagonal = forall a f. T.Unzip f => f a -> (f a,f a)

lawsUnzip :: Article
lawsUnzip = Article Documented
  "uncurry zip (unzip xs) ≡ xs"
  ["Recovery after zipping arbitrary shapes can fail when their intersection loses positions."]
  [ Spec Coherence ''Unzip_Projections $
      Law "Projections" [ForAll ("p" :| [])] $
        method "unzip" :@ "p" =:=
          fn QPair :@ (method "fmap" :@ fn QFst :@ "p") :@ (method "fmap" :@ fn QSnd :@ "p")
  , Spec Stated ''Unzip_Reconstruction $
      Law "Reconstruction" [] $
        fn QUncurry :@ method "zip" .:. method "unzip" =:= fnId
  , Spec Stated ''Unzip_Diagonal $
      Law "Diagonal" [ForAll ("x" :| [])] $
        method "unzip" :@ (method "zip" :@ "x" :@ "x") =:= fn QPair :@ "x" :@ "x"
  ]

type Zip_Idempotence = forall a f. T.Zip f => f a -> f (a,a)
type Zip_Symmetry = forall a b f. T.Zip f => f a -> f b -> f (a,b)
type Zip_LeftProjection = forall a f. T.Zip f => f a -> f a
type Zip_RightProjection = forall a f. T.Zip f => f a -> f a
type Zip_Reconstruction = forall a b f. T.Zip f => f (a,b) -> f (a,b)
type Zip_Associativity = forall a b c f. T.Zip f => f a -> f b -> f c -> f (a,(b,c))
type Zip_Combining = forall a b c f. T.Zip f => (a -> b -> c) -> f a -> f b -> f c
type Zip_Absorption = forall a b f. T.Zip f => f a -> f b -> f a
type Zip_Functoriality = forall a b c d f. T.Zip f => (a -> c) -> (b -> d) -> f a -> f b -> f (c,d)
type Zip_UnionOfAnIntersection = forall a b c f. T.Zip f => f a -> f b -> f c -> f (T.These (a,b) c)
type Zip_IntersectionOfAUnion = forall a b c f. T.Zip f => f a -> f b -> f c -> f (T.These (a,c) (b,c))
type Zip_RebuildIntersection = forall a b c f. T.Zip f => f a -> f b -> f c -> f (T.These a b,c)

lawsZip :: Article
lawsZip = Article Documented
  "Associativity zip x (zip y z) ≡ assoc <$> zip (zip x y) z"
  ["The zipWith line needs uncurry f to map a binary function over pairs. The converse distribution with distrThesePair fails on lists."]
  [ Spec Stated ''Zip_Idempotence $
      Law "Idempotence" [ForAll ("xs" :| [])] $
        method "zip" :@ "xs" :@ "xs" =:= method "fmap" :@ lam "x" (fn QPair :@ "x" :@ "x") :@ "xs"
  , Spec Stated ''Zip_Symmetry $
      Law "Symmetry" [ForAll ("xs" :| ["ys"])] $
        method "zip" :@ "xs" :@ "ys" =:= method "fmap" :@ fn QSwap :@ (method "zip" :@ "ys" :@ "xs")
  , Spec Stated ''Zip_LeftProjection $
      Law "Left projection" [ForAll ("x" :| [])] $
        fn QFst `mappedOver` (method "zip" :@ "x" :@ "x") =:= "x"
  , Spec Stated ''Zip_RightProjection $
      Law "Right projection" [ForAll ("x" :| [])] $
        fn QSnd `mappedOver` (method "zip" :@ "x" :@ "x") =:= "x"
  , Spec Stated ''Zip_Reconstruction $
      Law "Reconstruction" [ForAll ("x" :| [])] $
        method "zip" :@ (fn QFst `mappedOver` "x") :@ (fn QSnd `mappedOver` "x") =:= "x"
  , Spec Stated ''Zip_Associativity $
      Law "Associativity" [ForAll ("x" :| ["y", "z"]), assoc] $
        method "zip" :@ "x" :@ (method "zip" :@ "y" :@ "z") =:= Ref (LocalName "assoc") `mappedOver` (method "zip" :@ (method "zip" :@ "x" :@ "y") :@ "z")
  , Spec Corrected ''Zip_Combining $
      Law "Combining" [ForAll ("f" :| ["x", "y"])] $
        method "zipWith" :@ "f" :@ "x" :@ "y" =:= fn QUncurry :@ "f" `mappedOver` (method "zip" :@ "x" :@ "y")
  , Spec Stated ''Zip_Absorption $
      Law "Absorption" [ForAll ("x" :| ["y"])] $
        fn QFst `mappedOver` (method "zip" :@ "x" :@ (method "align" :@ "x" :@ "y")) =:= "x"
  , Spec Stated ''Zip_Functoriality $
      Law "Functoriality" [ForAll ("f" :| ["g", "x", "y"])] $
        method "zip" :@ ("f" `mappedOver` "x") :@ ("g" `mappedOver` "y") =:= Ref (Qualified Bifunctor "bimap") :@ "f" :@ "g" `mappedOver` (method "zip" :@ "x" :@ "y")
  , Spec Stated ''Zip_UnionOfAnIntersection $
      Law "Union of an intersection" [ForAll ("x" :| ["y", "z"])] $
        method "align" :@ (method "zip" :@ "x" :@ "y") :@ "z" =:=
          fn QUndistrThesePair `mappedOver` (method "zip" :@ (method "align" :@ "x" :@ "z") :@ (method "align" :@ "y" :@ "z"))
  , Spec Stated ''Zip_IntersectionOfAUnion $
      Law "Intersection of a union" [ForAll ("x" :| ["y", "z"])] $
        fn QDistrPairThese `mappedOver` (method "zip" :@ (method "align" :@ "x" :@ "y") :@ "z") =:=
          method "align" :@ (method "zip" :@ "x" :@ "z") :@ (method "zip" :@ "y" :@ "z")
  , Spec Stated ''Zip_RebuildIntersection $
      Law "Rebuild intersection" [ForAll ("x" :| ["y", "z"])] $
        method "zip" :@ (method "align" :@ "x" :@ "y") :@ "z" =:=
          fn QUndistrPairThese `mappedOver` (method "align" :@ (method "zip" :@ "x" :@ "z") :@ (method "zip" :@ "y" :@ "z"))
  ]

type Repeat_LeftUnit = forall a b f. T.Repeat f => a -> f b -> f (a,b)
type Repeat_RightUnit = forall a b f. T.Repeat f => f a -> b -> f (a,b)
type Repeat_LeftProjection = forall a b f. T.Repeat f => f a -> b -> f a
type Repeat_RightProjection = forall a b f. T.Repeat f => a -> f b -> f b

lawsRepeat :: Article
lawsRepeat = Article Documented
  "fst <$> zip xs (repeat y) ≡ xs"
  ["Pair-valued versions retain the repeated element before projecting."]
  [ Spec Derived ''Repeat_LeftUnit $
      Law "Left unit" [ForAll ("a" :| ["ys"])] $
        method "zip" :@ (method "repeat" :@ "a") :@ "ys" =:= method "fmap" :@ (fn QPair :@ "a") :@ "ys"
  , Spec Derived ''Repeat_RightUnit $
      Law "Right unit" [ForAll ("xs" :| ["b"])] $
        method "zip" :@ "xs" :@ (method "repeat" :@ "b") =:=
          method "fmap" :@ lam "x" (fn QPair :@ "x" :@ "b") :@ "xs"
  , Spec Stated ''Repeat_LeftProjection $
      Law "Left projection" [ForAll ("x" :| ["b"])] $
        fn QFst `mappedOver` (method "zip" :@ "x" :@ (method "repeat" :@ "b")) =:= "x"
  , Spec Stated ''Repeat_RightProjection $
      Law "Right projection" [ForAll ("a" :| ["y"])] $
        fn QSnd `mappedOver` (method "zip" :@ (method "repeat" :@ "a") :@ "y") =:= "y"
  ]

type Semialign_Idempotence = forall a f. T.Semialign f => f a -> f (T.These a a)
type Semialign_Mapping = forall a b c f. T.Semialign f => (T.These a b -> c) -> f a -> f b -> f c
type Semialign_Functoriality = forall a b c d f. T.Semialign f => (a -> c) -> (b -> d) -> f a -> f b -> f (T.These c d)
type Semialign_Symmetry = forall a b f. T.Semialign f => f a -> f b -> f (T.These a b)
type Semialign_Associativity = forall a b c f. T.Semialign f => f a -> f b -> f c -> f (T.These a (T.These b c))

lawsSemialign :: Article
lawsSemialign = Article Documented
  "Commutativity align x y ≡ swap <$> align y x"
  ["For Foldable containers the Haddock also requires that collecting the left values in fold order recovers the original list. Neither loss nor duplication is allowed."]
  [ Spec Stated ''Semialign_Idempotence $
      Law "Idempotence" [ForAll ("xs" :| [])] $
        method "align" :@ "xs" :@ "xs" =:= method "fmap" :@ lam "a" (fn QThese :@ "a" :@ "a") :@ "xs"
  , Spec Stated ''Semialign_Mapping $
      Law "Mapping" [ForAll ("f" :| ["xs", "ys"])] $
        method "alignWith" :@ "f" :@ "xs" :@ "ys" =:=
          method "fmap" :@ "f" :@ (method "align" :@ "xs" :@ "ys")
  , Spec Stated ''Semialign_Functoriality $
      Law "Functoriality" [ForAll ("f" :| ["g", "x", "y"])] $
        method "align" :@ ("f" `mappedOver` "x") :@ ("g" `mappedOver` "y") =:= Ref (Qualified Bifunctor "bimap") :@ "f" :@ "g" `mappedOver` (method "align" :@ "x" :@ "y")
  , Spec Stated ''Semialign_Symmetry $
      Law "Symmetry" [ForAll ("x" :| ["y"])] $
        method "align" :@ "x" :@ "y" =:= fn QSwapThese `mappedOver` (method "align" :@ "y" :@ "x")
  , Spec Stated ''Semialign_Associativity $
      Law "Associativity" [ForAll ("x" :| ["y", "z"])] $
        method "align" :@ "x" :@ (method "align" :@ "y" :@ "z") =:= fn QAssocThese `mappedOver` (method "align" :@ (method "align" :@ "x" :@ "y") :@ "z")
  ]

type Align_LeftUnit = forall a b f. T.Align f => f b -> f (T.These a b)
type Align_RightUnit = forall a b f. T.Align f => f a -> f (T.These a b)

lawsAlign :: Article
lawsAlign = Article Documented
  "A unit of align."
  []
  [ Spec Stated ''Align_LeftUnit $
      Law "Left unit" [ForAll ("ys" :| [])] $
        method "align" :@ method "nil" :@ "ys" =:= method "fmap" :@ fn QThat :@ "ys"
  , Spec Stated ''Align_RightUnit $
      Law "Right unit" [ForAll ("xs" :| [])] $
        method "align" :@ "xs" :@ method "nil" =:= method "fmap" :@ fn QThis :@ "xs"
  ]

type Unalign_Recovery = forall a b f. T.Unalign f => f a -> f b -> (f a,f b)
type Unalign_Reconstruction = forall a b f. T.Unalign f => f (T.These a b) -> f (T.These a b)

lawsUnalign :: Article
lawsUnalign = Article Documented
  "uncurry align (unalign xs) ≡ xs"
  []
  [ Spec Stated ''Unalign_Recovery $
      Law "Recovery" [ForAll ("xs" :| ["ys"])] $
        method "unalign" :@ (method "align" :@ "xs" :@ "ys") =:= fn QPair :@ "xs" :@ "ys"
  , Spec Stated ''Unalign_Reconstruction $
      Law "Reconstruction" [] $
        fn QUncurry :@ method "align" .:. method "unalign" =:= fnId
  ]

type Crosswalk_Sequencing = forall a f t. (T.Crosswalk t, T.Align f) => t (f a) -> f (t a)
type Crosswalk_Mapping = forall a b f t. (T.Crosswalk t, T.Align f) => (a -> f b) -> t a -> f (t b)
type Crosswalk_Empty = forall a b f t. (T.Crosswalk t, T.Align f) => t a -> f (t b)

lawsCrosswalk :: Article
lawsCrosswalk = Article Documented
  "crosswalk (const nil) = const nil crosswalk f = sequenceL . fmap f"
  []
  [ Spec Coherence ''Crosswalk_Sequencing $
      Law "Sequencing" [] $ method "sequenceL" =:= method "crosswalk" :@ fnId
  , Spec Stated ''Crosswalk_Mapping $
      Law "Mapping" [ForAll ("f" :| [])] $
        method "crosswalk" :@ "f" =:= method "sequenceL" .:. method "fmap" :@ "f"
  , Spec Stated ''Crosswalk_Empty $
      Law "Empty" [] $
        method "crosswalk" :@ (fn QConst :@ Ref (Qualified Align "nil")) =:= fn QConst :@ Ref (Qualified Align "nil")
  ]

type Keyed_ForgetTheKey = forall a b f. T.Keyed f => (a -> b) -> f a -> f b
type Keyed_Identity = forall a f. T.Keyed f => f a -> f a
type Keyed_Composition = forall a b c f. T.Keyed f => (T.Key f -> b -> c) -> (T.Key f -> a -> b) -> f a -> f c

lawsKeyed :: Article
lawsKeyed = Article Unspecified
  "class Functor f => Keyed (f :: Type -> Type) where"
  ["Forgetting the key should recover the Functor action. Composition assumes that mapping preserves keys."]
  [ Spec Coherence ''Keyed_ForgetTheKey $
      Law "Forget the key" [ForAll ("f" :| [])] $
        method "mapWithKey" :@ (fn QConst :@ "f") =:= method "fmap" :@ "f"
  , Spec Proposed ''Keyed_Identity $
      Law "Identity" [] $ method "mapWithKey" :@ (fn QConst :@ fnId) =:= fnId
  , Spec Proposed ''Keyed_Composition $
      Law "Composition" [ForAll ("f" :| ["g"])] $
        method "mapWithKey" :@ "f" .:. method "mapWithKey" :@ "g" =:= method "mapWithKey" :@ lam "k" ("f" :@ "k" .:. "g" :@ "k")
  ]

type KeyZip_Pairing = forall a b f. T.KeyZip f => f a -> f b -> f (a,b)
type KeyZip_Mapping = forall a b c f. T.KeyZip f => (a -> b -> c) -> f a -> f b -> f c
type KeyZip_LeftProjection = forall a f. T.KeyZip f => f a -> f a
type KeyZip_RightProjection = forall a f. T.KeyZip f => f a -> f a
type KeyZip_Reconstruction = forall a b f. T.KeyZip f => f (a,b) -> f (a,b)
type KeyZip_Symmetry = forall a b f. T.KeyZip f => f a -> f b -> f (b,a)

lawsKeyZip :: Article
lawsKeyZip = Article Documented
  "zip (flip (,)) x y = zip y x"
  ["The symmetry line supplies three arguments to zip. We use zipWith for its combining function."]
  [ Spec Coherence ''KeyZip_Pairing $
      Law "Pairing" [] $ method "zip" =:= method "zipWith" :@ fn QPair
  , Spec Coherence ''KeyZip_Mapping $
      Law "Mapping" [ForAll ("f" :| ["xs", "ys"])] $
        method "zipWith" :@ "f" :@ "xs" :@ "ys" =:=
          method "fmap" :@ (fn QUncurry :@ "f") :@ (method "zip" :@ "xs" :@ "ys")
  , Spec Stated ''KeyZip_LeftProjection $
      Law "Left projection" [ForAll ("x" :| [])] $
        fn QFst `mappedOver` (method "zip" :@ "x" :@ "x") =:= "x"
  , Spec Stated ''KeyZip_RightProjection $
      Law "Right projection" [ForAll ("x" :| [])] $
        fn QSnd `mappedOver` (method "zip" :@ "x" :@ "x") =:= "x"
  , Spec Stated ''KeyZip_Reconstruction $
      Law "Reconstruction" [ForAll ("x" :| [])] $
        method "zip" :@ (fn QFst `mappedOver` "x") :@ (fn QSnd `mappedOver` "x") =:= "x"
  , Spec Corrected ''KeyZip_Symmetry $
      Law "Symmetry" [ForAll ("x" :| ["y"])] $
        method "zipWith" :@ (fn QFlip :@ fn QPair) :@ "x" :@ "y" =:= method "zip" :@ "y" :@ "x"
  ]

type ZipWithKey_IgnoreKeys = forall a b c f. T.ZipWithKey f => (a -> b -> c) -> f a -> f b -> f c
type ZipWithKey_KeyedPairing = forall a b f. T.ZipWithKey f => f a -> f b -> f (T.Key f,(a,b))

lawsZipWithKey :: Article
lawsZipWithKey = Article Unspecified
  "class (Keyed f, Zip f) => ZipWithKey (f :: Type -> Type) where"
  ["Pairing should attach the key of the result at each position. No order on keys is assumed."]
  [ Spec Coherence ''ZipWithKey_IgnoreKeys $
      Law "Ignore keys" [ForAll ("f" :| [])] $
        method "zipWithKey" :@ (fn QConst :@ "f") =:= method "zipWith" :@ "f"
  , Spec Coherence ''ZipWithKey_KeyedPairing $
      Law "Keyed pairing" [ForAll ("xs" :| ["ys"])] $
        method "zipWithKey" :@ Lambda ("k" :| ["a", "b"]) (fn QPair :@ "k" :@ (fn QPair :@ "a" :@ "b")) :@ "xs" :@ "ys" =:=
          fn QKeyed :@ (method "zip" :@ "xs" :@ "ys")
  ]

type Lookup_DefaultForTotalIndexing = forall a f. T.Indexable f => T.Key f -> f a -> Maybe a

lawsLookup :: Article
lawsLookup = Article Unspecified
  "class Lookup (f :: Type -> Type) where"
  ["lookupDefault requires Indexable. A partial Lookup alone gives no such guarantee."]
  [ Spec Coherence ''Lookup_DefaultForTotalIndexing $
      Law "Default for total indexing" [ForAll ("k" :| ["xs"])] $
        fn QLookupDefault :@ "k" :@ "xs" =:=
          fn QJust :@ (Ref (Qualified Indexable "index") :@ "xs" :@ "k")
  ]

type Indexable_PresentKeys = forall a f. T.Indexable f => T.Key f -> f a -> a -> a

lawsIndexable :: Article
lawsIndexable = Article Unspecified
  "class Lookup f => Indexable (f :: Type -> Type) where"
  ["Only keys returning Just are covered. Failure behaviour of partial indexing is unspecified."]
  [ Spec Proposed ''Indexable_PresentKeys $
      Law "Present keys" [ForAll ("k" :| ["xs", "a"]), Assuming (method "lookup" :@ "k" :@ "xs") (fn QJust :@ "a")] $
        method "index" :@ "xs" :@ "k" =:= "a"
  ]

type Adjustable_Identity = forall a f. T.Adjustable f => T.Key f -> f a -> f a
type Adjustable_Replace = forall a f. T.Adjustable f => T.Key f -> a -> f a -> f a

lawsAdjustable :: Article
lawsAdjustable = Article Unspecified
  "class Functor f => Adjustable (f :: Type -> Type) where"
  ["Replacement is adjustment by a constant function. Behaviour at missing keys is left open."]
  [ Spec Proposed ''Adjustable_Identity $
      Law "Identity" [ForAll ("k" :| [])] $ method "adjust" :@ fnId :@ "k" =:= fnId
  , Spec Coherence ''Adjustable_Replace $
      Law "Replace" [ForAll ("k" :| ["a"])] $
        method "replace" :@ "k" :@ "a" =:= method "adjust" :@ (fn QConst :@ "a") :@ "k"
  ]

type FoldableWithKey_ForgetKeys = forall a b t. (T.FoldableWithKey t, T.Monoid b) => (a -> b) -> t a -> b

lawsFoldableWithKey :: Article
lawsFoldableWithKey = Article Unspecified
  "class Foldable t => FoldableWithKey (t :: Type -> Type) where"
  ["Ignoring keys should preserve the order of the underlying fold."]
  [ Spec Coherence ''FoldableWithKey_ForgetKeys $
      Law "Forget keys" [ForAll ("f" :| [])] $
        method "foldMapWithKey" :@ (fn QConst :@ "f") =:= method "foldMap" :@ "f"
  ]

type FoldableWithKey1_ForgetKeys = forall a b t. (T.FoldableWithKey1 t, T.Semigroup b) => (a -> b) -> t a -> b

lawsFoldableWithKey1 :: Article
lawsFoldableWithKey1 = Article Unspecified
  "class (Foldable1 t, FoldableWithKey t) => FoldableWithKey1 (t :: Type -> Type) where"
  ["The underlying non-empty fold needs only a Semigroup."]
  [ Spec Coherence ''FoldableWithKey1_ForgetKeys $
      Law "Forget keys" [ForAll ("f" :| [])] $
        method "foldMapWithKey1" :@ (fn QConst :@ "f") =:= method "foldMap1" :@ "f"
  ]

type TraversableWithKey_ForgetKeys = forall a b f t. (T.TraversableWithKey t, T.Applicative f) => (a -> f b) -> t a -> f (t b)
type TraversableWithKey_Mapping = forall a b t. T.TraversableWithKey t => (T.Key t -> a -> b) -> t a -> Identity (t b)
type TraversableWithKey_Folding = forall a b t. (T.TraversableWithKey t, T.Monoid b) => (T.Key t -> a -> b) -> t a -> b

lawsTraversableWithKey :: Article
lawsTraversableWithKey = Article Unspecified
  "class (Keyed t, FoldableWithKey t, Traversable t) => TraversableWithKey (t :: Type -> Type) where"
  ["Identity and Const compare traversal with the mapping and folding instances at the same keys."]
  [ Spec Coherence ''TraversableWithKey_ForgetKeys $
      Law "Forget keys" [ForAll ("f" :| [])] $
        method "traverseWithKey" :@ (fn QConst :@ "f") =:= method "traverse" :@ "f"
  , Spec Coherence ''TraversableWithKey_Mapping $
      Law "Mapping" [ForAll ("f" :| [])] $
        method "traverseWithKey" :@ lam "k" (fn QIdentity .:. "f" :@ "k") =:= fn QIdentity .:. method "mapWithKey" :@ "f"
  , Spec Coherence ''TraversableWithKey_Folding $
      Law "Folding" [ForAll ("f" :| [])] $
        fn QGetConst .:. method "traverseWithKey" :@ lam "k" (fn QConstCon .:. "f" :@ "k") =:= method "foldMapWithKey" :@ "f"
  ]

type TraversableWithKey1_ForgetKeys = forall a b f t. (T.TraversableWithKey1 t, T.Apply f) => (a -> f b) -> t a -> f (t b)

lawsTraversableWithKey1 :: Article
lawsTraversableWithKey1 = Article Unspecified
  "class (Traversable1 t, FoldableWithKey1 t, TraversableWithKey t) => TraversableWithKey1 (t :: Type -> Type) where"
  ["The effect needs only Apply. Forgetting the keys should recover traverse1."]
  [ Spec Coherence ''TraversableWithKey1_ForgetKeys $
      Law "Forget keys" [ForAll ("f" :| [])] $
        method "traverseWithKey1" :@ (fn QConst :@ "f") =:= method "traverse1" :@ "f"
  ]

type FunctorWithIndex_ForgetIndices = forall a b f i. T.FunctorWithIndex i f => (a -> b) -> f a -> f b
type FunctorWithIndex_Identity = forall a f i. T.FunctorWithIndex i f => f a -> f a
type FunctorWithIndex_Composition = forall a b c f i. T.FunctorWithIndex i f => (i -> b -> c) -> (i -> a -> b) -> f a -> f c

lawsFunctorWithIndex :: Article
lawsFunctorWithIndex = Article Documented
  "imap f . imap g ≡ imap (\\i -> f i . g i)"
  []
  [ Spec Coherence ''FunctorWithIndex_ForgetIndices $
      Law "Forget indices" [ForAll ("f" :| [])] $
        method "imap" :@ (fn QConst :@ "f") =:= method "fmap" :@ "f"
  , Spec Stated ''FunctorWithIndex_Identity $
      Law "Identity" [] $
        method "imap" :@ (fn QConst :@ fnId) =:= fnId
  , Spec Stated ''FunctorWithIndex_Composition $
      Law "Composition" [ForAll ("f" :| ["g"])] $
        method "imap" :@ "f" .:. method "imap" :@ "g" =:= method "imap" :@ lam "i" ("f" :@ "i" .:. "g" :@ "i")
  ]

type FoldableWithIndex_ForgetIndices = forall a b i t. (T.FoldableWithIndex i t, T.Monoid b) => (a -> b) -> t a -> b

lawsFoldableWithIndex :: Article
lawsFoldableWithIndex = Article Documented
  "foldMap ≡ ifoldMap . const"
  []
  [ Spec Coherence ''FoldableWithIndex_ForgetIndices $
      Law "Forget indices" [ForAll ("f" :| [])] $
        method "ifoldMap" :@ (fn QConst :@ "f") =:= method "foldMap" :@ "f"
  ]

type TraversableWithIndex_ForgetIndices = forall a b f i t. (T.TraversableWithIndex i t, T.Applicative f) => (a -> f b) -> t a -> f (t b)
type TraversableWithIndex_Identity = forall a i t. T.TraversableWithIndex i t => t a -> Identity (t a)
type TraversableWithIndex_Composition = forall a b c f g i t. (T.TraversableWithIndex i t, T.Applicative f, T.Applicative g) => (i -> b -> g c) -> (i -> a -> f b) -> t a -> Compose f g (t c)
type TraversableWithIndex_Mapping = forall a b i t. T.TraversableWithIndex i t => (i -> a -> b) -> t a -> Identity (t b)
type TraversableWithIndex_Folding = forall a b i t. (T.TraversableWithIndex i t, T.Monoid b) => (i -> a -> b) -> t a -> b

lawsTraversableWithIndex :: Article
lawsTraversableWithIndex = Article Documented
  "itraverse (const Identity) ≡ Identity"
  []
  [ Spec Coherence ''TraversableWithIndex_ForgetIndices $
      Law "Forget indices" [ForAll ("f" :| [])] $
        method "itraverse" :@ (fn QConst :@ "f") =:= method "traverse" :@ "f"
  , Spec Stated ''TraversableWithIndex_Identity $
      Law "Identity" [] $
        method "itraverse" :@ (fn QConst :@ fn QIdentity) =:= fn QIdentity
  , Spec Stated ''TraversableWithIndex_Composition $
      Law "Composition" [ForAll ("f" :| ["g"])] $
        fn QCompose .:. Ref (Qualified Functor "fmap") :@ (method "itraverse" :@ "f") .:. method "itraverse" :@ "g" =:=
          method "itraverse" :@ lam "i" (fn QCompose .:. Ref (Qualified Functor "fmap") :@ ("f" :@ "i") .:. "g" :@ "i")
  , Spec Coherence ''TraversableWithIndex_Mapping $
      Law "Mapping" [ForAll ("f" :| [])] $
        method "itraverse" :@ lam "i" (fn QIdentity .:. "f" :@ "i") =:= fn QIdentity .:. method "imap" :@ "f"
  , Spec Coherence ''TraversableWithIndex_Folding $
      Law "Folding" [ForAll ("f" :| [])] $
        fn QGetConst .:. method "itraverse" :@ lam "i" (fn QConstCon .:. "f" :@ "i") =:= method "ifoldMap" :@ "f"
  ]

type SemialignWithIndex_IndexAfterAligning = forall a b c f i. T.SemialignWithIndex i f => (i -> T.These a b -> c) -> f a -> f b -> f c

lawsSemialignWithIndex :: Article
lawsSemialignWithIndex = Article Descriptive
  "Indexed version of Semialign."
  []
  [ Spec Coherence ''SemialignWithIndex_IndexAfterAligning $
      Law "Index after aligning" [ForAll ("f" :| ["xs", "ys"])] $
        method "ialignWith" :@ "f" :@ "xs" :@ "ys" =:=
          method "imap" :@ "f" :@ (method "align" :@ "xs" :@ "ys")
  ]

type ZipWithIndex_ForgetIndices = forall a b c f i. T.ZipWithIndex i f => (a -> b -> c) -> f a -> f b -> f c
type ZipWithIndex_IndexAfterZipping = forall a b c f i. T.ZipWithIndex i f => (i -> a -> b -> c) -> f a -> f b -> f c

lawsZipWithIndex :: Article
lawsZipWithIndex = Article Descriptive
  "Indexed version of Zip."
  []
  [ Spec Coherence ''ZipWithIndex_ForgetIndices $
      Law "Forget indices" [ForAll ("f" :| [])] $
        method "izipWith" :@ (fn QConst :@ "f") =:= method "zipWith" :@ "f"
  , Spec Coherence ''ZipWithIndex_IndexAfterZipping $
      Law "Index after zipping" [ForAll ("f" :| ["x", "y"])] $
        method "izipWith" :@ "f" :@ "x" :@ "y" =:= method "imap" :@ lam "i" (fn QUncurry :@ ("f" :@ "i")) :@ (method "zip" :@ "x" :@ "y")
  ]

type RepeatWithIndex_Constant = forall a f i. T.RepeatWithIndex i f => a -> f a
type RepeatWithIndex_WithRepresentable = forall a f i. (T.RepeatWithIndex i f, T.Representable f, i ~ T.Rep f) => (i -> a) -> f a

lawsRepeatWithIndex :: Article
lawsRepeatWithIndex = Article Descriptive
  "This should be the same as tabulate for representable functors."
  ["The representation type must equal the index type, with matching indexing conventions."]
  [ Spec Coherence ''RepeatWithIndex_Constant $
      Law "Constant" [ForAll ("a" :| [])] $
        method "irepeat" :@ (fn QConst :@ "a") =:= method "repeat" :@ "a"
  , Spec Coherence ''RepeatWithIndex_WithRepresentable $
      Law "With Representable" [] $
        method "irepeat" =:= Ref (Qualified Representable "tabulate")
  ]

type Filterable_Identity = forall a f. T.Filterable f => f a -> f a
type Filterable_Composition = forall a b c f. T.Filterable f => (b -> Maybe c) -> (a -> Maybe b) -> f a -> f c
type Filterable_Conservation = forall a b f. T.Filterable f => (a -> b) -> f a -> f b
type Filterable_RemoveAbsentValues = forall a f. T.Filterable f => f (Maybe a) -> f a
type Filterable_Filtering = forall a f. T.Filterable f => (a -> Bool) -> (a -> Bool) -> f a -> f a
type Filterable_Drain = forall a b f. T.Filterable f => f a -> f b

lawsFilterable :: Article
lawsFilterable = Article Documented
  "conservation mapMaybe (Just . f) ≡ fmap f"
  []
  [ Spec Derived ''Filterable_Identity $
      Law "Identity" [] $ method "mapMaybe" :@ fn QJust =:= fnId
  , Spec Stated ''Filterable_Composition $
      Law "Composition" [ForAll ("g" :| ["f"])] $
        method "mapMaybe" :@ "g" .:. method "mapMaybe" :@ "f" =:=
          method "mapMaybe" :@ lam "x" (Ref (Qualified Monad ">>=") :@ ("f" :@ "x") :@ "g")
  , Spec Stated ''Filterable_Conservation $
      Law "Conservation" [ForAll ("f" :| [])] $
        method "mapMaybe" :@ (fn QJust .:. "f") =:= method "fmap" :@ "f"
  , Spec Coherence ''Filterable_RemoveAbsentValues $
      Law "Remove absent values" [] $
        method "catMaybes" =:= method "mapMaybe" :@ fnId
  , Spec Stated ''Filterable_Filtering $
      Law "Filtering" [ForAll ("f" :| ["g"])] $
        method "filter" :@ "f" .:. method "filter" :@ "g" =:= method "filter" :@ (Ref (Qualified Applicative "liftA2") :@ fn QAnd :@ "g" :@ "f")
  , Spec Coherence ''Filterable_Drain $
      Law "Drain" [] $
        method "drain" =:= method "mapMaybe" :@ (fn QConst :@ fn QNothing)
  ]

type Witherable_Traversal = forall a b f t. (T.Witherable t, T.Applicative f) => (a -> f (Maybe b)) -> t a -> f (t b)
type Witherable_Identity = forall a f t. (T.Witherable t, T.Applicative f) => t a -> f (t a)
type Witherable_Conservation = forall a b f t. (T.Witherable t, T.Applicative f) => (a -> f b) -> t a -> f (t b)
type Witherable_PureFiltering = forall a b f t. (T.Witherable t, T.Applicative f) => (a -> Maybe b) -> t a -> f (t b)
type Witherable_Naturality = forall a b f g t. (T.Witherable t, T.Applicative f, T.Applicative g) => (forall x. f x -> g x) -> (a -> f (Maybe b)) -> t a -> g (t b)
type Witherable_Composition = forall a b c f g t. (T.Witherable t, T.Applicative f, T.Applicative g) => (b -> g (Maybe c)) -> (a -> f (Maybe b)) -> t a -> Compose f g (t c)
type Witherable_IdentityViaIdentity = forall a t. T.Witherable t => t a -> Identity (t a)

lawsWitherable :: Article
lawsWitherable = Article Documented
  "conservation wither (fmap Just . f) = traverse f"
  ["The Identity law is a specialisation of the pure equation. Composition uses the Witherable instance of Maybe inside the first effect."]
  [ Spec Coherence ''Witherable_Traversal $
      Law "Traversal" [ForAll ("f" :| [])] $
        method "wither" :@ "f" =:= method "fmap" :@ method "catMaybes" .:. method "traverse" :@ "f"
  , Spec Derived ''Witherable_Identity $
      Law "Identity" [] $
        method "wither" :@ (Ref (Qualified Applicative "pure") .:. fn QJust) =:=
          Ref (Qualified Applicative "pure")
  , Spec Coherence ''Witherable_Conservation $
      Law "Conservation" [ForAll ("f" :| [])] $
        method "wither" :@ (Ref (Qualified Functor "fmap") :@ fn QJust .:. "f") =:= method "traverse" :@ "f"
  , Spec Coherence ''Witherable_PureFiltering $
      Law "Pure filtering" [ForAll ("f" :| [])] $
        method "wither" :@ (Ref (Qualified Applicative "pure") .:. "f") =:= Ref (Qualified Applicative "pure") .:. method "mapMaybe" :@ "f"
  , Spec Derived ''Witherable_Naturality $
      Law "Naturality" [ForAll ("h" :| ["f"]), Transformation ApplicativeTransformation "h"] $
        "h" .:. method "wither" :@ "f" =:= method "wither" :@ ("h" .:. "f")
  , Spec Stated ''Witherable_Composition $
      Law "Composition" [ForAll ("f" :| ["g"])] $
        fn QCompose .:. Ref (Qualified Functor "fmap") :@ (method "wither" :@ "f") .:. method "wither" :@ "g" =:=
          method "wither" :@ (fn QCompose .:. Ref (Qualified Functor "fmap") :@ (method "wither" :@ "f") .:. "g")
  , Spec Stated ''Witherable_IdentityViaIdentity $
      Law "Identity via Identity" [] $
        method "wither" :@ (fn QIdentity .:. fn QJust) =:= fn QIdentity
  ]

type FilterableWithIndex_ForgetIndices = forall a b i t. T.FilterableWithIndex i t => (a -> Maybe b) -> t a -> t b
type FilterableWithIndex_Filtering = forall a i t. T.FilterableWithIndex i t => (a -> Bool) -> (i -> a -> Bool) -> t a -> t a

lawsFilterableWithIndex :: Article
lawsFilterableWithIndex = Article Documented
  "filter f . ifilter g ≡ ifilter (i x -> f x && g i x)"
  ["The displayed predicate omits the lambda binding i and x."]
  [ Spec Coherence ''FilterableWithIndex_ForgetIndices $
      Law "Forget indices" [ForAll ("f" :| [])] $
        method "imapMaybe" :@ (fn QConst :@ "f") =:= method "mapMaybe" :@ "f"
  , Spec Corrected ''FilterableWithIndex_Filtering $
      Law "Filtering" [ForAll ("f" :| ["g"])] $
        method "filter" :@ "f" .:. method "ifilter" :@ "g" =:=
          method "ifilter" :@ lam "i" (lam "x" (fn QAnd :@ ("f" :@ "x") :@ ("g" :@ "i" :@ "x")))
  ]

type WitherableWithIndex_Traversal = forall a b f i t. (T.WitherableWithIndex i t, T.Applicative f) => (i -> a -> f (Maybe b)) -> t a -> f (t b)
type WitherableWithIndex_PureFiltering = forall a b f i t. (T.WitherableWithIndex i t, T.Applicative f) => (i -> a -> Maybe b) -> t a -> f (t b)
type WitherableWithIndex_ForgetIndices = forall a b f i t. (T.WitherableWithIndex i t, T.Applicative f) => (a -> f (Maybe b)) -> t a -> f (t b)

lawsWitherableWithIndex :: Article
lawsWitherableWithIndex = Article Documented
  "iwither (i -> pure . f i) ≡ pure . imapMaybe f"
  ["The indexed pure-filter equation omits the lambda binding i."]
  [ Spec Coherence ''WitherableWithIndex_Traversal $
      Law "Traversal" [ForAll ("f" :| [])] $
        method "iwither" :@ "f" =:= method "fmap" :@ method "catMaybes" .:. method "itraverse" :@ "f"
  , Spec Corrected ''WitherableWithIndex_PureFiltering $
      Law "Pure filtering" [ForAll ("f" :| [])] $
        method "iwither" :@ lam "i" (Ref (Qualified Applicative "pure") .:. "f" :@ "i") =:=
          Ref (Qualified Applicative "pure") .:. method "imapMaybe" :@ "f"
  , Spec Coherence ''WitherableWithIndex_ForgetIndices $
      Law "Forget indices" [ForAll ("f" :| [])] $
        method "iwither" :@ (fn QConst :@ "f") =:= method "wither" :@ "f"
  ]

type Distributive_Identity = forall a g. T.Distributive g => g a -> g (Identity a)
type Distributive_Collection = forall a b f g. (T.Distributive g, T.Functor f) => (a -> g b) -> f a -> g (f b)
type Distributive_Distribution = forall a f g. (T.Distributive g, T.Functor f) => f (g a) -> g (f a)
type Distributive_Involution = forall a f g. (T.Distributive g, T.Distributive f) => f (g a) -> f (g a)
type Distributive_Composition = forall a b f g h. (T.Distributive g, T.Functor f, T.Distributive h) => (a -> g (h b)) -> f a -> g (h (f b))
type Distributive_CollectionThroughIdentity = forall a b g. T.Distributive g => (a -> b) -> g a -> g b
type Distributive_MonadicDistribution = forall a g m. (T.Distributive g, T.Monad m) => m (g a) -> g (m a)
type Distributive_MonadicCollection = forall a b g m. (T.Distributive g, T.Monad m) => (a -> g b) -> m a -> g (m b)

lawsDistributive :: Article
lawsDistributive = Article Documented
  "distribute = collect id distribute . distribute = id"
  ["Double distribution and collection through Compose require two Distributive functors."]
  [ Spec Derived ''Distributive_Identity $
      Law "Identity" [] $
        method "distribute" .:. fn QIdentity =:= method "fmap" :@ fn QIdentity
  , Spec Stated ''Distributive_Collection $
      Law "Collection" [ForAll ("f" :| [])] $
        method "collect" :@ "f" =:= method "distribute" .:. method "fmap" :@ "f"
  , Spec Coherence ''Distributive_Distribution $
      Law "Distribution" [] $
        method "distribute" =:= method "collect" :@ fnId
  , Spec Stated ''Distributive_Involution $
      Law "Involution" [] $
        method "distribute" .:. method "distribute" =:= fnId
  , Spec Stated ''Distributive_Composition $
      Law "Composition" [ForAll ("f" :| [])] $
        method "fmap" :@ method "distribute" .:. method "collect" :@ "f" =:= fn QGetCompose .:. method "collect" :@ (fn QCompose .:. "f")
  , Spec Stated ''Distributive_CollectionThroughIdentity $
      Law "Collection through Identity" [ForAll ("f" :| [])] $
        method "fmap" :@ "f" =:= fn QRunIdentity .:. method "collect" :@ (fn QIdentity .:. "f")
  , Spec Coherence ''Distributive_MonadicDistribution $
      Law "Monadic distribution" [] $
        method "distributeM" =:= method "distribute"
  , Spec Coherence ''Distributive_MonadicCollection $
      Law "Monadic collection" [] $
        method "collectM" =:= method "collect"
  ]

type Representable_Tabulation = forall a f. T.Representable f => f a -> f a
type Representable_Indexing = forall a f. T.Representable f => (T.Rep f -> a) -> T.Rep f -> a
type Representable_Mapping = forall a b f. T.Representable f => (a -> b) -> (T.Rep f -> a) -> f b
type Representable_Injection = forall a f. (T.Representable f, T.Monad f) => a -> f a

lawsRepresentable :: Article
lawsRepresentable = Article Documented
  "tabulate . index ≡ id index . tabulate ≡ id"
  ["The return equation requires a compatible Monad, which Representable alone does not supply."]
  [ Spec Stated ''Representable_Tabulation $
      Law "Tabulation" [] $ method "tabulate" .:. method "index" =:= fnId
  , Spec Stated ''Representable_Indexing $
      Law "Indexing" [] $ method "index" .:. method "tabulate" =:= fnId
  , Spec Coherence ''Representable_Mapping $
      Law "Mapping" [ForAll ("f" :| [])] $
        method "fmap" :@ "f" .:. method "tabulate" =:= method "tabulate" .:. method "fmap" :@ "f"
  , Spec Coherence ''Representable_Injection $
      Law "Injection" [] $
        method "tabulate" .:. Ref (Qualified Monad "return") =:= Ref (Qualified Monad "return")
  ]

type Adjunction_LeftTriangle = forall a f u. T.Adjunction f u => f a -> f a
type Adjunction_RightTriangle = forall a f u. T.Adjunction f u => u a -> u a
type Adjunction_Unit = forall a f u. T.Adjunction f u => a -> u (f a)
type Adjunction_Counit = forall a f u. T.Adjunction f u => f (u a) -> a
type Adjunction_LeftAdjunct = forall a b f u. T.Adjunction f u => (f a -> b) -> a -> u b
type Adjunction_RightAdjunct = forall a b f u. T.Adjunction f u => (a -> u b) -> f a -> b
type Adjunction_RoundTrip = forall a b f u. T.Adjunction f u => (f a -> b) -> f a -> b
type Adjunction_ReverseRoundTrip = forall a b f u. T.Adjunction f u => (a -> u b) -> a -> u b

lawsAdjunction :: Article
lawsAdjunction = Article Documented
  "unit = leftAdjunct id counit = rightAdjunct id"
  []
  [ Spec Derived ''Adjunction_LeftTriangle $
      Law "Left triangle" [] $ method "counit" .:. method "fmap" :@ method "unit" =:= fnId
  , Spec Derived ''Adjunction_RightTriangle $
      Law "Right triangle" [] $ method "fmap" :@ method "counit" .:. method "unit" =:= fnId
  , Spec Coherence ''Adjunction_Unit $
      Law "Unit" [] $
        method "unit" =:= method "leftAdjunct" :@ fnId
  , Spec Coherence ''Adjunction_Counit $
      Law "Counit" [] $
        method "counit" =:= method "rightAdjunct" :@ fnId
  , Spec Coherence ''Adjunction_LeftAdjunct $
      Law "Left adjunct" [ForAll ("h" :| [])] $
        method "leftAdjunct" :@ "h" =:= method "fmap" :@ "h" .:. method "unit"
  , Spec Coherence ''Adjunction_RightAdjunct $
      Law "Right adjunct" [ForAll ("h" :| [])] $
        method "rightAdjunct" :@ "h" =:= method "counit" .:. method "fmap" :@ "h"
  , Spec Stated ''Adjunction_RoundTrip $
      Law "Round trip" [] $
        method "rightAdjunct" .:. method "leftAdjunct" =:= fnId
  , Spec Stated ''Adjunction_ReverseRoundTrip $
      Law "Reverse round trip" [] $
        method "leftAdjunct" .:. method "rightAdjunct" =:= fnId
  ]

type ContraRepresentable_Tabulation = forall a f. T.ContraRepresentable f => f a -> f a
type ContraRepresentable_Indexing = forall a f. T.ContraRepresentable f => (a -> T.ContraRep f) -> a -> T.ContraRep f
type ContraRepresentable_Mapping = forall a b f. T.ContraRepresentable f => (a -> b) -> (b -> T.ContraRep f) -> f a

lawsContraRepresentable :: Article
lawsContraRepresentable = Article Documented
  "contramap f (tabulate g) = tabulate (g . f)"
  []
  [ Spec Stated ''ContraRepresentable_Tabulation $
      Law "Tabulation" [] $ method "tabulate" .:. method "index" =:= fnId
  , Spec Stated ''ContraRepresentable_Indexing $
      Law "Indexing" [] $ method "index" .:. method "tabulate" =:= fnId
  , Spec Coherence ''ContraRepresentable_Mapping $
      Law "Mapping" [ForAll ("f" :| ["g"])] $
        method "contramap" :@ "f" :@ (method "tabulate" :@ "g") =:= method "tabulate" :@ ("g" .:. "f")
  ]

type ContraAdjunction_RoundTrip = forall a b f g. T.ContraAdjunction f g => (b -> f a) -> b -> f a
type ContraAdjunction_ReverseRoundTrip = forall a b f g. T.ContraAdjunction f g => (a -> g b) -> a -> g b
type ContraAdjunction_Unit = forall a f g. T.ContraAdjunction f g => a -> g (f a)
type ContraAdjunction_Counit = forall a f g. T.ContraAdjunction f g => a -> f (g a)
type ContraAdjunction_FirstTriangle = forall a f g. T.ContraAdjunction f g => f a -> f a
type ContraAdjunction_SecondTriangle = forall a f g. T.ContraAdjunction f g => g a -> g a

lawsContraAdjunction :: Article
lawsContraAdjunction = Article Documented
  "rightAdjunct unit = id leftAdjunct counit = id"
  ["The hom-set correspondence reverses the first argument."]
  [ Spec Derived ''ContraAdjunction_RoundTrip $
      Law "Round trip" [] $ method "rightAdjunct" .:. method "leftAdjunct" =:= fnId
  , Spec Derived ''ContraAdjunction_ReverseRoundTrip $
      Law "Reverse round trip" [] $ method "leftAdjunct" .:. method "rightAdjunct" =:= fnId
  , Spec Coherence ''ContraAdjunction_Unit $
      Law "Unit" [] $
        method "unit" =:= method "leftAdjunct" :@ fnId
  , Spec Coherence ''ContraAdjunction_Counit $
      Law "Counit" [] $
        method "counit" =:= method "rightAdjunct" :@ fnId
  , Spec Stated ''ContraAdjunction_FirstTriangle $
      Law "First triangle" [] $
        method "rightAdjunct" :@ method "unit" =:= fnId
  , Spec Stated ''ContraAdjunction_SecondTriangle $
      Law "Second triangle" [] $
        method "leftAdjunct" :@ method "counit" =:= fnId
  ]

type ComonadApply_Extraction = forall a b w. T.ComonadApply w => w (a -> b) -> w a -> b
type ComonadApply_KeepLeft = forall a b w. T.ComonadApply w => w a -> w b -> w a
type ComonadApply_KeepRight = forall a b w. T.ComonadApply w => w a -> w b -> w b
type ComonadApply_Composition = forall a b c w. T.ComonadApply w => w (b -> c) -> w (a -> b) -> w a -> w c
type ComonadApply_Duplication = forall a b w. T.ComonadApply w => w (a -> b) -> w a -> w (w b)
type ComonadApply_AgreementWithApplicative = forall a b w. (T.ComonadApply w, T.Applicative w) => w (a -> b) -> w a -> w b

lawsComonadApply :: Article
lawsComonadApply = Article Documented
  "duplicate (p <@> q) = (<@>) <$> duplicate p <@> duplicate q"
  ["Agreement with (<*>) requires an Applicative instance."]
  [ Spec Stated ''ComonadApply_Extraction $
      Law "Extraction" [ForAll ("fs" :| ["xs"])] $
        method "extract" :@ (method "<@>" :@ "fs" :@ "xs") =:=
          method "extract" :@ "fs" :@ (method "extract" :@ "xs")
  , Spec Coherence ''ComonadApply_KeepLeft $
      Law "Keep left" [ForAll ("x" :| ["y"])] $
        method "<@" :@ "x" :@ "y" =:= method "<@>" :@ (fn QConst `mappedOver` "x") :@ "y"
  , Spec Coherence ''ComonadApply_KeepRight $
      Law "Keep right" [ForAll ("x" :| ["y"])] $
        method "@>" :@ "x" :@ "y" =:= method "<@>" :@ (fn QConst :@ fnId `mappedOver` "x") :@ "y"
  , Spec Stated ''ComonadApply_Composition $
      Law "Composition" [ForAll ("u" :| ["v", "w"])] $
        method "<@>" :@ (method "<@>" :@ (fn QDot `mappedOver` "u") :@ "v") :@ "w" =:= method "<@>" :@ "u" :@ (method "<@>" :@ "v" :@ "w")
  , Spec Stated ''ComonadApply_Duplication $
      Law "Duplication" [ForAll ("p" :| ["q"])] $
        method "duplicate" :@ (method "<@>" :@ "p" :@ "q") =:=
          method "<@>" :@ (method "<@>" `mappedOver` (method "duplicate" :@ "p")) :@ (method "duplicate" :@ "q")
  , Spec Coherence ''ComonadApply_AgreementWithApplicative $
      Law "Agreement with Applicative" [] $
        Ref (Qualified Applicative "<*>") =:= method "<@>"
  ]

type ComonadEnv_StableEnvironment = forall a b e w. T.ComonadEnv e w => (a -> b) -> w a -> e
type ComonadEnv_Extension = forall a b e w. T.ComonadEnv e w => (w a -> b) -> w a -> e

lawsComonadEnv :: Article
lawsComonadEnv = Article Unspecified
  "class Comonad w => ComonadEnv e (w :: Type -> Type) | w -> e where"
  ["The proposed environment laws require observation to survive mapping and extension."]
  [ Spec Proposed ''ComonadEnv_StableEnvironment $
      Law "Stable environment" [ForAll ("f" :| ["w"])] $
        method "ask" :@ (method "fmap" :@ "f" :@ "w") =:= method "ask" :@ "w"
  , Spec Proposed ''ComonadEnv_Extension $
      Law "Extension" [ForAll ("f" :| ["w"])] $
        method "ask" :@ (method "extend" :@ "f" :@ "w") =:= method "ask" :@ "w"
  ]

type ComonadStore_CurrentPosition = forall a s w. T.ComonadStore s w => w a -> a
type ComonadStore_AfterMoving = forall a s w. T.ComonadStore s w => s -> w a -> s
type ComonadStore_ObservationAfterMoving = forall a s w. T.ComonadStore s w => s -> w a -> a
type ComonadStore_LastMoveWins = forall a s w. T.ComonadStore s w => s -> s -> w a -> w a
type ComonadStore_StayPut = forall a s w. T.ComonadStore s w => w a -> w a

lawsComonadStore :: Article
lawsComonadStore = Article Unspecified
  "class Comonad w => ComonadStore s (w :: Type -> Type) | w -> s where"
  ["Read the proposed store laws as observations at a position, with seek moving the focus without rewriting the store."]
  [ Spec Proposed ''ComonadStore_CurrentPosition $
      Law "Current position" [ForAll ("w" :| [])] $
        method "peek" :@ (method "pos" :@ "w") :@ "w" =:= method "extract" :@ "w"
  , Spec Proposed ''ComonadStore_AfterMoving $
      Law "After moving" [ForAll ("s" :| ["w"])] $
        method "pos" :@ (method "seek" :@ "s" :@ "w") =:= "s"
  , Spec Proposed ''ComonadStore_ObservationAfterMoving $
      Law "Observation after moving" [ForAll ("s" :| ["w"])] $
        method "extract" :@ (method "seek" :@ "s" :@ "w") =:= method "peek" :@ "s" :@ "w"
  , Spec Proposed ''ComonadStore_LastMoveWins $
      Law "Last move wins" [ForAll ("s" :| ["t"])] $
        method "seek" :@ "s" .:. method "seek" :@ "t" =:= method "seek" :@ "s"
  , Spec Proposed ''ComonadStore_StayPut $
      Law "Stay put" [ForAll ("w" :| [])] $
        method "seek" :@ (method "pos" :@ "w") :@ "w" =:= "w"
  ]

type ComonadTraced_ZeroDisplacementForAMonoid = forall a m w. (T.ComonadTraced m w, T.Monoid m) => w a -> a

lawsComonadTraced :: Article
lawsComonadTraced = Article Unspecified
  "class Comonad w => ComonadTraced m (w :: Type -> Type) | w -> m where"
  ["This proposed identity requires a Monoid on the displacement type."]
  [ Spec Proposed ''ComonadTraced_ZeroDisplacementForAMonoid $
      Law "Zero displacement for a monoid" [ForAll ("w" :| [])] $
        method "trace" :@ Ref (Qualified Monoid "mempty") :@ "w" =:= method "extract" :@ "w"
  ]

formOwner :: PresentationId -> ClassId
formOwner Semigroupal = Apply
formOwner Monoidal = Applicative
formOwner SumPairing = Alt
formOwner SumUnit = Plus
formOwner Join = Bind
formOwner UnitAndJoin = Monad

formSpecs :: PresentationId -> [Spec]
formSpecs Semigroupal = lawsSemigroupal
formSpecs Monoidal = lawsMonoidal
formSpecs SumPairing = lawsSumPairing
formSpecs SumUnit = lawsSumUnit
formSpecs Join = lawsJoin
formSpecs UnitAndJoin = lawsUnitAndJoin

type Semigroupal_Naturality = forall a b c d f. T.Apply f => (a -> c) -> (b -> d) -> f a -> f b -> f (c,d)
type Semigroupal_Associativity = forall a b c f. T.Apply f => f a -> f b -> f c -> f (a,(b,c))

lawsSemigroupal :: [Spec]
lawsSemigroupal =
  [ Spec Stated ''Semigroupal_Naturality $
      Law "Naturality" [ForAll ("f" :| ["g", "x", "y"])] $
          method "fmap" :@ (fn QBoth :@ "f" :@ "g") :@ (Ref (Presented "pair") :@ "x" :@ "y") =:=
            Ref (Presented "pair") :@ (method "fmap" :@ "f" :@ "x") :@ (method "fmap" :@ "g" :@ "y")
  , Spec Stated ''Semigroupal_Associativity $
      Law "Associativity" [ForAll ("x" :| ["y", "z"]), assoc] $
          method "fmap" :@ Ref (LocalName "assoc") :@ (Ref (Presented "pair") :@ (Ref (Presented "pair") :@ "x" :@ "y") :@ "z") =:=
            Ref (Presented "pair") :@ "x" :@ (Ref (Presented "pair") :@ "y" :@ "z")
  ]

type Monoidal_Naturality = forall a b c d f. T.Applicative f => (a -> c) -> (b -> d) -> f a -> f b -> f (c,d)
type Monoidal_Associativity = forall a b c f. T.Applicative f => f a -> f b -> f c -> f (a,(b,c))
type Monoidal_LeftUnit = forall a f. T.Applicative f => f a -> f a
type Monoidal_RightUnit = forall a f. T.Applicative f => f a -> f a

lawsMonoidal :: [Spec]
lawsMonoidal =
  [ Spec Stated ''Monoidal_Naturality $
      Law "Naturality" [ForAll ("f" :| ["g", "x", "y"])] $
          method "fmap" :@ (fn QBoth :@ "f" :@ "g") :@ (Ref (Presented "pair") :@ "x" :@ "y") =:=
            Ref (Presented "pair") :@ (method "fmap" :@ "f" :@ "x") :@ (method "fmap" :@ "g" :@ "y")
  , Spec Stated ''Monoidal_Associativity $
      Law "Associativity" [ForAll ("x" :| ["y", "z"]), assoc] $
          method "fmap" :@ Ref (LocalName "assoc") :@ (Ref (Presented "pair") :@ (Ref (Presented "pair") :@ "x" :@ "y") :@ "z") =:=
            Ref (Presented "pair") :@ "x" :@ (Ref (Presented "pair") :@ "y" :@ "z")
  , Spec Stated ''Monoidal_LeftUnit $
      Law "Left unit" [ForAll ("x" :| [])] $
        method "fmap" :@ fn QSnd :@ (Ref (Presented "pair") :@ Ref (Presented "unit") :@ "x") =:= "x"
  , Spec Stated ''Monoidal_RightUnit $
      Law "Right unit" [ForAll ("x" :| [])] $
        method "fmap" :@ fn QFst :@ (Ref (Presented "pair") :@ "x" :@ Ref (Presented "unit")) =:= "x"
  ]

type SumPairing_Associativity = forall a f. T.Alt f => f a -> f a -> f a -> f a
type SumPairing_Naturality = forall a b f. T.Alt f => (a -> b) -> f a -> f a -> f b

lawsSumPairing :: [Spec]
lawsSumPairing =
  [ Spec Stated ''SumPairing_Associativity $
      Law "Associativity" [ForAll ("u" :| ["v", "w"])] $
          method "<!>" :@ (method "<!>" :@ "u" :@ "v") :@ "w" =:=
            method "<!>" :@ "u" :@ (method "<!>" :@ "v" :@ "w")
  , Spec Stated ''SumPairing_Naturality $
      Law "Naturality" [ForAll ("f" :| ["u", "v"])] $
          "f" `mappedOver` method "<!>" :@ "u" :@ "v" =:=
            method "<!>" :@ ("f" `mappedOver` "u") :@ ("f" `mappedOver` "v")
  ]

type SumUnit_Associativity = forall a f. T.Plus f => f a -> f a -> f a -> f a
type SumUnit_Naturality = forall a b f. T.Plus f => (a -> b) -> f a -> f a -> f b
type SumUnit_LeftUnit = forall a f. T.Plus f => f a -> f a
type SumUnit_RightUnit = forall a f. T.Plus f => f a -> f a

lawsSumUnit :: [Spec]
lawsSumUnit =
  [ Spec Stated ''SumUnit_Associativity $
      Law "Associativity" [ForAll ("u" :| ["v", "w"])] $
          method "<!>" :@ (method "<!>" :@ "u" :@ "v") :@ "w" =:=
            method "<!>" :@ "u" :@ (method "<!>" :@ "v" :@ "w")
  , Spec Stated ''SumUnit_Naturality $
      Law "Naturality" [ForAll ("f" :| ["u", "v"])] $
          "f" `mappedOver` method "<!>" :@ "u" :@ "v" =:=
            method "<!>" :@ ("f" `mappedOver` "u") :@ ("f" `mappedOver` "v")
  , Spec Stated ''SumUnit_LeftUnit $
      Law "Left unit" [ForAll ("v" :| [])] $
        method "fmap" :@ (fn QEither :@ fn QAbsurd :@ fnId) :@ (Ref (Presented "branch") :@ Ref (Presented "none") :@ "v") =:=
          "v"
  , Spec Stated ''SumUnit_RightUnit $
      Law "Right unit" [ForAll ("v" :| [])] $
        method "fmap" :@ (fn QEither :@ fnId :@ fn QAbsurd) :@ (Ref (Presented "branch") :@ "v" :@ Ref (Presented "none")) =:=
          "v"
  ]

type Join_Associativity = forall a m. T.Bind m => m (m (m a)) -> m a
type Join_Naturality = forall a b m. T.Bind m => (a -> b) -> m (m a) -> m b

lawsJoin :: [Spec]
lawsJoin =
  [ Spec Stated ''Join_Associativity $
      Law "Associativity" [] $
        method "join" .:. method "join" =:= method "join" .:. method "fmap" :@ method "join"
  , Spec Stated ''Join_Naturality $
      Law "Naturality" [ForAll ("f" :| [])] $
        method "fmap" :@ "f" .:. method "join" =:=
          method "join" .:. method "fmap" :@ (method "fmap" :@ "f")
  ]

type UnitAndJoin_Associativity = forall a m. T.Monad m => m (m (m a)) -> m a
type UnitAndJoin_LeftUnit = forall a m. T.Monad m => m a -> m a
type UnitAndJoin_RightUnit = forall a m. T.Monad m => m a -> m a
type UnitAndJoin_Naturality = forall a b m. T.Monad m => (a -> b) -> m (m a) -> m b

lawsUnitAndJoin :: [Spec]
lawsUnitAndJoin =
  [ Spec Stated ''UnitAndJoin_Associativity $
      Law "Associativity" [] $
        Ref (Presented "join") .:. Ref (Presented "join") =:=
          Ref (Presented "join") .:. method "fmap" :@ Ref (Presented "join")
  , Spec Stated ''UnitAndJoin_LeftUnit $
      Law "Left unit" [] $ Ref (Presented "join") .:. method "pure" =:= fnId
  , Spec Stated ''UnitAndJoin_RightUnit $
      Law "Right unit" [] $
        Ref (Presented "join") .:. method "fmap" :@ method "pure" =:= fnId
  , Spec Stated ''UnitAndJoin_Naturality $
      Law "Naturality" [ForAll ("f" :| [])] $
        method "fmap" :@ "f" .:. Ref (Presented "join") =:=
          Ref (Presented "join") .:. method "fmap" :@ (method "fmap" :@ "f")
  ]

type ApplyTransformation_Naturality = forall a b f g. (T.Apply f, T.Apply g) => (forall x. f x -> g x) -> (a -> b) -> f a -> g b
type ApplyTransformation_Application = forall a b f g. (T.Apply f, T.Apply g) => (forall x. f x -> g x) -> f (a -> b) -> f a -> g b
type ApplicativeTransformation_Naturality = forall a b f g. (T.Applicative f, T.Applicative g) => (forall x. f x -> g x) -> (a -> b) -> f a -> g b
type ApplicativeTransformation_Application = forall a b f g. (T.Applicative f, T.Applicative g) => (forall x. f x -> g x) -> f (a -> b) -> f a -> g b
type ApplicativeTransformation_PreservesPure = forall a f g. (T.Applicative f, T.Applicative g) => (forall x. f x -> g x) -> a -> g a

transformationSpecs :: LawSetId -> (ClassId, NonEmpty Spec)
transformationSpecs ApplicativeTransformation =
  (Applicative, Spec Stated ''ApplicativeTransformation_Naturality (naturality)
    :| [Spec Stated ''ApplicativeTransformation_Application (application "<*>"),
        Spec Stated ''ApplicativeTransformation_PreservesPure (preservesPure)])
transformationSpecs ApplyTransformation =
  (Apply, Spec Stated ''ApplyTransformation_Naturality (naturality)
    :| [Spec Stated ''ApplyTransformation_Application (application "<.>")])

naturality, preservesPure :: Statement
application :: Text -> Statement
naturality = Law "Naturality" [ForAll ("h" :| ["f","x"])] $
  "h" :@ (method "fmap" :@ "f" :@ "x") =:= method "fmap" :@ "f" :@ ("h" :@ "x")
application op = Law "Preserves application" [ForAll ("h" :| ["u","v"])] $
  "h" :@ (method op :@ "u" :@ "v") =:= method op :@ ("h" :@ "u") :@ ("h" :@ "v")
preservesPure = Law "Preserves pure" [ForAll ("h" :| ["x"])] $
  "h" :@ (method "pure" :@ "x") =:= method "pure" :@ "x"
