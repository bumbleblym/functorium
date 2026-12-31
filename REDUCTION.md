# Signature reduction

Why do `foldr` and `toList` belong to one operation? Under the assumptions
below, each signature can be transformed into the other by reversible
maps. Reduction looks for a path of such maps. It compares types.
Agreement of particular implementations is a question for
[Reviewing the law book](LAW.md).

A match is conditional on the model. Failure to find one leaves the
question open. The proof here establishes termination for a restricted
grammar. It makes no claim of completeness or of formal verification of
the implementation.

[Assumptions](#assumptions) ·
[Scope depth](#scope-depth) ·
[Qualified types](#qualified-types) ·
[Binder translations](#binder-translations) ·
[Single step theory](#single-step-theory) ·
[Structural theory](#structural-theory) ·
[Functorium rules](#functorium-rules) ·
[Termination of the copying rules](#termination-of-the-copying-rules) ·
[Progress](#progress) ·
[Search and matching](#search-and-matching) ·
[Coverage gaps](#coverage-gaps)

## Assumptions

In [Signature reduction](#signature-reduction) · Next [Scope depth](#scope-depth)

The reducer checks shapes, scope and variance. Its conclusions depend
on additional promises about the interpretation of those types.

| Assumption | What the reducer relies on |
| --- | --- |
| Total, extensional equality | Functions agree when their results agree on total inputs. Observations of partial values lie outside the comparison. |
| Parametricity | Polymorphic families satisfy the naturality equations used by Yoneda. A signature alone cannot establish this for arbitrary Haskell with `seq`. |
| Lawful mapping | Declared covariant and contravariant actions preserve identities and composition in their respective directions. A phantom parameter admits both directions independently of its argument. |
| Transport through opaque applications | Assume that an opaque head transports isomorphisms in arguments whose roles allow it. A nominal position retains its syntax. An unknown head has no guaranteed one-way map or distributive law. |

See [Totality and parametricity](REFERENCES.md#totality-and-parametricity)
for the scope of these assumptions. A match supplies no evidence that a
particular instance obeys its laws.

## Scope depth

In [Signature reduction](#signature-reduction) · Previous [Assumptions](#assumptions) · Next [Qualified types](#qualified-types)

A bound occurrence refers to a position in scope, counting from zero at
the nearest binder. In `∀f a. f a`, `a` is at position zero and `f` at
one. See [Bound occurrences](REFERENCES.md#bound-occurrences). Every
local reference must fit the enclosing depth. Free names remain distinct
even at depth zero. Kind correctness is a separate obligation.

A substitution crossing a binder must preserve the new local variable
and shift outer references to avoid capture. A bare variable can stand
for a whole type. An applied bound head must still refer to a binder.
A binder can be removed as unused exactly when all references survive
at the shallower depth. A family still depending on that variable needs
a fresh binder if it becomes a fixed point.

Adjacent binders of the same quantifier can exchange places with their
kinds. A change of quantifier or a fixed point ends the group. Only
universals admit instantiation in absorption or movement out of an arrow
result. A single existential witness stays shared by all product factors.

## Qualified types

In [Signature reduction](#signature-reduction) · Previous [Scope depth](#scope-depth) · Next [Binder translations](#binder-translations)

A predicate qualifies an operation. Treating it as an ordinary input
would allow reduction to rearrange the evidence. See
[Qualified signatures](REFERENCES.md#qualified-signatures).

```haskell
forall t m a. (Foldable t, Monoid m) => (a -> m) -> t a -> m
```

For this type of `foldMap`, the method key already identifies `Foldable`.
Removing just that declaring predicate leaves `Monoid m` in force. An instance index of
kind `Type` stays fixed by class and parameter. The caller cannot choose
it afresh.

Bind a group’s residual context over only the variables it mentions.
The remaining binders sit inside the guard. A vacuous context slot has
kind `Type`. Renaming and substitution cover the predicates as well as
the body. Compare predicates up to ordering, preserving multiplicity
and argument order. Nominal syntax matters. Exchanging product factors
in the body cannot turn `C (a,b)` into `C (b,a)` or `(a,b) ~ c` into
`(b,a) ~ c`.

In `∀t g a b. Applicative g ⇒ (a → g b) → t a → g (t b)` only `g`
occurs in the predicate. Eliminating `a` leaves `t (g b) → g (t b)`
under the same assumption. Thus `traverse` meets `sequenceA` while the
`Monad` constraint keeps `mapM` and `sequence` in a separate component.

Reduction may act inside the guarded body. It cannot eliminate or split
the guarded binder, select a Yoneda variable across the guard or rewrite
a predicate operand. Predicate occurrences have no assumed mapping
action. Neither superclass entailment, instance search nor type-family
evaluation discharges a residual predicate.

## Binder translations

In [Signature reduction](#signature-reduction) · Previous [Qualified types](#qualified-types) · Next [Single step theory](#single-step-theory)

An explicit existential or recursive fixed point admits reduction in its
body. A vacuous binder drops out even if only a later step erases its
last occurrence. Only a universal admits Yoneda elimination.

For unqualified types the following encodings justify the binder laws.
Use one fresh result variable outside the whole group of witnesses.
Definition 2.1 and Figure 13a refer to the extended edition of
[The Yoneda reduction of polymorphic types](REFERENCES.md#the-yoneda-reduction-of-polymorphic-types).

| Binder | Translation | Basis |
| --- | --- | --- |
| `∃x₁…xₙ. A` | `∀r. (∀x₁…xₙ. A → r) → r` | Definition 2.1 |
| `μx. A` | `∀x. (A → x) → x` | Fig. 13a |
| `νx. A` | `∀r. (∀x. x → (x → A) → r) → r` | Fig. 13a, equivalently `∃x. (x, x → A)` |

The consumer binds the witnesses universally. Exchange and removal of
unused witnesses follow from the corresponding universal laws. After
the last witness disappears, Eq. (1) gives `∀r. (A → r) → r ≅ A`.

For a positive family, assume an initial algebra or final coalgebra as
appropriate. The recursive slot must remain covariant even when the
enclosing context reverses an outer variable’s polarity. For either
`C = μx. A` or `C = νx. A`, Figure 4c gives `A[C/x] ≅ C`. The choice
of carrier still matters.

A folding step needs an explicit carrier in scope and one exact positive
layer, including multiplicities. Extra summands, product factors and
curried inputs outside the layer survive. A local witness cannot escape
its binder. Orienting the step towards the carrier lets a path witness
unfolding in reverse without generating infinitely many layers.

## Single step theory

In [Signature reduction](#signature-reduction) · Previous [Binder translations](#binder-translations) · Next [Structural theory](#structural-theory)

The directed Yoneda step follows CSL Definition 14 and Figure 5 in
[The Yoneda reduction of polymorphic types](REFERENCES.md#the-yoneda-reduction-of-polymorphic-types).
Here CSL numbering refers to the published edition. Equation numbers and
other figure numbers refer to the extended edition.

Choose a universal variable `x` of kind `Type` and consider its inputs
and result relative to the binder. Each arrow input reverses polarity,
so the same two local cases cover both outer polarities. Collect the
representing inputs. Each `zᵢ` below binds variables local to one input.
Close each member separately. Substitute the carrier for `x` in the
remainder `B`, including any uncollected inputs.

| Required action of `B` | Inputs | Family `A(x)` | Constant carrier | Recursive carrier |
| --- | --- | --- | --- | --- |
| Covariant | `∀zᵢ. Dᵢ(x,zᵢ) → x` | `Σᵢ ∃zᵢ. Dᵢ(x,zᵢ)` | `A`, Eq. (1) | `μx. A(x)`, Eq. (3) |
| Contravariant | `∀zᵢ. x → Dᵢ(x,zᵢ)` | `Πᵢ ∀zᵢ. Dᵢ(x,zᵢ)` | `A`, Eq. (2) | `νx. A(x)`, Eq. (4) |

Each family member must be positive in `x`. Apply the occurrence test
separately to each input subtree (CSL Definitions 5, 9–10 and Proposition
13). The binder’s own head supplies no map. In the covariant case a bare
`x` has source `()`. Retain every copy, so `∀x. x → x → x` reduces to
`() + ()`. In the contravariant case remove one bare `x` argument per
matching input. Two inputs `x → a` give two factors. In `x → x → a`
removing either argument leaves a negative occurrence, excluding that
direction. An empty sum gives `Void` and an empty product gives `()`.
Both directions can take `∀x. x → b` to `b`.

Compose the actions along every path to each tracked variable and
require the indicated direction at every occurrence. See
[Kinds and variance](REFERENCES.md#kinds-and-variance). An unknown head
guarantees only invariance. A phantom argument admits both directions,
but a fixed point within it still needs a positive recursive slot.

A nominal argument must be independent of tracked variables even under
a phantom path. It admits no internal step. An isomorphism of `f` and
`g` cannot justify replacing `Rep f` with `Rep g`. A mixed occurrence
in `Endo a` can still transport an isomorphism using both directions.
See [Roles](REFERENCES.md#roles).

[Folding and unfolding lists](#folding-and-unfolding-lists)

### Folding and unfolding lists

In [Single step theory](#single-step-theory)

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
alone does not supply one. Lazy Haskell lists can represent both behaviours.

## Structural theory

In [Signature reduction](#signature-reduction) · Previous [Single step theory](#single-step-theory) · Next [Functorium rules](#functorium-rules)

Product factors and summands keep their multiplicities under exchange.
All the equations here give reversible maps under [Assumptions](#assumptions). The axiom
numbers below follow [Provable isomorphisms of types](REFERENCES.md#provable-isomorphisms-of-types).
The figure numbers follow [The Yoneda reduction of polymorphic types](REFERENCES.md#the-yoneda-reduction-of-polymorphic-types).

Products form a commutative monoid with unit `1` (axioms 1, 2 and 5).
Currying identifies `(A × B) → C` with `A → B → C` (axiom 3).
A map to a product is a product of maps (axiom 4). A map to `1` is
unique and a map from `1` amounts to a value of its result type
(axioms 6 and 7).

Sums form a commutative monoid with unit `0`. A product with `0`
is empty and a map out of `0` is unique. Products distribute over
sums, and a map out of a sum is a product of maps (Fig. 4b, rows 4–6).
These equations hold inside larger types wherever transport permits.

Exchange of arrow inputs follows from currying. Adjacent universal
binders commute and unused binders disappear. A universal on an arrow
result can move outside the arrow when its variable is fresh for the
domain. Each factor of a universally quantified product can quantify
independently (Figs. 4a–b and Lemma 4.1). See
[Binder translations](#binder-translations) for existentials and fixed
points.

## Functorium rules

In [Signature reduction](#signature-reduction) · Previous [Structural theory](#structural-theory) · Next [Termination of the copying rules](#termination-of-the-copying-rules)

Two further steps compose the preceding isomorphisms.

**Absorption** removes a map determined by a map into `Void`. Curry the
extra inputs, combine a pair of maps into a map to a product and use
annihilation (axioms 3–4 and Fig. 4b, row 4).

```text
(u → Void) × ((u × v) → a)
  ≅ (u → Void) × (u → (v → a))
  ≅ u → (Void × (v → a))
  ≅ u → Void
```

Require one explicit map into `Void` among the remaining factors.
Its inputs must occur in the candidate’s domain with at least
the same multiplicities. Align universal slots of matching kinds and
keep existential witnesses opaque. The extra input `v` can be `()`,
so a repeated map into `Void` also contracts. The pair `u → b` and
`b → Void` cannot stand in for an explicit `u → Void`.

**Exposure** introduces a fresh `p` for each dependent input `F t`.
For a fixed result `R`, first use Yoneda in reverse. Then eliminate the
original variable using the whole family of maps, including any already
present.

| Action of `F` | Replace `F t → R` by | First step | Second step |
| --- | --- | --- | --- |
| Covariant | `∀p. (p → t) → F p → R` | Eq. (2) backwards | Fig. 3, upper schema |
| Contravariant | `∀p. (t → p) → F p → R` | Eq. (1) backwards | Fig. 3, lower schema |

For example, exposing both inputs of `∀x. F x → F x → F x` gives
`∀a b. F a → F b → F (a + b)` for covariant `F`. This relates `(<|>)`
to the Alt cell. Exposing the function input of `(<*>)` gives the Apply
cell by currying. Neither signature provides the required maps directly.

A phantom head supports either direction independently. Exposure needs
nonrecursive representing objects. The new maps must disappear in the
same step. A mere renaming supplies no new edge.

## Termination of the copying rules

In [Signature reduction](#signature-reduction) · Previous [Functorium rules](#functorium-rules) · Next [Progress](#progress)

**Claim.** On catalogue signatures, every sequence of Yoneda substitutions,
distributions and splits is finite, in any order and in any context.
Each step includes rebuilding the surrounding form. These steps can copy
subtrees, so a direct count of binders or nodes will not suffice.

CSL Proposition 17 and extended Proposition 5.4 of
[The Yoneda reduction of polymorphic types](REFERENCES.md#the-yoneda-reduction-of-polymorphic-types)
treat directed Yoneda reduction on polynomial trees. Interleaving it with
structural steps requires a common decreasing weight. The proof below
uses no bound from that proposition.

[Catalogue signatures](#catalogue-signatures) ·
[A weight on the source type](#a-weight-on-the-source-type) ·
[Distribution and splitting](#distribution-and-splitting) ·
[Yoneda substitution](#yoneda-substitution)

### Catalogue signatures

In [Termination of the copying rules](#termination-of-the-copying-rules) · Next [A weight on the source type](#a-weight-on-the-source-type)

A single outer block of universals can split across a product. The
invariant needed here is weaker. **Every path from the root to a universal
passes only through universals, products and sums.** With `M` ranging
over types containing no universal, the grammar is

```text
T ::= M | T × T | T + T | ∀x. [P] T
P ::= a finite list of predicates C M₁ … Mₖ or equalities M ~ M
```

The empty context recovers the unqualified rule. Existential contexts
in `M` obey the same restriction on predicates. Both sides of every
arrow, every application argument, existential body, fixed-point body
and predicate operand must belong to `M`.

This boundary applies to every search root before any simplification,
even in a comparison of identical types. For example, `(∀a. a) → b`
lies outside the grammar at the arrow input. Such a failure identifies
the source and boundary. A valid search can instead finish without a
match. The grammar restricts entire searches. An individual rewrite
can still be checked outside it.

Every representing input lies under an arrow and contains
no universal. Building the carrier from those inputs and substituting it
therefore preserves the grammar. Distribution and universal splitting
stay within the outer grammar. Both arrow splits take place inside `M`.

The same observations apply during rebuilding. For example, the positive
empty family replaces `x` by `Void` in

```text
∀a x. (a × a × a) + (a × x)
  ↝ ∀a. a × a × a
  ≅ (∀a. a) × (∀a. a) × (∀a. a)
```

Rebuilding can perform the split immediately. Counting quantifiers
would give two before the step and three afterwards.

### A weight on the source type

In [Termination of the copying rules](#termination-of-the-copying-rules) · Previous [Catalogue signatures](#catalogue-signatures) · Next [Distribution and splitting](#distribution-and-splitting)

Read flattened sums and products as binary trees in any order.
Apply the arrow formula even when a split is deferred. Write $a=W(A)$, $b=W(B)$ and $c=W(C)$.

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
substitution. It depends only on the source. Its existence suffices
for the proof. All weights are at least three and every constructor is
strictly increasing in each argument, so a local decrease survives
in every surrounding context.

### Distribution and splitting

In [Termination of the copying rules](#termination-of-the-copying-rules) · Previous [A weight on the source type](#a-weight-on-the-source-type) · Next [Yoneda substitution](#yoneda-substitution)

Orient the equations from [Structural theory](#structural-theory) in
the direction of strict decrease.

| Rule | Source ↝ target | Strict decrease |
| --- | --- | --- |
| Distribution | `A × (B + C)` ↝ `(A × B) + (A × C)` | $a(b+c+1)>ab+ac+1$ |
| Sum domain | `(A + B) → C` ↝ `(A → C) × (B → C)` | $2^{(a+b+1)c}>2^{ac}2^{bc}$ |
| Product result | `A → (B × C)` ↝ `(A → B) × (A → C)` | $2^{abc}>2^{ab}2^{ac}$ |
| Universal product | `∀x. (A × B)` ↝ `(∀x. A) × (∀x. B)` | $Q(ab)>Q(a)Q(b)$ |

The third inequality uses $bc>b+c$. For the fourth, take $m=\max(a,b)$.
Since $ab>m$, the definition gives at least one extra iteration,
so $Q(ab)\ge H(Q(m))>Q(m)^2\ge Q(a)Q(b)$.
The binary inequalities compose for any finite number of factors.

Sorting, reassociation and binder exchange preserve $W$. Removing units,
annihilating a product, simplifying an empty domain or terminal result,
and deleting vacuous binders decrease it. Collecting curried inputs
`A → (B → C)` into `(A × B) → C` decreases it because
$2^{a\,2^{bc}}>2^{abc}$. Moving a universal out of an arrow result
cannot arise in this grammar. Thus rebuilding cannot undo a decrease.

### Yoneda substitution

In [Termination of the copying rules](#termination-of-the-copying-rules) · Previous [Distribution and splitting](#distribution-and-splitting)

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

Set $n=W(E)$. The rules of [Single step theory](#single-step-theory) remove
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
only a bare sum can admit this contraction. A guarded universal blocks
it and a product with several factors admits no direct Yoneda step.
The sum supplies no inputs, so either permitted direction substitutes
a unit of the same weight as `x`. Removing `∀x` strictly decreases the
weight. Reclosing the remaining binders preserves the decrease, even if
a product splits.

Hence each copying step strictly decreases a natural number. This
proves the claim for arbitrary interleavings. A higher-rank input such
as `∀x. (∀z. D z → x) → B x` can put a universal inside a representing
input. The size argument for universal-free substitution gives no termination
guarantee for arbitrary types.

## Progress

In [Signature reduction](#signature-reduction) · Previous [Termination of the copying rules](#termination-of-the-copying-rules) · Next [Search and matching](#search-and-matching)

Some equations identify two forms before search. Every edge between
distinct forms must strictly decrease a lexicographic measure of the
whole form after rebuilding.

The measure is a Functorium search policy. Start with two natural numbers.

1. Count universal `Type` slots except independent input parameters.
   Look through adjacent universals. A parameter has exactly one dependent
   input, a plain `F x` for that slot `x`. The result may still use `x`.
2. Count subforms, including empty domains and the
   type arguments of classes and both operands of equalities.

For every path of copying steps, add its length to the second coordinate
of its endpoint. Take the lexicographic maximum, including the empty path.

Each finite form has finitely many immediate candidates. By
[Termination of the copying rules](#termination-of-the-copying-rules),
the copying tree has finite depth bounded by the source weight $W$.
The maximum therefore exists. For a copying edge from `s` to `t`,
prefixing a maximising path from `t` by that edge preserves its first
coordinate and adds one to its second. Thus `measure s > measure t`.

Other steps must lower the same bound without contributing to its
definition. In the Alt example, exposure turns one shared variable into
two independent parameters. The first coordinate decreases despite the
growth in syntax.

These candidates also preserve the catalogue grammar. Absorption and
empty-domain elimination discard syntax. Folding uses an existing
carrier whose body contains no universal. Exposure closes fresh
parameters outside the result after consuming the representing maps.

Thus even a rejected candidate has a finite measure.
Every admitted edge strictly decreases the lexicographic pair of natural
numbers. Finite branching then gives a finite search from finitely many
catalogue roots.

## Search and matching

In [Signature reduction](#signature-reduction) · Previous [Progress](#progress) · Next [Coverage gaps](#coverage-gaps)

A reduction path witnesses an isomorphism, so matching can traverse
an edge either way. Preserve all labelled alternatives and isolated
forms. Two roots match in a catalogue exactly when they lie in the
same weakly connected component of its directed reduction graph.

Order matters. In `x → (a × (b + c))` splitting the result first separates
`a` from the sum. Distributing first copies `a`. Both routes must remain
available, including in a nested occurrence. A split can change a
representing object and eliminating one variable can block another.

For two roots alone, each forward closure is connected through its own
root. Every edge belongs to at least one closure. Therefore the roots
connect exactly when the closures intersect. Equal endpoints on chosen
paths suffice to establish a match. Unequal endpoints settle nothing.
A third root can bridge previously disjoint closures. Consequently a
component identifier has meaning only within its catalogue.

[Consequences for operations](#consequences-for-operations)

### Consequences for operations

In [Search and matching](#search-and-matching)

A component can join several methods, several cells or both. A method
alone still supplies an operation. A cell alone can remain an open
question. A binary operation does not entail its unit. For instance,
`decide` and `choose` restate the same operation, but a provision of
`lose` needs separate evidence.

Recognise fixed functors and distributive laws at the component level
with the method’s own parameters and residual predicates, allowing both
orientations. Thus `s → f a → a` and `f a → s → a` can share a coordinate.
Looking up a candidate shape must never introduce a path between two
existing components.

## Coverage gaps

In [Signature reduction](#signature-reduction) · Previous [Search and matching](#search-and-matching)

The results in
[Remarks on isomorphisms in typed lambda calculi with empty and sum types](REFERENCES.md#remarks-on-isomorphisms-in-typed-lambda-calculi-with-empty-and-sum-types)
give examples outside this search.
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
Every candidate must satisfy [Progress](#progress).

Search does not compute coherence, standard reduction or characteristic
(CSL §6). [Termination of the copying rules](#termination-of-the-copying-rules)
covers the catalogue grammar. It implies neither confluence nor
completeness of signature matching.

[Rank two arguments in the catalogue](#rank-two-arguments-in-the-catalogue)

### Rank two arguments in the catalogue

In [Coverage gaps](#coverage-gaps)

Retain the full declared method, including nested constraints. For
catalogue search a universally quantified arrow argument is opaque.
Its identity includes the entire scoped syntax, with nominal dependence
on surrounding binders. For example `wander` retains its `Applicative`
quantifier, but search cannot enter that argument or equate it with
`roam`. Even renaming an inner binder can hide a correspondence. Raw
higher-rank inputs to general search still fail the grammar check.
