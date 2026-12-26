# Signature reduction

[Architecture](ARCHITECTURE.md) · [Testing](TESTING.md#test-a-reduction) · [References](REFERENCES.md)

[Normal](src/core/Functorium/Normal.hs) compares signatures in two phases.
`factorise` builds a common representation. `oneStep` returns each
permitted change as a pair of its rule and its immediate result.
Keep the original term for display and for reversing the outer arrow.

The [single-step theory](#single-step-theory) specifies the Yoneda rules.
The [termination argument](#termination-of-the-copying-rules) justifies
computing the [progress measure](#progress) for catalogue signatures.
The [search graph](#search-and-matching) records alternative reductions
even when they lead to different terminal forms.

Every reduction step has [implementation tests](test/Reduction.hs) for
both admitted and rejected cases. No step has a formal proof of its
implementation. The references justify the mathematical laws under the
stated assumptions. Executable counterexamples illustrate the limits of
those assumptions without verifying them for Haskell programs or instances.

## Scope depth

The source `Term` retains written binder groups. In a `Normal n`, the
index `n` counts enclosing binders. `AQuant` stores a quantifier, one kind and a context.
`AFix` stores the choice of fixed point. Each binds one slot and accepts
a body at depth `'S n`. For example, `forall f a. f a` introduces
two nested quantifiers. Inside the body, `FZ` names `a` and `FS FZ` names
the applied head `f`. [Finite indices](src/core/Functorium/Normal/Scope.hs)
keep every local reference in scope. `Closed` abbreviates `Normal 'Z`,
which may still contain named free heads. Kind checking remains separate.

Use the result of removing a binder as evidence of independence.
`strengthenAt` takes a finite index in the current scope. It returns the
term one scope shallower when the slot is unused and fails on any reference
to that slot. If the family depends on that slot, rebind it under
the chosen fixed point before substitution.

Following [de Bruijn §§4–6](REFERENCES.md#type-structure-and-binding),
`normaliseIn` resolves bound heads by position before sorting. Free heads
keep their names. `rename`, `weaken`, `strengthenAt` and `substitute` share
the capture-avoiding traversal `walk`. At a binder, `liftAction` preserves
the new local variable and weakens outer replacements. An applied head
must remain a slot. A bare variable can be replaced by an entire term.
Exchange groups adjacent binders of the same quantifier. A change of
quantifier or a fixed point ends the group. Only universal groups can be
instantiated during absorption or move out of an arrow result. Existential
witnesses stay shared across the entire body, including product factors.

## Qualified types

A [source quantifier](src/core/Functorium/Term.hs) binds a group over both
its predicates and its body. In `Constraint t`, `Class Name [t]` records
the class and its ordered type arguments. `Equal t t` records two types.
Both can contain applications. For example, the superclass
`forall a. Functor (p a)` of `Bifunctor p` applies the class to a partial
application of `p`.
The full signature of `foldMap` has two predicates.

```haskell
forall t m a. (Foldable t, Monoid m) => (a -> m) -> t a -> m
```

[Reification](src/evidence/Functorium/Reification.hs) records the declaring class
first. Its identity is already part of the method key, so projecting the
method for comparison removes just that predicate. The residual
`Monoid m` still qualifies the whole operation. An instance index of
kind `Type` stays fixed as a constant identified by class and parameter.
The [five sources on qualified signatures](REFERENCES.md#qualified-signatures)
explain the distinction between a predicate, its evidence and its discharge.

Exchange a group’s binders so the ones mentioned by its context come
first. The last of those `AQuant` slots carries the whole context.
Bind the remaining variables inside it. When no local binder occurs
in the context, use an anonymous slot of kind `Type`, even if the
discarded variable had a higher kind.
At depth `n`, every class argument and equality operand is a `Normal n`.
Its local variables use `Fin n`, just as in the body. In `Functor (p a)`
under binders `p` and `a`, the applied head is `FS FZ` and the argument is
`FZ`. The shared traversal checks every occurrence during strengthening
and substitutes whole types for bare variables. Sort predicates together
with each candidate binder alignment, retaining multiplicity and argument
order. Preserve nominal syntax throughout each predicate. Exchanging
product factors in the body cannot turn `C (a,b)` into `C (b,a)` or
`(a,b) ~ c` into `(b,a) ~ c`.

For example, in `forall t g a b. Applicative g => (a -> g b) -> t a -> g (t b)`
only `g` occurs in the predicate. The body can contract `a`, leaving
`t (g b) -> g (t b)` under the same assumption. This joins traverse
and sequenceA. The Monad constraint on mapM and sequence keeps their
component distinct. The same argument applies to traverse1 and sequence1,
crosswalk and sequenceL, and both collect and distribute pairs.

Treat residual predicates as assumptions. Search can reduce the body
under them. It cannot split or eliminate the guarded binder, pass
through its context to select a Yoneda variable, or rewrite a predicate
operand. A tracked variable in a predicate has no assumed mapping
action. No instance search, superclass discharge or type-family
evaluation takes place. This leaves a method requiring `Rep f ~ Bool`
distinct from an unconditional method even when their bodies coincide.

## Binder translations

Keep used existential binders and genuinely recursive fixed points explicit
in the graph. Search may reduce inside their bodies. When building
or rebuilding `μx. A` or `νx. A`, use `strengthenAt FZ` to drop an unused
`x` and lower outer references. This also covers a last occurrence erased
by substitution or an inner reduction. Only a universal binder is a
candidate for Yoneda elimination.
The separate `churchEncode` traversal translates unqualified binders on request and
retains native sums, products and units. It uses the same scope machinery
as substitution. In the existential encoding one fresh result variable
sits outside the entire group of witnesses.

| Binder | Translation | Basis |
| --- | --- | --- |
| `∃x₁…xₙ. A` | `∀r. (∀x₁…xₙ. A → r) → r` | [§2, Definition 2.1](https://arxiv.org/pdf/1907.03481#page=5) |
| `μx. A` | `∀x. (A → x) → x` | [Fig. 13a](https://arxiv.org/pdf/1907.03481#page=21) |
| `νx. A` | `∀r. (∀x. x → (x → A) → r) → r` | Fig. 13a, equivalently `∃x. (x, x → A)` |

The consumer binds the witnesses universally. Exchanging them or
dropping an unused witness there gives the same laws for the explicit
existential group. When the last witness drops out, Eq. (1) reduces
`∀r. (A → r) → r` to `A`. Apply these laws directly so that a Yoneda
step and its written target agree regardless of witness order.

The fixed-point interpretations assume a positive family with an initial
algebra or final coalgebra respectively. `kindOf` checks kinds alone. When
mapping through a fixed point, `respects` checks the recursive slot for
covariance alongside the required action on the enclosing variables.
The recursive slot starts positive even in a negative context.

[Figure 4c, row 2](https://arxiv.org/pdf/1907.03481#page=6) gives the
same equation for either choice of carrier. For `C = μx. A` or
`C = νx. A`, `unfold` computes one layer `A[C/x]` by capture-avoiding
substitution. [FoldFixedPoint](src/core/Functorium/Normal/Step.hs) checks
the equation in reverse. Find an explicit carrier in scope, verify
positivity and compare the entire layer, including multiplicities.
Flattened sums and products can contain extra terms outside the layer.
Keep extra curried inputs on the folded result. A witness local to a
binder cannot escape it.

Generate the edge from the layer to its carrier. Reading it backwards
witnesses unfolding. This lets an input contain arbitrarily many written
layers without growing an infinite tower from a bare carrier. An identity
body gives a self-loop, so it adds no edge. Least and greatest carriers
remain distinct.

## Assumptions

The reducer checks shapes, scope and variance. Its conclusions depend
on additional promises about the interpretation of those types.

| Assumption | What the reducer relies on |
| --- | --- |
| Total, extensional equality | Functions agree when their results agree on total inputs. Observations of partial values lie outside the comparison. |
| Parametricity | Polymorphic families satisfy the naturality equations used by Yoneda. A signature alone cannot establish this for arbitrary Haskell with `seq`. |
| Lawful mapping | Declared covariant and contravariant actions preserve identities and composition in their respective directions. A phantom parameter admits both directions independently of its argument. |
| Transport through opaque applications | Assume that an opaque head transports isomorphisms in arguments whose roles allow it. A nominal position retains its syntax. An unknown head has no guaranteed one-way map or distributive law. |

See [Danielsson et al. and Johann & Voigtländer](REFERENCES.md#totality-and-parametricity)
for the scope of these assumptions. A match supplies no evidence that a
particular instance obeys its laws.

## Single-step theory

Use [Pistone & Tranchini, CSL 2021](REFERENCES.md#the-yoneda-reduction-of-polymorphic-types),
Definition 14 and Figure 5, for the directed Yoneda step. Add a rule only
when a [failing example](TESTING.md#test-a-reduction) requires it. Keep
one [rule vocabulary](src/core/Functorium/Normal/Rule.hs) and one search.
The order of the names gives no step priority.

For arrows and universals, the factored form stores the tree of
Definitions 5–6 directly. Adjacent universals bind at one node. Its
`Power` stores the children in the input and the head in the result.
An arrow input reverses polarity. Reading polarity relative to the binder
lets the same two cases handle positive contexts (Fig. 5a/b) and negative
contexts (Fig. 5d/c).

Apply modularity to the occurrences in each input subtree (Definitions
5, 9–10). The binder's own head cannot supply a map. For covariance,
collect each input with head `x`. A bare `x` is a nullary input, with
source `()`. Retain every copy. In `∀x. x → x → x` the two inputs give
two empty products, so Church Bool reduces to `() + ()` (Fig. 1, first equation).

For contravariance, remove one bare argument `x` from each matching
input. Two separate maps `x → a` contribute two factors. Within a single
input `x → x → a`, removing either argument leaves `x → a`, which fails
the positivity check. This rules out that direction only.

The remaining occurrences must have the polarities in Proposition 13.
Every family member must be positive in `x`. The remainder `B`, including
all uncollected inputs, must have the action in the table. Only variables
of kind `Type` can be eliminated.

`respects` starts each tracked binder at `Covariant` and composes the
[variance](ARCHITECTURE.md#kinds-and-variance) of each argument with `after`. An arrow
input contributes `Contravariant`. An unknown head guarantees only
`Invariant`. Each occurrence must supply the binder’s required action
by `subsumes`. This checks the join of all paths without collecting them.
A phantom argument absorbs the path to any outer binder. A fixed point
inside that argument still starts its own path and requires positivity.

A known constructor also carries [GHC roles](REFERENCES.md#roles).
Require independence of tracked variables in every nominal argument,
including under a phantom path. Preserve that argument during
factorisation and rebuilding, and omit steps inside it. For example,
an isomorphism of `f` and `g` gives no licence to replace `Rep f` with
`Rep g`. A mixed occurrence in `Endo a` still allows transport along
an isomorphism using both directions.

[Definition 1](REFERENCES.md#the-yoneda-reduction-of-polymorphic-types)
gives the substitution in type notation (extended Fig. 3). Each `zᵢ`
stands for the variables local to one input. Close each member separately,
combine the family and substitute the resulting carrier in `B`.

| Rule and required action of `B` | Inputs | Family `A(x)` | Constant carrier | Recursive carrier |
| --- | --- | --- | --- | --- |
| `Yoneda Positive` | `∀zᵢ. Dᵢ(x,zᵢ) → x` | `Σᵢ ∃zᵢ. Dᵢ(x,zᵢ)` | `A`, Eq. (1) | `μx. A(x)`, Eq. (3) |
| `Yoneda Negative` | `∀zᵢ. x → Dᵢ(x,zᵢ)` | `Πᵢ ∀zᵢ. Dᵢ(x,zᵢ)` | `A`, Eq. (2) | `νx. A(x)`, Eq. (4) |

Eqs. (1)–(4) are the single-map instances without local quantifiers.
An empty sum gives `Void` and an empty product gives `()`. For example,
`∀x. x → b` reaches `b` by covariance with one source `()` and by
contravariance with an empty family. Keep both labels in `oneStep`.

### Folding and unfolding lists

Fix the constructor `t` and element type `a`. Both examples use
`L r = 1 + a × r`. Only the accumulator or seed `b` is eliminated.

| Signature quantified over `b` | Representing map | Result |
| --- | --- | --- |
| `foldr :: (a → b → b) → b → t a → b` | `L b → b` | `t a → μr. L r` |
| `unfoldr :: (b → L b) → b → t a` | `b → L b` | `(νr. L r) → t a` |

For `foldr`, currying gives a map from `a × b` to `b`. The initial
value contributes a map from `1` to `b`. Their coproduct is the algebra
in the first row. Positive Yoneda substitutes the initial algebra in
`t a → b`. In the total model this is a finite list. The corresponding
Haskell operation is `toList = foldr (:) []`.

The mirror takes one coalgebra, a step of type
`b -> Maybe (a,b)`. Negative Yoneda substitutes the final coalgebra in
`b → t a`. A step can keep yielding a head and a new seed forever,
so the builder must accept a possibly infinite list. Given such a
builder `build`, the operation is `build . Data.List.unfoldr step`.
The polymorphic builder is an input to this construction. `Foldable`
alone does not supply one. Lazy Haskell lists can represent both
behaviours. The [paired tests](test/Signatures.hs) distinguish the two
carriers and [evidence](test/evidence/Check.hs) also compares the actual
`Foldable.foldr` and `Foldable.toList` declarations.

## Structural theory

[Structure](src/core/Functorium/Normal/Structure.hs) builds a sorted product of
arrows with atomic results on entry and after substitution. The seven
numbered axioms follow [Bruce, Di Cosmo & Longo (1992), Theorem 2.6](REFERENCES.md#provable-isomorphisms-of-types).
[Pistone & Tranchini, Figure 4b](https://arxiv.org/pdf/1907.03481#page=6)
also lists five of them. Each shared law has one implementation.

| Law | Operation and boundary | Basis |
| --- | --- | --- |
| `ArgumentExchange` | Collect arrow inputs in a sorted product. | Fig. 4a, row 1 |
| `QuantifierExchange` | Exchange adjacent binders of the same quantifier with their kinds. | Fig. 4a, row 2, via Def. 2.1 for witnesses |
| `VacuousQuantification` | Drop unused slots. | Fig. 4a, row 3, via Def. 2.1 and Eq. (1) for witnesses |
| `QuantifierMovement` | Weaken inputs before moving them under a universal result binder. | Fig. 4a, row 3, §4.1, Lemma 4.1 |
| `Commutativity Product` | Sort product factors. | Axiom 1, also Fig. 4b, row 2 |
| `Associativity Product` | Flatten nested products. | Axiom 2, also Fig. 4b, row 2 |
| `Currying` | Collect curried inputs in one product. | Axiom 3, also Fig. 4b, row 3 |
| `SplitProductResult` | Split a map into a product into its components. | Axiom 4 |
| `TensorUnit Product` | Remove `()` as a product factor. | Axiom 5, also Fig. 4b, row 1 |
| `TerminalResult` | A map to `()` is unique. | Axiom 6 |
| `TerminalDomain` | Remove `()` as an arrow domain. | Axiom 7, also Fig. 4b, row 1 |
| `UniversalProduct` | Quantify each product factor independently. | Fig. 4b, row 3 |
| `TensorUnit Sum`, `ProductAnnihilation`, `EmptyDomain` | Drop `Void` summands, collapse products containing `Void` and reduce `Void → a` to `()`. | Fig. 4b, row 4 |
| `Associativity Sum`, `Commutativity Sum` | Flatten and sort summands with multiplicity. | Fig. 4b, row 5 |
| `Distributivity` | Expand `a × (b + c)` to `(a × b) + (a × c)` in any context, preserving multiplicity. | Fig. 4b, row 6 |
| `SplitSumDomain` | Split a map out of a sum into a product of maps. | Fig. 4b, row 6 |
| `VacuousFixedPoint Least`, `VacuousFixedPoint Greatest` | Remove either fixed-point binder exactly when its slot is unused. | Fig. 4c, row 1 |
| `FoldFixedPoint Least`, `FoldFixedPoint Greatest` | Fold an exact [one-layer unfolding](#binder-translations) of a positive family. | Fig. 4c, row 2 |

## Functorium rules

Both steps compose isomorphisms under the assumptions above.

**`Absorption`** removes a map determined by a map into `Void`. Curry
the extra inputs, apply `SplitProductResult` backwards and use
`ProductAnnihilation` (Bruce, Di Cosmo & Longo, axioms 3–4, then
Pistone & Tranchini, Fig. 4b, row 4).

```text
(u → Void) × ((u × v) → a)
  ≅ (u → Void) × (u → (v → a))
  ≅ u → (Void × (v → a))
  ≅ u → Void
```

Keep this as a labelled search step so other orders remain available.
Require one explicit map into `Void` among the remaining factors.
Its sorted inputs must occur in the candidate's domain with at least
the same multiplicities. Align universal slots of matching kinds and
keep existential witnesses opaque. The extra input `v` can be `()`,
so a repeated map into `Void` also contracts. The pair `u → b` and
`b → Void` cannot stand in for an explicit `u → Void`.

**`ExposeRepresentingMaps v`** introduces a fresh `p` for each dependent
input `F t`. For a fixed surrounding result `R`, the first step is an
inverse Yoneda isomorphism. The second eliminates the original variable
using the whole family of maps, including any already present.

| Action of `F` | Replace `F t → R` by | First step | Second step |
| --- | --- | --- | --- |
| Covariant | `∀p. (p → t) → F p → R` | Eq. (2) backwards | Fig. 3, upper schema |
| Contravariant | `∀p. (t → p) → F p → R` | Eq. (1) backwards | Fig. 3, lower schema |

For example, exposing both inputs of `∀x. F x → F x → F x` gives
`∀a b. F a → F b → F (a + b)` for covariant `F`. This relates `(<|>)`
to the Alt cell. Exposing the function input of `(<*>)` gives the Apply
cell by currying. Neither signature provides the required maps directly.
Check the requested action with `index`. A phantom head supports each
direction independently, so both labelled steps can be available.
Exposure requires nonrecursive representing objects. Consume the fresh
maps in the same step, skip mere renamings and retain direct alternatives.

## Termination of the copying rules

**Claim.** On catalogue signatures, every sequence of `Yoneda` (either
polarity), `Distributivity`, `SplitProductResult`, `SplitSumDomain` and
`UniversalProduct` steps is finite, in any order and in any context.
Each step includes rebuilding the surrounding form.

These are the [`canCopy` rules](src/core/Functorium/Normal.hs). `prepare`
visits their [immediate candidates](src/core/Functorium/Normal/Step.hs) before
`outgoing` checks progress. We therefore need a termination argument
independent of `Measure`.

[CSL Proposition 17](https://drops.dagstuhl.de/storage/00lipics/lipics-vol183-csl2021/LIPIcs.CSL.2021.35/LIPIcs.CSL.2021.35.pdf#page=11)
states termination for directed Yoneda reduction on polynomial trees.
Pistone & Tranchini give the argument in the [extended version, §5.2,
Proposition 5.4](https://arxiv.org/pdf/1907.03481#page=13).
Functorium interleaves those steps with [structural laws](#structural-theory)
that can themselves copy subtrees. The proof below gives all five rules
one decreasing weight and uses no bound from Proposition 5.4.

### Catalogue signatures

[Reified methods](src/evidence/Functorium/Reification.hs) and [operation and unit
signatures](src/Functorium/Operations.hs) start with their universals
in a single outer block. Splitting a product can separate the block
into several copies. The invariant we need is weaker. **Every path from
the root to a universal passes only through universals, products and
sums.** With `M` ranging over types containing no universal, this gives

```text
T ::= M | T × T | T + T | ∀x. [P] T
P ::= a finite list of predicates C M₁ … Mₖ or equalities M ~ M
```

The empty context recovers the unqualified rule. Existential contexts
in `M` obey the same restriction on predicates. The
[grammar judgment](src/core/Functorium/Normal/Grammar.hs) starts in `T`.
Products and sums keep the current judgment. Under either side of an
arrow, an application argument, an existential, a fixed point or a
predicate operand, require `M` all the way down. A universal succeeds
only in `T`. Kind inference and this judgment are independent.

`checkSeed` checks the source before factorisation can move a result
binder or erase a vacuous one. Every source search returns
`Either SeedError …`. Check the entire batch before exploring any root,
including both sides of `matches`, even for identical inputs.
`OutsideGrammar` identifies the one-based seed position, original term
and enclosing boundary. In `indexSignatures` methods precede cells.
For example, `(∀a. a) → b` fails at `ArrowInput`. A failed check is
distinct from a successful search that finds no match.

`measure` and `oneStep` accept already factored forms. `checkForm`
checks the corresponding tree and reports `OutsideForm`. Read a power
with empty input as its result and a deferred saturated `Fun` as an
arrow. The local `candidates` judgment checks one rewrite at a time
without exploring its targets or computing a measure. This allows
individual steps of the higher-rank examples to be checked separately.

Every representing input lies under an arrow and contains
no universal. Building the carrier from those inputs and substituting it
therefore preserves the grammar. Distribution and universal splitting
stay within the outer grammar. Both arrow splits take place inside `M`.
The same observations apply during [rebuilding](src/core/Functorium/Normal/Structure.hs).

For example, in [`checkProgress`](test/Reduction.hs) the positive
empty family replaces `x` by `Void` in

```text
∀a x. (a × a × a) + (a × x)
  ↝ ∀a. a × a × a
  ≅ (∀a. a) × (∀a. a) × (∀a. a)
```

Rebuilding can perform the split immediately. Counting quantifiers
would give two before the step and three afterwards.

### A weight on the source type

Read flattened sums and products as binary trees in any order. Interpret
both representations of an arrow, `Power` with a nonempty input and a
deferred saturated `Fun`, by the same formula. Write $a=W(A)$, $b=W(B)$
and $c=W(C)$.

| Type | Natural number $W$ |
| --- | --- |
| Variable, constant, `()` or `Void` | $3$ |
| `A + B` | $a+b+1$ |
| `A × B` | $ab$ |
| `A → B` | $2^{ab}$ |
| `∃x. A`, `μx. A` or `νx. A` | $a+3$ |
| Opaque head applied to arguments $A_i$ | $3+\sum_i W(A_i)$ |
| `∀x. A` | $Q(a)$ |
| Class predicate with arguments $A_i$ | $3+\sum_i W(A_i)$ |
| Equality `A ~ B` | $3+a+b$ |
| Guard `[p] A` | $3+W(p)+a$ |

For a qualified binder, weigh the guards inside the binder, one per
predicate. Weigh every nominal application as an opaque head.
Predicate order does not change the sum. Binder exchange keeps the
context inside the same block. Removing a vacuous slot can transfer
its guards to the next binder without adding a guard.

Let $H(t)=2^{t^2}$ and let $H^k$ mean $k$ iterations of $H$. Set

$$
Q(n)=H^{(n+1)^2}(3).
$$

The large bound leaves room for every copy introduced by one
substitution. It depends only on the source. The implementation never
evaluates it. All weights are at least three and every constructor is
strictly increasing in each argument, so a local decrease survives
in every surrounding context.

### Distribution and splitting

The [structural laws](#structural-theory) are oriented as follows.

| Rule | Source ↝ target | Strict decrease |
| --- | --- | --- |
| `Distributivity` | `A × (B + C)` ↝ `(A × B) + (A × C)` | $a(b+c+1)>ab+ac+1$ |
| `SplitSumDomain` | `(A + B) → C` ↝ `(A → C) × (B → C)` | $2^{(a+b+1)c}>2^{ac}2^{bc}$ |
| `SplitProductResult` | `A → (B × C)` ↝ `(A → B) × (A → C)` | $2^{abc}>2^{ab}2^{ac}$ |
| `UniversalProduct` | `∀x. (A × B)` ↝ `(∀x. A) × (∀x. B)` | $Q(ab)>Q(a)Q(b)$ |

The third inequality uses $bc>b+c$. For the fourth, take $m=\max(a,b)$.
Since $ab>m$, the definition gives at least one extra iteration,
so $Q(ab)\ge H(Q(m))>Q(m)^2\ge Q(a)Q(b)$.
The binary inequalities compose for any finite number of factors.
In particular `arrowByCases` uses `domainCases` to distribute the
input into alternatives and splits the resulting sum in one step.

Sorting, reassociation and binder exchange preserve $W$. Removing units,
annihilating a product, simplifying an empty domain or terminal result,
and deleting vacuous binders decrease it. Collecting curried inputs
`A → (B → C)` into `(A × B) → C` decreases it because
$2^{a\,2^{bc}}>2^{abc}$. Moving a universal out of an arrow result
cannot arise in this grammar. Thus rebuilding cannot undo a decrease.

### Yoneda substitution

Exchange adjacent universals to put the selected binder innermost.
Write its redex as `∀x. E`. First suppose `E` contains no universal.
Count one node per variable, constant, binary constructor or binder.
Count an opaque head once and add one application node per argument.
Count a class predicate like an opaque application, including each
argument subtree. Count an equality and its two subtrees and one node
for each guard.
For a universal-free type $U$ of size $s$, induction gives

$$
s+2\le W(U)\le H^s(3).
$$

Leaves weigh three. Each unary operation adds at least one and each
binary operation gives at least $a+b$, including application of an
opaque head to one more argument. For the upper bound, if the child
weights are at most $t$, each operation gives at most $H(t)$.

Set $n=W(E)$. The [two Yoneda rules](#single-step-theory) remove
disjoint inputs from `E`. The positive rule takes each source of a map
to `x`, using `()` for a bare `x`. The negative rule deletes one bare
`x` argument from each selected map. Neither operation enlarges the
selected input. Predicates remain opaque and no selected variable can
occur in them. Joining $k>0$ objects into a sum or product needs
$k-1$ binary nodes, already available in the input product. An empty
family costs one unit node. Thus the family has at most $n$ nodes
and its carrier `C` at most $n+1$, including a possible `μ` or `ν`.

The remainder `B` has at most $n$ nodes. Replacing each bare `x` in
it by `C` gives at most $n(n+1)$ nodes before rebuilding. The carrier
and remainder are universal-free, so

$$
W(B[C/x])\le H^{n(n+1)}(3)<Q(n)=W(\forall x.\,E).
$$

If `E` still contains a universal after passing the adjacent binders,
the grammar and [`contract`](src/core/Functorium/Normal/Step.hs) leave only
a bare sum as a possible Yoneda redex body. Contraction stops at a
guarded universal. A product with several
factors admits no direct Yoneda step. The sum supplies no inputs, so either
permitted direction substitutes a unit of the same weight as `x`.
Removing `∀x` strictly decreases the weight. Reclosing the remaining
binders preserves the decrease, even if a product splits.

Hence each copying step strictly decreases a natural number. This
proves the claim for arbitrary interleavings. A higher-rank input such
as `∀x. (∀z. D z → x) → B x` can put a universal inside a representing
input. The size argument for universal-free substitution gives no
termination guarantee for arbitrary `Normal` values.

## Progress

[Classify each rule](src/core/Functorium/Normal/Rule.hs) by its effect on the
rebuilt form. A `Level` equation already identifies its sides during
factorisation. Each `Contraction` must strictly lower the lexicographic
measure of the whole form. `UniversalProduct` and `SplitProductResult`
can also act on entry, in which case both inputs already name one vertex.

The measure is a Functorium search policy. Start with two natural numbers.

1. Count universal `Type` slots except independent input parameters.
   Look through adjacent universals. A parameter has exactly one dependent
   input, a plain `F x` for that slot `x`. The result may still use `x`.
2. Count occurrences of `Normal`, including empty domains and the
   type arguments of classes and both operands of equalities.

A case split or substitution can copy a subtree. For each path through
`Distributivity`, `SplitProductResult`, `SplitSumDomain`, `UniversalProduct`
and `Yoneda`, add the path length to the second coordinate of its endpoint.
Use the lexicographic maximum, including the empty path. Cache the result
with the immediate candidates so shared descendants are computed once.

Each finite form has finitely many immediate candidates. By
[termination of the copying rules](#termination-of-the-copying-rules),
the copying tree has finite depth bounded by the source weight $W$.
The maximum therefore exists. For a copying edge from `s` to `t`,
prefixing a maximising path from `t` by that edge preserves its first
coordinate and adds one to its second. Thus `measure s > measure t`.

Check `Absorption`, `FoldFixedPoint`, `EmptyDomain` and
`ExposeRepresentingMaps` against the same bound without using them to
compute it. Exposure is one-way.
In the Alt example, the one shared slot becomes two independent inputs.
The first coordinate decreases even though the syntax grows.

These candidates also preserve the catalogue grammar. Absorption and
empty-domain elimination discard syntax. Folding uses an existing
carrier whose body contains no universal. Exposure closes fresh
parameters outside the result after consuming the representing maps.
So `prepare` terminates even for candidates that `outgoing` rejects.
Every admitted edge strictly decreases the lexicographic pair of natural
numbers. Finite branching then gives a finite search from finitely many
catalogue roots.

## Search and matching

`rules` lists judgments for documentation and tests. The reducer applies
deterministic laws while building and rebuilding forms. `oneStep` labels
choices, including Yoneda, exposure, distribution, domain splitting
and absorption.
The label identifies the chosen step even when rebuilding simplifies
the surrounding term.

Preserve a choice until search can explore both orders. In
`x → (a × (b + c))`, splitting the result first separates `a` from the
sum. Keep the arrow as a saturated `AApp (Former Fun)` until search can
choose `SplitProductResult` or `Distributivity`. The same principle delays
`UniversalProduct` for a distributable universal body. Each distribution
step selects one sum factor. A map out of a sum can still split directly
using `domainCases`.

[Reduction order matters](REFERENCES.md#the-yoneda-reduction-of-polymorphic-types).
A case split can change the representing object. Eliminating one binder can
block another. Explore one occurrence at a time, including nested choices.
Ignore self-loops and visit each target once regardless of how it was reached.

`reductionGraph` shares one worklist across all factored roots. Keep
isolated forms, intermediate forms and every rule label. Compute weakly
connected components after the directed search. Every edge witnesses an
isomorphism in the stated model, so a path may traverse it either way.
In the §5.2 fork the two disjoint reducts become connected through their
common source. Adding a new root can therefore join existing components.
The least form in each component serves only as a deterministic local ID.

[`indexSignatures`](src/evidence/Functorium/SignatureIndex.hs) projects each component
onto its original method and cell identities.

| Projection | Result |
| --- | --- |
| `methodMatches` | Each cell receives the set of methods in its component, possibly empty. |
| `cellMerges` | All groups with at least two cells, even without methods. |
| `restatements` | All groups with at least two methods, even without cells. |

At each closed cell, emit a provision for every method in its component,
including a lone method. For example, `decide` and `choose` restate the
same operation, so `Decide` and `Decidable` both provide it. Only the
separate unit lookup can establish who supplies `lose`. A component
with methods alone still has an operation node and declared provisions
in the atlas. It contributes no cube witnesses. Shape roots participate
in the same search and have component positions, but only actual cube
cells enter `methodMatches` and `cellMerges`.

For fixed functors and distributive laws, retain the owner arguments from
GHC while projecting away the declaring predicate. [Shapes](src/Functorium/Shapes.hs)
instantiates both orientations of each candidate with the method’s own
binders and residual constraints. Look up the factorised candidate in
the existing graph and require the method’s component. For example,
`s → f a → a` and `f a → s → a` give the same fixed-reader coordinate.
The splice stores successful coordinates alongside their original
methods. Candidate lookup adds no roots or edges. It cannot merge two
components. A table keeps one coordinate per component.

A restatement concerns signatures. It makes no claim that implementations
agree. Check declared and derived witnesses against the shared graph.
Keep `normalise` for inspecting terminal forms and `matches` for isolated
two-root comparisons. Disconnected components leave isomorphism open.

For exactly two roots, each forward closure is connected through its
own root. Every edge belongs to at least one closure, so the union
connects the roots exactly when the closures intersect. `matches` checks
for equal roots, a direct copying edge or a common immediate copying
target first. [Strict descent](#progress) already establishes admission
for those edges. Next try one deterministic path of sum-domain and
product-result splits on each side. Each step is a copying edge, so
equal endpoints give a witness. Unequal endpoints settle nothing.
Intersect the full forward closures in that case, stopping
at the first witness. A third root can bridge disjoint closures, so
catalogue indexing still requires the shared graph.

## Coverage gaps

[Fiore, Di Cosmo & Balat](REFERENCES.md#remarks-on-isomorphisms-in-typed-lambda-calculi-with-empty-and-sum-types)
supply [independent coverage tests](TESTING.md#test-a-reduction).
Search has no general Wilkie–Gurevič exchange (Lemma 2.5), comparison
of negations (Proposition 2.7) or emptiness decision (Corollary 2.8).
Individual instances can follow from the structural laws.

Exposure only recognises an input factor with empty domain whose head
is a local unary constructor binder with the required directional action.
Named constructors, partially applied heads and heads with several
arguments fall outside this rule, even if mapping evidence exists.
An exposed map cannot be recursive.

Folding requires an explicit layer. Search cannot discover a route
that first needs fresh unfolded syntax absent from all reachable forms.
A candidate outside its rule's progress classification is also excluded.

Search does not compute coherence, standard reduction or characteristic
(CSL §6). The [termination argument](#termination-of-the-copying-rules)
covers the catalogue grammar. It implies neither confluence nor
completeness of signature matching.

### Rank-two arguments in the catalogue

The signature index keeps the complete reified method, including nested
constraints. For graph construction only, `searchRoot` replaces a universally
quantified arrow argument by a rigid constructor keyed by its entire scoped
syntax and applied nominally to the surrounding binders. For example `wander`
retains its `Applicative` quantifier in the declaration and the atlas, while
the search cannot enter that argument or equate it with `roam`. This is a
conservative boundary. Renaming an inner binder can miss a correspondence.
Raw higher-rank inputs to the general search still fail the grammar check.
