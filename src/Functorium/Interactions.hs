-- These comparisons are static examples. Avoid expanding each record at its use sites.
{-# OPTIONS_GHC -O0 #-}
{-# LANGUAGE OverloadedStrings #-}

-- | Evidence about chosen structures is independent of either coordinate graph.
module Functorium.Interactions
  ( Kind (..), RoundTrips (..), Interaction (..)
  , interactions, roundTripCases, disagreements, interactionJSON
  ) where

import Data.Aeson (Value, ToJSON (..), object, (.=))
import Data.Foldable (toList)
import Data.List.NonEmpty (NonEmpty (..))
import qualified Data.Map.Strict as Map
import Data.Text (Text)
import qualified Functorium.Declarations as D
import qualified Functorium.Laws as Book
import Functorium.Law (LawRef(..), Owner(..), Subject(..), Observation(..), caseOutcome, Outcome(..))
import Functorium.Edges (operationId)
import Functorium.Guide (Reference (..), referenceId)
import qualified Functorium.Model as M
import Functorium.Operations
import Functorium.Term (Term, Tensor (..))

data Kind = Compatibility | Distributivity | Annihilation | Section | Retraction
          | Isomorphism | LaxOplax | Specification deriving (Eq,Show)
-- | With f lax and g oplax. Either equation can hold independently.
data RoundTrips = RoundTrips { section :: LawRef, retraction :: LawRef }
  deriving (Eq,Show)

-- | An arbitrary nonempty group can share evidence. Neither binary nor
-- nullary structure is mandatory for law-only specifications.
data Interaction = Interaction
  { subject :: Text, carrier :: [Text], participants :: NonEmpty Operation, kinds :: [Kind]
  , assumptions :: Text, obligations :: [LawRef], implementations :: [Text]
  , binaryTrips :: Maybe RoundTrips, unitTrips :: Maybe RoundTrips, citations :: [Reference]
  } deriving (Eq,Show)

instance ToJSON RoundTrips where
  toJSON (RoundTrips s r) = object ["section" .= s,"retraction" .= r]

interactionJSON :: (Term -> Text) -> Interaction -> Value
interactionJSON key i = object
    [ "title" .= subject i,"instance" .= carrier i
    , "members" .= fmap operationId (participants i)
    , "keys" .= Map.fromList
        [(operationId op,object ["operation" .= key (operationTerm op),"unit" .= key (unitTerm op)])
        | op <- toList (participants i)]
    , "kinds" .= map show (kinds i),"assumptions" .= assumptions i
    , "laws" .= obligations i,"implementations" .= implementations i
    , "binary" .= binaryTrips i,"unit" .= unitTrips i
    , "refs" .= map referenceId (citations i) ]

roundTripCases :: [(Bool,Bool,Text)]
roundTripCases =
  [ (False,False,"Neither identity required")
  , (True,False,"f is a section of g")
  , (False,True,"f is a retraction of g")
  , (True,True,"Isomorphism") ]

productLax, productOplax, choice :: Operation
productLax = toCategorical (Operational Product Positive Lax Product)
productOplax = toCategorical (Operational Product Positive Oplax Product)
choice = toCategorical (Operational Sum Positive Lax Product)

-- Resolve through GHC's inventory. The display name is not the key.
instanceOf :: M.ClassId -> Text -> [Text]
instanceOf c label = case [k | i <- D.instanceDecls (D.declaration c),
                               D.headLabel i == [label], Just k <- [D.headKey i]] of
  [key] -> key
  _ -> error ("No unique instance for " ++ show (c,label))

law :: M.ClassId -> Text -> LawRef
law = LawRef . ClassOwner

example :: Text -> Text -> Text -> Interaction
example title model note =
  Interaction title (instanceOf M.Applicative model) (productLax :| [productOplax]) [LaxOplax] note []
    ["products"] (trips "Project after pairing" "Pair after projection")
    (trips "Discard after injection" "Inject after discard")
    [Cartesian,Retract,Haddock M.Applicative,Haddock M.Functor]
  where trips a b = Just (RoundTrips (law M.Applicative a) (law M.Applicative b))

interactions :: [Interaction]
interactions =
  [ example "Reader r" "(->) a" "Pointwise pairing at the same environment. Compare total functions extensionally."
  , example "Maybe" "Maybe" "Both inputs must succeed. Projection maps fst and snd independently."
  , example "Finite lists" "[]" "List Applicative uses Cartesian order. Both projections use map."
  , Interaction "Alternative" (instanceOf M.Alternative "[]") (productLax :| [choice]) [Compatibility,Specification]
    "Compare compatible Apply, Alt and Alternative dictionaries. Choice of functions and choice of arguments give different tests."
    (map (law M.Alternative) ["Associativity","Left identity","Right identity"] ++
     map (law M.Alt) ["Agreement with Alternative","Left distribution (Apply)","Distribution over argument choice"])
    [] Nothing Nothing [Haddock M.Alternative,Haddock M.Applicative,Haddock M.Alt,Haddock M.Plus]
  , Interaction "Decidable" (instanceOf M.Decidable "Predicate")
    (toCategorical (Operational Product Negative Lax Product) :|
       [toCategorical (Operational Sum Negative Lax Product)]) [Compatibility]
    "Compare implementations for the same consumer."
    [law M.Divise "With compatible Divisible",law M.Decide "With compatible Decidable",
     law M.Conclude "Agreement with Decidable"]
    [] Nothing Nothing [Haddock M.Decidable,Haddock M.Divisible,Haddock M.Decide,Haddock M.Conclude] ]

-- The comparison names the dictionaries. Only actual failed witnesses
-- create rows in the disagreement index.
disagreements :: [(Term,[Text],M.LawIdentifier,M.LawIdentifier,LawRef)]
disagreements =
  [ (operationTerm productLax,caseInstance t,M.MethodRef M.MonadZip "mzip",M.MethodRef M.Apply "liftF2",ref)
  | let ref = law M.MonadZip "Agreement with Apply pairing"
  , t <- Book.lawCases, caseSubject t == LawSubject ref, caseOutcome t == Differs ]
