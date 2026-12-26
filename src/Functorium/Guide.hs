-- The guide is a table of literals read once by the exporter. Keep code generation small.
{-# OPTIONS_GHC -O0 #-}
{-# LANGUAGE OverloadedStrings #-}

-- | Reusable mathematical evidence. The graph's versioned class catalogue
-- supplies Haddock links, conventional methods, examples and presentation sources.
module Functorium.Guide
  ( Reference (..), referenceId, references, Condition (..), Subject (..), Correspondence (..), symbolicConversion
  , Study (..), study, conditions, guide
  ) where

import Data.Aeson (ToJSON (..), Value, object, (.=))
import Data.Char (isAlpha)
import Data.List (nub)
import qualified Data.Set as Set
import qualified Data.Map.Strict as Map
import Data.Text (Text)
import qualified Data.Text as T
import Functorium.Evidence (Provision (..), WitnessName (..), baseClass, isCanonical, providers, provisions)
import qualified Functorium.Model as M
import Functorium.Operations
import Functorium.Term (Tensor (..))
import Functorium.Universe (universe)

data Reference
  = Haddock M.ClassId
  | ApplicativeProgrammingWithEffects
  | Monoidal | OplaxArticle | Natural | Cartesian | Retract
  deriving (Eq, Ord, Show)

referenceId :: Reference -> Text
referenceId (Haddock c) = M.conceptName (M.Class c)
referenceId r = T.pack (show r)

references :: [Reference]
references =
  [ Monoidal, OplaxArticle, Natural, Cartesian, Retract
  , ApplicativeProgrammingWithEffects
  ] ++ map Haddock (nub [cls | Provision cls _ _ <- provisions])

instance ToJSON Reference where
  toJSON (Haddock c) = object ["class" .= c]
  toJSON ApplicativeProgrammingWithEffects = object ["paper" .= M.Form M.Monoidal]
  toJSON Monoidal = article "monoidal functor"
  toJSON OplaxArticle = article "oplax monoidal functor"
  toJSON Natural = article "natural transformation"
  toJSON Cartesian = article "cartesian monoidal category"
  toJSON Retract = article "retract"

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

-- Keep the qualified method separate from its presentation. A class can
-- supply both the binary operation and its unit through different methods.
data Subject = Method M.ClassId Text | Construction Text deriving (Eq,Show)
data Correspondence = Correspondence Subject Text Text Text [Reference] deriving (Eq,Show)

symbolic :: Text -> Bool
symbolic = not . T.any isAlpha

instance ToJSON Correspondence where
  toJSON (Correspondence subject code assumptions proof refs) = object
    ["title" .= title subject, "code" .= code, "assumptions" .= assumptions,
     "proof" .= proof, "refs" .= map referenceId refs]
    where
      title (Construction text) = text
      title (Method cls name) = M.conceptName (M.Class cls) <> " · " <>
        (if symbolic name then "(" <> name <> ")" else name)

-- | Only a conversion of a method in this component may name it. Break
-- ties by code so presentation order and provider order are immaterial.
symbolicConversion :: (M.ClassId -> [Text]) -> [(M.ClassId,Text)] -> [Correspondence] -> Maybe Text
symbolicConversion documented methods forms = Set.lookupMin (Set.fromList
  [code | Correspondence (Method cls method) code _ _ _ <- forms
        , (cls,method) `elem` methods
        , let names = documented cls, not (null names), all symbolic names])

-- | The implementation keys index compiled regions in Constructions.hs.
alternatives :: Operation -> [Correspondence]
alternatives op = case toOperational op of
  Operational Product Positive Lax Product ->
    [ Correspondence (Method M.Apply "<.>") "pairing"
      "Lawful fmap, natural pairing and the Apply composition and mapping laws. Use (<*>) for compatible Applicative."
      "apFromPair undoes pairFromAp by evaluation. In the other order naturality moves (,) through the pair, then evaluation restores the tuple."
      [Haddock M.Apply,ApplicativeProgrammingWithEffects]
    , Correspondence (Method M.Applicative "pure") "pure"
      "A natural pure and the same Functor. Both unit laws and associativity are extra conditions for the bundle."
      "Mapping const a across pure () gives pure a. At () the constant map is identity."
      [Haddock M.Applicative,ApplicativeProgrammingWithEffects] ]
  Operational Sum Positive Lax Product ->
    [ Correspondence (Method M.Alt "<!>") "choice"
      "Choice must commute with fmap. Branching must be natural in both slots."
      "Fold after tagging erases both tags. Tag after folding inserts Left and Right in the two slots by naturality, then collapses the nested tags." [Haddock M.Alt,Natural]
    , Correspondence (Method M.Plus "zero") "zero"
      "A polymorphic natural zero. A two-sided identity is also required for Plus."
      "Specialize at Void and map absurd. Naturality gives the original family, and absurd at Void acts as identity." [Haddock M.Plus] ]
  Operational Product Negative Lax Product ->
    [ Correspondence (Method M.Divise "divise") "split"
      "Contravariant laws and split h p q = contramap h (split id p q)."
      "Specializing h to id recovers pairing. The stated factorization recovers any split." [Haddock M.Divise]
    , Correspondence (Method M.Divisible "conquer") "conquer"
      "Conquer must be natural under precomposition and neutral for the chosen split."
      "Every input maps uniquely to (). Precomposing with this map recovers conquer. At () it is identity." [Haddock M.Divisible] ]
  Operational Sum Negative Lax Product ->
    [ Correspondence (Method M.Decide "decide") "branch"
      "Contravariant laws and route h p q = contramap h (route id p q)."
      "Specializing to id recovers the branch. The factorization recovers any routing function." [Haddock M.Decide]
    , Correspondence (Method M.Conclude "conclude") "conclude"
      "Uniform dependence on the refutation via contramap. Decidable additionally requires Divisible."
      "Specialization at id and precomposition cancel by contramap id and the stated uniformity." [Haddock M.Conclude,Haddock M.Decidable] ]
  _ -> case (direction op,codomain op) of
    (Lax,_) -> [Correspondence (Construction "Coproduct elimination") "coproduct"
      "Take a = F x, b = F y and c = F (x ⋆ y)."
      "Case analysis on Left and Right proves one composite. Restricting either l r to the two injections proves the other." [Natural]]
    (Oplax,Side _ Product) -> [Correspondence (Construction "Two projections") "projections"
      "Take a = F (x ⋆ y), b = F x and c = F y."
      "Pair eta and the projection equations give the two round trips pointwise." [Cartesian]]
    _ -> [Correspondence (Construction "Sum eliminator") "eliminator"
      "Take t = F (x ⋆ y), a = F x and b = F y. The result type r must be universally quantified and parametric."
      "Case analysis recovers either constructor. In the other direction parametricity forces k x l r = either l r (k x Left Right)." [Natural]]

data Study = Study
  { interpretation :: Text, construction :: Text, boundary :: Text
  , mappingClass :: M.ClassId, operationClasses :: [M.ClassId]
  , unitNote :: Text, unitBoundary :: Text, unitClasses :: [M.ClassId]
  , unitCode :: Maybe Text, canonical :: Bool, coincidingMethods :: Map.Map M.ConceptId [Text]
  , sources :: [Reference], conversions :: [Correspondence]
  } deriving (Eq,Show)

instance ToJSON Study where
  toJSON s = object
    [ "interpretation" .= interpretation s, "construction" .= construction s
    , "boundary" .= boundary s, "unitNote" .= unitNote s, "unitBoundary" .= unitBoundary s
    , "mappingClass" .= mappingClass s, "operationClasses" .= operationClasses s
    , "unitClasses" .= unitClasses s, "unitCode" .= unitCode s
    , "canonical" .= canonical s
    , "coincidingMethods" .= coincidingMethods s
    , "refs" .= map referenceId (sources s), "conversions" .= conversions s ]

binary :: Operational -> (Text,Text,Text)
binary (Operational x v z w) = case (w,z,v,x) of
  (Product,Lax,Positive,Product) ->
    ("Combine two contexts and retain both values.",
     "Requires a pairing. Reader evaluates both functions at the same environment. Lists take the Cartesian product in left-to-right order.",
     "Functoriality alone specifies no choice between Cartesian and pointwise list pairing. Both can be associative.")
  (Product,Lax,Positive,Sum) ->
    ("Combine two alternatives while tagging the source of each result.",
     "Map Left and Right before choosing with (<!>), (<|>) or mplus. Maybe keeps the first success. Lists can concatenate the tagged results.",
     "Choosing the first tagged input is associative, yet has no left unit on a nontrivial constant functor.")
  (Product,Lax,Negative,Product) ->
    ("Run two consumers on the parts of a pair.",
     "For Predicate, test each component and combine with (&&). More generally Op r needs a chosen associative result combiner.",
     "Boolean disjunction gives a different associative pairing. Subtraction for integer results fails associativity at 1, 2, 3.")
  (Product,Lax,Negative,Sum) ->
    ("Route an input to the consumer for its tag.",
     "For Op r, combine p and q with either p q. Predicate is the Boolean example. This uses the function representation of Op.",
     "A constant functor can always keep the first consumer value, but that choice fails the left unit for distinct constants.")
  (Product,Oplax,Positive,Product) ->
    ("Read the two projections of a paired context.",
     "Map fst and snd separately. For a natural split, the two counit laws force these projections.",
     "Maybe loses independent failure information when re-paired. The counit laws do not make pairing invertible.")
  (Product,Oplax,Positive,Sum) ->
    ("Separate a tagged context into two contexts.",
     "Use Filterable’s mapMaybe twice, keeping Left values on one side and Right values on the other. Lists preserve order within each branch. Maybe returns Nothing on the missing side.",
     "For Identity with a = () and b = Void, Left () supplies input but the second output needs a Void. Total covariance alone cannot supply it.")
  (Product,Oplax,Negative,Product) ->
    ("Extract individual consumers from a consumer of pairs.",
     "Const m can duplicate its stored value. This uses constancy. For general consumers, supplying a missing partner needs further data and naturality checks.",
     "For Op Void, a = () and b = Void, the input exists by absurd . snd. A total first output () → Void cannot exist.")
  (Product,Oplax,Negative,Sum) ->
    ("Restrict a consumer to each injection.",
     "Precompose with Left and Right. For Predicate these are the two tests recovered from a tagged test.",
     "On Const Bool, always returning (False,False) is natural and coassociative, yet loses True under either counit.")
  (Sum,Lax,Positive,Sum) ->
    ("Preserve a known tag inside the context.",
     "Map Left or Right according to the tag. For a natural operation, the two unit laws force these injections.",
     "For Maybe, Left Nothing and Right Nothing both map to Nothing. The original tag can be lost.")
  (Sum,Lax,Negative,Product) ->
    ("Use a single consumer on the indicated component.",
     "Precompose the left consumer with fst or the right consumer with snd. Predicate ignores the unused field.",
     "Two constantly true predicates on opposite sides give the same result. The source tag need not be recoverable.")
  (Sum,Lax,Positive,Product) ->
    ("Build a paired context given only one side.",
     "Const m can forget the tag with either id id. The input already contains the entire constant.",
     "Identity, with a = () and b = Void, admits Left () as input but no total output pair.")
  (Sum,Lax,Negative,Sum) ->
    ("Build a consumer of either input from one consumer.",
     "Const m can discard the tag. An ordinary predicate would need a policy for the other branch.",
     "For Op Void, a = Void and b = (), Left id is available. A consumer of Right () returning Void cannot be total.")
  (Sum,Oplax,Positive,Sum) ->
    ("Choose one tagged output from a context of alternatives.",
     "Identity exposes the tag directly. NonEmpty lists can keep the first tag and retain only values of that tag, a candidate requiring its own law checks.",
     "Maybe permits Nothing at Void. Its proposed counit would have to produce a total Void from Nothing.")
  (Sum,Oplax,Positive,Product) ->
    ("Choose one projected side of a paired context.",
     "Always choose Left after mapping fst. This is a natural, coassociative binary choice, as is always choosing Right after snd.",
     "Identity () supplies a value at the unit. No total counit to Void can accept it.")
  (Sum,Oplax,Negative,Sum) ->
    ("Choose one restriction of a consumer of alternatives.",
     "Always choose Left after precomposing with Left, or choose Right using Right. These natural coassociative choices are distinct.",
     "Predicate Void is inhabited, so a total counit to Void is unavailable for Predicate.")
  (Sum,Oplax,Negative,Product) ->
    ("Choose one consumer from a paired-input consumer.",
     "Const m can tag its value Left. This is a binary example only. A coherent nonconstant classification is left open here.",
     "For Const (), a total counit would send () to Void. A binary tag alone supplies no such map.")

unitInfo :: Operational -> (Text,Text)
unitInfo (Operational x v Lax Product) = case (v,x) of
  (Positive,Product) -> ("Choose a point in F (). Applicative supplies pure (). Monad declares return, which must agree with pure. Reader uses the constant unit function.",
    "Maybe allows both Nothing and Just (). Nothing annihilates the usual pairing. Only Just () is neutral.")
  (Positive,Sum) -> ("Choose a point in F Void. Plus supplies zero. Alternative bundles choice and empty with Applicative and repetition. Agreement with Alt and Plus must be checked.",
    "Maybe uses Nothing. Identity would need a total Void.")
  (Negative,Product) -> ("Choose a consumer at (). Divisible supplies conquer, neutral for its divide. Agreement with divise is extra.",
    "For conjunctive Predicate the neutral consumer always succeeds. Always failing violates neutrality.")
  (Negative,Sum) -> ("Choose a consumer at Void. Conclude uses conclude id. Decidable bundles choose and lose with Divisible. Check that the choices agree.",
    "Predicate Void has a unique total extensional test. Const Bool has two candidates, so contravariance alone does not ensure uniqueness.")
unitInfo (Operational _ _ Lax Sum) =
  ("Initiality gives a unique map from Void. Use absurd independently of the binary choice.",
   "On Const Bool, folding either id id works with this unit. A constant False binary operation fails on True in the surviving branch.")
unitInfo (Operational _ _ Oplax Product) =
  ("Terminality gives a unique map to (). Discard the context and return (). Both counit equations must still hold.",
   "Const Bool with diagonal duplication is coherent. The constant pair (False,False) instead loses True.")
unitInfo (Operational x v Oplax Sum) =
  ("A total counit exists exactly when the set F I is empty, and is then unique. Const Void works vacuously. " <>
    case (v,x) of
      (Positive,Sum) -> "Comonad supplies extract at Void. For Identity this unwraps the value."
      (Negative,Product) -> "Op Void at () is empty. Evaluating at () yields a counit, without supplying the binary operation."
      (Positive,Product) -> "Mapping each a → () forces every F a empty if F () is empty."
      (Negative,Sum) -> "Precomposition along Void → a forces every F a empty if F Void is empty.",
   "Const () is a counterexample to unconditional existence. Its unit object image is inhabited.")

study :: Operation -> Study
study op = Study
  { interpretation = intent, construction = example, boundary = limit
  , mappingClass = base, operationClasses = binaryClasses
  , canonical = fromBase, coincidingMethods = others
  , unitNote = note, unitBoundary = unitLimit, unitClasses = nullaryClasses
  , unitCode = case (z,w) of
      (Lax,Sum) -> Just "fromVoid"
      (Oplax,Product) -> Just "discard"
      _ -> Nothing
  , sources = refs, conversions = forms
  }
  where
    coords@(Operational _ v z w) = toOperational op
    (intent,example,limit) = binary coords
    (note,unitLimit) = unitInfo coords
    term = operationTerm op
    binaryClasses = providers term
    nullaryClasses = providers (unitTerm op)
    base = baseClass v
    fromBase = isCanonical v term
    others = Map.fromListWith (flip (++))
      [(M.Class cls,[name]) | fromBase, Provision cls t (WitnessName name) <- provisions
                            , t == term, cls /= base]
    forms = alternatives op
    refs = nub $
      concat [rs | Condition _ _ _ rs <- conditions z] ++
      concat [rs | Correspondence _ _ _ _ rs <- forms] ++
      map Haddock (base : binaryClasses ++ nullaryClasses)

guide :: Value
guide = object
  [ "references" .= Map.fromList [(referenceId r,r) | r <- references]
  , "studies" .= Map.fromList [(className op,study op) | op <- binaryOperations]
  , "conditions" .= Map.fromList [(show z,conditions z) | z <- universe]
  ]
