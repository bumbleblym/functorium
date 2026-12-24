-- | Judgments in the total, extensional model of ARCHITECTURE.md.
-- Rewriting under an opaque head assumes transport of isomorphisms.
-- Yoneda also assumes parametricity and lawful declared mapping actions.
-- The baseline is Pistone & Tranchini, /The Yoneda Reduction of Polymorphic
-- Types/, CSL 2021, Definition 14 and Fig. 5. Other figure and equation
-- numbers refer to the <https://arxiv.org/pdf/1907.03481#page=5 extended version>.
-- Axiom numbers follow the proof of Theorem 2.6 in Bruce, Di Cosmo &
-- Longo, /Provable isomorphisms of types/ (1992).
-- REFERENCES.md maps both editions, including the tree rules in §5.
module Functorium.Normal.Rule
  ( Rule (..), rules ) where

import Functorium.Term (FixedPoint, Tensor (..))
import qualified Functorium.Variance as V

-- | Only the index of a paired judgment has a dual. A rule need not
-- have a counterpart, and a reduction need not run in reverse.
data Rule
  = Yoneda V.Variance
    -- ^ CSL Defs. 9–10, 14 and Fig. 5. Includes constant, empty and
    -- recursive families in both polarities (extended Fig. 3).
  | ArgumentExchange       -- ^ Fig. 4a, row 1.
  | QuantifierExchange     -- ^ Fig. 4a, row 2. Includes a witness block via Def. 2.1.
  | VacuousQuantification  -- ^ Fig. 4a, row 3. For an unused witness use Def. 2.1 and Eq. (1).
  | QuantifierMovement     -- ^ Fig. 4a, row 3. Avoid capturing the input.
  | TensorUnit Tensor      -- ^ Product uses axiom 5 (also Fig. 4b, row 1). Sum uses Fig. 4b, row 4.
  | TerminalDomain         -- ^ Axiom 7 (also Fig. 4b, row 1).
  | Associativity Tensor   -- ^ Product uses axiom 2 (also Fig. 4b, row 2). Sum uses Fig. 4b, row 5.
  | Commutativity Tensor   -- ^ Product uses axiom 1 (also Fig. 4b, row 2). Sum uses Fig. 4b, row 5.
  | Currying               -- ^ Axiom 3 (also Fig. 4b, row 3).
  | UniversalProduct       -- ^ Fig. 4b, row 3.
  | ProductAnnihilation    -- ^ Fig. 4b, row 4.
  | EmptyDomain            -- ^ Fig. 4b, row 4.
  | Distributivity         -- ^ Fig. 4b, row 6. Distribute a product over one sum.
  | SplitSumDomain         -- ^ Fig. 4b, row 6.
  | VacuousFixedPoint FixedPoint -- ^ Fig. 4c, row 1. The recursive slot must be unused.
  | SplitProductResult     -- ^ Axiom 4.
  | TerminalResult         -- ^ Axiom 6.
  | WilkieGurevic  -- ^ Fiore, Di Cosmo & Balat (2006), Lemma 2.5.
  | NegatedType    -- ^ Proposition 2.7. Compare functions into Void.
  | EmptyType      -- ^ Corollary 2.8. Empty in every finite interpretation.
  | Absorption     -- ^ Drop a map whose input is impossible in the remaining context.
  | ExposeRepresentingMaps V.Variance
    -- ^ Reverse Eq. (2) then use Fig. 3's upper schema for covariance.
    -- Reverse Eq. (1) then use the lower schema for contravariance.
  deriving (Eq, Ord, Show)

-- | Presentation order, independent of search. Follow Fig. 4 row by row,
-- instantiating the paired tensor laws where each appears.
rules :: [Rule]
rules = both Yoneda
     ++ [ ArgumentExchange, QuantifierExchange, VacuousQuantification, QuantifierMovement
        , TensorUnit Product, TerminalDomain, Associativity Product, Commutativity Product
        , Currying, UniversalProduct
        , TensorUnit Sum, ProductAnnihilation, EmptyDomain, Associativity Sum, Commutativity Sum
        , Distributivity, SplitSumDomain ]
     ++ both VacuousFixedPoint
     ++ [SplitProductResult, TerminalResult, WilkieGurevic, NegatedType, EmptyType, Absorption]
     ++ both ExposeRepresentingMaps
  where both r = map r [minBound .. maxBound]
