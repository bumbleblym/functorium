-- The guide is a table of literals read once by the exporter. Keep code generation small.
{-# OPTIONS_GHC -O0 -fno-ignore-interface-pragmas #-}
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
import Data.String (IsString (..))
import qualified Data.Set as Set
import qualified Data.Map.Strict as Map
import Data.Text (Text)
import qualified Data.Text as T
import Functorium.Evidence (Provision (..), WitnessName (..), baseClass, isCanonical, providers, provisions)
import qualified Functorium.Model as M
import Functorium.Operations
import Functorium.Ty (Tensor (..))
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
article title = object ["title" .= ("nLab on " <> title),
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
data Correspondence = Correspondence Subject Text Explanation Explanation [Reference] deriving (Eq,Show)

-- Each displayed equation travels with the sentence that reads it.
-- The compiled construction is separate from these mathematical claims.
data Explanation = Prose Text | Equation Text Text deriving (Eq,Show)

instance IsString Explanation where
  fromString = Prose . T.pack

instance ToJSON Explanation where
  toJSON (Prose sentence) = object ["sentence" .= sentence]
  toJSON (Equation sentence equation) = object ["sentence" .= sentence, "equation" .= equation]

symbolic :: Text -> Bool
symbolic = not . T.any isAlpha

instance ToJSON Correspondence where
  toJSON (Correspondence subject code assumptions proof refs) = object
    ["title" .= title subject, "code" .= code, "assumptions" .= assumptions,
     "proof" .= proof, "refs" .= map referenceId refs]
    where
      title (Construction text) = text
      title (Method cls name) = M.conceptName (M.Class cls) <> " uses " <>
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
      (Equation "Assume the Functor and Apply laws. The operator *** applies the left function to the first component of a pair and the right function to the second. Naturality of pairing means that mapping over both inputs agrees with mapping over the corresponding parts of each pair."
        "pair (fmap f u, fmap g v) = fmap (f *** g) (pair (u,v))")
      "Applying the function in each pair undoes pairing by application. In the other direction, move the pair constructor through the mapping step. Evaluation then restores the tuple."
      [Haddock M.Apply,ApplicativeProgrammingWithEffects]
    , Correspondence (Method M.Applicative "pure") "pure"
      "Applying a function before pure must agree with mapping it afterwards. To obtain an Applicative, also check associativity and both unit laws."
      (Equation "Mapping a constant function over the injected unit gives the same result as injecting the constant. This follows from naturality of pure."
        "fmap (const a) (pure ()) = pure a")
      [Haddock M.Applicative,ApplicativeProgrammingWithEffects] ]
  Operational Sum Positive Lax Product ->
    [ Correspondence (Method M.Alt "<!>") "choice"
      (Equation "Mapping must commute with choice as shown below. The tagged operation must also be natural in each branch."
        "fmap f (u <!> v) = fmap f u <!> fmap f v")
      "Folding after tagging erases both tags. In the other direction, move Left and Right through both branches and collapse the nested tags." [Haddock M.Alt,Natural]
    , Correspondence (Method M.Plus "zero") "zero"
      (Equation "Mapping over the identity for choice must produce the identity at the new type. Plus requires the identity to work on both sides."
        "fmap f zero = zero")
      "Specialise the identity to Void and map absurd. Naturality restores the identity at any type. At Void, absurd acts as the identity." [Haddock M.Plus] ]
  Operational Product Negative Lax Product ->
    [ Correspondence (Method M.Divise "divise") "split"
      (Equation "Assume the Contravariant laws. Splitting with h must agree with using contramap to apply h before a split by the identity."
        "split h p q = contramap h (split id p q)")
      "Specialising the split to the identity recovers pairing. Precomposing with the original function recovers the original split." [Haddock M.Divise]
    , Correspondence (Method M.Divisible "conquer") "conquer"
      (Equation "Precomposing conquer with any function must give conquer again. Adding it to either side of a split must leave the other consumer unchanged."
        "contramap h conquer = conquer")
      "Every input maps uniquely to the unit value. Precomposing with this map recovers conquer. At the unit type it is the identity." [Haddock M.Divisible] ]
  Operational Sum Negative Lax Product ->
    [ Correspondence (Method M.Decide "decide") "branch"
      (Equation "Assume the Contravariant laws. Routing with h must agree with using contramap to apply h before routing by the identity."
        "route h p q = contramap h (route id p q)")
      "Specialising to the identity recovers the branch. Precomposing with the original function recovers the original routing choice." [Haddock M.Decide]
    , Correspondence (Method M.Conclude "conclude") "conclude"
      (Equation "A function h into Void rules out its input. Using it with conclude must agree with applying it by contramap before the consumer of Void. Decidable also requires Divisible."
        "conclude h = contramap h (conclude id)")
      "Using the identity function recovers the consumer of Void by the identity law for contramap. Precomposing with the given function recovers conclude by assumption." [Haddock M.Conclude,Haddock M.Decidable] ]
  _ -> case (direction op,codomain op) of
    (Lax,_) -> [Correspondence (Construction "The branches determine a function on Either") "coproduct"
      (Equation "Use the input types as the branches a and b of Either. The common result c combines the element types inside F."
        "a = F x\nb = F y\nc = F (x ⋆ y)")
      "Reassembling the branches returns the original result on both Left and Right. Conversely, applying the combined function to each tag selects its original branch." [Natural]]
    (Oplax,Side _ Product) -> [Correspondence (Construction "The projections determine a pair") "projections"
      (Equation "Both functions take the same input type a. Their results b and c are the components of the output pair."
        "a = F (x ⋆ y)\nb = F x\nc = F y")
      "Rebuilding a pair from its components gives the same pair. Projecting each component from a rebuilt pair returns the corresponding function’s result." [Cartesian]]
    _ -> [Correspondence (Construction "A choice can be represented by its branch handlers") "eliminator"
      (Equation "The input type t applies F to the combined type. The caller supplies handlers for a and b. Their common result type is universally quantified, so the implementation must be parametric in it."
        "t = F (x ⋆ y)\na = F x\nb = F y")
      (Equation "Using Left and Right as handlers recovers the choice. Parametricity forces k to pass the same argument to the same branch for any handlers l and r. We can therefore recover the choice first and apply the handlers afterwards."
        "k x l r = either l r (k x Left Right)") [Natural]]

data Study = Study
  { interpretation :: Text, construction :: Explanation, boundary :: Explanation
  , mappingClass :: M.ClassId, operationClasses :: [M.ClassId]
  , unitNote :: Explanation, unitBoundary :: Explanation, unitClasses :: [M.ClassId]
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

binary :: Operational -> (Text,Explanation,Explanation)
binary (Operational x v z w) = case (w,z,v,x) of
  (Product,Lax,Positive,Product) ->
    ("pairs results from both inputs.",
     "Reader runs both functions in the same environment. For lists, Apply forms the Cartesian product, taking each element of the first list with every element of the second in order.",
     "Lists can also pair elements at matching positions. Both pairings are associative. The Functor laws alone cannot choose between them.")
  (Product,Lax,Positive,Sum) ->
    ("tags each result with the side it came from.",
     "Use Left for the first input and Right for the second before choosing. Maybe keeps the first Just, falling back to the second input if the first is Nothing. Lists concatenate the tagged results.",
     "Always taking the first input is associative. On a constant functor with distinct values it cannot have a left identity.")
  (Product,Lax,Negative,Product) ->
    ("feeds each part of a pair to its own consumer.",
     "A consumer takes an input and produces a result. Predicate produces a Boolean, so the combined test can require both tests to pass. For Op, choose an associative way to combine both results.",
     Equation "Boolean disjunction also gives an associative pairing. Subtracting integers fails associativity because regrouping changes the answer."
       "(1 - 2) - 3 ≠ 1 - (2 - 3)")
  (Product,Lax,Negative,Sum) ->
    ("uses the Either tag to choose a consumer.",
     "A consumer takes an input and produces a result. Op wraps such a function. Use either to send a Left value to the first function and a Right value to the second. Predicate is the Boolean case.",
     "A constant functor can always keep the first result. With distinct constants, this choice has no left identity.")
  (Product,Oplax,Positive,Product) ->
    ("splits paired results into separate outputs.",
     "Map fst and snd separately. If splitting commutes with mapping, the left and right counit laws force these projections.",
     "Pairing Maybe inputs gives Nothing as soon as either input is Nothing. Splitting afterwards cannot restore the missing information.")
  (Product,Oplax,Positive,Sum) ->
    ("separates Left results from Right results.",
     "Use mapMaybe from Filterable twice, keeping a single tag each time. Lists retain the order within each branch. Maybe returns Nothing on the missing side.",
     Equation "Identity can wrap a Left containing the unit value. Splitting it would require a value of Void in the second output."
       "a = ()\nb = Void\nIdentity (Left ()) :: Identity (Either a b)")
  (Product,Oplax,Negative,Product) ->
    ("asks for a consumer of each part of a pair.",
     "A consumer takes an input and produces a result. Const ignores the input, so it can duplicate its stored value. A consumer that inspects both components may need a value for the missing partner.",
     Equation "Op wraps a function. Here the second projection gives a function from pairs to Void. Splitting would give a total function from the unit type alone to Void, which is impossible."
       "a = ()\nb = Void\nOp (absurd . snd) :: Op Void (a,b)")
  (Product,Oplax,Negative,Sum) ->
    ("splits an Either consumer by branch.",
     "A consumer takes an input and produces a result. Precompose it with Left and Right to obtain a consumer for each branch. For Predicate the results are Boolean tests.",
     "For a constant Boolean functor, always returning False on both sides is natural and coassociative. Either counit law fails on True.")
  (Sum,Lax,Positive,Sum) ->
    ("moves the Either tag inside the functor.",
     "Map Left or Right according to the input tag. If this operation commutes with mapping, the left and right unit laws force these choices.",
     "For Maybe, both tags on Nothing give Nothing. The original tag can be lost.")
  (Sum,Lax,Negative,Product) ->
    ("feeds a single component of a pair to a consumer.",
     "A consumer takes an input and produces a result. Give the left consumer the first component or the right consumer the second. A Predicate then ignores the other field.",
     "If both tests always pass, the result is the same whichever side was selected. The result cannot reveal the original tag.")
  (Sum,Lax,Positive,Product) ->
    ("asks for pairs given only a single side.",
     "Const ignores the element type. Either input already holds the constant needed for the result, so dropping the tag suffices.",
     Equation "The left branch can supply the unit value wrapped in Identity. The output pair would require a second component of type Void."
       "a = ()\nb = Void\nLeft (Identity ()) :: Either (Identity a) (Identity b)")
  (Sum,Lax,Negative,Sum) ->
    ("asks a single consumer to handle either branch.",
     "A consumer takes an input and produces a result. Const can drop the tag and keep its stored value. A Predicate needs a policy for the other branch.",
     Equation "Op wraps a function. The identity function on Void handles the left branch. Extending it to the right branch would require producing a value of Void from the unit value."
       "a = Void\nb = ()\nLeft (Op id) :: Either (Op Void a) (Op Void b)")
  (Sum,Oplax,Positive,Sum) ->
    ("selects a branch of the tagged results.",
     "Identity exposes its tag directly. A nonempty list could keep only values with the first element’s tag. That choice still needs its own law checks.",
     "Maybe can contain Nothing even when its element type is Void. The proposed counit would have to produce a value of Void from Nothing.")
  (Sum,Oplax,Positive,Product) ->
    ("keeps a single side of the paired results.",
     "Map fst and tag the result with Left, or map snd and use Right. Either fixed choice is natural and coassociative.",
     "Identity can hold the unit value. No total function can turn that input into a value of Void.")
  (Sum,Oplax,Negative,Sum) ->
    ("keeps a consumer for a single branch of Either.",
     "A consumer takes an input and produces a result. Restrict it to Left inputs and return the left test, or do the same for Right. Either fixed choice is natural and coassociative.",
     "A Predicate can test values of Void because it never receives a total input. No total counit can turn that test into a value of Void.")
  (Sum,Oplax,Negative,Product) ->
    ("asks a pair consumer to handle a single side.",
     "A consumer takes an input and produces a result. Const ignores the input and can return its stored value tagged Left. Which nonconstant consumers can also satisfy the laws remains open here.",
     "Const can store the unit value. Tagging that value cannot turn it into a value of Void as the counit requires.")

unitInfo :: Operational -> (Explanation,Explanation)
unitInfo (Operational x v Lax Product) = case (v,x) of
  (Positive,Product) -> ("A unit leaves the other input unchanged when paired with it, apart from the extra unit component. Applicative injects the unit value with pure. Monad requires return to agree with pure. Reader uses a constant function.",
    "Maybe allows Nothing or a Just containing the unit value. Only the latter is neutral because pairing with Nothing discards both inputs.")
  (Positive,Sum) -> ("A unit leaves the other alternative unchanged. Plus supplies the identity for choice at Void. Alternative supplies empty alongside choice, repetition and Applicative. Agreement with Alt and Plus needs a separate check.",
    "Maybe uses Nothing. Identity would need a value of Void.")
  (Negative,Product) -> ("A unit is a consumer of the unit value that leaves the other consumer unchanged. Divisible supplies conquer for divide. Its compatibility with divise needs a separate check.",
    "When both predicates must pass, the neutral predicate always passes. A predicate that always fails would reject every pair.")
  (Negative,Sum) -> ("The neutral consumer handles the impossible branch of type Void. Conclude uses conclude with the identity function. Decidable adds choose and lose to Divisible. Their agreement with decide and conclude needs a separate check.",
    "All total tests on Void agree because there are no inputs. A constant Boolean functor permits both True and False even at Void.")
unitInfo (Operational _ _ Lax Sum) =
  ("The unit takes an input of type Void. There are no total inputs, so absurd gives the unique total function independently of the binary operation.",
   "For a constant Boolean functor, dropping the tag preserves the surviving value. Always returning False loses True and violates the unit laws.")
unitInfo (Operational _ _ Oplax Product) =
  ("A counit removes the extra unit component after a split. The only total function to the unit type discards its input. Both counit laws still need checking.",
   "Duplicating a stored Boolean works. Always producing False on both sides loses True.")
unitInfo (Operational x v Oplax Sum) =
  (Prose $ "The counit must produce a value of Void. It exists and is unique exactly when there are no total inputs. A constant functor storing Void meets that condition. " <>
    case (v,x) of
      (Positive,Sum) -> "Comonad supplies extract at Void. For Identity this unwraps the value."
      (Negative,Product) -> "Op can wrap a function from the unit type to Void. Evaluating it at the unit value gives a counit, although no such wrapped function is total."
      (Positive,Product) -> "Any element maps to the unit value. Mapping this function would give an input to the counit, so the functor must always return an empty type."
      (Negative,Sum) -> "Precomposing a consumer with the unique function from Void gives an input to the counit. Thus there can be no total consumers at any input type.",
   "A constant functor storing the unit value always has an input, so it has no such counit.")

study :: Operation -> Study
study op = Study
  { interpretation = className op <> " " <> intent, construction = example, boundary = limit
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
    ty = operationTy op
    binaryClasses = providers ty
    nullaryClasses = providers (unitTy op)
    base = baseClass v
    fromBase = isCanonical v ty
    others = Map.fromListWith (flip (++))
      [(M.Class cls,[name]) | fromBase, Provision cls t (WitnessName name) <- provisions
                            , t == ty, cls /= base]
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
