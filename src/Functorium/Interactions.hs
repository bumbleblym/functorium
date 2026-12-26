-- These comparisons are static examples. Avoid expanding each record at its use sites.
{-# OPTIONS_GHC -O0 #-}
{-# LANGUAGE OverloadedStrings #-}

-- | Evidence about chosen structures is independent of either coordinate graph.
module Functorium.Interactions
  ( Kind (..), Status (..), Evidence (..), RoundTrips (..), Interaction (..)
  , interactions, roundTripCases, disagreements, interactionJSON, statuses
  ) where

import Data.Aeson (Value, ToJSON (..), object, (.=))
import Data.Foldable (toList)
import Data.List.NonEmpty (NonEmpty (..))
import qualified Data.Map.Strict as Map
import Data.Text (Text)
import qualified Data.Text as Text
import Functorium.Edges (operationId)
import Functorium.Guide (Reference (..), referenceId)
import qualified Functorium.Model as M
import Functorium.Operations
import Functorium.Term (Term, Tensor (..))

data Kind = Compatibility | Distributivity | Annihilation | Section | Retraction
          | Isomorphism | LaxOplax | Specification deriving (Eq,Show)
data Status = Extensional | Counterexample | Sampled | Required | Open deriving (Eq,Show,Enum,Bounded)

statuses :: Map.Map Text Text
statuses = Map.fromList [(Text.pack (show s),meaning s) | s <- [minBound..maxBound]]
  where
    meaning Extensional = "Equal on all total inputs under the stated assumptions."
    meaning Counterexample = "A named input refutes the claim."
    meaning Sampled = "The claim held on the tested inputs only."
    meaning Required = "A law that these implementations must satisfy."
    meaning Open = "No conclusion is recorded. Missing evidence does not establish agreement."

data Evidence = Evidence { statement :: Text, status :: Status, justification :: Text }
  deriving (Eq,Show)

-- | With f lax and g oplax. Either equation can hold independently.
data RoundTrips = RoundTrips { section :: Evidence, retraction :: Evidence }
  deriving (Eq,Show)

-- | An arbitrary nonempty group can share evidence. Neither binary nor
-- nullary structure is mandatory for law-only specifications.
data Interaction = Interaction
  { subject :: Text, namedInstances :: [Text], participants :: NonEmpty Operation, kinds :: [Kind]
  , assumptions :: Text, obligations :: [Evidence], implementations :: [Text]
  , binaryTrips :: Maybe RoundTrips, unitTrips :: Maybe RoundTrips, citations :: [Reference]
  } deriving (Eq,Show)

instance ToJSON Evidence where
  toJSON (Evidence claim result reason) =
    object ["claim" .= claim,"status" .= show result,"reason" .= reason]
instance ToJSON RoundTrips where
  toJSON (RoundTrips s r) = object ["section" .= s,"retraction" .= r]

interactionJSON :: (Term -> Text) -> Interaction -> Value
interactionJSON key i = object
    [ "title" .= subject i,"instances" .= namedInstances i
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

trips :: (Status,Text) -> (Status,Text) -> RoundTrips
trips (s,u) (r,v) = RoundTrips (Evidence "g . f = id" s u) (Evidence "f . g = id" r v)

example :: Text -> Text -> Text -> RoundTrips -> (Status,Text) -> Interaction
example title instanceName note binary unitReturn =
  Interaction title [instanceName] (productLax :| [productOplax]) [LaxOplax] note []
    ["products"] (Just binary) (Just unit) [Cartesian,Retract,Haddock M.Applicative,Haddock M.Functor]
  where unit = trips (Extensional,"Discard after pure returns () on the sole input.") unitReturn

interactions :: [Interaction]
interactions =
  [ example "Reader r" "(->) r" "Pointwise pairing at the same environment. Compare total functions extensionally."
    (trips (Extensional,"At each r the two projections recover the original functions.")
           (Extensional,"At each r, rebuilding the pair of projections recovers the input tuple."))
    (Extensional,"All total functions r → () agree pointwise.")
  , example "Maybe" "Maybe" "Both inputs must succeed. Projection maps fst and snd independently."
    (trips (Counterexample,"(Nothing, Just True) becomes (Nothing, Nothing).")
           (Extensional,"Nothing projects to two failures. Just (a,b) projects to two successes. Pairing restores each case."))
    (Counterexample,"Nothing becomes Just ().")
  , example "Finite lists" "[]" "Use list Applicative in Cartesian order, with ordinary map for each projection."
    (trips (Counterexample,"([1], []) becomes ([], []).")
           (Counterexample,"[(1,3),(2,4)] generates four pairs including (1,4) and (2,3)."))
    (Counterexample,"[] becomes [()].")
  , Interaction "Alternative" ["[]"] (productLax :| [choice]) [Compatibility,Specification]
    "Use one Functor with compatible Applicative and choice operations. The separate Apply and Alt classes are not declared superclasses of Alternative."
    [Evidence "Associative choice with a two-sided empty" Required "The same empty must serve both sides. Repetition adds further requirements.",
     Evidence "Distribution of application over argument choice" Counterexample "No general distribution law is inferred. In [] with fs = [(+1),(*2)], fs <*> ([2] ++ [4]) gives [3,5,4,8], whereas appending the separate applications gives [3,4,5,8]."]
    [] Nothing Nothing [Haddock M.Alternative,Haddock M.Applicative,Haddock M.Alt,Haddock M.Plus]
  , Interaction "Decidable" ["Predicate"] (toCategorical (Operational Product Negative Lax Product) :|
       [toCategorical (Operational Sum Negative Lax Product)]) [Compatibility]
    "Decidable bundles routing and loss with Divisible. Compare implementations for the same consumer."
    [Evidence "divide = divise, choose = decide, lose = conclude" Required
      "Check these agreements when identifying separately defined dictionaries. Predicate can use conjunction on pairs and case analysis on alternatives."]
    [] Nothing Nothing [Haddock M.Decidable,Haddock M.Divisible,Haddock M.Decide,Haddock M.Conclude] ]

-- A disagreement concerns two implementations of one operation.
-- It is neither an edge of the cube nor a class implication.
disagreements :: [(Term,Text,M.LawIdentifier,M.LawIdentifier,Evidence)]
disagreements =
  [ (operationTerm productLax,"[]",M.MethodRef M.MonadZip "mzip",M.MethodRef M.Apply "liftF2",
     Evidence "MonadZip.mzip and Apply pairing disagree on lists" Counterexample
       "mzip [1,2] [3,4] gives [(1,3),(2,4)]. Apply uses liftF2 (,) and gives [(1,3),(1,4),(2,3),(2,4)].") ]
