{-# OPTIONS_GHC -O0 #-}
{-# LANGUAGE TypeFamilies, TypeOperators, FlexibleContexts, OverloadedStrings, RankNTypes, TemplateHaskell #-}

-- | The canonical reading. Signature parameters follow the owner declaration.
-- Arguments of each signature follow the ForAll
-- binders in order. The result is the common type of the conclusion.
module Functorium.Law.Book where

import Data.Functor.Compose (Compose)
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

data Article = Article Coverage Text [Text] [Spec]
data Spec = Spec Provenance LawKind Name Statement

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

type Functor_Identity f = forall a. f a -> f a
type Functor_Composition f = forall a b c. (b -> c) -> (a -> b) -> f a -> f c
type Functor_ConstantMapping f = forall a b. b -> f a -> f b

lawsFunctor :: Article
lawsFunctor = Article Documented
  "Identity fmap id == id Composition fmap (f . g) == fmap f . fmap g"
  ["Identity implies composition by parametricity. The equations do not encode that argument."]
  [ Spec Stated Structural ''Functor_Identity $
      Law "Identity" [ForAll ("x" :| [])] $ method "fmap" :@ fnId :@ "x" =:= "x"
  , Spec Stated Structural ''Functor_Composition $
      Law "Composition" [ForAll ("g" :| ["f", "x"])] $
        method "fmap" :@ ("g" .:. "f") :@ "x" =:= method "fmap" :@ "g" :@ (method "fmap" :@ "f" :@ "x")
  , Spec Stated Coherence ''Functor_ConstantMapping $
      Law "Constant mapping" [ForAll ("b" :| [])] $
        method "<$" :@ "b" =:= method "fmap" :@ (fn QConst :@ "b")
  ]

type Apply_Composition f = forall a b c. f (b -> c) -> f (a -> b) -> f a -> f c
type Apply_MapTheArgument f = forall a b c. f (b -> c) -> (a -> b) -> f a -> f c
type Apply_MapTheResult f = forall a b c. (b -> c) -> f (a -> b) -> f a -> f c
type Apply_KeepLeft f = forall a b. f a -> f b -> f a
type Apply_KeepRight f = forall a b. f a -> f b -> f b
type Apply_BinaryLift f = forall a b c. (a -> b -> c) -> f a -> f b -> f c

lawsApply :: Article
lawsApply = Article Documented
  "(.) <$> u <.> v <.> w = u <.> (v <.> w)"
  []
  [ Spec Stated Structural ''Apply_Composition $
      Law "Composition" [ForAll ("u" :| ["v", "w"])] $
        fn QDot `mappedOver` "u" <.> "v" <.> "w" =:= "u" <.> ("v" <.> "w")
  , Spec Stated Structural ''Apply_MapTheArgument $
      Law "Map the argument" [ForAll ("x" :| ["f", "y"])] $
        "x" <.> ("f" `mappedOver` "y") =:= lam "arg" (fn QDot :@ "arg" :@ "f") `mappedOver` "x" <.> "y"
  , Spec Stated Structural ''Apply_MapTheResult $
      Law "Map the result" [ForAll ("f" :| ["x", "y"])] $
        "f" `mappedOver` ("x" <.> "y") =:= fn QDot :@ "f" `mappedOver` "x" <.> "y"
  , Spec Stated Coherence ''Apply_KeepLeft $
      Law "Keep left" [ForAll ("x" :| ["y"])] $
        method "<." :@ "x" :@ "y" =:= method "<.>" :@ (fn QConst `mappedOver` "x") :@ "y"
  , Spec Stated Coherence ''Apply_KeepRight $
      Law "Keep right" [ForAll ("x" :| ["y"])] $
        method ".>" :@ "x" :@ "y" =:= method "<.>" :@ (fn QConst :@ fnId `mappedOver` "x") :@ "y"
  , Spec Derived Coherence ''Apply_BinaryLift $
      Law "Binary lift" [ForAll ("f" :| ["x", "y"])] $
        method "liftF2" :@ "f" :@ "x" :@ "y" =:= ("f" `mappedOver` "x") <.> "y"
  ]

type Applicative_Identity f = forall a. f a -> f a
type Applicative_Composition f = forall a b c. f (b -> c) -> f (a -> b) -> f a -> f c
type Applicative_Homomorphism f = forall a b. (a -> b) -> a -> f b
type Applicative_Interchange f = forall a b. f (a -> b) -> a -> f b
type Applicative_Mapping f = forall a b. (a -> b) -> f a -> f b
type Applicative_Application f = forall a b. f (a -> b) -> f a -> f b
type Applicative_BinaryLift f = forall a b c. (a -> b -> c) -> f a -> f b -> f c
type Applicative_KeepRight f = forall a b. f a -> f b -> f b
type Applicative_KeepLeft f = forall a b. f a -> f b -> f a

lawsApplicative :: Article
lawsApplicative = Article Documented
  "Identity pure id <*> v = v Composition pure (.) <*> u <*> v <*> w = u <*> (v <*> w)"
  ["The liftA2 interchange generalisation has a universally quantified side condition. We give the ordinary interchange law."]
  [ Spec Stated Structural ''Applicative_Identity $
      Law "Identity" [ForAll ("v" :| [])] $
        method "<*>" :@ (method "pure" :@ fnId) :@ "v" =:= "v"
  , Spec Stated Structural ''Applicative_Composition $
      Law "Composition" [ForAll ("u" :| ["v", "w"])] $
        method "<*>" :@ (method "<*>" :@ (method "<*>" :@ (method "pure" :@ fn QDot) :@ "u") :@ "v") :@ "w" =:=
          method "<*>" :@ "u" :@ (method "<*>" :@ "v" :@ "w")
  , Spec Stated Structural ''Applicative_Homomorphism $
      Law "Homomorphism" [ForAll ("f" :| ["x"])] $
        method "<*>" :@ (method "pure" :@ "f") :@ (method "pure" :@ "x") =:= method "pure" :@ ("f" :@ "x")
  , Spec Stated Structural ''Applicative_Interchange $
      Law "Interchange" [ForAll ("u" :| ["y"])] $
        method "<*>" :@ "u" :@ (method "pure" :@ "y") =:=
          method "<*>" :@ (method "pure" :@ lam "arg" (fn QDollar :@ "arg" :@ "y")) :@ "u"
  , Spec Stated Coherence ''Applicative_Mapping $
      Law "Mapping" [ForAll ("f" :| [])] $
        method "fmap" :@ "f" =:= method "<*>" :@ (method "pure" :@ "f")
  , Spec Stated Coherence ''Applicative_Application $
      Law "Application" [] $
        method "<*>" =:= method "liftA2" :@ fnId
  , Spec Stated Coherence ''Applicative_BinaryLift $
      Law "Binary lift" [ForAll ("f" :| ["x", "y"])] $
        method "liftA2" :@ "f" :@ "x" :@ "y" =:= method "<*>" :@ ("f" `mappedOver` "x") :@ "y"
  , Spec Stated Coherence ''Applicative_KeepRight $
      Law "Keep right" [ForAll ("x" :| [])] $
        method "*>" :@ "x" =:= method "<*>" :@ (method "<$" :@ fnId :@ "x")
  , Spec Stated Coherence ''Applicative_KeepLeft $
      Law "Keep left" [] $
        method "<*" =:= method "liftA2" :@ fn QConst
  ]

type Alt_Associativity f = forall a. f a -> f a -> f a -> f a
type Alt_MappingPreservesChoice f = forall a b. (a -> b) -> f a -> f a -> f b
type Alt_AgreementWithAlternative f = forall a. T.Alternative f => f a -> f a -> f a
type Alt_Some f = forall a. T.Applicative f => f a -> f [a]
type Alt_Many f = forall a. T.Applicative f => f a -> f [a]

lawsAlt :: Article
lawsAlt = Article Documented
  "(a <!> b) <!> c = a <!> (b <!> c)"
  ["Distribution and left catch are separate conventions. In the optional bind distribution examples the last branch must use n, where the Haddock repeats m."]
  [ Spec Stated Structural ''Alt_Associativity $
      Law "Associativity" [ForAll ("x" :| ["y", "z"])] $
        method "<!>" :@ (method "<!>" :@ "x" :@ "y") :@ "z" =:=
          method "<!>" :@ "x" :@ (method "<!>" :@ "y" :@ "z")
  , Spec Stated Structural ''Alt_MappingPreservesChoice $
      Law "Mapping preserves choice" [ForAll ("f" :| ["x", "y"])] $
        "f" `mappedOver` method "<!>" :@ "x" :@ "y" =:=
          method "<!>" :@ ("f" `mappedOver` "x") :@ ("f" `mappedOver` "y")
  , Spec Stated Coherence ''Alt_AgreementWithAlternative $
      Law "Agreement with Alternative" [] $
        method "<!>" =:= at "f" Alternative "<|>"
  , Spec Proposed Coherence ''Alt_Some $
      Law "Some repetitions" [ForAll ("v" :| [])] $
        method "some" :@ "v" =:= at "f" Applicative "<*>" :@ (fn QCons `mappedOver` "v") :@ (method "many" :@ "v")
  , Spec Proposed Coherence ''Alt_Many $
      Law "Many repetitions" [ForAll ("v" :| [])] $
        method "many" :@ "v" =:= method "<!>" :@ (method "some" :@ "v") :@ (at "f" Applicative "pure" :@ fn QNil)
  ]

type Plus_LeftIdentity f = forall a. f a -> f a
type Plus_RightIdentity f = forall a. f a -> f a
type Plus_AgreementWithAlternative f = forall a. T.Alternative f => f a

lawsPlus :: Article
lawsPlus = Article Documented
  "zero <!> m = m m <!> zero = m"
  []
  [ Spec Stated Structural ''Plus_LeftIdentity $
      Law "Left identity" [ForAll ("x" :| [])] $
        method "<!>" :@ method "zero" :@ "x" =:= "x"
  , Spec Stated Structural ''Plus_RightIdentity $
      Law "Right identity" [ForAll ("x" :| [])] $
        method "<!>" :@ "x" :@ method "zero" =:= "x"
  , Spec Stated Coherence ''Plus_AgreementWithAlternative $
      Law "Agreement with Alternative" [] $
        method "zero" =:= at "f" Alternative "empty"
  ]

type Bind_Associativity m = forall a b c. m a -> (a -> m b) -> (b -> m c) -> m c
type Bind_Flattening m = forall a. m (m (m a)) -> m a
type Bind_AgreementWithApply m = forall a b. m (a -> b) -> m a -> m b
type Bind_AgreementWithJoin m = forall a b. m a -> (a -> m b) -> m b
type Bind_JoinFromBind m = forall a. m (m a) -> m a

lawsBind :: Article
lawsBind = Article Documented
  "join = (>>- id) m >>- f = join (fmap f m)"
  []
  [ Spec Stated Structural ''Bind_Associativity $
      Law "Associativity" [ForAll ("m" :| ["f", "g"])] $
        method ">>-" :@ (method ">>-" :@ "m" :@ "f") :@ "g" =:=
          method ">>-" :@ "m" :@ lam "x" (method ">>-" :@ ("f" :@ "x") :@ "g")
  , Spec Stated Structural ''Bind_Flattening $
      Law "Flattening" [] $
        method "join" .:. method "join" =:= method "join" .:. method "fmap" :@ method "join"
  , Spec Stated Coherence ''Bind_AgreementWithApply $
      Law "Agreement with Apply" [ForAll ("u" :| ["v"])] $
        "u" <.> "v" =:= method ">>-" :@ "u" :@ lam "f" (method "fmap" :@ "f" :@ "v")
  , Spec Stated Coherence ''Bind_AgreementWithJoin $
      Law "Agreement with join" [ForAll ("m" :| ["f"])] $
        method ">>-" :@ "m" :@ "f" =:= method "join" :@ (method "fmap" :@ "f" :@ "m")
  , Spec Stated Coherence ''Bind_JoinFromBind $
      Law "Join from bind" [] $
        method "join" =:= lam "x" (method ">>-" :@ "x" :@ fnId)
  ]

type Monad_LeftIdentity m = forall a b. a -> (a -> m b) -> m b
type Monad_RightIdentity m = forall a. m a -> m a
type Monad_Associativity m = forall a b c. m a -> (a -> m b) -> (b -> m c) -> m c
type Monad_ApplicativeCoherence m = forall a b. m (a -> b) -> m a -> m b
type Monad_Injection m = forall a. a -> m a
type Monad_Sequencing m = forall a b. m a -> m b -> m b
type Monad_Mapping m = forall a b. (a -> b) -> m a -> m b

lawsMonad :: Article
lawsMonad = Article Documented
  "Associativity m >>= (\\x -> k x >>= h) = (m >>= k) >>= h"
  ["Identity uses pure via the documented agreement with return."]
  [ Spec Stated Structural ''Monad_LeftIdentity $
      Law "Left identity" [ForAll ("a" :| ["k"])] $
        method ">>=" :@ (method "pure" :@ "a") :@ "k" =:= "k" :@ "a"
  , Spec Stated Structural ''Monad_RightIdentity $
      Law "Right identity" [ForAll ("m" :| [])] $
        method ">>=" :@ "m" :@ method "pure" =:= "m"
  , Spec Stated Structural ''Monad_Associativity $
      Law "Associativity" [ForAll ("m" :| ["f", "g"])] $
        method ">>=" :@ (method ">>=" :@ "m" :@ "f") :@ "g" =:=
          method ">>=" :@ "m" :@ lam "x" (method ">>=" :@ ("f" :@ "x") :@ "g")
  , Spec Stated Coherence ''Monad_ApplicativeCoherence $
      Law "Applicative coherence" [ForAll ("u" :| ["v"])] $
        method "<*>" :@ "u" :@ "v" =:= method ">>=" :@ "u" :@ lam "f" (method "fmap" :@ "f" :@ "v")
  , Spec Stated Coherence ''Monad_Injection $
      Law "Injection" [] $
        method "pure" =:= method "return"
  , Spec Derived Coherence ''Monad_Sequencing $
      Law "Sequencing" [] $
        method ">>" =:= method "*>"
  , Spec Derived Coherence ''Monad_Mapping $
      Law "Mapping" [ForAll ("f" :| ["x"])] $
        method "fmap" :@ "f" :@ "x" =:= method ">>=" :@ "x" :@ (method "return" .:. "f")
  ]

type Alternative_Associativity f = forall a. f a -> f a -> f a -> f a
type Alternative_LeftIdentity f = forall a. f a -> f a
type Alternative_RightIdentity f = forall a. f a -> f a
type Alternative_RepetitionLeastSolutionsSome f = forall a. f a -> f [a]
type Alternative_RepetitionLeastSolutionsMany f = forall a. f a -> f [a]

lawsAlternative :: Article
lawsAlternative = Article Documented
  "some v = (:) <$> v <*> many v many v = some v <|> pure []"
  ["The two recursion equations specify fixed points. Leastness also requires an order on computations."]
  [ Spec Derived Structural ''Alternative_Associativity $
      Law "Associativity" [ForAll ("x" :| ["y", "z"])] $
        method "<|>" :@ (method "<|>" :@ "x" :@ "y") :@ "z" =:=
          method "<|>" :@ "x" :@ (method "<|>" :@ "y" :@ "z")
  , Spec Derived Structural ''Alternative_LeftIdentity $
      Law "Left identity" [ForAll ("x" :| [])] $
        method "<|>" :@ method "empty" :@ "x" =:= "x"
  , Spec Derived Structural ''Alternative_RightIdentity $
      Law "Right identity" [ForAll ("x" :| [])] $
        method "<|>" :@ "x" :@ method "empty" =:= "x"
  , Spec Stated Structural ''Alternative_RepetitionLeastSolutionsSome $
      Law "Repetition (least solutions) · some" [ForAll ("v" :| [])] $
        method "some" :@ "v" =:= method "<*>" :@ (fn QCons `mappedOver` "v") :@ (method "many" :@ "v")
  , Spec Stated Structural ''Alternative_RepetitionLeastSolutionsMany $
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
  "mzero >>= f = mzero v >> mzero = mzero"
  ["Right zero is a documented expectation. An effect before failure can remain observable, for example in IO."]
  [ Spec Stated Coherence ''MonadPlus_LeftZero $
      Law "Left zero" [ForAll ("k" :| [])] $
        method ">>=" :@ method "mzero" :@ "k" =:= method "mzero"
  , Spec Stated Coherence ''MonadPlus_RightZeroDocumentedExpectation $
      Law "Right zero (documented expectation)" [ForAll ("v" :| [])] $
        method ">>" :@ "v" :@ method "mzero" =:= method "mzero"
  , Spec Derived Coherence ''MonadPlus_MonoidIdentity $
      Law "Monoid identity" [ForAll ("m" :| [])] $
        Conclusion (method "mplus" :@ method "mzero" :@ "m") "m" [method "mplus" :@ "m" :@ method "mzero"]
  , Spec Derived Coherence ''MonadPlus_Associativity $
      Law "Associativity" [ForAll ("x" :| ["y", "z"])] $
        method "mplus" :@ (method "mplus" :@ "x" :@ "y") :@ "z" =:=
          method "mplus" :@ "x" :@ (method "mplus" :@ "y" :@ "z")
  , Spec Stated Coherence ''MonadPlus_Empty $
      Law "Empty" [] $
        method "mzero" =:= method "empty"
  , Spec Stated Coherence ''MonadPlus_Choice $
      Law "Choice" [] $
        method "mplus" =:= method "<|>"
  ]

type MonadFail_LeftZero m = forall a b. String -> (a -> m b) -> m b

lawsMonadFail :: Article
lawsMonadFail = Article Documented
  "fail s >>= f = fail s"
  ["An equation cannot enforce the guidance on raising exceptions or using error."]
  [ Spec Stated Structural ''MonadFail_LeftZero $
      Law "Left zero" [ForAll ("msg" :| ["k"])] $
        method ">>=" :@ (method "fail" :@ "msg") :@ "k" =:= method "fail" :@ "msg"
  ]

type MonadFix_Purity m = forall a. (a -> a) -> m a
type MonadFix_LeftShrinking m = forall a b. m b -> (a -> b -> m a) -> m a
type MonadFix_SlidingStrictH m = forall a b. (a -> b) -> (b -> m a) -> m b
type MonadFix_Nesting m = forall a. (a -> a -> m a) -> m a

lawsMonadFix :: Article
lawsMonadFix = Article Documented
  "Purity mfix (return . h) = return (fix h)"
  ["Sliding assumes a strict function. The checker verifies the types, leaving strictness as a premise."]
  [ Spec Stated Structural ''MonadFix_Purity $
      Law "Purity" [ForAll ("h" :| [])] $
        method "mfix" :@ (method "pure" .:. "h") =:= method "pure" :@ (fn QFix :@ "h")
  , Spec Stated Structural ''MonadFix_LeftShrinking $
      Law "Left shrinking" [ForAll ("a" :| ["f"])] $
        method "mfix" :@ lam "x" (method ">>=" :@ "a" :@ lam "y" ("f" :@ "x" :@ "y")) =:=
          method ">>=" :@ "a" :@ lam "y" (method "mfix" :@ lam "x" ("f" :@ "x" :@ "y"))
  , Spec Stated Structural ''MonadFix_SlidingStrictH $
      Law "Sliding (strict h)" [ForAll ("h" :| ["f"]), Strict "h"] $
        method "mfix" :@ (method "fmap" :@ "h" .:. "f") =:=
          method "fmap" :@ "h" :@ (method "mfix" :@ ("f" .:. "h"))
  , Spec Stated Structural ''MonadFix_Nesting $
      Law "Nesting" [ForAll ("f" :| [])] $
        method "mfix" :@ lam "x" (method "mfix" :@ lam "y" ("f" :@ "x" :@ "y")) =:=
          method "mfix" :@ lam "x" ("f" :@ "x" :@ "x")
  ]

type MonadZip_Naturality m = forall a b c d. (a -> c) -> (b -> d) -> m a -> m b -> m (c,d)
type MonadZip_InformationPreservation m = forall a b. m a -> m b -> (m a,m b)
type MonadZip_Pairing m = forall a b. m a -> m b -> m (a,b)
type MonadZip_Combination m = forall a b c. (a -> b -> c) -> m a -> m b -> m c
type MonadZip_Projections m = forall a b. m (a,b) -> (m a,m b)

lawsMonadZip :: Article
lawsMonadZip = Article Documented
  "Naturality liftM (f *** g) (mzip ma mb) = mzip (liftM f ma) (liftM g mb)"
  ["Here fmap stands for liftM. Recovery requires identical shapes, tested by replacing the elements with ()."]
  [ Spec Stated Structural ''MonadZip_Naturality $
      Law "Naturality" [ForAll ("f" :| ["g", "x", "y"])] $
        method "fmap" :@ (fn QBoth :@ "f" :@ "g") :@ (method "mzip" :@ "x" :@ "y") =:=
          method "mzip" :@ (method "fmap" :@ "f" :@ "x") :@ (method "fmap" :@ "g" :@ "y")
  , Spec Stated Structural ''MonadZip_InformationPreservation $
      Law "Information preservation" [ForAll ("x" :| ["y"]), Assuming (method "<$" :@ fn QUnit :@ "x") (method "<$" :@ fn QUnit :@ "y")] $
        method "munzip" :@ (method "mzip" :@ "x" :@ "y") =:= fn QPair :@ "x" :@ "y"
  , Spec Derived Coherence ''MonadZip_Pairing $
      Law "Pairing" [] $
        method "mzip" =:= method "mzipWith" :@ fn QPair
  , Spec Derived Coherence ''MonadZip_Combination $
      Law "Combination" [ForAll ("f" :| ["x", "y"])] $
        method "mzipWith" :@ "f" :@ "x" :@ "y" =:= (fn QUncurry :@ "f" `mappedOver` (method "mzip" :@ "x" :@ "y"))
  , Spec Derived Coherence ''MonadZip_Projections $
      Law "Projections" [ForAll ("p" :| [])] $
        method "munzip" :@ "p" =:= fn QPair :@ (fn QFst `mappedOver` "p") :@ (fn QSnd `mappedOver` "p")
  ]

type Semigroup_Associativity a = a -> a -> a -> a
type Semigroup_Singleton a = a -> a
type Semigroup_Multiplication a = NonEmpty (NonEmpty a) -> a
type Semigroup_Repetition a = Integer -> a -> a

lawsSemigroup :: Article
lawsSemigroup = Article Documented
  "Associativity x <> (y <> z) = (x <> y) <> z"
  ["The recurrence uses positive Integer multipliers to avoid bounded arithmetic overflow."]
  [ Spec Stated Structural ''Semigroup_Associativity $
      Law "Associativity" [ForAll ("x" :| ["y", "z"])] $
        method "<>" :@ (method "<>" :@ "x" :@ "y") :@ "z" =:=
          method "<>" :@ "x" :@ (method "<>" :@ "y" :@ "z")
  , Spec Stated Structural ''Semigroup_Singleton $
      Law "Singleton" [] $
        method "sconcat" .:. at (Fixed ''NonEmpty) Applicative "pure" =:= fnId
  , Spec Stated Structural ''Semigroup_Multiplication $
      Law "Multiplication" [] $
        method "sconcat" .:. fn QJoin =:= method "sconcat" .:. at (Fixed ''NonEmpty) Functor "fmap" :@ method "sconcat"
  , Spec Derived Coherence ''Semigroup_Repetition $
      Law "Positive repetition" [ForAll ("n" :| ["x"]), Assuming (fn QGreater :@ "n" :@ Natural 0) (fn QTrue)] $
        method "stimes" :@ (fn QPlus :@ "n" :@ Natural 1) :@ "x" =:=
          method "<>" :@ "x" :@ (method "stimes" :@ "n" :@ "x")
  ]

type Monoid_LeftIdentity a = a -> a
type Monoid_RightIdentity a = a -> a
type Monoid_Concatenation a = [a] -> a
type Monoid_Singleton a = a -> a
type Monoid_Multiplication a = [[a]] -> a
type Monoid_Append a = a -> a -> a
type Monoid_NonEmptyConcatenation a = NonEmpty a -> a

lawsMonoid :: Article
lawsMonoid = Article Documented
  "Right identity x <> mempty = x Left identity mempty <> x = x"
  ["Associativity is inherited from Semigroup."]
  [ Spec Stated Structural ''Monoid_LeftIdentity $
      Law "Left identity" [ForAll ("x" :| [])] $
        method "<>" :@ method "mempty" :@ "x" =:= "x"
  , Spec Stated Structural ''Monoid_RightIdentity $
      Law "Right identity" [ForAll ("x" :| [])] $
        method "<>" :@ "x" :@ method "mempty" =:= "x"
  , Spec Stated Structural ''Monoid_Concatenation $
      Law "Concatenation" [ForAll ("xs" :| [])] $
        method "mconcat" :@ "xs" =:=
          at (Fixed ''[]) Foldable "foldr" :@ method "<>" :@ method "mempty" :@ "xs"
  , Spec Stated Structural ''Monoid_Singleton $
      Law "Singleton" [] $
        method "mconcat" .:. at (Fixed ''[]) Applicative "pure" =:= fnId
  , Spec Stated Structural ''Monoid_Multiplication $
      Law "Multiplication" [] $
        method "mconcat" .:. fn QJoin =:= method "mconcat" .:. at (Fixed ''[]) Functor "fmap" :@ method "mconcat"
  , Spec Stated Coherence ''Monoid_Append $
      Law "Append" [] $
        method "mappend" =:= method "<>"
  , Spec Derived Coherence ''Monoid_NonEmptyConcatenation $
      Law "Non-empty concatenation" [] $
        method "mconcat" .:. at (Fixed ''NonEmpty) Foldable "toList" =:= method "sconcat"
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

lawsFoldable :: Article
lawsFoldable = Article Documented
  "length = getSum . foldMap (Sum . const 1)"
  ["Agreement includes evaluation order and strictness. Equality alone does not check productivity on infinite structures. The numeric and extrema forms assume lawful operations on finite inputs. The extrema require a nonempty structure. Haddock calls for foldMap equivalents and gives explicit formulas for sum and product."]
  [ Spec Stated Coherence ''Foldable_RightFold $
      Law "Right fold" [ForAll ("f" :| ["z", "t"])] $
        method "foldr" :@ "f" :@ "z" :@ "t" =:=
          fn QAppEndo :@ (method "foldMap" :@ (fn QEndo .:. "f") :@ "t") :@ "z"
  , Spec Stated Coherence ''Foldable_LeftFold $
      Law "Left fold" [ForAll ("f" :| ["z", "t"])] $
        method "foldl" :@ "f" :@ "z" :@ "t" =:=
          fn QAppEndo :@ (fn QGetDual :@ (method "foldMap" :@ (fn QDual .:. fn QEndo .:. fn QFlip :@ "f") :@ "t")) :@ "z"
  , Spec Stated Coherence ''Foldable_Consistency $
      Law "Consistency" [ForAll ("t" :| [])] $
        method "fold" :@ "t" =:= method "foldMap" :@ fnId :@ "t"
  , Spec Derived Coherence ''Foldable_ListOrder $
      Law "List order" [] $
        method "toList" =:= method "foldr" :@ fn QCons :@ fn QNil
  , Spec Derived Coherence ''Foldable_Mapping $
      Law "Mapping" [ForAll ("f" :| ["g"])] $
        method "foldMap" :@ "f" .:. at "t" Functor "fmap" :@ "g" =:= method "foldMap" :@ ("f" .:. "g")
  , Spec Stated Coherence ''Foldable_Length $
      Law "Length" [] $
        method "length" =:= fn QGetSum .:. method "foldMap" :@ (fn QSum .:. fn QConst :@ Natural 1)
  , Spec Stated Coherence ''Foldable_Sum $
      Law "Sum" [] $
        Conclusion (method "sum") (fn QGetSum .:. method "foldMap'" :@ fn QSum)
          [method "foldl'" :@ fn QPlus :@ Natural 0]
  , Spec Stated Coherence ''Foldable_Product $
      Law "Product" [] $
        Conclusion (method "product") (fn QGetProduct .:. method "foldMap'" :@ fn QProduct)
          [method "foldl'" :@ fn QTimes :@ Natural 1]
  , Spec Derived Coherence ''Foldable_Maximum $
      Law "Maximum on nonempty inputs" [ForAll ("t" :| []), Assuming (method "null" :@ "t") (fn QFalse)] $
        Conclusion (fn QJust :@ (method "maximum" :@ "t"))
          (at (Fixed ''Maybe) Functor "fmap" :@ fn QGetMax :@ (method "foldMap'" :@ (fn QJust .:. fn QMax) :@ "t"))
          [fn QJust :@ (method "foldl1" :@ fn QMaxOf :@ "t")]
  , Spec Derived Coherence ''Foldable_Minimum $
      Law "Minimum on nonempty inputs" [ForAll ("t" :| []), Assuming (method "null" :@ "t") (fn QFalse)] $
        Conclusion (fn QJust :@ (method "minimum" :@ "t"))
          (at (Fixed ''Maybe) Functor "fmap" :@ fn QGetMin :@ (method "foldMap'" :@ (fn QJust .:. fn QMin) :@ "t"))
          [fn QJust :@ (method "foldr1" :@ fn QMinOf :@ "t")]
  , Spec Stated Coherence ''Foldable_FoldAfterMap $
      Law "Folding after mapping" [ForAll ("f" :| [])] $
        method "foldMap" :@ "f" =:= method "fold" .:. at "t" Functor "fmap" :@ "f"
  , Spec Derived Coherence ''Foldable_Emptiness $
      Law "Emptiness" [] $
        method "null" =:= method "foldr" :@ (fn QConst :@ (fn QConst :@ fn QFalse)) :@ fn QTrue
  , Spec Derived Coherence ''Foldable_Membership $
      Law "Membership" [ForAll ("x" :| [])] $
        method "elem" :@ "x" =:= method "foldr" :@ (fn QOr .:. fn QEq :@ "x") :@ fn QFalse
  , Spec Derived Coherence ''Foldable_StrictRight $
      Law "Strict right fold" [ForAll ("f" :| ["z"])] $
        method "foldr'" :@ "f" :@ "z" =:= at (Fixed ''[]) Foldable "foldr'" :@ "f" :@ "z" .:. method "toList"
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
  "The largest element of a non-empty structure. This function is equivalent to foldr1 max"
  ["The consistency with foldMap needs a Monoid. The non-empty reductions need only a Semigroup."]
  [ Spec Derived Coherence ''Foldable1_ConsistencyForMonoids $
      Law "Consistency for monoids" [ForAll ("f" :| ["t"])] $
        method "foldMap1" :@ "f" :@ "t" =:= method "foldMap" :@ "f" :@ "t"
  , Spec Derived Coherence ''Foldable1_Reduction $
      Law "Reduction" [ForAll ("t" :| [])] $
        method "fold1" :@ "t" =:= method "foldMap1" :@ fnId :@ "t"
  , Spec Derived Coherence ''Foldable1_Order $
      Law "Order" [ForAll ("f" :| ["t"])] $
        method "foldMap1" :@ "f" :@ "t" =:=
          at "b" Semigroup "sconcat" :@ (at (Fixed ''NonEmpty) Functor "fmap" :@ "f" :@ (method "toNonEmpty" :@ "t"))
  , Spec Derived Coherence ''Foldable1_NonEmptyOrder $
      Law "Non-empty order" [] $
        at (Fixed ''NonEmpty) Foldable "toList" .:. method "toNonEmpty" =:= method "toList"
  , Spec Stated Coherence ''Foldable1_Max $
      Law "Maximum" [] $
        method "maximum" =:= method "foldr1" :@ fn QMaxOf
  , Spec Stated Coherence ''Foldable1_Min $
      Law "Minimum" [] $
        method "minimum" =:= method "foldr1" :@ fn QMinOf
  , Spec Derived Coherence ''Foldable1_Head $
      Law "Head" [] $
        method "head" =:= method "foldr1" :@ fn QConst
  , Spec Derived Coherence ''Foldable1_Last $
      Law "Last" [] $
        method "last" =:= method "foldl1" :@ (fn QFlip :@ fn QConst)
  , Spec Derived Coherence ''Foldable1_Left $
      Law "Left reduction" [ForAll ("f" :| ["g"])] $
        method "foldlMap1" :@ "f" :@ "g" =:=
          at (Fixed ''NonEmpty) Foldable1 "foldlMap1" :@ "f" :@ "g" .:. method "toNonEmpty"
  , Spec Derived Coherence ''Foldable1_StrictLeft $
      Law "Strict left reduction" [ForAll ("f" :| ["g"])] $
        method "foldlMap1'" :@ "f" :@ "g" =:=
          at (Fixed ''NonEmpty) Foldable1 "foldlMap1'" :@ "f" :@ "g" .:. method "toNonEmpty"
  , Spec Derived Coherence ''Foldable1_Right $
      Law "Right reduction" [ForAll ("f" :| ["g"])] $
        method "foldrMap1" :@ "f" :@ "g" =:=
          at (Fixed ''NonEmpty) Foldable1 "foldrMap1" :@ "f" :@ "g" .:. method "toNonEmpty"
  , Spec Derived Coherence ''Foldable1_StrictRight $
      Law "Strict right reduction" [ForAll ("f" :| ["g"])] $
        method "foldrMap1'" :@ "f" :@ "g" =:=
          at (Fixed ''NonEmpty) Foldable1 "foldrMap1'" :@ "f" :@ "g" .:. method "toNonEmpty"
  , Spec Derived Coherence ''Foldable1_StrictMap $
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
type Traversable_SequenceIdentity t = forall a. t (Identity a) -> Identity (t a)
type Traversable_SequenceComposition t = forall a f g. (T.Applicative f, T.Applicative g) => t (f (g a)) -> Compose f g (t a)

lawsTraversable :: Article
lawsTraversable = Article Documented
  "Naturality t . traverse f = traverse (t . f) for every applicative transformation t"
  ["The order of effects must agree with the fold. The applicative laws also give the sequenceA formulation."]
  [ Spec Stated Structural ''Traversable_Identity $
      Law "Identity" [] $ method "traverse" :@ fn QIdentity =:= fn QIdentity
  , Spec Stated Structural ''Traversable_Composition $
      Law "Composition" [ForAll ("g" :| ["f"])] $
        method "traverse" :@ (fn QCompose .:. at "f" Functor "fmap" :@ "g" .:. "f") =:=
          fn QCompose .:. at "f" Functor "fmap" :@ (method "traverse" :@ "g") .:. method "traverse" :@ "f"
  , Spec Stated Structural ''Traversable_Naturality $
      Law "Naturality" [ForAll ("h" :| ["f"]), Transformation ApplicativeTransformation "h"] $
        "h" .:. method "traverse" :@ "f" =:= method "traverse" :@ ("h" .:. "f")
  , Spec Stated Coherence ''Traversable_CoherenceFmap $
      Law "Coherence · fmap" [] $ method "fmap" =:= fn QFmapDefault
  , Spec Stated Coherence ''Traversable_CoherenceFoldMap $
      Law "Coherence · foldMap" [] $ method "foldMap" =:= fn QFoldMapDefault
  , Spec Derived Coherence ''Traversable_Sequencing $
      Law "Sequencing" [] $
        method "sequenceA" =:= method "traverse" :@ fnId
  , Spec Derived Coherence ''Traversable_TraversalFromSequencing $
      Law "Traversal from sequencing" [ForAll ("f" :| [])] $
        method "traverse" :@ "f" =:= method "sequenceA" .:. method "fmap" :@ "f"
  , Spec Stated Coherence ''Traversable_MonadicTraversal $
      Law "Monadic traversal" [] $
        method "mapM" =:= method "traverse"
  , Spec Stated Coherence ''Traversable_MonadicSequencing $
      Law "Monadic sequencing" [] $
        method "sequence" =:= method "sequenceA"
  , Spec Stated Structural ''Traversable_SequenceIdentity $
      Law "Sequence identity" [] $
        method "sequenceA" =:= fn QIdentity .:. method "fmap" :@ fn QRunIdentity
  , Spec Stated Structural ''Traversable_SequenceComposition $
      Law "Sequence composition" [] $
        method "sequenceA" .:. method "fmap" :@ fn QCompose =:=
          fn QCompose .:. at "f" Functor "fmap" :@ method "sequenceA" .:. method "sequenceA"
  ]

type Traversable1_Identity t = forall a. t a -> Identity (t a)
type Traversable1_NaturalityForApplyTransformations t = forall a b f g. (T.Apply f, T.Apply g) => (forall x. f x -> g x) -> (a -> f b) -> t a -> g (t b)
type Traversable1_AgreementForCompatibleEffects t = forall a b f. (T.Apply f, T.Applicative f) => (a -> f b) -> t a -> f (t b)
type Traversable1_Composition t = forall a b c f g. (T.Apply f, T.Apply g) => (b -> g c) -> (a -> f b) -> t a -> Compose f g (t c)
type Traversable1_Sequencing t = forall a f. T.Apply f => t (f a) -> f (t a)
type Traversable1_TraversalFromSequencing t = forall a b f. T.Apply f => (a -> f b) -> t a -> f (t b)

lawsTraversable1 :: Article
lawsTraversable1 = Article Unspecified
  "class (Foldable1 t, Traversable t) => Traversable1 (t :: Type -> Type) where"
  ["These are the Traversable laws restricted to non-empty structures and Apply. Agreement assumes compatible application operations."]
  [ Spec Proposed Structural ''Traversable1_Identity $
      Law "Identity" [] $ method "traverse1" :@ fn QIdentity =:= fn QIdentity
  , Spec Proposed Structural ''Traversable1_NaturalityForApplyTransformations $
      Law "Naturality for Apply transformations" [ForAll ("h" :| ["f"]), Transformation ApplyTransformation "h"] $
        "h" .:. method "traverse1" :@ "f" =:= method "traverse1" :@ ("h" .:. "f")
  , Spec Proposed Coherence ''Traversable1_AgreementForCompatibleEffects $
      Law "Agreement for compatible effects" [ForAll ("f" :| ["t"])] $
        method "traverse1" :@ "f" :@ "t" =:= method "traverse" :@ "f" :@ "t"
  , Spec Proposed Structural ''Traversable1_Composition $
      Law "Composition" [ForAll ("g" :| ["f"])] $
        method "traverse1" :@ (fn QCompose .:. at "f" Functor "fmap" :@ "g" .:. "f") =:=
          fn QCompose .:. at "f" Functor "fmap" :@ (method "traverse1" :@ "g") .:. method "traverse1" :@ "f"
  , Spec Proposed Coherence ''Traversable1_Sequencing $
      Law "Sequencing" [] $
        method "sequence1" =:= method "traverse1" :@ fnId
  , Spec Proposed Coherence ''Traversable1_TraversalFromSequencing $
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

lawsBifunctor :: Article
lawsBifunctor = Article Documented
  "The second method must agree with fmap: second ≡ fmap"
  []
  [ Spec Stated Structural ''Bifunctor_Identity $
      Law "Identity" [] $ method "bimap" :@ fnId :@ fnId =:= fnId
  , Spec Derived Structural ''Bifunctor_Composition $
      Law "Composition" [ForAll ("f" :| ["g", "h", "i"])] $
        method "bimap" :@ ("f" .:. "g") :@ ("h" .:. "i") =:=
          method "bimap" :@ "f" :@ "h" .:. method "bimap" :@ "g" :@ "i"
  , Spec Stated Coherence ''Bifunctor_SuperclassCoherence $
      Law "Superclass coherence" [] $ method "second" =:= at ("p" :$ "c") Functor "fmap"
  , Spec Stated Coherence ''Bifunctor_BothArguments $
      Law "Both arguments" [ForAll ("f" :| ["g"])] $
        method "bimap" :@ "f" :@ "g" =:= method "first" :@ "f" .:. method "second" :@ "g"
  , Spec Stated Coherence ''Bifunctor_FirstViaBimap $
      Law "first via bimap" [ForAll ("f" :| [])] $
        method "first" :@ "f" =:= method "bimap" :@ "f" :@ fnId
  , Spec Stated Structural ''Bifunctor_FirstIdentity $
      Law "first identity" [] $
        method "first" :@ fnId =:= fnId
  , Spec Stated Coherence ''Bifunctor_SecondViaBimap $
      Law "second via bimap" [ForAll ("f" :| [])] $
        method "second" :@ "f" =:= method "bimap" :@ fnId :@ "f"
  , Spec Stated Structural ''Bifunctor_SecondIdentity $
      Law "second identity" [] $
        method "second" :@ fnId =:= fnId
  ]

type Bifoldable_Reduction p = forall m. T.Monoid m => p m m -> m
type Bifoldable_RightFold p = forall a b m. T.Monoid m => (a -> m) -> (b -> m) -> p a b -> m
type Bifoldable_WithBifunctor p = forall a b m. (T.Monoid m, T.Bifunctor p) => (a -> m) -> (b -> m) -> p a b -> m
type Bifoldable_RightFoldViaEndo p = forall a b c. (a -> c -> c) -> (b -> c -> c) -> c -> p a b -> c
type Bifoldable_LeftFoldWithFoldable p = forall a b c. (T.Foldable (p a)) => (c -> b -> c) -> c -> p a b -> c
type Bifoldable_RightFoldWithFoldable p = forall a b c. (T.Foldable (p a)) => (b -> c -> c) -> c -> p a b -> c
type Bifoldable_ReductionWithFoldable p = forall a b m. (T.Monoid m, T.Foldable (p a)) => (b -> m) -> p a b -> m

lawsBifoldable :: Article
lawsBifoldable = Article Documented
  "bifold ≡ bifoldMap id id"
  ["The fold with bimap assumes both instances. Use (<>) for mappend. Agreements with Foldable are up to laziness."]
  [ Spec Stated Structural ''Bifoldable_Reduction $
      Law "Reduction" [] $ method "bifold" =:= method "bifoldMap" :@ fnId :@ fnId
  , Spec Stated Structural ''Bifoldable_RightFold $
      Law "Right fold" [ForAll ("f" :| ["g"])] $
        method "bifoldMap" :@ "f" :@ "g" =:=
          method "bifoldr" :@ (at "m" Semigroup "<>" .:. "f") :@ (at "m" Semigroup "<>" .:. "g") :@ at "m" Monoid "mempty"
  , Spec Stated Coherence ''Bifoldable_WithBifunctor $
      Law "With Bifunctor" [ForAll ("f" :| ["g"])] $
        method "bifoldMap" :@ "f" :@ "g" =:=
          method "bifold" .:. at "p" Bifunctor "bimap" :@ "f" :@ "g"
  , Spec Stated Structural ''Bifoldable_RightFoldViaEndo $
      Law "Right fold via Endo" [ForAll ("f" :| ["g", "z", "t"])] $
        method "bifoldr" :@ "f" :@ "g" :@ "z" :@ "t" =:=
          fn QAppEndo :@ (method "bifoldMap" :@ (fn QEndo .:. "f") :@ (fn QEndo .:. "g") :@ "t") :@ "z"
  , Spec Stated Coherence ''Bifoldable_LeftFoldWithFoldable $
      Law "Left fold with Foldable" [] $
        method "bifoldl" :@ fn QConst =:= at ("p" :$ "a") Foldable "foldl"
  , Spec Stated Coherence ''Bifoldable_RightFoldWithFoldable $
      Law "Right fold with Foldable" [] $
        method "bifoldr" :@ (fn QFlip :@ fn QConst) =:= at ("p" :$ "a") Foldable "foldr"
  , Spec Stated Coherence ''Bifoldable_ReductionWithFoldable $
      Law "Reduction with Foldable" [] $
        method "bifoldMap" :@ (fn QConst :@ at "m" Monoid "mempty") =:= at ("p" :$ "a") Foldable "foldMap"
  ]

type Bitraversable_Identity t = forall a b. t a b -> Identity (t a b)
type Bitraversable_NaturalityForApplicativeTransformations t = forall a b c d f g. (T.Applicative f, T.Applicative g) => (forall x. f x -> g x) -> (a -> f c) -> (b -> f d) -> t a b -> g (t c d)
type Bitraversable_Composition t = forall a b c d e f g h. (T.Applicative f, T.Applicative g) => (c -> g e) -> (a -> f c) -> (d -> g h) -> (b -> f d) -> t a b -> Compose f g (t e h)
type Bitraversable_Sequencing t = forall a b f. T.Applicative f => t (f a) (f b) -> f (t a b)
type Bitraversable_TraversalFromSequencing t = forall a b c d f. T.Applicative f => (a -> f c) -> (b -> f d) -> t a b -> f (t c d)
type Bitraversable_Mapping t = forall a b c d. (a -> c) -> (b -> d) -> t a b -> Identity (t c d)
type Bitraversable_Folding t = forall a b m. T.Monoid m => (a -> m) -> (b -> m) -> t a b -> m
type Bitraversable_WithTraversable t = forall a b c f. (T.Traversable (t a), T.Applicative f) => (b -> f c) -> t a b -> f (t a c)

lawsBitraversable :: Article
lawsBitraversable = Article Documented
  "traverse ≡ bitraverse pure"
  ["Agreement with Traversable assumes an instance for the partially applied type and holds up to laziness."]
  [ Spec Stated Structural ''Bitraversable_Identity $
      Law "Identity" [] $
        method "bitraverse" :@ fn QIdentity :@ fn QIdentity =:= fn QIdentity
  , Spec Stated Structural ''Bitraversable_NaturalityForApplicativeTransformations $
      Law "Naturality for applicative transformations" [ForAll ("h" :| ["f", "g"]), Transformation ApplicativeTransformation "h"] $
        "h" .:. method "bitraverse" :@ "f" :@ "g" =:=
          method "bitraverse" :@ ("h" .:. "f") :@ ("h" .:. "g")
  , Spec Stated Structural ''Bitraversable_Composition $
      Law "Composition" [ForAll ("h" :| ["f", "k", "g"])] $
        method "bitraverse" :@ (fn QCompose .:. at "f" Functor "fmap" :@ "h" .:. "f") :@ (fn QCompose .:. at "f" Functor "fmap" :@ "k" .:. "g") =:=
          fn QCompose .:. at "f" Functor "fmap" :@ (method "bitraverse" :@ "h" :@ "k") .:. method "bitraverse" :@ "f" :@ "g"
  , Spec Derived Coherence ''Bitraversable_Sequencing $
      Law "Sequencing" [] $
        fn QBisequence =:= method "bitraverse" :@ fnId :@ fnId
  , Spec Derived Coherence ''Bitraversable_TraversalFromSequencing $
      Law "Traversal from sequencing" [ForAll ("f" :| ["g"])] $
        method "bitraverse" :@ "f" :@ "g" =:= fn QBisequence .:. method "bimap" :@ "f" :@ "g"
  , Spec Derived Coherence ''Bitraversable_Mapping $
      Law "Mapping" [ForAll ("f" :| ["g"])] $
        fn QIdentity .:. method "bimap" :@ "f" :@ "g" =:= method "bitraverse" :@ (fn QIdentity .:. "f") :@ (fn QIdentity .:. "g")
  , Spec Derived Coherence ''Bitraversable_Folding $
      Law "Folding" [ForAll ("f" :| ["g"])] $
        method "bifoldMap" :@ "f" :@ "g" =:= fn QGetConst .:. method "bitraverse" :@ (fn QConstCon .:. "f") :@ (fn QConstCon .:. "g")
  , Spec Stated Coherence ''Bitraversable_WithTraversable $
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
  "duplicated = extended id"
  []
  [ Spec Derived Structural ''Extend_Coassociativity $
      Law "Coassociativity" [] $
        method "duplicated" .:. method "duplicated" =:=
          method "fmap" :@ method "duplicated" .:. method "duplicated"
  , Spec Derived Structural ''Extend_Extension $
      Law "Extension" [ForAll ("f" :| ["g"])] $
        method "extended" :@ "f" .:. method "extended" :@ "g" =:=
          method "extended" :@ ("f" .:. method "extended" :@ "g")
  , Spec Stated Coherence ''Extend_CoherenceExtended $
      Law "Coherence · extended" [ForAll ("f" :| [])] $
        method "extended" :@ "f" =:= method "fmap" :@ "f" .:. method "duplicated"
  , Spec Stated Coherence ''Extend_CoherenceDuplicated $
      Law "Coherence · duplicated" [] $ method "duplicated" =:= method "extended" :@ fnId
  , Spec Stated Structural ''Extend_NaturalityOfDuplication $
      Law "Naturality of duplication" [ForAll ("f" :| [])] $
        method "fmap" :@ (method "fmap" :@ "f") .:. method "duplicated" =:= method "duplicated" .:. method "fmap" :@ "f"
  ]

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

lawsComonad :: Article
lawsComonad = Article Documented
  "extend f = fmap f . duplicate duplicate = extend id fmap f = extend (f . extract)"
  []
  [ Spec Stated Structural ''Comonad_LeftCounit $
      Law "Left counit" [] $ method "extract" .:. method "duplicate" =:= fnId
  , Spec Stated Structural ''Comonad_RightCounit $
      Law "Right counit" [] $
        method "fmap" :@ method "extract" .:. method "duplicate" =:= fnId
  , Spec Stated Structural ''Comonad_Coassociativity $
      Law "Coassociativity" [] $
        method "duplicate" .:. method "duplicate" =:=
          method "fmap" :@ method "duplicate" .:. method "duplicate"
  , Spec Stated Coherence ''Comonad_Coherence $
      Law "Coherence" [ForAll ("f" :| [])] $
        method "extend" :@ "f" =:= method "fmap" :@ "f" .:. method "duplicate"
  , Spec Stated Structural ''Comonad_NaturalityOfDuplication $
      Law "Naturality of duplication" [ForAll ("f" :| [])] $
        method "fmap" :@ (method "fmap" :@ "f") .:. method "duplicate" =:= method "duplicate" .:. method "fmap" :@ "f"
  , Spec Stated Coherence ''Comonad_Duplication $
      Law "Duplication" [] $
        method "duplicate" =:= method "extend" :@ fnId
  , Spec Stated Coherence ''Comonad_Mapping $
      Law "Mapping" [ForAll ("f" :| [])] $
        method "fmap" :@ "f" =:= method "extend" :@ ("f" .:. method "extract")
  , Spec Stated Structural ''Comonad_LeftIdentity $
      Law "Left identity" [] $
        method "extend" :@ method "extract" =:= fnId
  , Spec Stated Structural ''Comonad_RightIdentity $
      Law "Right identity" [ForAll ("f" :| [])] $
        method "extract" .:. method "extend" :@ "f" =:= "f"
  , Spec Stated Structural ''Comonad_Associativity $
      Law "Associativity" [ForAll ("f" :| ["g"])] $
        method "extend" :@ "f" .:. method "extend" :@ "g" =:= method "extend" :@ ("f" .:. method "extend" :@ "g")
  , Spec Stated Structural ''Comonad_NaturalityOfExtraction $
      Law "Naturality of extraction" [ForAll ("f" :| [])] $
        method "extract" .:. method "fmap" :@ "f" =:= "f" .:. method "extract"
  ]

type Semigroupoid_Associativity p = forall a b c d. p c d -> p b c -> p a b -> p a d

lawsSemigroupoid :: Article
lawsSemigroupoid = Article Descriptive
  "Category sans id"
  []
  [ Spec Derived Structural ''Semigroupoid_Associativity $
      Law "Associativity" [ForAll ("h" :| ["g", "f"])] $
        method "o" :@ "h" :@ (method "o" :@ "g" :@ "f") =:=
          method "o" :@ (method "o" :@ "h" :@ "g") :@ "f"
  ]

type Category_Associativity p = forall a b c d. p c d -> p b c -> p a b -> p a d
type Category_LeftIdentity p = forall a b. p a b -> p a b
type Category_RightIdentity p = forall a b. p a b -> p a b

lawsCategory :: Article
lawsCategory = Article Documented
  "Associativity f . (g . h) = (f . g) . h"
  []
  [ Spec Stated Structural ''Category_Associativity $
      Law "Associativity" [ForAll ("h" :| ["g", "f"])] $
        method "." :@ "h" :@ (method "." :@ "g" :@ "f") =:=
          method "." :@ (method "." :@ "h" :@ "g") :@ "f"
  , Spec Stated Structural ''Category_LeftIdentity $
      Law "Left identity" [ForAll ("f" :| [])] $ method "." :@ method "id" :@ "f" =:= "f"
  , Spec Stated Structural ''Category_RightIdentity $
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
  "arr id = id arr (f >>> g) = arr f >>> arr g"
  ["Inside arr, id and the arrow combinators act on functions. The outer identity is Category.id."]
  [ Spec Stated Structural ''Arrow_Identity $
      Law "Identity" [] $ method "arr" :@ fnId =:= method "id"
  , Spec Stated Structural ''Arrow_Composition $
      Law "Composition" [ForAll ("f" :| ["g"])] $
        method "arr" :@ ("f" >.> "g") =:= method "arr" :@ "f" >.> method "arr" :@ "g"
  , Spec Stated Structural ''Arrow_Lifting $
      Law "Lifting" [ForAll ("f" :| [])] $
        method "first" :@ (method "arr" :@ "f") =:= method "arr" :@ (fn QFirst :@ "f")
  , Spec Stated Structural ''Arrow_Sequencing $
      Law "Sequencing" [ForAll ("f" :| ["g"])] $
        method "first" :@ ("f" >.> "g") =:= method "first" :@ "f" >.> method "first" :@ "g"
  , Spec Stated Structural ''Arrow_Projection $
      Law "Projection" [ForAll ("f" :| [])] $
        method "first" :@ "f" >.> method "arr" :@ fn QFst =:= method "arr" :@ fn QFst >.> "f"
  , Spec Stated Structural ''Arrow_Independence $
      Law "Independence" [ForAll ("f" :| ["g"])] $
        method "first" :@ "f" >.> method "arr" :@ (fn QBoth :@ fnId :@ "g") =:=
          method "arr" :@ (fn QBoth :@ fnId :@ "g") >.> method "first" :@ "f"
  , Spec Stated Structural ''Arrow_Reassociation $
      Law "Reassociation" [ForAll ("f" :| []), assoc] $
        method "first" :@ (method "first" :@ "f") >.> method "arr" :@ Ref (LocalName "assoc") =:=
          method "arr" :@ Ref (LocalName "assoc") >.> method "first" :@ "f"
  , Spec Derived Coherence ''Arrow_Second $
      Law "Second" [ForAll ("f" :| [])] $
        method "second" :@ "f" =:= method "arr" :@ fn QSwap >.> method "first" :@ "f" >.> method "arr" :@ fn QSwap
  , Spec Derived Coherence ''Arrow_ParallelComposition $
      Law "Parallel composition" [ForAll ("f" :| ["g"])] $
        method "***" :@ "f" :@ "g" =:= method "first" :@ "f" >.> method "second" :@ "g"
  , Spec Derived Coherence ''Arrow_Fanout $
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
  "left (arr f) = arr (left f)"
  []
  [ Spec Stated Structural ''ArrowChoice_Lifting $
      Law "Lifting" [ForAll ("f" :| [])] $
        method "left" :@ (method "arr" :@ "f") =:= method "arr" :@ (fn QLeftArrow :@ "f")
  , Spec Stated Structural ''ArrowChoice_Sequencing $
      Law "Sequencing" [ForAll ("f" :| ["g"])] $
        method "left" :@ ("f" >.> "g") =:= method "left" :@ "f" >.> method "left" :@ "g"
  , Spec Stated Structural ''ArrowChoice_Injection $
      Law "Injection" [ForAll ("f" :| [])] $
        "f" >.> method "arr" :@ fn QLeft =:= method "arr" :@ fn QLeft >.> method "left" :@ "f"
  , Spec Stated Structural ''ArrowChoice_Independence $
      Law "Independence" [ForAll ("f" :| ["g"])] $
        method "left" :@ "f" >.> method "arr" :@ (fn QSplit :@ fnId :@ "g") =:=
          method "arr" :@ (fn QSplit :@ fnId :@ "g") >.> method "left" :@ "f"
  , Spec Stated Structural ''ArrowChoice_Reassociation $
      Law "Reassociation" [ForAll ("f" :| []), assocSum] $
        method "left" :@ (method "left" :@ "f") >.> method "arr" :@ Ref (LocalName "assocSum") =:=
          method "arr" :@ Ref (LocalName "assocSum") >.> method "left" :@ "f"
  , Spec Derived Coherence ''ArrowChoice_Right $
      Law "Right" [ForAll ("f" :| []), Define "swap" (method "arr" :@ (fn QEither :@ fn QRight :@ fn QLeft))] $
        method "right" :@ "f" =:= Ref (LocalName "swap") >.> method "left" :@ "f" >.> Ref (LocalName "swap")
  , Spec Derived Coherence ''ArrowChoice_Split $
      Law "Split" [ForAll ("f" :| ["g"])] $
        method "+++" :@ "f" :@ "g" =:= method "left" :@ "f" >.> method "right" :@ "g"
  , Spec Derived Coherence ''ArrowChoice_Fanin $
      Law "Fanin" [ForAll ("f" :| ["g"])] $
        method "|||" :@ "f" :@ "g" =:= method "+++" :@ "f" :@ "g" >.> method "arr" :@ (fn QEither :@ fnId :@ fnId)
  ]

type ArrowApply_Evaluation p = forall a b. p (a,b) (a,b)
type ArrowApply_InputComposition p = forall a b c. p a b -> p (p b c,a) c
type ArrowApply_OutputComposition p = forall a b c. p b c -> p (p a b,a) c

lawsArrowApply :: Article
lawsArrowApply = Article Documented
  "first (arr (g >>>)) >>> app = second g >>> app"
  []
  [ Spec Stated Structural ''ArrowApply_Evaluation $
      Law "Evaluation" [] $
        method "first" :@ (method "arr" :@ lam "x" (method "arr" :@ lam "y" (fn QPair :@ "x" :@ "y"))) >.> method "app" =:=
          method "id"
  , Spec Stated Structural ''ArrowApply_InputComposition $
      Law "Input composition" [ForAll ("g" :| [])] $
        method "first" :@ (method "arr" :@ (fn QThen :@ "g")) >.> method "app" =:=
          method "second" :@ "g" >.> method "app"
  , Spec Stated Structural ''ArrowApply_OutputComposition $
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
  "extension loop (arr f) = arr (\\b -> fst (fix (\\(c,d) -> f (b,d))))"
  ["The feedback tuple uses a lazy pattern. The printed strict match forces the very pair being tied, even for constant output."]
  [ Spec Corrected Structural ''ArrowLoop_Extension $
      Law "Extension" [ForAll ("f" :| [])] $
        method "loop" :@ (method "arr" :@ "f") =:=
          method "arr" :@ lam "b" (fn QFst :@ (fn QFix :@ lam (Lazy (pairPattern Wildcard "d")) ("f" :@ (fn QPair :@ "b" :@ "d"))))
  , Spec Stated Structural ''ArrowLoop_LeftTightening $
      Law "Left tightening" [ForAll ("h" :| ["f"])] $
        method "loop" :@ (method "first" :@ "h" >.> "f") =:= "h" >.> method "loop" :@ "f"
  , Spec Stated Structural ''ArrowLoop_RightTightening $
      Law "Right tightening" [ForAll ("f" :| ["h"])] $
        method "loop" :@ ("f" >.> method "first" :@ "h") =:= method "loop" :@ "f" >.> "h"
  , Spec Stated Structural ''ArrowLoop_Sliding $
      Law "Sliding" [ForAll ("f" :| ["k"])] $
        method "loop" :@ ("f" >.> method "arr" :@ (fn QBoth :@ fnId :@ "k")) =:=
          method "loop" :@ (method "arr" :@ (fn QBoth :@ fnId :@ "k") >.> "f")
  , Spec Stated Structural ''ArrowLoop_Vanishing $
      Law "Vanishing" [ForAll ("f" :| []), unassoc, assoc] $
        method "loop" :@ (method "loop" :@ "f") =:=
          method "loop" :@ (method "arr" :@ Ref (LocalName "unassoc") >.> "f" >.> method "arr" :@ Ref (LocalName "assoc"))
  , Spec Stated Structural ''ArrowLoop_Superposing $
      Law "Superposing" [ForAll ("f" :| []), assoc, unassoc] $
        method "second" :@ (method "loop" :@ "f") =:=
          method "loop" :@ (method "arr" :@ Ref (LocalName "assoc") >.> method "second" :@ "f" >.> method "arr" :@ Ref (LocalName "unassoc"))
  ]

type ArrowZero_WhenArrowPlusIsPresentLeft p = forall a b. T.ArrowPlus p => p a b -> p a b
type ArrowZero_WhenArrowPlusIsPresentRight p = forall a b. T.ArrowPlus p => p a b -> p a b

lawsArrowZero :: Article
lawsArrowZero = Article Unspecified
  "class Arrow a => ArrowZero (a :: Type -> Type -> Type) where"
  ["ArrowZero alone states no equation. These two identities require ArrowPlus."]
  [ Spec Derived Structural ''ArrowZero_WhenArrowPlusIsPresentLeft $
      Law "When ArrowPlus is present · left" [ForAll ("f" :| [])] $
        at "p" ArrowPlus "<+>" :@ method "zeroArrow" :@ "f" =:= "f"
  , Spec Derived Structural ''ArrowZero_WhenArrowPlusIsPresentRight $
      Law "When ArrowPlus is present · right" [ForAll ("f" :| [])] $
        at "p" ArrowPlus "<+>" :@ "f" :@ method "zeroArrow" =:= "f"
  ]

type ArrowPlus_Associativity p = forall a b. p a b -> p a b -> p a b -> p a b
type ArrowPlus_Identity p = forall a b. p a b -> p a b

lawsArrowPlus :: Article
lawsArrowPlus = Article Descriptive
  "An associative operation with identity zeroArrow."
  []
  [ Spec Derived Structural ''ArrowPlus_Associativity $
      Law "Associativity" [ForAll ("f" :| ["g", "h"])] $
        method "<+>" :@ (method "<+>" :@ "f" :@ "g") :@ "h" =:=
          method "<+>" :@ "f" :@ (method "<+>" :@ "g" :@ "h")
  , Spec Derived Structural ''ArrowPlus_Identity $
      Law "Identity" [ForAll ("f" :| [])] $
        Conclusion (method "<+>" :@ method "zeroArrow" :@ "f") "f" [method "<+>" :@ "f" :@ method "zeroArrow"]
  ]

type Contravariant_Identity f = forall a. f a -> f a
type Contravariant_Composition f = forall a b c. (b -> c) -> (a -> b) -> f c -> f a
type Contravariant_ConstantInput f = forall a b. b -> f b -> f a

lawsContravariant :: Article
lawsContravariant = Article Documented
  "Identity contramap id = id Composition contramap (g . f) = contramap f . contramap g"
  []
  [ Spec Stated Structural ''Contravariant_Identity $
      Law "Identity" [] $ method "contramap" :@ fnId =:= fnId
  , Spec Stated Structural ''Contravariant_Composition $
      Law "Composition" [ForAll ("g" :| ["f"])] $
        method "contramap" :@ ("g" .:. "f") =:= method "contramap" :@ "f" .:. method "contramap" :@ "g"
  , Spec Derived Coherence ''Contravariant_ConstantInput $
      Law "Constant input" [ForAll ("b" :| [])] $
        method ">$" :@ "b" =:= method "contramap" :@ (fn QConst :@ "b")
  ]

type Divise_AssociativityOfSplitting f = forall a. f a -> f a -> f a -> f a
type Divise_WithCompatibleDivisible f = forall a b c. T.Divisible f => (a -> (b,c)) -> f b -> f c -> f a

lawsDivise :: Article
lawsDivise = Article Documented
  "All instances of Divisible should be instances of Divise with divise = divide."
  ["Splitting duplicates the same input. This specialises the more general Day convolution associativity."]
  [ Spec Derived Structural ''Divise_AssociativityOfSplitting $
      Law "Associativity of splitting" [ForAll ("x" :| ["y", "z"]), bothWith "divise"] $
        Ref (LocalName "both") :@ (Ref (LocalName "both") :@ "x" :@ "y") :@ "z" =:=
          Ref (LocalName "both") :@ "x" :@ (Ref (LocalName "both") :@ "y" :@ "z")
  , Spec Stated Coherence ''Divise_WithCompatibleDivisible $
      Law "With compatible Divisible" [] $
        method "divise" =:= at "f" Divisible "divide"
  ]

type Divisible_AssociativityOfSplitting f = forall a. f a -> f a -> f a -> f a
type Divisible_LeftUnit f = forall a. f a -> f a
type Divisible_RightUnit f = forall a. f a -> f a
type Divisible_Mapping f = forall a b. (a -> b) -> f b -> f a

lawsDivisible :: Article
lawsDivisible = Article Descriptive
  "Conquer acts as an identity for combining Divisible functors."
  ["Associativity here is for the monoid induced on consumers of a common input."]
  [ Spec Proposed Structural ''Divisible_AssociativityOfSplitting $
      Law "Associativity of splitting" [ForAll ("x" :| ["y", "z"]), bothWith "divide"] $
        Ref (LocalName "both") :@ (Ref (LocalName "both") :@ "x" :@ "y") :@ "z" =:=
          Ref (LocalName "both") :@ "x" :@ (Ref (LocalName "both") :@ "y" :@ "z")
  , Spec Derived Structural ''Divisible_LeftUnit $
      Law "Left unit" [ForAll ("x" :| []), bothWith "divide"] $
        Ref (LocalName "both") :@ method "conquer" :@ "x" =:= "x"
  , Spec Derived Structural ''Divisible_RightUnit $
      Law "Right unit" [ForAll ("x" :| []), bothWith "divide"] $
        Ref (LocalName "both") :@ "x" :@ method "conquer" =:= "x"
  , Spec Derived Coherence ''Divisible_Mapping $
      Law "Mapping" [ForAll ("f" :| ["x"])] $
        method "contramap" :@ "f" :@ "x" =:= method "divide" :@ lam "a" (fn QPair :@ ("f" :@ "a") :@ fn QUnit) :@ "x" :@ method "conquer"
  ]

type Decide_Reassociation f = forall a b c. f a -> f b -> f c -> f (Either (Either a b) c)
type Decide_WithCompatibleDecidable f = forall a b c. T.Decidable f => (a -> Either b c) -> f b -> f c -> f a

lawsDecide :: Article
lawsDecide = Article Descriptive
  "The contravariant analogue of Alt."
  ["The comparison with choose requires a compatible Decidable instance."]
  [ Spec Derived Structural ''Decide_Reassociation $
      Law "Reassociation" [ForAll ("x" :| ["y", "z"]), routeWith "decide", assocSum] $
        Ref (LocalName "route") :@ (Ref (LocalName "route") :@ "x" :@ "y") :@ "z" =:=
          method "contramap" :@ Ref (LocalName "assocSum") :@ (Ref (LocalName "route") :@ "x" :@ (Ref (LocalName "route") :@ "y" :@ "z"))
  , Spec Derived Coherence ''Decide_WithCompatibleDecidable $
      Law "With compatible Decidable" [] $
        method "decide" =:= at "f" Decidable "choose"
  ]

type Conclude_LeftUnit f = forall a. f a -> f (Either Void a)
type Conclude_RightUnit f = forall a. f a -> f (Either a Void)
type Conclude_AgreementWithDecidable f = forall a. T.Decidable f => (a -> Void) -> f a

lawsConclude :: Article
lawsConclude = Article Descriptive
  "Conclude acts as an identity with decide"
  ["The informal identities omit the change of input type. The Void branch is eliminated by contramap."]
  [ Spec Corrected Structural ''Conclude_LeftUnit $
      Law "Left unit" [ForAll ("x" :| []), routeWith "decide", noneWith "conclude"] $
        Ref (LocalName "route") :@ Ref (LocalName "none") :@ "x" =:=
          method "contramap" :@ (fn QEither :@ fn QAbsurd :@ fnId) :@ "x"
  , Spec Corrected Structural ''Conclude_RightUnit $
      Law "Right unit" [ForAll ("x" :| []), routeWith "decide", noneWith "conclude"] $
        Ref (LocalName "route") :@ "x" :@ Ref (LocalName "none") =:=
          method "contramap" :@ (fn QEither :@ fnId :@ fn QAbsurd) :@ "x"
  , Spec Derived Coherence ''Conclude_AgreementWithDecidable $
      Law "Agreement with Decidable" [] $
        method "conclude" =:= at "f" Decidable "lose"
  ]

type Decidable_Reassociation f = forall a b c. f a -> f b -> f c -> f (Either (Either a b) c)
type Decidable_LeftUnit f = forall a. f a -> f (Either Void a)
type Decidable_RightUnit f = forall a. f a -> f (Either a Void)

lawsDecidable :: Article
lawsDecidable = Article Descriptive
  "Acts as identity to choose."
  ["Reassociation transports the nested Either input along its canonical isomorphism."]
  [ Spec Proposed Structural ''Decidable_Reassociation $
      Law "Reassociation" [ForAll ("x" :| ["y", "z"]), routeWith "choose", assocSum] $
        Ref (LocalName "route") :@ (Ref (LocalName "route") :@ "x" :@ "y") :@ "z" =:=
          method "contramap" :@ Ref (LocalName "assocSum") :@ (Ref (LocalName "route") :@ "x" :@ (Ref (LocalName "route") :@ "y" :@ "z"))
  , Spec Derived Structural ''Decidable_LeftUnit $
      Law "Left unit" [ForAll ("x" :| []), routeWith "choose", noneWith "lose"] $
        Ref (LocalName "route") :@ Ref (LocalName "none") :@ "x" =:=
          method "contramap" :@ (fn QEither :@ fn QAbsurd :@ fnId) :@ "x"
  , Spec Derived Structural ''Decidable_RightUnit $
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

lawsProfunctor :: Article
lawsProfunctor = Article Documented
  "dimap f g ≡ lmap f . rmap g"
  []
  [ Spec Stated Structural ''Profunctor_Identity $
      Law "Identity" [] $ method "dimap" :@ fnId :@ fnId =:= fnId
  , Spec Derived Structural ''Profunctor_Composition $
      Law "Composition" [ForAll ("f" :| ["g", "h", "i"])] $
        method "dimap" :@ ("f" .:. "g") :@ ("h" .:. "i") =:=
          method "dimap" :@ "g" :@ "h" .:. method "dimap" :@ "f" :@ "i"
  , Spec Stated Coherence ''Profunctor_Coherence $
      Law "Coherence" [ForAll ("f" :| ["g"])] $
        method "dimap" :@ "f" :@ "g" =:= method "lmap" :@ "f" .:. method "rmap" :@ "g"
  , Spec Derived Coherence ''Profunctor_LmapViaDimap $
      Law "lmap via dimap" [ForAll ("f" :| [])] $
        method "lmap" :@ "f" =:= method "dimap" :@ "f" :@ fnId
  , Spec Stated Structural ''Profunctor_LmapIdentity $
      Law "lmap identity" [] $
        method "lmap" :@ fnId =:= fnId
  , Spec Derived Coherence ''Profunctor_RmapViaDimap $
      Law "rmap via dimap" [ForAll ("f" :| [])] $
        method "rmap" :@ "f" =:= method "dimap" :@ fnId :@ "f"
  , Spec Stated Structural ''Profunctor_RmapIdentity $
      Law "rmap identity" [] $
        method "rmap" :@ fnId =:= fnId
  ]

type Invariant_Identity f = forall a. f a -> f a
type Invariant_Composition f = forall a b c. (b -> c) -> (c -> b) -> (a -> b) -> (b -> a) -> f a -> f c
type Invariant_WithFunctor f = forall a b. T.Functor f => (a -> b) -> (b -> a) -> f a -> f b
type Invariant_WithContravariant f = forall a b. T.Contravariant f => (a -> b) -> (b -> a) -> f a -> f b

lawsInvariant :: Article
lawsInvariant = Article Documented
  "invmap id id = id"
  ["Agreement with fmap or contramap applies to the corresponding induced instance."]
  [ Spec Stated Structural ''Invariant_Identity $
      Law "Identity" [] $ method "invmap" :@ fnId :@ fnId =:= fnId
  , Spec Stated Structural ''Invariant_Composition $
      Law "Composition" [ForAll ("g" :| ["g'", "f", "f'"])] $
        method "invmap" :@ "g" :@ "g'" .:. method "invmap" :@ "f" :@ "f'" =:=
          method "invmap" :@ ("g" .:. "f") :@ ("f'" .:. "g'")
  , Spec Stated Coherence ''Invariant_WithFunctor $
      Law "With Functor" [ForAll ("g" :| ["h"])] $
        method "invmap" :@ "g" :@ "h" =:= at "f" Functor "fmap" :@ "g"
  , Spec Stated Coherence ''Invariant_WithContravariant $
      Law "With Contravariant" [ForAll ("g" :| ["h"])] $
        method "invmap" :@ "g" :@ "h" =:= at "f" Contravariant "contramap" :@ "h"
  ]

type Inply_Pairing f = forall a b. f a -> f b -> f (a,b)
type Inply_Reshaping f = forall a b c. (a -> b -> c) -> (c -> (a,b)) -> f a -> f b -> f c

lawsInply :: Article
lawsInply = Article Descriptive
  "A simplified version of gather that combines into a tuple."
  ["The class description says both components are used and also says “exactly one”. Pairing uses both components. The equations do not specify how often either is evaluated."]
  [ Spec Proposed Coherence ''Inply_Pairing $
      Law "Pairing" [] $ method "gathered" =:= method "gather" :@ fn QPair :@ fnId
  , Spec Proposed Coherence ''Inply_Reshaping $
      Law "Reshaping" [ForAll ("f" :| ["g", "x", "y"])] $
        method "gather" :@ "f" :@ "g" :@ "x" :@ "y" =:=
          method "invmap" :@ (fn QUncurry :@ "f") :@ "g" :@ (method "gathered" :@ "x" :@ "y")
  ]

type Inplicative_LeftUnit f = forall a. f a -> f a
type Inplicative_RightUnit f = forall a. f a -> f a

lawsInplicative :: Article
lawsInplicative = Article Descriptive
  "The invariant counterpart of Applicative and Divisible."
  []
  [ Spec Derived Structural ''Inplicative_LeftUnit $
      Law "Left unit" [ForAll ("x" :| [])] $
        method "invmap" :@ fn QSnd :@ (fn QPair :@ fn QUnit) :@ (method "gathered" :@ (method "knot" :@ fn QUnit) :@ "x") =:=
          "x"
  , Spec Derived Structural ''Inplicative_RightUnit $
      Law "Right unit" [ForAll ("x" :| [])] $
        method "invmap" :@ fn QFst :@ lam "a" (fn QPair :@ "a" :@ fn QUnit) :@ (method "gathered" :@ "x" :@ (method "knot" :@ fn QUnit)) =:=
          "x"
  ]

type Inalt_TaggedChoice f = forall a b. f a -> f b -> f (Either a b)
type Inalt_Reshaping f = forall a b c. (a -> c) -> (b -> c) -> (c -> Either a b) -> f a -> f b -> f c

lawsInalt :: Article
lawsInalt = Article Descriptive
  "it will only ever use exactly one of the options given in order to fulfil its job."
  ["The equations relate the two operations. They do not count evaluations of the branches."]
  [ Spec Proposed Coherence ''Inalt_TaggedChoice $
      Law "Tagged choice" [] $
        method "swerved" =:= method "swerve" :@ fn QLeft :@ fn QRight :@ fnId
  , Spec Proposed Coherence ''Inalt_Reshaping $
      Law "Reshaping" [ForAll ("l" :| ["r", "split", "x", "y"])] $
        method "swerve" :@ "l" :@ "r" :@ "split" :@ "x" :@ "y" =:=
          method "invmap" :@ (fn QEither :@ "l" :@ "r") :@ "split" :@ (method "swerved" :@ "x" :@ "y")
  ]

type Inplus_LeftUnit f = forall a. f a -> f a
type Inplus_RightUnit f = forall a. f a -> f a

lawsInplus :: Article
lawsInplus = Article Descriptive
  "The invariant counterpart of Alt and Conclude."
  ["The passage calls this an Alt analogue. The added empty choice corresponds to Plus."]
  [ Spec Derived Structural ''Inplus_LeftUnit $
      Law "Left unit" [ForAll ("x" :| [])] $
        method "invmap" :@ (fn QEither :@ fn QAbsurd :@ fnId) :@ fn QRight :@ (method "swerved" :@ (method "reject" :@ fnId) :@ "x") =:=
          "x"
  , Spec Derived Structural ''Inplus_RightUnit $
      Law "Right unit" [ForAll ("x" :| [])] $
        method "invmap" :@ (fn QEither :@ fnId :@ fn QAbsurd) :@ fn QLeft :@ (method "swerved" :@ "x" :@ (method "reject" :@ fnId)) =:= "x"
  ]

type Internative_InheritedChoice f = forall a b. f a -> f b -> f (Either a b)
type Internative_InheritedProduct f = forall a b. f a -> f b -> f (a,b)

lawsInternative :: Article
lawsInternative = Article Descriptive
  "The invariant counterpart to Alternative and Decidable: represents a combination of both Applicative and Alt, or Divisible and Conclude."
  ["These are inherited agreements. The class adds no methods."]
  [ Spec Proposed Coherence ''Internative_InheritedChoice $
      Law "Inherited choice" [] $
        method "swerved" =:= method "swerve" :@ fn QLeft :@ fn QRight :@ fnId
  , Spec Proposed Coherence ''Internative_InheritedProduct $
      Law "Inherited product" [] $ method "gathered" =:= method "gather" :@ fn QPair :@ fnId
  ]

type Unzip_Projections f = forall a b. f (a,b) -> (f a,f b)
type Unzip_Reconstruction f = forall a b. f (a,b) -> f (a,b)
type Unzip_Diagonal f = forall a. f a -> (f a,f a)
type Unzip_Mapping f = forall a b c. (a -> (b,c)) -> f a -> (f b,f c)

lawsUnzip :: Article
lawsUnzip = Article Documented
  "uncurry zip (unzip xs) ≡ xs"
  ["Recovery after zipping arbitrary shapes can fail when their intersection loses positions."]
  [ Spec Derived Coherence ''Unzip_Projections $
      Law "Projections" [ForAll ("p" :| [])] $
        method "unzip" :@ "p" =:=
          fn QPair :@ (method "fmap" :@ fn QFst :@ "p") :@ (method "fmap" :@ fn QSnd :@ "p")
  , Spec Stated Structural ''Unzip_Reconstruction $
      Law "Reconstruction" [] $
        fn QUncurry :@ method "zip" .:. method "unzip" =:= fnId
  , Spec Stated Structural ''Unzip_Diagonal $
      Law "Diagonal" [ForAll ("x" :| [])] $
        method "unzip" :@ (method "zip" :@ "x" :@ "x") =:= fn QPair :@ "x" :@ "x"
  , Spec Derived Coherence ''Unzip_Mapping $
      Law "Mapped splitting" [ForAll ("f" :| [])] $
        method "unzipWith" :@ "f" =:= method "unzip" .:. method "fmap" :@ "f"
  ]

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

lawsZip :: Article
lawsZip = Article Documented
  "Associativity zip x (zip y z) ≡ assoc <$> zip (zip x y) z"
  ["The zipWith line needs uncurry f to map a binary function over pairs. The converse distribution with distrThesePair fails on lists."]
  [ Spec Stated Structural ''Zip_Idempotence $
      Law "Idempotence" [ForAll ("xs" :| [])] $
        method "zip" :@ "xs" :@ "xs" =:= method "fmap" :@ lam "x" (fn QPair :@ "x" :@ "x") :@ "xs"
  , Spec Stated Structural ''Zip_Symmetry $
      Law "Symmetry" [ForAll ("xs" :| ["ys"])] $
        method "zip" :@ "xs" :@ "ys" =:= method "fmap" :@ fn QSwap :@ (method "zip" :@ "ys" :@ "xs")
  , Spec Stated Structural ''Zip_LeftProjection $
      Law "Left projection" [ForAll ("x" :| [])] $
        fn QFst `mappedOver` (method "zip" :@ "x" :@ "x") =:= "x"
  , Spec Stated Structural ''Zip_RightProjection $
      Law "Right projection" [ForAll ("x" :| [])] $
        fn QSnd `mappedOver` (method "zip" :@ "x" :@ "x") =:= "x"
  , Spec Stated Structural ''Zip_Reconstruction $
      Law "Reconstruction" [ForAll ("x" :| [])] $
        method "zip" :@ (fn QFst `mappedOver` "x") :@ (fn QSnd `mappedOver` "x") =:= "x"
  , Spec Stated Structural ''Zip_Associativity $
      Law "Associativity" [ForAll ("x" :| ["y", "z"]), assoc] $
        method "zip" :@ "x" :@ (method "zip" :@ "y" :@ "z") =:= Ref (LocalName "assoc") `mappedOver` (method "zip" :@ (method "zip" :@ "x" :@ "y") :@ "z")
  , Spec Corrected Coherence ''Zip_Combining $
      Law "Combining" [ForAll ("f" :| ["x", "y"])] $
        method "zipWith" :@ "f" :@ "x" :@ "y" =:= fn QUncurry :@ "f" `mappedOver` (method "zip" :@ "x" :@ "y")
  , Spec Stated Structural ''Zip_Absorption $
      Law "Absorption" [ForAll ("x" :| ["y"])] $
        fn QFst `mappedOver` (method "zip" :@ "x" :@ (method "align" :@ "x" :@ "y")) =:= "x"
  , Spec Stated Structural ''Zip_Functoriality $
      Law "Functoriality" [ForAll ("f" :| ["g", "x", "y"])] $
        method "zip" :@ ("f" `mappedOver` "x") :@ ("g" `mappedOver` "y") =:= at (Fixed ''(,)) Bifunctor "bimap" :@ "f" :@ "g" `mappedOver` (method "zip" :@ "x" :@ "y")
  , Spec Stated Structural ''Zip_UnionOfAnIntersection $
      Law "Union of an intersection" [ForAll ("x" :| ["y", "z"])] $
        method "align" :@ (method "zip" :@ "x" :@ "y") :@ "z" =:=
          fn QUndistrThesePair `mappedOver` (method "zip" :@ (method "align" :@ "x" :@ "z") :@ (method "align" :@ "y" :@ "z"))
  , Spec Stated Structural ''Zip_IntersectionOfAUnion $
      Law "Intersection of a union" [ForAll ("x" :| ["y", "z"])] $
        fn QDistrPairThese `mappedOver` (method "zip" :@ (method "align" :@ "x" :@ "y") :@ "z") =:=
          method "align" :@ (method "zip" :@ "x" :@ "z") :@ (method "zip" :@ "y" :@ "z")
  , Spec Stated Structural ''Zip_RebuildIntersection $
      Law "Rebuild intersection" [ForAll ("x" :| ["y", "z"])] $
        method "zip" :@ (method "align" :@ "x" :@ "y") :@ "z" =:=
          fn QUndistrPairThese `mappedOver` (method "align" :@ (method "zip" :@ "x" :@ "z") :@ (method "zip" :@ "y" :@ "z"))
  ]

type Repeat_LeftUnit f = forall a b. a -> f b -> f (a,b)
type Repeat_RightUnit f = forall a b. f a -> b -> f (a,b)
type Repeat_LeftProjection f = forall a b. f a -> b -> f a
type Repeat_RightProjection f = forall a b. a -> f b -> f b

lawsRepeat :: Article
lawsRepeat = Article Documented
  "fst <$> zip xs (repeat y) ≡ xs"
  ["Pair-valued versions retain the repeated element before projecting."]
  [ Spec Derived Structural ''Repeat_LeftUnit $
      Law "Left unit" [ForAll ("a" :| ["ys"])] $
        method "zip" :@ (method "repeat" :@ "a") :@ "ys" =:= method "fmap" :@ (fn QPair :@ "a") :@ "ys"
  , Spec Derived Structural ''Repeat_RightUnit $
      Law "Right unit" [ForAll ("xs" :| ["b"])] $
        method "zip" :@ "xs" :@ (method "repeat" :@ "b") =:=
          method "fmap" :@ lam "x" (fn QPair :@ "x" :@ "b") :@ "xs"
  , Spec Stated Structural ''Repeat_LeftProjection $
      Law "Left projection" [ForAll ("x" :| ["b"])] $
        fn QFst `mappedOver` (method "zip" :@ "x" :@ (method "repeat" :@ "b")) =:= "x"
  , Spec Stated Structural ''Repeat_RightProjection $
      Law "Right projection" [ForAll ("a" :| ["y"])] $
        fn QSnd `mappedOver` (method "zip" :@ (method "repeat" :@ "a") :@ "y") =:= "y"
  ]

type Semialign_Idempotence f = forall a. f a -> f (T.These a a)
type Semialign_Mapping f = forall a b c. (T.These a b -> c) -> f a -> f b -> f c
type Semialign_Functoriality f = forall a b c d. (a -> c) -> (b -> d) -> f a -> f b -> f (T.These c d)
type Semialign_Symmetry f = forall a b. f a -> f b -> f (T.These a b)
type Semialign_Associativity f = forall a b c. f a -> f b -> f c -> f (T.These a (T.These b c))

lawsSemialign :: Article
lawsSemialign = Article Documented
  "Commutativity align x y ≡ swap <$> align y x"
  ["For Foldable containers the Haddock also requires that collecting the left values in fold order recovers the original list. Neither loss nor duplication is allowed."]
  [ Spec Stated Structural ''Semialign_Idempotence $
      Law "Idempotence" [ForAll ("xs" :| [])] $
        method "align" :@ "xs" :@ "xs" =:= method "fmap" :@ lam "a" (fn QThese :@ "a" :@ "a") :@ "xs"
  , Spec Stated Structural ''Semialign_Mapping $
      Law "Mapping" [ForAll ("f" :| ["xs", "ys"])] $
        method "alignWith" :@ "f" :@ "xs" :@ "ys" =:=
          method "fmap" :@ "f" :@ (method "align" :@ "xs" :@ "ys")
  , Spec Stated Structural ''Semialign_Functoriality $
      Law "Functoriality" [ForAll ("f" :| ["g", "x", "y"])] $
        method "align" :@ ("f" `mappedOver` "x") :@ ("g" `mappedOver` "y") =:= at (Fixed ''T.These) Bifunctor "bimap" :@ "f" :@ "g" `mappedOver` (method "align" :@ "x" :@ "y")
  , Spec Stated Structural ''Semialign_Symmetry $
      Law "Symmetry" [ForAll ("x" :| ["y"])] $
        method "align" :@ "x" :@ "y" =:= fn QSwapThese `mappedOver` (method "align" :@ "y" :@ "x")
  , Spec Stated Structural ''Semialign_Associativity $
      Law "Associativity" [ForAll ("x" :| ["y", "z"])] $
        method "align" :@ "x" :@ (method "align" :@ "y" :@ "z") =:= fn QAssocThese `mappedOver` (method "align" :@ (method "align" :@ "x" :@ "y") :@ "z")
  ]

type Align_LeftUnit f = forall a b. f b -> f (T.These a b)
type Align_RightUnit f = forall a b. f a -> f (T.These a b)

lawsAlign :: Article
lawsAlign = Article Documented
  "(`align` nil) ≡ fmap This (nil `align`) ≡ fmap That"
  []
  [ Spec Stated Structural ''Align_LeftUnit $
      Law "Left unit" [ForAll ("ys" :| [])] $
        method "align" :@ method "nil" :@ "ys" =:= method "fmap" :@ fn QThat :@ "ys"
  , Spec Stated Structural ''Align_RightUnit $
      Law "Right unit" [ForAll ("xs" :| [])] $
        method "align" :@ "xs" :@ method "nil" =:= method "fmap" :@ fn QThis :@ "xs"
  ]

type Unalign_Recovery f = forall a b. f a -> f b -> (f a,f b)
type Unalign_Reconstruction f = forall a b. f (T.These a b) -> f (T.These a b)
type Unalign_Mapping f = forall a b c. (a -> T.These b c) -> f a -> (f b,f c)

lawsUnalign :: Article
lawsUnalign = Article Documented
  "uncurry align (unalign xs) ≡ xs"
  []
  [ Spec Stated Structural ''Unalign_Recovery $
      Law "Recovery" [ForAll ("xs" :| ["ys"])] $
        method "unalign" :@ (method "align" :@ "xs" :@ "ys") =:= fn QPair :@ "xs" :@ "ys"
  , Spec Stated Structural ''Unalign_Reconstruction $
      Law "Reconstruction" [] $
        fn QUncurry :@ method "align" .:. method "unalign" =:= fnId
  , Spec Derived Coherence ''Unalign_Mapping $
      Law "Mapped splitting" [ForAll ("f" :| [])] $
        method "unalignWith" :@ "f" =:= method "unalign" .:. method "fmap" :@ "f"
  ]

type Crosswalk_Sequencing t = forall a f. T.Align f => t (f a) -> f (t a)
type Crosswalk_Mapping t = forall a b f. T.Align f => (a -> f b) -> t a -> f (t b)
type Crosswalk_Empty t = forall a b f. T.Align f => t a -> f (t b)

lawsCrosswalk :: Article
lawsCrosswalk = Article Documented
  "crosswalk (const nil) = const nil crosswalk f = sequenceL . fmap f"
  []
  [ Spec Stated Coherence ''Crosswalk_Sequencing $
      Law "Sequencing" [] $ method "sequenceL" =:= method "crosswalk" :@ fnId
  , Spec Stated Structural ''Crosswalk_Mapping $
      Law "Mapping" [ForAll ("f" :| [])] $
        method "crosswalk" :@ "f" =:= method "sequenceL" .:. method "fmap" :@ "f"
  , Spec Stated Structural ''Crosswalk_Empty $
      Law "Empty" [] $
        method "crosswalk" :@ (fn QConst :@ at "f" Align "nil") =:= fn QConst :@ at "f" Align "nil"
  ]

type Keyed_ForgetTheKey f = forall a b. (a -> b) -> f a -> f b
type Keyed_Identity f = forall a. f a -> f a
type Keyed_Composition f = forall a b c. (T.Key f -> b -> c) -> (T.Key f -> a -> b) -> f a -> f c

lawsKeyed :: Article
lawsKeyed = Article Unspecified
  "class Functor f => Keyed (f :: Type -> Type) where"
  ["Forgetting the key should recover the Functor action. Composition assumes that mapping preserves keys."]
  [ Spec Proposed Coherence ''Keyed_ForgetTheKey $
      Law "Forget the key" [ForAll ("f" :| [])] $
        method "mapWithKey" :@ (fn QConst :@ "f") =:= method "fmap" :@ "f"
  , Spec Proposed Structural ''Keyed_Identity $
      Law "Identity" [] $ method "mapWithKey" :@ (fn QConst :@ fnId) =:= fnId
  , Spec Proposed Structural ''Keyed_Composition $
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
  "zip (flip (,)) x y = zip y x"
  ["The symmetry line supplies three arguments to zip. We use zipWith for its combining function."]
  [ Spec Proposed Coherence ''KeyZip_Pairing $
      Law "Pairing" [] $ method "zip" =:= method "zipWith" :@ fn QPair
  , Spec Proposed Coherence ''KeyZip_Mapping $
      Law "Mapping" [ForAll ("f" :| ["xs", "ys"])] $
        method "zipWith" :@ "f" :@ "xs" :@ "ys" =:=
          method "fmap" :@ (fn QUncurry :@ "f") :@ (method "zip" :@ "xs" :@ "ys")
  , Spec Stated Structural ''KeyZip_LeftProjection $
      Law "Left projection" [ForAll ("x" :| [])] $
        fn QFst `mappedOver` (method "zip" :@ "x" :@ "x") =:= "x"
  , Spec Stated Structural ''KeyZip_RightProjection $
      Law "Right projection" [ForAll ("x" :| [])] $
        fn QSnd `mappedOver` (method "zip" :@ "x" :@ "x") =:= "x"
  , Spec Stated Structural ''KeyZip_Reconstruction $
      Law "Reconstruction" [ForAll ("x" :| [])] $
        method "zip" :@ (fn QFst `mappedOver` "x") :@ (fn QSnd `mappedOver` "x") =:= "x"
  , Spec Corrected Structural ''KeyZip_Symmetry $
      Law "Symmetry" [ForAll ("x" :| ["y"])] $
        method "zipWith" :@ (fn QFlip :@ fn QPair) :@ "x" :@ "y" =:= method "zip" :@ "y" :@ "x"
  , Spec Proposed Coherence ''KeyZip_Application $
      Law "Zipped application" [] $
        method "zap" =:= method "zipWith" :@ fn QDollar
  ]

type ZipWithKey_IgnoreKeys f = forall a b c. (a -> b -> c) -> f a -> f b -> f c
type ZipWithKey_KeyedPairing f = forall a b. f a -> f b -> f (T.Key f,(a,b))
type ZipWithKey_Application f = forall a b. f (T.Key f -> a -> b) -> f a -> f b

lawsZipWithKey :: Article
lawsZipWithKey = Article Unspecified
  "class (Keyed f, Zip f) => ZipWithKey (f :: Type -> Type) where"
  ["Pairing should attach the key of the result at each position. No order on keys is assumed."]
  [ Spec Proposed Coherence ''ZipWithKey_IgnoreKeys $
      Law "Ignore keys" [ForAll ("f" :| [])] $
        method "zipWithKey" :@ (fn QConst :@ "f") =:= method "zipWith" :@ "f"
  , Spec Proposed Coherence ''ZipWithKey_KeyedPairing $
      Law "Keyed pairing" [ForAll ("xs" :| ["ys"])] $
        method "zipWithKey" :@ Lambda ("k" :| ["a", "b"]) (fn QPair :@ "k" :@ (fn QPair :@ "a" :@ "b")) :@ "xs" :@ "ys" =:=
          fn QKeyed :@ (method "zip" :@ "xs" :@ "ys")
  , Spec Proposed Coherence ''ZipWithKey_Application $
      Law "Keyed application" [] $
        method "zapWithKey" =:= method "zipWithKey" :@ (fn QFlip :@ fn QDollar)
  ]

type Lookup_DefaultForTotalIndexing f = forall a. T.Indexable f => T.Key f -> f a -> Maybe a
type Lookup_Agreement f = forall a. T.Indexable f => T.Key f -> f a -> a -> Maybe a

lawsLookup :: Article
lawsLookup = Article Unspecified
  "class Lookup (f :: Type -> Type) where"
  ["The proposed agreement with lookupDefault only covers successful lookups on an Indexable structure. A partial Lookup alone gives no such guarantee."]
  [ Spec Proposed Coherence ''Lookup_DefaultForTotalIndexing $
      Law "Default for total indexing" [ForAll ("k" :| ["xs"])] $
        fn QLookupDefault :@ "k" :@ "xs" =:=
          fn QJust :@ (at "f" Indexable "index" :@ "xs" :@ "k")
  , Spec Proposed Coherence ''Lookup_Agreement $
      Law "Agreement on present keys" [ForAll ("k" :| ["xs","a"]), Assuming (method "lookup" :@ "k" :@ "xs") (fn QJust :@ "a")] $
        method "lookup" :@ "k" :@ "xs" =:= fn QLookupDefault :@ "k" :@ "xs"
  ]

type Indexable_PresentKeys f = forall a. T.Key f -> f a -> a -> a

lawsIndexable :: Article
lawsIndexable = Article Unspecified
  "class Lookup f => Indexable (f :: Type -> Type) where"
  ["Only keys returning Just are covered. Failure behaviour of partial indexing is unspecified."]
  [ Spec Proposed Structural ''Indexable_PresentKeys $
      Law "Present keys" [ForAll ("k" :| ["xs", "a"]), Assuming (method "lookup" :@ "k" :@ "xs") (fn QJust :@ "a")] $
        method "index" :@ "xs" :@ "k" =:= "a"
  ]

type Adjustable_Identity f = forall a. T.Key f -> f a -> f a
type Adjustable_Replace f = forall a. T.Key f -> a -> f a -> f a

lawsAdjustable :: Article
lawsAdjustable = Article Unspecified
  "class Functor f => Adjustable (f :: Type -> Type) where"
  ["Replacement is adjustment by a constant function. Behaviour at missing keys is left open."]
  [ Spec Proposed Structural ''Adjustable_Identity $
      Law "Identity" [ForAll ("k" :| [])] $ method "adjust" :@ fnId :@ "k" =:= fnId
  , Spec Proposed Coherence ''Adjustable_Replace $
      Law "Replace" [ForAll ("k" :| ["a"])] $
        method "replace" :@ "k" :@ "a" =:= method "adjust" :@ (fn QConst :@ "a") :@ "k"
  ]

type FoldableWithKey_ForgetKeys t = forall a b. T.Monoid b => (a -> b) -> t a -> b
type FoldableWithKey_List t = forall a. t a -> [(T.Key t,a)]
type FoldableWithKey_Foldl t = forall a b. (b -> a -> b) -> b -> t a -> b
type FoldableWithKey_Foldr t = forall a b. (a -> b -> b) -> b -> t a -> b

lawsFoldableWithKey :: Article
lawsFoldableWithKey = Article Unspecified
  "class Foldable t => FoldableWithKey (t :: Type -> Type) where"
  ["Ignoring keys should preserve the order of the underlying fold."]
  [ Spec Proposed Coherence ''FoldableWithKey_ForgetKeys $
      Law "Forget keys" [ForAll ("f" :| [])] $
        method "foldMapWithKey" :@ (fn QConst :@ "f") =:= method "foldMap" :@ "f"
  , Spec Proposed Coherence ''FoldableWithKey_List $
      Law "Keyed list order" [] $
        method "toKeyedList" =:= method "foldrWithKey" :@ Lambda ("k" :| ["a"]) (fn QCons :@ (fn QPair :@ "k" :@ "a")) :@ fn QNil
  , Spec Proposed Coherence ''FoldableWithKey_Foldl $
      Law "Forget keys in foldl" [ForAll ("f" :| [])] $
        method "foldlWithKey" :@ (fn QConst .:. "f") =:= method "foldl" :@ "f"
  , Spec Proposed Coherence ''FoldableWithKey_Foldr $
      Law "Forget keys in foldr" [ForAll ("f" :| [])] $
        method "foldrWithKey" :@ (fn QConst :@ "f") =:= method "foldr" :@ "f"
  ]

type FoldableWithKey1_ForgetKeys t = forall a b. T.Semigroup b => (a -> b) -> t a -> b

lawsFoldableWithKey1 :: Article
lawsFoldableWithKey1 = Article Unspecified
  "class (Foldable1 t, FoldableWithKey t) => FoldableWithKey1 (t :: Type -> Type) where"
  ["The underlying non-empty fold needs only a Semigroup."]
  [ Spec Proposed Coherence ''FoldableWithKey1_ForgetKeys $
      Law "Forget keys" [ForAll ("f" :| [])] $
        method "foldMapWithKey1" :@ (fn QConst :@ "f") =:= method "foldMap1" :@ "f"
  ]

type TraversableWithKey_ForgetKeys t = forall a b f. T.Applicative f => (a -> f b) -> t a -> f (t b)
type TraversableWithKey_Mapping t = forall a b. (T.Key t -> a -> b) -> t a -> Identity (t b)
type TraversableWithKey_Folding t = forall a b. T.Monoid b => (T.Key t -> a -> b) -> t a -> b
type TraversableWithKey_Monadic t = forall a b m. T.Monad m => (T.Key t -> a -> m b) -> t a -> m (t b)

lawsTraversableWithKey :: Article
lawsTraversableWithKey = Article Unspecified
  "class (Keyed t, FoldableWithKey t, Traversable t) => TraversableWithKey (t :: Type -> Type) where"
  ["Identity and Const compare traversal with the mapping and folding instances at the same keys."]
  [ Spec Proposed Coherence ''TraversableWithKey_ForgetKeys $
      Law "Forget keys" [ForAll ("f" :| [])] $
        method "traverseWithKey" :@ (fn QConst :@ "f") =:= method "traverse" :@ "f"
  , Spec Proposed Coherence ''TraversableWithKey_Mapping $
      Law "Mapping" [ForAll ("f" :| [])] $
        method "traverseWithKey" :@ lam "k" (fn QIdentity .:. "f" :@ "k") =:= fn QIdentity .:. method "mapWithKey" :@ "f"
  , Spec Proposed Coherence ''TraversableWithKey_Folding $
      Law "Folding" [ForAll ("f" :| [])] $
        fn QGetConst .:. method "traverseWithKey" :@ lam "k" (fn QConstCon .:. "f" :@ "k") =:= method "foldMapWithKey" :@ "f"
  , Spec Proposed Coherence ''TraversableWithKey_Monadic $
      Law "Monadic traversal" [] $
        method "mapWithKeyM" =:= method "traverseWithKey"
  ]

type TraversableWithKey1_ForgetKeys t = forall a b f. T.Apply f => (a -> f b) -> t a -> f (t b)

lawsTraversableWithKey1 :: Article
lawsTraversableWithKey1 = Article Unspecified
  "class (Traversable1 t, FoldableWithKey1 t, TraversableWithKey t) => TraversableWithKey1 (t :: Type -> Type) where"
  ["The effect needs only Apply. Forgetting the keys should recover traverse1."]
  [ Spec Proposed Coherence ''TraversableWithKey1_ForgetKeys $
      Law "Forget keys" [ForAll ("f" :| [])] $
        method "traverseWithKey1" :@ (fn QConst :@ "f") =:= method "traverse1" :@ "f"
  ]

type FunctorWithIndex_ForgetIndices i f = forall a b. (a -> b) -> f a -> f b
type FunctorWithIndex_Identity i f = forall a. f a -> f a
type FunctorWithIndex_Composition i f = forall a b c. (i -> b -> c) -> (i -> a -> b) -> f a -> f c

lawsFunctorWithIndex :: Article
lawsFunctorWithIndex = Article Documented
  "imap f . imap g ≡ imap (\\i -> f i . g i)"
  []
  [ Spec Derived Coherence ''FunctorWithIndex_ForgetIndices $
      Law "Forget indices" [ForAll ("f" :| [])] $
        method "imap" :@ (fn QConst :@ "f") =:= method "fmap" :@ "f"
  , Spec Stated Structural ''FunctorWithIndex_Identity $
      Law "Identity" [] $
        method "imap" :@ (fn QConst :@ fnId) =:= fnId
  , Spec Stated Structural ''FunctorWithIndex_Composition $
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
  "foldl' l ≡ ifoldl' l . const"
  ["The strict left fold in this version places l on the wrong side of const. The corrected equation supplies the index-ignoring step to ifoldl'."]
  [ Spec Stated Coherence ''FoldableWithIndex_ForgetIndices $
      Law "Forget indices" [ForAll ("f" :| [])] $
        method "ifoldMap" :@ (fn QConst :@ "f") =:= method "foldMap" :@ "f"
  , Spec Stated Coherence ''FoldableWithIndex_Foldl $
      Law "Forget indices in foldl" [ForAll ("f" :| [])] $
        method "ifoldl" :@ (fn QConst :@ "f") =:= method "foldl" :@ "f"
  , Spec Corrected Coherence ''FoldableWithIndex_FoldlStrict $
      Law "Forget indices in foldl'" [ForAll ("f" :| [])] $
        method "ifoldl'" :@ (fn QConst :@ "f") =:= method "foldl'" :@ "f"
  , Spec Stated Coherence ''FoldableWithIndex_Foldr $
      Law "Forget indices in foldr" [ForAll ("f" :| [])] $
        method "ifoldr" :@ (fn QConst :@ "f") =:= method "foldr" :@ "f"
  , Spec Stated Coherence ''FoldableWithIndex_FoldrStrict $
      Law "Forget indices in foldr'" [ForAll ("f" :| [])] $
        method "ifoldr'" :@ (fn QConst :@ "f") =:= method "foldr'" :@ "f"
  , Spec Stated Coherence ''FoldableWithIndex_FoldmapStrict $
      Law "Forget indices in foldMap'" [ForAll ("f" :| [])] $
        method "ifoldMap'" :@ (fn QConst :@ "f") =:= method "foldMap'" :@ "f"
  ]

type TraversableWithIndex_ForgetIndices i t = forall a b f. T.Applicative f => (a -> f b) -> t a -> f (t b)
type TraversableWithIndex_Identity i t = forall a. t a -> Identity (t a)
type TraversableWithIndex_Composition i t = forall a b c f g. (T.Applicative f, T.Applicative g) => (i -> b -> g c) -> (i -> a -> f b) -> t a -> Compose f g (t c)
type TraversableWithIndex_Mapping i t = forall a b. (i -> a -> b) -> t a -> Identity (t b)
type TraversableWithIndex_Folding i t = forall a b. T.Monoid b => (i -> a -> b) -> t a -> b

lawsTraversableWithIndex :: Article
lawsTraversableWithIndex = Article Documented
  "itraverse (const Identity) ≡ Identity"
  []
  [ Spec Derived Coherence ''TraversableWithIndex_ForgetIndices $
      Law "Forget indices" [ForAll ("f" :| [])] $
        method "itraverse" :@ (fn QConst :@ "f") =:= method "traverse" :@ "f"
  , Spec Stated Structural ''TraversableWithIndex_Identity $
      Law "Identity" [] $
        method "itraverse" :@ (fn QConst :@ fn QIdentity) =:= fn QIdentity
  , Spec Stated Structural ''TraversableWithIndex_Composition $
      Law "Composition" [ForAll ("f" :| ["g"])] $
        fn QCompose .:. at "f" Functor "fmap" :@ (method "itraverse" :@ "f") .:. method "itraverse" :@ "g" =:=
          method "itraverse" :@ lam "i" (fn QCompose .:. at "f" Functor "fmap" :@ ("f" :@ "i") .:. "g" :@ "i")
  , Spec Derived Coherence ''TraversableWithIndex_Mapping $
      Law "Mapping" [ForAll ("f" :| [])] $
        method "itraverse" :@ lam "i" (fn QIdentity .:. "f" :@ "i") =:= fn QIdentity .:. method "imap" :@ "f"
  , Spec Derived Coherence ''TraversableWithIndex_Folding $
      Law "Folding" [ForAll ("f" :| [])] $
        fn QGetConst .:. method "itraverse" :@ lam "i" (fn QConstCon .:. "f" :@ "i") =:= method "ifoldMap" :@ "f"
  ]

type SemialignWithIndex_IndexAfterAligning i f = forall a b c. (i -> T.These a b -> c) -> f a -> f b -> f c

lawsSemialignWithIndex :: Article
lawsSemialignWithIndex = Article Descriptive
  "Indexed version of Semialign."
  []
  [ Spec Derived Coherence ''SemialignWithIndex_IndexAfterAligning $
      Law "Index after aligning" [ForAll ("f" :| ["xs", "ys"])] $
        method "ialignWith" :@ "f" :@ "xs" :@ "ys" =:=
          method "imap" :@ "f" :@ (method "align" :@ "xs" :@ "ys")
  ]

type ZipWithIndex_ForgetIndices i f = forall a b c. (a -> b -> c) -> f a -> f b -> f c
type ZipWithIndex_IndexAfterZipping i f = forall a b c. (i -> a -> b -> c) -> f a -> f b -> f c

lawsZipWithIndex :: Article
lawsZipWithIndex = Article Descriptive
  "Indexed version of Zip."
  []
  [ Spec Derived Coherence ''ZipWithIndex_ForgetIndices $
      Law "Forget indices" [ForAll ("f" :| [])] $
        method "izipWith" :@ (fn QConst :@ "f") =:= method "zipWith" :@ "f"
  , Spec Derived Coherence ''ZipWithIndex_IndexAfterZipping $
      Law "Index after zipping" [ForAll ("f" :| ["x", "y"])] $
        method "izipWith" :@ "f" :@ "x" :@ "y" =:= method "imap" :@ lam "i" (fn QUncurry :@ ("f" :@ "i")) :@ (method "zip" :@ "x" :@ "y")
  ]

type RepeatWithIndex_Constant i f = forall a. a -> f a
type RepeatWithIndex_WithRepresentable i f = forall a. (T.Representable f, i ~ T.Rep f) => (i -> a) -> f a

lawsRepeatWithIndex :: Article
lawsRepeatWithIndex = Article Descriptive
  "This should be the same as tabulate for representable functors."
  ["The representation type must equal the index type, with matching indexing conventions."]
  [ Spec Derived Coherence ''RepeatWithIndex_Constant $
      Law "Constant" [ForAll ("a" :| [])] $
        method "irepeat" :@ (fn QConst :@ "a") =:= method "repeat" :@ "a"
  , Spec Derived Coherence ''RepeatWithIndex_WithRepresentable $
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
  "conservation mapMaybe (Just . f) ≡ fmap f"
  []
  [ Spec Derived Structural ''Filterable_Identity $
      Law "Identity" [] $ method "mapMaybe" :@ fn QJust =:= fnId
  , Spec Stated Structural ''Filterable_Composition $
      Law "Composition" [ForAll ("g" :| ["f"])] $
        method "mapMaybe" :@ "g" .:. method "mapMaybe" :@ "f" =:=
          method "mapMaybe" :@ lam "x" (at (Fixed ''Maybe) Monad ">>=" :@ ("f" :@ "x") :@ "g")
  , Spec Stated Coherence ''Filterable_Conservation $
      Law "Conservation" [ForAll ("f" :| [])] $
        method "mapMaybe" :@ (fn QJust .:. "f") =:= method "fmap" :@ "f"
  , Spec Derived Coherence ''Filterable_RemoveAbsentValues $
      Law "Remove absent values" [] $
        method "catMaybes" =:= method "mapMaybe" :@ fnId
  , Spec Stated Structural ''Filterable_Filtering $
      Law "Filtering" [ForAll ("f" :| ["g"])] $
        method "filter" :@ "f" .:. method "filter" :@ "g" =:= method "filter" :@ (at (Fixed ''(->) :$ "a") Applicative "liftA2" :@ fn QAnd :@ "g" :@ "f")
  , Spec Derived Coherence ''Filterable_Drain $
      Law "Drain" [] $
        method "drain" =:= method "mapMaybe" :@ (fn QConst :@ fn QNothing)
  ]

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

lawsWitherable :: Article
lawsWitherable = Article Documented
  "composition Compose . fmap (wither f) . wither g ≡ wither (Compose . fmap (wither f) . g)"
  ["The Identity law is a specialisation of the pure equation. Composition uses the Witherable instance of Maybe inside the first effect."]
  [ Spec Derived Coherence ''Witherable_Traversal $
      Law "Traversal" [ForAll ("f" :| [])] $
        method "wither" :@ "f" =:= at "f" Functor "fmap" :@ method "catMaybes" .:. method "traverse" :@ "f"
  , Spec Derived Structural ''Witherable_Identity $
      Law "Identity" [] $
        method "wither" :@ (at "f" Applicative "pure" .:. fn QJust) =:=
          at "f" Applicative "pure"
  , Spec Stated Coherence ''Witherable_Conservation $
      Law "Conservation" [ForAll ("f" :| [])] $
        method "wither" :@ (at "f" Functor "fmap" :@ fn QJust .:. "f") =:= method "traverse" :@ "f"
  , Spec Stated Coherence ''Witherable_PureFiltering $
      Law "Pure filtering" [ForAll ("f" :| [])] $
        method "wither" :@ (at "f" Applicative "pure" .:. "f") =:= at "f" Applicative "pure" .:. method "mapMaybe" :@ "f"
  , Spec Derived Structural ''Witherable_Naturality $
      Law "Naturality" [ForAll ("h" :| ["f"]), Transformation ApplicativeTransformation "h"] $
        "h" .:. method "wither" :@ "f" =:= method "wither" :@ ("h" .:. "f")
  , Spec Stated Structural ''Witherable_Composition $
      Law "Composition" [ForAll ("f" :| ["g"])] $
        fn QCompose .:. at "f" Functor "fmap" :@ (method "wither" :@ "f") .:. method "wither" :@ "g" =:=
          method "wither" :@ (fn QCompose .:. at "f" Functor "fmap" :@ (at (Fixed ''Maybe) Witherable "wither" :@ "f") .:. "g")
  , Spec Stated Structural ''Witherable_IdentityViaIdentity $
      Law "Identity via Identity" [] $
        method "wither" :@ (fn QIdentity .:. fn QJust) =:= fn QIdentity
  , Spec Derived Coherence ''Witherable_Monadic $
      Law "Monadic filtering" [] $
        method "witherM" =:= method "wither"
  , Spec Derived Coherence ''Witherable_Filtering $
      Law "Pure predicate" [ForAll ("p" :| [])] $
        method "filterA" :@ (at "f" Applicative "pure" .:. "p") =:= at "f" Applicative "pure" .:. method "filter" :@ "p"
  , Spec Derived Coherence ''Witherable_Result $
      Law "Map the filtered result" [ForAll ("h" :| ["f"])] $
        method "witherMap" :@ "h" :@ "f" =:= at "f" Functor "fmap" :@ "h" .:. method "wither" :@ "f"
  ]

type FilterableWithIndex_ForgetIndices i t = forall a b. (a -> Maybe b) -> t a -> t b
type FilterableWithIndex_Filtering i t = forall a. (a -> Bool) -> (i -> a -> Bool) -> t a -> t a

lawsFilterableWithIndex :: Article
lawsFilterableWithIndex = Article Documented
  "filter f . ifilter g ≡ ifilter (i x -> f x && g i x)"
  ["The displayed predicate omits the lambda binding i and x."]
  [ Spec Derived Coherence ''FilterableWithIndex_ForgetIndices $
      Law "Forget indices" [ForAll ("f" :| [])] $
        method "imapMaybe" :@ (fn QConst :@ "f") =:= method "mapMaybe" :@ "f"
  , Spec Corrected Coherence ''FilterableWithIndex_Filtering $
      Law "Filtering" [ForAll ("f" :| ["g"])] $
        method "filter" :@ "f" .:. method "ifilter" :@ "g" =:=
          method "ifilter" :@ lam "i" (lam "x" (fn QAnd :@ ("f" :@ "x") :@ ("g" :@ "i" :@ "x")))
  ]

type WitherableWithIndex_Traversal i t = forall a b f. T.Applicative f => (i -> a -> f (Maybe b)) -> t a -> f (t b)
type WitherableWithIndex_PureFiltering i t = forall a b f. T.Applicative f => (i -> a -> Maybe b) -> t a -> f (t b)
type WitherableWithIndex_ForgetIndices i t = forall a b f. T.Applicative f => (a -> f (Maybe b)) -> t a -> f (t b)
type WitherableWithIndex_Monadic i t = forall a b m. T.Monad m => (i -> a -> m (Maybe b)) -> t a -> m (t b)
type WitherableWithIndex_Filtering i t = forall a f. T.Applicative f => (i -> a -> Bool) -> t a -> f (t a)

lawsWitherableWithIndex :: Article
lawsWitherableWithIndex = Article Documented
  "iwither (i -> pure . f i) ≡ pure . imapMaybe f"
  ["The indexed pure-filter equation omits the lambda binding i."]
  [ Spec Derived Coherence ''WitherableWithIndex_Traversal $
      Law "Traversal" [ForAll ("f" :| [])] $
        method "iwither" :@ "f" =:= at "f" Functor "fmap" :@ method "catMaybes" .:. method "itraverse" :@ "f"
  , Spec Corrected Coherence ''WitherableWithIndex_PureFiltering $
      Law "Pure filtering" [ForAll ("f" :| [])] $
        method "iwither" :@ lam "i" (at "f" Applicative "pure" .:. "f" :@ "i") =:=
          at "f" Applicative "pure" .:. method "imapMaybe" :@ "f"
  , Spec Derived Coherence ''WitherableWithIndex_ForgetIndices $
      Law "Forget indices" [ForAll ("f" :| [])] $
        method "iwither" :@ (fn QConst :@ "f") =:= method "wither" :@ "f"
  , Spec Derived Coherence ''WitherableWithIndex_Monadic $
      Law "Monadic filtering" [] $
        method "iwitherM" =:= method "iwither"
  , Spec Derived Coherence ''WitherableWithIndex_Filtering $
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
  "distribute = collect id distribute . distribute = id"
  ["Double distribution and collection through Compose require two Distributive functors."]
  [ Spec Derived Structural ''Distributive_Identity $
      Law "Identity" [] $
        method "distribute" .:. fn QIdentity =:= method "fmap" :@ fn QIdentity
  , Spec Stated Coherence ''Distributive_Collection $
      Law "Collection" [ForAll ("f" :| [])] $
        method "collect" :@ "f" =:= method "distribute" .:. at "f" Functor "fmap" :@ "f"
  , Spec Stated Coherence ''Distributive_Distribution $
      Law "Distribution" [] $
        method "distribute" =:= method "collect" :@ fnId
  , Spec Stated Structural ''Distributive_Involution $
      Law "Involution" [] $
        at "f" Distributive "distribute" .:. method "distribute" =:= fnId
  , Spec Stated Structural ''Distributive_Composition $
      Law "Composition" [ForAll ("f" :| [])] $
        method "fmap" :@ at "h" Distributive "distribute" .:. method "collect" :@ "f" =:= fn QGetCompose .:. at (Fixed ''Compose :$ "g" :$ "h") Distributive "collect" :@ (fn QCompose .:. "f")
  , Spec Stated Coherence ''Distributive_CollectionThroughIdentity $
      Law "Collection through Identity" [ForAll ("f" :| [])] $
        method "fmap" :@ "f" =:= fn QRunIdentity .:. at (Fixed ''Identity) Distributive "collect" :@ (fn QIdentity .:. "f")
  , Spec Derived Coherence ''Distributive_MonadicDistribution $
      Law "Monadic distribution" [] $
        method "distributeM" =:= method "distribute"
  , Spec Derived Coherence ''Distributive_MonadicCollection $
      Law "Monadic collection" [] $
        method "collectM" =:= method "collect"
  ]

type Representable_Tabulation f = forall a. f a -> f a
type Representable_Indexing f = forall a. (T.Rep f -> a) -> T.Rep f -> a
type Representable_Mapping f = forall a b. (a -> b) -> (T.Rep f -> a) -> f b
type Representable_Injection f = forall a. T.Monad f => a -> f a

lawsRepresentable :: Article
lawsRepresentable = Article Documented
  "tabulate . index ≡ id index . tabulate ≡ id"
  ["The return equation requires a compatible Monad, which Representable alone does not supply."]
  [ Spec Stated Structural ''Representable_Tabulation $
      Law "Tabulation" [] $ method "tabulate" .:. method "index" =:= fnId
  , Spec Stated Structural ''Representable_Indexing $
      Law "Indexing" [] $ method "index" .:. method "tabulate" =:= fnId
  , Spec Derived Coherence ''Representable_Mapping $
      Law "Mapping" [ForAll ("f" :| [])] $
        method "fmap" :@ "f" .:. method "tabulate" =:= method "tabulate" .:. at (Fixed ''(->) :$ (Fixed ''T.Rep :$ "f")) Functor "fmap" :@ "f"
  , Spec Derived Coherence ''Representable_Injection $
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

lawsAdjunction :: Article
lawsAdjunction = Article Documented
  "unit = leftAdjunct id counit = rightAdjunct id"
  []
  [ Spec Derived Structural ''Adjunction_LeftTriangle $
      Law "Left triangle" [] $ method "counit" .:. at "f" Functor "fmap" :@ method "unit" =:= fnId
  , Spec Derived Structural ''Adjunction_RightTriangle $
      Law "Right triangle" [] $ at "u" Functor "fmap" :@ method "counit" .:. method "unit" =:= fnId
  , Spec Stated Coherence ''Adjunction_Unit $
      Law "Unit" [] $
        method "unit" =:= method "leftAdjunct" :@ fnId
  , Spec Stated Coherence ''Adjunction_Counit $
      Law "Counit" [] $
        method "counit" =:= method "rightAdjunct" :@ fnId
  , Spec Stated Coherence ''Adjunction_LeftAdjunct $
      Law "Left adjunct" [ForAll ("h" :| [])] $
        method "leftAdjunct" :@ "h" =:= at "u" Functor "fmap" :@ "h" .:. method "unit"
  , Spec Stated Coherence ''Adjunction_RightAdjunct $
      Law "Right adjunct" [ForAll ("h" :| [])] $
        method "rightAdjunct" :@ "h" =:= method "counit" .:. at "f" Functor "fmap" :@ "h"
  , Spec Stated Structural ''Adjunction_RoundTrip $
      Law "Round trip" [] $
        method "rightAdjunct" .:. method "leftAdjunct" =:= fnId
  , Spec Stated Structural ''Adjunction_ReverseRoundTrip $
      Law "Reverse round trip" [] $
        method "leftAdjunct" .:. method "rightAdjunct" =:= fnId
  ]

type ContraRepresentable_Tabulation f = forall a. f a -> f a
type ContraRepresentable_Indexing f = forall a. (a -> T.ContraRep f) -> a -> T.ContraRep f
type ContraRepresentable_Mapping f = forall a b. (a -> b) -> (b -> T.ContraRep f) -> f a
type ContraRepresentable_MappingWithRep f = forall a b. (a -> Either b (T.ContraRep f)) -> f b -> f a

lawsContraRepresentable :: Article
lawsContraRepresentable = Article Documented
  "contramapWithRep f p ≡ tabulate $ either (index p) id . f"
  []
  [ Spec Stated Structural ''ContraRepresentable_Tabulation $
      Law "Tabulation" [] $ method "tabulate" .:. method "index" =:= fnId
  , Spec Stated Structural ''ContraRepresentable_Indexing $
      Law "Indexing" [] $ method "index" .:. method "tabulate" =:= fnId
  , Spec Derived Coherence ''ContraRepresentable_Mapping $
      Law "Mapping" [ForAll ("f" :| ["g"])] $
        method "contramap" :@ "f" :@ (method "tabulate" :@ "g") =:= method "tabulate" :@ ("g" .:. "f")
  , Spec Stated Coherence ''ContraRepresentable_MappingWithRep $
      Law "Mapping with a representation" [ForAll ("f" :| ["p"])] $
        method "contramapWithRep" :@ "f" :@ "p" =:= method "tabulate" :@ (fn QEither :@ (method "index" :@ "p") :@ fnId .:. "f")
  ]

type ContraAdjunction_RoundTrip f g = forall a b. (b -> f a) -> b -> f a
type ContraAdjunction_ReverseRoundTrip f g = forall a b. (a -> g b) -> a -> g b
type ContraAdjunction_Unit f g = forall a. a -> g (f a)
type ContraAdjunction_Counit f g = forall a. a -> f (g a)
type ContraAdjunction_FirstTriangle f g = forall a. f a -> f a
type ContraAdjunction_SecondTriangle f g = forall a. g a -> g a

lawsContraAdjunction :: Article
lawsContraAdjunction = Article Documented
  "rightAdjunct unit = id leftAdjunct counit = id"
  ["The hom-set correspondence reverses the first argument."]
  [ Spec Derived Structural ''ContraAdjunction_RoundTrip $
      Law "Round trip" [] $ method "rightAdjunct" .:. method "leftAdjunct" =:= fnId
  , Spec Derived Structural ''ContraAdjunction_ReverseRoundTrip $
      Law "Reverse round trip" [] $ method "leftAdjunct" .:. method "rightAdjunct" =:= fnId
  , Spec Stated Coherence ''ContraAdjunction_Unit $
      Law "Unit" [] $
        method "unit" =:= method "leftAdjunct" :@ fnId
  , Spec Stated Coherence ''ContraAdjunction_Counit $
      Law "Counit" [] $
        method "counit" =:= method "rightAdjunct" :@ fnId
  , Spec Stated Structural ''ContraAdjunction_FirstTriangle $
      Law "First triangle" [] $
        method "rightAdjunct" :@ method "unit" =:= fnId
  , Spec Stated Structural ''ContraAdjunction_SecondTriangle $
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
  "duplicate (p <@> q) = (<@>) <$> duplicate p <@> duplicate q"
  ["Agreement with (<*>) requires an Applicative instance."]
  [ Spec Stated Structural ''ComonadApply_Extraction $
      Law "Extraction" [ForAll ("fs" :| ["xs"])] $
        method "extract" :@ (method "<@>" :@ "fs" :@ "xs") =:=
          method "extract" :@ "fs" :@ (method "extract" :@ "xs")
  , Spec Derived Coherence ''ComonadApply_KeepLeft $
      Law "Keep left" [ForAll ("x" :| ["y"])] $
        method "<@" :@ "x" :@ "y" =:= method "<@>" :@ (fn QConst `mappedOver` "x") :@ "y"
  , Spec Derived Coherence ''ComonadApply_KeepRight $
      Law "Keep right" [ForAll ("x" :| ["y"])] $
        method "@>" :@ "x" :@ "y" =:= method "<@>" :@ (fn QConst :@ fnId `mappedOver` "x") :@ "y"
  , Spec Stated Structural ''ComonadApply_Composition $
      Law "Composition" [ForAll ("u" :| ["v", "w"])] $
        method "<@>" :@ (method "<@>" :@ (fn QDot `mappedOver` "u") :@ "v") :@ "w" =:= method "<@>" :@ "u" :@ (method "<@>" :@ "v" :@ "w")
  , Spec Stated Structural ''ComonadApply_Duplication $
      Law "Duplication" [ForAll ("p" :| ["q"])] $
        method "duplicate" :@ (method "<@>" :@ "p" :@ "q") =:=
          method "<@>" :@ (method "<@>" `mappedOver` (method "duplicate" :@ "p")) :@ (method "duplicate" :@ "q")
  , Spec Stated Coherence ''ComonadApply_AgreementWithApplicative $
      Law "Agreement with Applicative" [] $
        at "w" Applicative "<*>" =:= method "<@>"
  ]

type ComonadEnv_StableEnvironment e w = forall a b. (a -> b) -> w a -> e
type ComonadEnv_Extension e w = forall a b. (w a -> b) -> w a -> e

lawsComonadEnv :: Article
lawsComonadEnv = Article Unspecified
  "class Comonad w => ComonadEnv e (w :: Type -> Type) | w -> e where"
  ["The proposed environment laws require observation to survive mapping and extension."]
  [ Spec Proposed Structural ''ComonadEnv_StableEnvironment $
      Law "Stable environment" [ForAll ("f" :| ["w"])] $
        method "ask" :@ (method "fmap" :@ "f" :@ "w") =:= method "ask" :@ "w"
  , Spec Proposed Structural ''ComonadEnv_Extension $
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
  "class Comonad w => ComonadStore s (w :: Type -> Type) | w -> s where"
  ["Read the proposed store laws as observations at a position, with seek moving the focus without rewriting the store."]
  [ Spec Proposed Structural ''ComonadStore_CurrentPosition $
      Law "Current position" [ForAll ("w" :| [])] $
        method "peek" :@ (method "pos" :@ "w") :@ "w" =:= method "extract" :@ "w"
  , Spec Proposed Structural ''ComonadStore_AfterMoving $
      Law "After moving" [ForAll ("s" :| ["w"])] $
        method "pos" :@ (method "seek" :@ "s" :@ "w") =:= "s"
  , Spec Proposed Structural ''ComonadStore_ObservationAfterMoving $
      Law "Observation after moving" [ForAll ("s" :| ["w"])] $
        method "extract" :@ (method "seek" :@ "s" :@ "w") =:= method "peek" :@ "s" :@ "w"
  , Spec Proposed Structural ''ComonadStore_LastMoveWins $
      Law "Last move wins" [ForAll ("s" :| ["t"])] $
        method "seek" :@ "s" .:. method "seek" :@ "t" =:= method "seek" :@ "s"
  , Spec Proposed Structural ''ComonadStore_StayPut $
      Law "Stay put" [ForAll ("w" :| [])] $
        method "seek" :@ (method "pos" :@ "w") :@ "w" =:= "w"
  , Spec Proposed Coherence ''ComonadStore_Peeks $
      Law "Relative peek" [ForAll ("f" :| ["w"])] $
        method "peeks" :@ "f" :@ "w" =:= method "peek" :@ ("f" :@ (method "pos" :@ "w")) :@ "w"
  , Spec Proposed Coherence ''ComonadStore_Seeks $
      Law "Relative seek" [ForAll ("f" :| ["w"])] $
        method "seeks" :@ "f" :@ "w" =:= method "seek" :@ ("f" :@ (method "pos" :@ "w")) :@ "w"
  , Spec Proposed Coherence ''ComonadStore_Experiment $
      Law "Observe nearby positions" [ForAll ("f" :| ["w"])] $
        method "experiment" :@ "f" :@ "w" =:= at "f" Functor "fmap" :@ (fn QFlip :@ method "peek" :@ "w") :@ ("f" :@ (method "pos" :@ "w"))
  ]

type ComonadTraced_ZeroDisplacementForAMonoid m w = forall a. T.Monoid m => w a -> a

lawsComonadTraced :: Article
lawsComonadTraced = Article Unspecified
  "class Comonad w => ComonadTraced m (w :: Type -> Type) | w -> m where"
  ["This proposed identity requires a Monoid on the displacement type."]
  [ Spec Proposed Structural ''ComonadTraced_ZeroDisplacementForAMonoid $
      Law "Zero displacement for a monoid" [ForAll ("w" :| [])] $
        method "trace" :@ at "m" Monoid "mempty" :@ "w" =:= method "extract" :@ "w"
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

type Semigroupal_Naturality f = forall a b c d. (a -> c) -> (b -> d) -> f a -> f b -> f (c,d)
type Semigroupal_Associativity f = forall a b c. f a -> f b -> f c -> f (a,(b,c))

lawsSemigroupal :: [Spec]
lawsSemigroupal =
  [ Spec Stated Structural ''Semigroupal_Naturality $
      Law "Naturality" [ForAll ("f" :| ["g", "x", "y"])] $
          method "fmap" :@ (fn QBoth :@ "f" :@ "g") :@ (Ref (Presented "pair") :@ "x" :@ "y") =:=
            Ref (Presented "pair") :@ (method "fmap" :@ "f" :@ "x") :@ (method "fmap" :@ "g" :@ "y")
  , Spec Stated Structural ''Semigroupal_Associativity $
      Law "Associativity" [ForAll ("x" :| ["y", "z"]), assoc] $
          method "fmap" :@ Ref (LocalName "assoc") :@ (Ref (Presented "pair") :@ (Ref (Presented "pair") :@ "x" :@ "y") :@ "z") =:=
            Ref (Presented "pair") :@ "x" :@ (Ref (Presented "pair") :@ "y" :@ "z")
  ]

type Monoidal_Naturality f = forall a b c d. (a -> c) -> (b -> d) -> f a -> f b -> f (c,d)
type Monoidal_Associativity f = forall a b c. f a -> f b -> f c -> f (a,(b,c))
type Monoidal_LeftUnit f = forall a. f a -> f a
type Monoidal_RightUnit f = forall a. f a -> f a

lawsMonoidal :: [Spec]
lawsMonoidal =
  [ Spec Stated Structural ''Monoidal_Naturality $
      Law "Naturality" [ForAll ("f" :| ["g", "x", "y"])] $
          method "fmap" :@ (fn QBoth :@ "f" :@ "g") :@ (Ref (Presented "pair") :@ "x" :@ "y") =:=
            Ref (Presented "pair") :@ (method "fmap" :@ "f" :@ "x") :@ (method "fmap" :@ "g" :@ "y")
  , Spec Stated Structural ''Monoidal_Associativity $
      Law "Associativity" [ForAll ("x" :| ["y", "z"]), assoc] $
          method "fmap" :@ Ref (LocalName "assoc") :@ (Ref (Presented "pair") :@ (Ref (Presented "pair") :@ "x" :@ "y") :@ "z") =:=
            Ref (Presented "pair") :@ "x" :@ (Ref (Presented "pair") :@ "y" :@ "z")
  , Spec Stated Structural ''Monoidal_LeftUnit $
      Law "Left unit" [ForAll ("x" :| [])] $
        method "fmap" :@ fn QSnd :@ (Ref (Presented "pair") :@ Ref (Presented "unit") :@ "x") =:= "x"
  , Spec Stated Structural ''Monoidal_RightUnit $
      Law "Right unit" [ForAll ("x" :| [])] $
        method "fmap" :@ fn QFst :@ (Ref (Presented "pair") :@ "x" :@ Ref (Presented "unit")) =:= "x"
  ]

type SumPairing_Associativity f = forall a. f a -> f a -> f a -> f a
type SumPairing_Naturality f = forall a b. (a -> b) -> f a -> f a -> f b

lawsSumPairing :: [Spec]
lawsSumPairing =
  [ Spec Stated Structural ''SumPairing_Associativity $
      Law "Associativity" [ForAll ("u" :| ["v", "w"])] $
          method "<!>" :@ (method "<!>" :@ "u" :@ "v") :@ "w" =:=
            method "<!>" :@ "u" :@ (method "<!>" :@ "v" :@ "w")
  , Spec Stated Structural ''SumPairing_Naturality $
      Law "Naturality" [ForAll ("f" :| ["u", "v"])] $
          "f" `mappedOver` method "<!>" :@ "u" :@ "v" =:=
            method "<!>" :@ ("f" `mappedOver` "u") :@ ("f" `mappedOver` "v")
  ]

type SumUnit_Associativity f = forall a. f a -> f a -> f a -> f a
type SumUnit_Naturality f = forall a b. (a -> b) -> f a -> f a -> f b
type SumUnit_LeftUnit f = forall a. f a -> f a
type SumUnit_RightUnit f = forall a. f a -> f a

lawsSumUnit :: [Spec]
lawsSumUnit =
  [ Spec Stated Structural ''SumUnit_Associativity $
      Law "Associativity" [ForAll ("u" :| ["v", "w"])] $
          method "<!>" :@ (method "<!>" :@ "u" :@ "v") :@ "w" =:=
            method "<!>" :@ "u" :@ (method "<!>" :@ "v" :@ "w")
  , Spec Stated Structural ''SumUnit_Naturality $
      Law "Naturality" [ForAll ("f" :| ["u", "v"])] $
          "f" `mappedOver` method "<!>" :@ "u" :@ "v" =:=
            method "<!>" :@ ("f" `mappedOver` "u") :@ ("f" `mappedOver` "v")
  , Spec Stated Structural ''SumUnit_LeftUnit $
      Law "Left unit" [ForAll ("v" :| [])] $
        method "fmap" :@ (fn QEither :@ fn QAbsurd :@ fnId) :@ (Ref (Presented "branch") :@ Ref (Presented "none") :@ "v") =:=
          "v"
  , Spec Stated Structural ''SumUnit_RightUnit $
      Law "Right unit" [ForAll ("v" :| [])] $
        method "fmap" :@ (fn QEither :@ fnId :@ fn QAbsurd) :@ (Ref (Presented "branch") :@ "v" :@ Ref (Presented "none")) =:=
          "v"
  ]

type Join_Associativity m = forall a. m (m (m a)) -> m a
type Join_Naturality m = forall a b. (a -> b) -> m (m a) -> m b

lawsJoin :: [Spec]
lawsJoin =
  [ Spec Stated Structural ''Join_Associativity $
      Law "Associativity" [] $
        method "join" .:. method "join" =:= method "join" .:. method "fmap" :@ method "join"
  , Spec Stated Structural ''Join_Naturality $
      Law "Naturality" [ForAll ("f" :| [])] $
        method "fmap" :@ "f" .:. method "join" =:=
          method "join" .:. method "fmap" :@ (method "fmap" :@ "f")
  ]

type UnitAndJoin_Associativity m = forall a. m (m (m a)) -> m a
type UnitAndJoin_LeftUnit m = forall a. m a -> m a
type UnitAndJoin_RightUnit m = forall a. m a -> m a
type UnitAndJoin_Naturality m = forall a b. (a -> b) -> m (m a) -> m b

lawsUnitAndJoin :: [Spec]
lawsUnitAndJoin =
  [ Spec Stated Structural ''UnitAndJoin_Associativity $
      Law "Associativity" [] $
        Ref (Presented "join") .:. Ref (Presented "join") =:=
          Ref (Presented "join") .:. method "fmap" :@ Ref (Presented "join")
  , Spec Stated Structural ''UnitAndJoin_LeftUnit $
      Law "Left unit" [] $ Ref (Presented "join") .:. method "pure" =:= fnId
  , Spec Stated Structural ''UnitAndJoin_RightUnit $
      Law "Right unit" [] $
        Ref (Presented "join") .:. method "fmap" :@ method "pure" =:= fnId
  , Spec Stated Structural ''UnitAndJoin_Naturality $
      Law "Naturality" [ForAll ("f" :| [])] $
        method "fmap" :@ "f" .:. Ref (Presented "join") =:=
          Ref (Presented "join") .:. method "fmap" :@ (method "fmap" :@ "f")
  ]

type ApplyTransformation_Naturality f g = forall a b. (forall x. f x -> g x) -> (a -> b) -> f a -> g b
type ApplyTransformation_Application f g = forall a b. (forall x. f x -> g x) -> f (a -> b) -> f a -> g b
type ApplicativeTransformation_Naturality f g = forall a b. (forall x. f x -> g x) -> (a -> b) -> f a -> g b
type ApplicativeTransformation_Application f g = forall a b. (forall x. f x -> g x) -> f (a -> b) -> f a -> g b
type ApplicativeTransformation_PreservesPure f g = forall a. (forall x. f x -> g x) -> a -> g a

transformationSpecs :: LawSetId -> (ClassId, NonEmpty Spec)
transformationSpecs ApplicativeTransformation =
  (Applicative, Spec Stated Structural ''ApplicativeTransformation_Naturality (naturality)
    :| [Spec Stated Structural ''ApplicativeTransformation_Application (application Applicative "<*>"),
        Spec Stated Structural ''ApplicativeTransformation_PreservesPure (preservesPure)])
transformationSpecs ApplyTransformation =
  (Apply, Spec Stated Structural ''ApplyTransformation_Naturality (naturality)
    :| [Spec Stated Structural ''ApplyTransformation_Application (application Apply "<.>")])

naturality, preservesPure :: Statement
application :: ClassId -> Text -> Statement
naturality = Law "Naturality" [ForAll ("h" :| ["f","x"])] $
  "h" :@ (method "fmap" :@ "f" :@ "x") =:= at "g" Functor "fmap" :@ "f" :@ ("h" :@ "x")
application c op = Law "Preserves application" [ForAll ("h" :| ["u","v"])] $
  "h" :@ (method op :@ "u" :@ "v") =:= at "g" c op :@ ("h" :@ "u") :@ ("h" :@ "v")
preservesPure = Law "Preserves pure" [ForAll ("h" :| ["x"])] $
  "h" :@ (method "pure" :@ "x") =:= at "g" Applicative "pure" :@ "x"

-- Keep these independent of the compiler's installed versions.
reviewed :: Package -> Text
reviewed Base = "4.21.3.0"
reviewed Semigroupoids = "6.0.2"
reviewed ComonadPackage = "5.0.10"
reviewed ContravariantPackage = "1.5.6"
reviewed Profunctors = "5.6.3"
reviewed InvariantPackage = "0.6.5"
reviewed FunctorCombinators = "0.4.1.4"
reviewed SemialignPackage = "1.3.1.1"
reviewed Keys = "3.12.5"
reviewed Adjunctions = "4.4.4"
reviewed WitherablePackage = "0.5"
reviewed DistributivePackage = "0.6.3"
reviewed IndexedTraversable = "0.1.5"

lawSection :: ClassId -> Maybe Text
lawSection Foldable = Just "laws"
lawSection Traversable = Just "laws"
lawSection _ = Nothing

lawlessMethods :: ClassId -> Map.Map Text Text
lawlessMethods Profunctor = Map.fromList
  [ (op, "This optimisation relies on representational equality (Coercible). The equations do not specify a coercion implementation.")
  | op <- ["#.",".#"] ]
lawlessMethods _ = Map.empty
