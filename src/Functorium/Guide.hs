{-# LANGUAGE OverloadedStrings #-}

-- | Reusable mathematical evidence. The graph's versioned class catalogue
-- supplies Haddock links, conventional methods, examples and presentation sources.
module Functorium.Guide
  ( Reference (..), referenceId, references, Condition (..), Correspondence (..)
  , Study (..), study, conditions, guide
  ) where

import Data.Aeson (ToJSON (..), Value, object, (.=))
import Data.List (nub)
import qualified Data.Map.Strict as Map
import Data.Text (Text)
import qualified Data.Text as T
import Functorium.Evidence (Provision (..), providers, provisions)
import qualified Functorium.Model as M
import Functorium.Operations
import Functorium.Term (Tensor (..))

data Reference
  = Haddock M.ClassId
  | ApplicativeProgrammingWithEffects
  | AFormulationOfTheSimpleTheoryOfTypes
  | TheSystemFOfVariableTypesFifteenYearsLater
  | TowardsATheoryOfTypeStructure
  | TheLambdaCalculus
  | UsingTypesAsSearchKeysInFunctionLibraries
  | ProvableIsomorphismsOfTypes
  | IsomorphismsOfTypes
  | ASystemOfConstructorClasses
  | PolarizedHigherOrderSubtyping
  | PolarizedSubtypingForSizedTypes
  | TemplateMetaProgrammingForHaskell
  | Monoidal | OplaxArticle | Natural | Cartesian | Retract
  deriving (Eq, Ord, Show)

referenceId :: Reference -> Text
referenceId (Haddock c) = M.conceptName (M.Class c)
referenceId r = T.pack (show r)

references :: [Reference]
references =
  [ Monoidal, OplaxArticle, Natural, Cartesian, Retract
  , ApplicativeProgrammingWithEffects, AFormulationOfTheSimpleTheoryOfTypes
  , TheSystemFOfVariableTypesFifteenYearsLater, TowardsATheoryOfTypeStructure, TheLambdaCalculus
  , UsingTypesAsSearchKeysInFunctionLibraries, ProvableIsomorphismsOfTypes, IsomorphismsOfTypes
  , ASystemOfConstructorClasses, PolarizedHigherOrderSubtyping, PolarizedSubtypingForSizedTypes
  , TemplateMetaProgrammingForHaskell
  ] ++ map Haddock (nub [cls | Provision cls _ _ <- provisions])

instance ToJSON Reference where
  toJSON (Haddock c) = object ["class" .= c]
  toJSON ApplicativeProgrammingWithEffects = object ["paper" .= M.Form M.Monoidal]
  toJSON AFormulationOfTheSimpleTheoryOfTypes =
    byDOI "A formulation of the simple theory of types" "Alonzo Church (1940)" "10.2307/2266170"
  toJSON TheSystemFOfVariableTypesFifteenYearsLater =
    byDOI "The system F of variable types, fifteen years later" "Jean-Yves Girard (1986)"
          "10.1016/0304-3975(86)90044-7"
  toJSON TowardsATheoryOfTypeStructure =
    byDOI "Towards a theory of type structure" "John C. Reynolds (1974)" "10.1007/3-540-06859-7_148"
  toJSON TheLambdaCalculus =
    publication "The Lambda Calculus: Its Syntax and Semantics" "H. P. Barendregt (1984)"
                "https://shop.elsevier.com/books/the-lambda-calculus/barendregt/978-0-444-87508-2"
  toJSON UsingTypesAsSearchKeysInFunctionLibraries =
    byDOI "Using types as search keys in function libraries" "Mikael Rittri (1991)" "10.1017/S095679680000006X"
  toJSON ProvableIsomorphismsOfTypes =
    byDOI "Provable isomorphisms of types" "Kim B. Bruce, Roberto Di Cosmo & Giuseppe Longo (1992)"
          "10.1017/S0960129500001444"
  toJSON IsomorphismsOfTypes =
    byDOI "Isomorphisms of Types: from λ-calculus to information retrieval and language design"
          "Roberto Di Cosmo (1995)" "10.1007/978-1-4612-2572-0"
  toJSON ASystemOfConstructorClasses =
    byDOI "A system of constructor classes: overloading and implicit higher-order polymorphism"
          "Mark P. Jones (1995)" "10.1017/S0956796800001210"
  toJSON PolarizedHigherOrderSubtyping =
    publication "Polarized Higher-Order Subtyping" "Martin Steffen (1998)"
                "https://martinsteffen.github.io/assets/download/theses/diss/diss.pdf#page=80"
  toJSON PolarizedSubtypingForSizedTypes =
    byDOI "Polarized Subtyping for Sized Types" "Andreas Abel (2006)" "10.1007/11753728_39"
  toJSON TemplateMetaProgrammingForHaskell =
    byDOI "Template meta-programming for Haskell" "Tim Sheard & Simon Peyton Jones (2002)"
          "10.1145/581690.581691"
  toJSON Monoidal = article "monoidal functor"
  toJSON OplaxArticle = article "oplax monoidal functor"
  toJSON Natural = article "natural transformation"
  toJSON Cartesian = article "cartesian monoidal category"
  toJSON Retract = article "retract"

byDOI :: Text -> Text -> Text -> Value
byDOI title credit doi = publication title credit ("https://doi.org/" <> doi)

publication :: Text -> Text -> Text -> Value
publication title credit url = object ["title" .= (title <> " · " <> credit), "url" .= url]

article :: Text -> Value
article title = object ["title" .= ("nLab · " <> title),
  "url" .= ("https://ncatlab.org/nlab/show/" <> T.replace " " "+" title)]

data Condition = Condition Text Text Text [Reference] deriving (Eq,Show)
instance ToJSON Condition where
  toJSON (Condition label path1 path2 refs) = object
    ["label" .= label,"paths" .= [path1,path2],"refs" .= map referenceId refs]

-- | Two routes around each diagram. In the contravariant case F acts
-- on the inverse of every structural isomorphism in these diagrams.
conditions :: Direction -> [Condition]
conditions Lax =
  [ Condition "Naturality"
    "Fa ⊗ Fb →[Fu ⊗ Fv] Fa′ ⊗ Fb′ →[μ] F(a′ ⋆ b′)"
    "Fa ⊗ Fb →[μ] F(a ⋆ b) →[F(u ⋆ v)] F(a′ ⋆ b′)" [Natural,Monoidal]
  , Condition "Associativity"
    "(Fa ⊗ Fb) ⊗ Fc →[μ ⊗ id] F(a ⋆ b) ⊗ Fc →[μ] F((a ⋆ b) ⋆ c) →[Fα] F(a ⋆ (b ⋆ c))"
    "(Fa ⊗ Fb) ⊗ Fc →[α] Fa ⊗ (Fb ⊗ Fc) →[id ⊗ μ] Fa ⊗ F(b ⋆ c) →[μ] F(a ⋆ (b ⋆ c))" [Monoidal]
  , Condition "Left unit"
    "J ⊗ Fa →[η ⊗ id] FI ⊗ Fa →[μ] F(I ⋆ a) →[Fλ] Fa"
    "J ⊗ Fa →[λ] Fa" [Monoidal]
  , Condition "Right unit"
    "Fa ⊗ J →[id ⊗ η] Fa ⊗ FI →[μ] F(a ⋆ I) →[Fρ] Fa"
    "Fa ⊗ J →[ρ] Fa" [Monoidal] ]
conditions Oplax =
  [ Condition "Naturality"
    "F(a ⋆ b) →[F(u ⋆ v)] F(a′ ⋆ b′) →[δ] Fa′ ⊗ Fb′"
    "F(a ⋆ b) →[δ] Fa ⊗ Fb →[Fu ⊗ Fv] Fa′ ⊗ Fb′" [Natural,OplaxArticle]
  , Condition "Coassociativity"
    "F((a ⋆ b) ⋆ c) →[δ] F(a ⋆ b) ⊗ Fc →[δ ⊗ id] (Fa ⊗ Fb) ⊗ Fc →[α] Fa ⊗ (Fb ⊗ Fc)"
    "F((a ⋆ b) ⋆ c) →[Fα] F(a ⋆ (b ⋆ c)) →[δ] Fa ⊗ F(b ⋆ c) →[id ⊗ δ] Fa ⊗ (Fb ⊗ Fc)" [OplaxArticle]
  , Condition "Left counit"
    "F(I ⋆ a) →[δ] FI ⊗ Fa →[ε ⊗ id] J ⊗ Fa →[λ] Fa"
    "F(I ⋆ a) →[Fλ] Fa" [OplaxArticle]
  , Condition "Right counit"
    "F(a ⋆ I) →[δ] Fa ⊗ FI →[id ⊗ ε] Fa ⊗ J →[ρ] Fa"
    "F(a ⋆ I) →[Fρ] Fa" [OplaxArticle] ]

data Correspondence = Correspondence Text Text Text Text [Reference] deriving (Eq,Show)
instance ToJSON Correspondence where
  toJSON (Correspondence title code assumptions proof refs) = object
    ["title" .= title, "code" .= code, "assumptions" .= assumptions,
     "proof" .= proof, "refs" .= map referenceId refs]

-- | The implementation keys index compiled regions in Constructions.hs.
alternatives :: Operation -> [Correspondence]
alternatives op = case M.relatedClass op of
  Just M.Apply ->
    [ Correspondence "Apply · (<.>)" "pairing"
      "Lawful fmap, natural pairing and the Apply composition and mapping laws. Use (<*>) for compatible Applicative."
      "apFromPair undoes pairFromAp by evaluation. In the other order naturality moves (,) through the pair, then evaluation restores the tuple."
      [Haddock M.Apply,ApplicativeProgrammingWithEffects]
    , Correspondence "Applicative · pure" "pure"
      "A natural pure and the same Functor. Both unit laws and associativity are extra conditions for the bundle."
      "Mapping const a across pure () gives pure a. At () the constant map is identity."
      [Haddock M.Applicative,ApplicativeProgrammingWithEffects] ]
  Just M.Alt ->
    [ Correspondence "Alt · (<!>)" "choice"
      "Choice must commute with fmap. Branching must be natural in both slots."
      "Fold after tagging erases both tags. Tag after folding inserts Left and Right in the two slots by naturality, then collapses the nested tags." [Haddock M.Alt,Natural]
    , Correspondence "Plus · zero" "zero"
      "A polymorphic natural zero. A two-sided identity is also required for Plus."
      "Specialize at Void and map absurd. Naturality gives the original family, and absurd at Void acts as identity." [Haddock M.Plus] ]
  Just M.Divise ->
    [ Correspondence "Divise · divise" "split"
      "Contravariant laws and split h p q = contramap h (split id p q)."
      "Specializing h to id recovers pairing. The stated factorization recovers any split." [Haddock M.Divise]
    , Correspondence "Divisible · conquer" "conquer"
      "Conquer must be natural under precomposition and neutral for the chosen split."
      "Every input maps uniquely to (). Precomposing with this map recovers conquer. At () it is identity." [Haddock M.Divisible] ]
  Just M.Decide ->
    [ Correspondence "Decide · decide" "branch"
      "Contravariant laws and route h p q = contramap h (route id p q)."
      "Specializing to id recovers the branch. The factorization recovers any routing function." [Haddock M.Decide]
    , Correspondence "Conclude · conclude" "conclude"
      "Uniform dependence on the refutation via contramap. Decidable additionally requires Divisible."
      "Specialization at id and precomposition cancel by contramap id and the stated uniformity." [Haddock M.Conclude,Haddock M.Decidable] ]
  _ -> case (direction op,codomain op) of
    (Lax,_) -> [Correspondence "Coproduct elimination" "coproduct"
      "Take a = F x, b = F y and c = F (x ⋆ y)."
      "Case analysis on Left and Right proves one composite. Restricting either l r to the two injections proves the other." [Natural]]
    (Oplax,Side _ Product) -> [Correspondence "Two projections" "projections"
      "Take a = F (x ⋆ y), b = F x and c = F y."
      "Pair eta and the projection equations give the two round trips pointwise." [Cartesian]]
    _ -> [Correspondence "Sum eliminator" "eliminator"
      "Take t = F (x ⋆ y), a = F x and b = F y. The result type r must be universally quantified and parametric."
      "Case analysis recovers either constructor. In the other direction parametricity forces k x l r = either l r (k x Left Right)." [Natural]]

data Study = Study
  { interpretation :: Text, construction :: Text, boundary :: Text
  , operationClasses :: [M.ClassId]
  , unitNote :: Text, unitBoundary :: Text, extensions :: [M.ClassId]
  , canonicalCode :: Maybe Text, sources :: [Reference], conversions :: [Correspondence]
  } deriving (Eq,Show)

instance ToJSON Study where
  toJSON s = object
    [ "interpretation" .= interpretation s, "construction" .= construction s
    , "boundary" .= boundary s, "unitNote" .= unitNote s, "unitBoundary" .= unitBoundary s
    , "operationClasses" .= operationClasses s
    , "extensions" .= extensions s, "canonicalCode" .= canonicalCode s
    , "refs" .= map referenceId (sources s), "conversions" .= conversions s ]

binary :: Operational -> (Text,Text,Text)
binary (Operational x v z w) = case (w,z,v,x) of
  (Product,Lax,Covariant,Product) ->
    ("Combine two contexts and retain both values.",
     "Requires a pairing. Reader evaluates both functions at the same environment. Lists take the Cartesian product in left-to-right order.",
     "Functoriality alone specifies no choice between Cartesian and pointwise list pairing. Both can be associative.")
  (Product,Lax,Covariant,Sum) ->
    ("Combine two alternatives while tagging the source of each result.",
     "Given natural choice, map Left and Right before choosing. Maybe keeps the first success. Lists can concatenate the tagged results.",
     "Choosing the first tagged input is associative, yet has no left unit on a nontrivial constant functor.")
  (Product,Lax,Contravariant,Product) ->
    ("Run two consumers on the parts of a pair.",
     "For Predicate, test each component and combine with (&&). More generally Op r needs a chosen associative result combiner.",
     "Boolean disjunction gives a different associative pairing. Subtraction for integer results fails associativity at 1, 2, 3.")
  (Product,Lax,Contravariant,Sum) ->
    ("Route an input to the consumer for its tag.",
     "For Op r, combine p and q with either p q. Predicate is the Boolean example. This uses the function representation of Op.",
     "A constant functor can always keep the first consumer value, but that choice fails the left unit for distinct constants.")
  (Product,Oplax,Covariant,Product) ->
    ("Read the two projections of a paired context.",
     "Unzip supplies unzip. For any Functor, map fst and snd to get the canonical pair. The projection equations give naturality, coassociativity and both counit laws.",
     "Maybe loses independent failure information when re-paired. The counit laws do not make pairing invertible.")
  (Product,Oplax,Covariant,Sum) ->
    ("Separate a tagged context into two contexts.",
     "Use Filterable’s mapMaybe twice, keeping Left values on one side and Right values on the other. Lists preserve order within each branch. Maybe returns Nothing on the missing side.",
     "For Identity with a = () and b = Void, Left () supplies input but the second output needs a Void. Total covariance alone cannot supply it.")
  (Product,Oplax,Contravariant,Product) ->
    ("Extract individual consumers from a consumer of pairs.",
     "Const m can duplicate its stored value. This uses constancy. For general consumers, supplying a missing partner needs further data and naturality checks.",
     "For Op Void, a = () and b = Void, the input exists by absurd . snd. A total first output () → Void cannot exist.")
  (Product,Oplax,Contravariant,Sum) ->
    ("Restrict a consumer to each injection.",
     "Canonical from Contravariant alone. Precompose with Left and Right. For Predicate these are the two tests recovered from a tagged test.",
     "On Const Bool, always returning (False,False) is natural and coassociative, yet loses True under either counit.")
  (Sum,Lax,Covariant,Sum) ->
    ("Preserve a known tag inside the context.",
     "Canonical from Functor alone. Map the matching injection. For Maybe, either tagged Nothing maps to Nothing.",
     "The two Nothing inputs coincide after mapping. Canonical construction does not guarantee injectivity.")
  (Sum,Lax,Contravariant,Product) ->
    ("Use a single consumer on the indicated component.",
     "Canonical from Contravariant alone. Precompose the left consumer with fst or the right consumer with snd. Predicate ignores the unused field.",
     "Two constantly true predicates on opposite sides give the same result. The source tag need not be recoverable.")
  (Sum,Lax,Covariant,Product) ->
    ("Build a paired context given only one side.",
     "Const m can forget the tag with either id id. The input already contains the entire constant.",
     "Identity, with a = () and b = Void, admits Left () as input but no total output pair.")
  (Sum,Lax,Contravariant,Sum) ->
    ("Build a consumer of either input from one consumer.",
     "Const m can discard the tag. An ordinary predicate would need a policy for the other branch.",
     "For Op Void, a = Void and b = (), Left id is available. A consumer of Right () returning Void cannot be total.")
  (Sum,Oplax,Covariant,Sum) ->
    ("Choose one tagged output from a context of alternatives.",
     "Identity exposes the tag directly. NonEmpty lists can keep the first tag and retain only values of that tag, a candidate requiring its own law checks.",
     "Maybe permits Nothing at Void. Its proposed counit would have to produce a total Void from Nothing.")
  (Sum,Oplax,Covariant,Product) ->
    ("Choose one projected side of a paired context.",
     "Always choose Left after mapping fst. This is a natural, coassociative binary choice, as is always choosing Right after snd.",
     "Identity () supplies a value at the unit. No total counit to Void can accept it.")
  (Sum,Oplax,Contravariant,Sum) ->
    ("Choose one restriction of a consumer of alternatives.",
     "Always choose Left after precomposing with Left, or choose Right using Right. These natural coassociative choices are distinct.",
     "Predicate Void is inhabited, so a total counit to Void is unavailable for Predicate.")
  (Sum,Oplax,Contravariant,Product) ->
    ("Choose one consumer from a paired-input consumer.",
     "Const m can tag its value Left. This is a binary example only. A coherent nonconstant classification is left open here.",
     "For Const (), a total counit would send () to Void. A binary tag alone supplies no such map.")

unitInfo :: Operational -> (Text,Text)
unitInfo (Operational x v Lax Product) = case (v,x) of
  (Covariant,Product) -> ("Choose a point in F (). Applicative supplies pure (). Reader uses the constant unit function.",
    "Maybe allows both Nothing and Just (). Nothing annihilates the usual pairing. Only Just () is neutral.")
  (Covariant,Sum) -> ("Choose a point in F Void. Plus supplies zero. Alternative bundles choice and empty with Applicative and repetition. Agreement with Alt and Plus must be checked.",
    "Maybe uses Nothing. Identity would need a total Void.")
  (Contravariant,Product) -> ("Choose a consumer at (). Divisible supplies conquer, neutral for its divide. Agreement with divise is extra.",
    "For conjunctive Predicate the neutral consumer always succeeds. Always failing violates neutrality.")
  (Contravariant,Sum) -> ("Choose a consumer at Void. Conclude uses conclude id. Decidable bundles choose and lose with Divisible. Check that the choices agree.",
    "Predicate Void has a unique total extensional test. Const Bool has two candidates, so contravariance alone does not ensure uniqueness.")
unitInfo (Operational _ _ Lax Sum) =
  ("Canonical and unique from initiality. Use absurd from Void. This gives the nullary map independently of the binary choice.",
   "On Const Bool, folding either id id works with this unit. A constant False binary operation fails on True in the surviving branch.")
unitInfo (Operational _ _ Oplax Product) =
  ("Canonical and unique by terminality. Discard the context and return (). Both counit equations must still hold.",
   "Const Bool with diagonal duplication is coherent. The constant pair (False,False) instead loses True.")
unitInfo (Operational x v Oplax Sum) =
  ("A total counit exists exactly when the set F I is empty, and is then unique. Const Void works vacuously. " <>
    case (v,x) of
      (Covariant,Sum) -> "Comonad supplies extract at Void. For Identity this unwraps the value."
      (Contravariant,Product) -> "Op Void at () is empty. Evaluating at () yields a counit, without supplying the binary operation."
      (Covariant,Product) -> "Mapping each a → () forces every F a empty if F () is empty."
      (Contravariant,Sum) -> "Precomposition along Void → a forces every F a empty if F Void is empty.",
   "Const () is a counterexample to unconditional existence. Its unit object image is inhabited.")

study :: Operation -> Study
study op = Study intent example limit binaryClasses unitNote' unitLimit classes code refs (alternatives op)
  where
    coords@(Operational _ v z _) = toOperational op
    (intent,example,limit) = binary coords
    (unitNote',unitLimit) = unitInfo coords
    binaryClasses = providers (operationTerm op)
    classes = providers (unitTerm op)
    code = if base `elem` binaryClasses then Just "canonical" else Nothing
    base = case v of Covariant -> M.Functor; Contravariant -> M.Contravariant
    refs = [Natural,Cartesian,Monoidal,ApplicativeProgrammingWithEffects] ++ [OplaxArticle | z==Oplax] ++
      map Haddock (nub (base : binaryClasses ++ classes))

guide :: Value
guide = object
  [ "references" .= Map.fromList [(referenceId r,r) | r <- references]
  , "studies" .= Map.fromList [(className op,study op) | op <- binaryOperations]
  , "conditions" .= Map.fromList [(show z,conditions z) | z <- [Lax,Oplax]]
  ]
