-- | Judgments in the total, extensional model of ARCHITECTURE.md.
-- Rewriting under an opaque head assumes transport of isomorphisms.
-- Yoneda also assumes parametricity and lawful declared mapping actions.
-- The baseline is Pistone & Tranchini, /The Yoneda Reduction of Polymorphic
-- Types/, CSL 2021, Definition 1 and Figs. 9–11. Use the numbering of the
-- <https://arxiv.org/pdf/1907.03481#page=5 extended version> below.
-- REFERENCES.md maps both editions, including the tree rules in §5.
module Functorium.Normal.Rule
  ( Rule (..), StructuralLaw (..), DerivedRule (..), rules ) where

import Functorium.Term (Tensor (..))
import qualified Functorium.Variance as V

-- | Only the index of a paired judgment has a dual. A rule need not
-- have a counterpart, and a reduction need not run in reverse.
data Rule
  = Yoneda V.Variance
    -- ^ Eqs. (1)–(2), Fig. 3. A nonempty, nonrecursive family.
  | LeastFixedPoint
    -- ^ Eq. (3) and Fig. 3. Form the initial algebra of the family.
    -- The recogniser accepts only bare recursive fields.
  | EmptyFamily V.Variance
    -- ^ Fig. 3 with no inputs. Use the unit of the representing tensor.
  | Structural StructuralLaw
  | Derived DerivedRule
  deriving (Eq, Ord, Show)

-- | Structural isomorphisms. The last two axioms are from Bruce,
-- Di Cosmo & Longo, /Provable isomorphisms of types/, Theorem 2.6.
data StructuralLaw
  = ArgumentExchange       -- ^ Fig. 4a, row 1.
  | QuantifierExchange     -- ^ Fig. 4a, row 2. Keep each kind with its binder.
  | VacuousQuantification  -- ^ Fig. 4a, row 3. The slot must be unused.
  | QuantifierMovement     -- ^ Fig. 4a, row 3. Avoid capturing the input.
  | TensorUnit Tensor      -- ^ Fig. 4b, rows 1 and 4.
  | TerminalDomain         -- ^ Fig. 4b, row 1.
  | Associativity Tensor   -- ^ Fig. 4b, rows 2 and 5.
  | Commutativity Tensor   -- ^ Fig. 4b, rows 2 and 5.
  | Currying               -- ^ Fig. 4b, row 3.
  | UniversalProduct       -- ^ Fig. 4b, row 3.
  | ProductAnnihilation    -- ^ Fig. 4b, row 4.
  | EmptyDomain            -- ^ Fig. 4b, row 4.
  | Distributivity         -- ^ Fig. 4b, row 6. Currently only in a domain.
  | SplitSumDomain         -- ^ Fig. 4b, row 6.
  | SplitProductResult     -- ^ Axiom 4.
  | TerminalResult         -- ^ Axiom 6.
  deriving (Eq, Ord, Show)

data DerivedRule
  = Absorption
    -- ^ Curry extra inputs, reverse 'SplitProductResult' and apply
    -- 'ProductAnnihilation'. See Fig. 4b, rows 3–4 and Theorem 2.6, axiom 4.
  | ExposeRepresentingMaps V.Variance
    -- ^ Reverse Eq. (2) then use Fig. 3's upper schema for covariance.
    -- Reverse Eq. (1) then use the lower schema for contravariance.
  deriving (Eq, Ord, Show)

-- | Presentation order, independent of search. Follow Fig. 4 row by row,
-- instantiating the paired tensor laws where each appears.
rules :: [Rule]
rules = both Yoneda ++ [LeastFixedPoint] ++ both EmptyFamily
     ++ map Structural
          [ ArgumentExchange, QuantifierExchange, VacuousQuantification, QuantifierMovement
          , TensorUnit Product, TerminalDomain, Associativity Product, Commutativity Product
          , Currying, UniversalProduct
          , TensorUnit Sum, ProductAnnihilation, EmptyDomain, Associativity Sum, Commutativity Sum
          , Distributivity, SplitSumDomain, SplitProductResult, TerminalResult ]
     ++ map Derived (Absorption : both ExposeRepresentingMaps)
  where both r = map r [minBound .. maxBound]
