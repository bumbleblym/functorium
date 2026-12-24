# Functorium architecture

[Run and build](README.md) · [Design rules](DESIGN.md) · [Testing](TESTING.md)

## Data flow and ownership

The [Cabal library](src/Functorium.hs) owns stable identifiers, declarations,
operations, laws and references. [The exporter](catalogue.mjs) produces
four static JSON documents. The browser needs no application server.
Keep layout, camera and interaction state outside this interchange boundary.

Identify each work by a distinctive title-based key and credit all authors
in publication order. Match reading notes and page numbers to the linked
edition. Keep section links with their source. Derive a study’s sources
from its providers, laws and constructions. Keep implementation background
in [References](REFERENCES.md), outside the exported catalogue.

| Document | Source and interpretation |
| --- | --- |
| `catalogue.json` | Version 1 class declarations, packages and presentations. [data.js](web/data.js) indexes the entire catalogue for search and comparison before filtering the graph. |
| `operations.json` | [Operations](src/Functorium/Operations.hs) derives signatures from coordinates. [Term](src/Functorium/Term.hs) defines and renders the syntax. A bare operation encodes structural fields. [Model](src/Functorium/Model.hs) selects the first binary provider as the primary graph link. |
| `guide.json` | [Guide](src/Functorium/Guide.hs) links each operation and unit to all its providers, sources, diagram paths and examples. The build embeds marked definitions from [Constructions](src/Functorium/Constructions.hs) so the displayed code is what Cabal compiles. |
| `comparisons.json` | [Edges](src/Functorium/Edges.hs) enumerates differences. [Interactions](src/Functorium/Interactions.hs) attaches evidence to groups of operations independently of adjacency. |

[Evidence](src/Functorium/Evidence.hs) records a class, the exact closed
term it supplies and a named Haskell witness. Seed one [reduction graph](#search-and-matching)
with every reified method and every operation and unit. A method may
match multiple cells in its component only if all are canonical.
A cell is canonical when its variance’s base class (`Functor` or
`Contravariant`) supplies its closed term. Link each class once, with
the base class first. State the laws
that force coincidence without inferring agreement between implementations.

### Derived provisions

Resolve the witness, its owner and its signature before applying the
[derivation checks](test/evidence/Derivation.hs). A declared method is
evidence in its own right. A local derivation, including a canonical map
from variance, must pass both checks independently.

[Parametricity](REFERENCES.md#totality-and-parametricity) is the basis
for asking what can be constructed uniformly from the declared evidence
(Reynolds §8, Wadler §3.4). Assume total, parametric functions and lawful
class operations. Apply two catalogue criteria to keep choices explicit
and record a provision at the weakest known constraint.

| Check | Admission criterion | Boundary |
| --- | --- | --- |
| `NoChosenValues` | Inspect the declaration GHC compiles. Allow its arguments, methods of the class or its superclasses, and explicitly trusted constructors and polymorphic combinators. | A literal, arbitrary constant or unapproved helper can introduce a choice outside the inputs. A type alone cannot exclude that choice. |
| `Minimality` | Remove the candidate once. Reject it if another provision of the class or any direct or transitive superclass supplies the exact same closed term. | Both declared and derived provisions count. Sharing a component alone cannot make another cell redundant. |

For example, [`liftR2 (,)`](https://hackage.haskell.org/package/adjunctions/docs/Data-Functor-Rep.html#v:liftR2)
reads both inputs at the same position. Reading the second at `not i`
is still parametric in the elements, but requires `Rep f ~ Bool` and
chooses a permutation that `Representable f` does not supply.

The structural check trusts the listed primitives. Minimality is relative
to the recorded provisions and superclass graph. Parametricity alone
proves neither minimality nor coherence with a unit.

### Guide and signatures

The guide keeps `operationClasses` and `unitClasses` separate. Only an
operation provider can be the primary graph link. The mapping class
supplies variance even where neither list contains it. Keep a graph
extension distinct from a class that supplies a unit. Scope compiled
examples to one signature using the canonical operation name or the
unit construction key selected by the guide.

### Kinds and variance

A term applies a head to ordered arguments, quantifies over a body or
forms a least or greatest fixed point. A name is free when no enclosing
binder declares it.

[Polarity](src/Functorium/Variance.hs) chooses one direction, `Positive` or
`Negative`, for an operation or reduction. Each kind arrow records a
`Variance` (`VarianceF Bool`). `index` asks whether a direction is available
and `tabulate` builds both entries from one function. `toVariance` selects
exactly one action. The catalogue keeps the variance names. When
indexing a method, check each direction against the declaring class and
its superclasses. A class that supplies both actions yields `Phantom`.

[Steffen](REFERENCES.md#polarized-higher-order-subtyping) calls the four
values polarities. His order places the stronger guarantee below the weaker
one. `subsumes available required` means `available ≤ required`. Every
required one-way action must be available. An invariant argument supplies
both maps to the constructor, so it requires no one-way action.

| Variance | Steffen §4.4 | Positive action | Negative action |
| --- | --- | --- | --- |
| `Invariant` | ± | No | No |
| `Covariant` | + | Yes | No |
| `Contravariant` | − | No | Yes |
| `Phantom` | ◦ | Yes | Yes |

The two entries vary independently. Enumerate `variances` by traversing
both Boolean choices. Compare, join and meet pointwise. With Steffen’s
order, join (`\/`) retains common actions and meet (`/\`) combines all
available actions. The syntax order used to sort normal forms is separate.

For `F (G x)`, `after f g` composes the declared variances of `F` and `G`
(Steffen §5.3, Table 5.2, ×). A covariant outer constructor preserves the
inner action. A contravariant one reverses it. An invariant one requires
both directions from `G`. A phantom one ignores its argument. Consequently
`Covariant` is the unit and `Phantom` absorbs on either side.

[Kind inference](src/Functorium/Term.hs) trusts binder declarations and
the kinds of built-in formers. It checks their use. Each application
consumes one arrow, so a partial application can itself be a constructor.
A complete signature must have kind `Type`. `inferKind` identifies the
first failing rule and preserves errors from inner judgments. `kindOf`
returns the same result with just the diagnostic.

| Step | Checked premise and result | Basis |
| --- | --- | --- |
| `KRefl` | Equal kinds compare. | §4.4, K-Refl |
| `KSub` | Compare arrow inputs in reverse, results and mapping capabilities forward. | §4.4, K-Sub |
| `DistinctBinders` | Names in one group are distinct. A nested group may shadow outer names. | Functorium’s named scopes |
| `KTVar` | Use the nearest declaration. A free name fails kind inference. | Def. 5.16, K-TVar |
| `KArrowEA` | The head must have an arrow kind. The argument’s inferred kind must be a subkind of its input. Return its result kind. | Def. 5.16, K-Arrow-E-A |
| `KQuant q` | Check the body at `Type` under the group of binders. Return `Type`. | Def. 5.16, K-All for unbounded universals. Functorium extends this check to existentials. |
| `KFix fp` | Bind one recursive variable at `Type` and check the body at `Type`. Return `Type`. | Functorium’s rule for μ and ν. The reducer checks positivity separately. |

`subkind` accepts a comparison when either rule admits it. Equal kinds
satisfy `KRefl`. For different arrow kinds, `KSub` can still admit the
argument. For example, a covariant constructor can fill an invariant
slot. The function former has a negative input and positive result.
Applying it twice implements K-Arrow through the ordinary argument check.

### Signature reduction

[Normal](src/Functorium/Normal.hs) compares signatures in two phases.
`factorise` builds a common representation. `oneStep` returns each
permitted change as a pair of its rule and its immediate result.
Keep the original term for display and for reversing the outer arrow.

Every reduction step has [implementation tests](test/Reduction.hs) for
both admitted and rejected cases. No step has a formal proof of its
implementation. The references justify the mathematical laws under the
stated assumptions. Executable counterexamples illustrate the limits of
those assumptions without verifying them for Haskell programs or instances.

#### Scope depth

The source `Term` retains written binder groups. In a `Normal n`, the
index `n` counts enclosing binders. `AQuant` stores a quantifier and one kind.
`AFix` stores the choice of fixed point. Each binds one slot and accepts
a body at depth `'S n`. For example, `forall f a. f a` introduces
two nested quantifiers. Inside the body, `FZ` names `a` and `FS FZ` names
the applied head `f`. [Finite indices](src/Functorium/Normal/Scope.hs)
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

#### Binder translations

Keep used existential binders and genuinely recursive fixed points explicit
in the graph. Search may reduce inside their bodies. When building
or rebuilding `μx. A` or `νx. A`, use `strengthenAt FZ` to drop an unused
`x` and lower outer references. This also covers a last occurrence erased
by substitution or an inner reduction. Only a universal binder is a
candidate for Yoneda elimination.
The separate `churchEncode` traversal translates binders on request and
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
substitution. [FoldFixedPoint](src/Functorium/Normal/Step.hs) checks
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

#### Assumptions

The reducer checks shapes, scope and variance. Its conclusions depend
on additional promises about the interpretation of those types.

| Assumption | What the reducer relies on |
| --- | --- |
| Total, extensional equality | Functions agree when their results agree on total inputs. Observations of partial values lie outside the comparison. |
| Parametricity | Polymorphic families satisfy the naturality equations used by Yoneda. A signature alone cannot establish this for arbitrary Haskell with `seq`. |
| Lawful mapping | Declared covariant and contravariant actions preserve identities and composition in their respective directions. A phantom parameter admits both directions independently of its argument. |
| Transport through opaque applications | Replacing an argument by an isomorphic type preserves the application up to isomorphism. This grants neither a one-way map for an unknown head nor distribution over sums or products. |

See [Danielsson et al. and Johann & Voigtländer](REFERENCES.md#totality-and-parametricity)
for the scope of these assumptions. A match supplies no evidence that a
particular instance obeys its laws.

#### Single-step theory

Use [Pistone & Tranchini, CSL 2021](REFERENCES.md#the-yoneda-reduction-of-polymorphic-types),
Definition 14 and Figure 5, for the directed Yoneda step. Add a rule only
when a [failing example](TESTING.md#test-a-reduction) requires it. Keep
one [rule vocabulary](src/Functorium/Normal/Rule.hs) and one search.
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
[variance](#kinds-and-variance) of each argument with `after`. An arrow
input contributes `Contravariant`. An unknown head guarantees only
`Invariant`. Each occurrence must supply the binder’s required action
by `subsumes`. This checks the join of all paths without collecting them.
A phantom argument absorbs the path to any outer binder. A fixed point
inside that argument still starts its own path and requires positivity.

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

#### Structural theory

[Structure](src/Functorium/Normal/Structure.hs) builds a sorted product of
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

#### Functorium rules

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

#### Progress

[Classify each rule](src/Functorium/Normal/Rule.hs) by its effect on the
rebuilt form. A `Level` equation already identifies its sides during
factorisation. Each `Contraction` must strictly lower the lexicographic
measure of the whole form. `UniversalProduct` and `SplitProductResult`
can also act on entry, in which case both inputs already name one vertex.

The measure is a Functorium search policy. Start with two natural numbers.

1. Count universal `Type` slots except independent input parameters.
   Look through adjacent universals. A parameter has exactly one dependent
   input, a plain `F x` for that slot `x`. The result may still use `x`.
2. Count occurrences of `Normal`, including empty domains.

A case split or substitution can copy a subtree. For each path through
`Distributivity`, `SplitProductResult`, `SplitSumDomain`, `UniversalProduct`
and `Yoneda`, add the path length to the second coordinate of its endpoint.
Use the lexicographic maximum, including the empty path. Cache the result
with the immediate candidates so shared descendants are computed once.
Computing this measure assumes that the copying fragment terminates.
The measure gives no independent proof of that assumption.

Check `Absorption`, `FoldFixedPoint` and `ExposeRepresentingMaps` against
the same bound without using them to compute it. Exposure is one-way.
In the Alt example, the one shared slot becomes two independent inputs.
The first coordinate decreases even though the syntax grows.

#### Search and matching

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

[`indexSignatures`](src/Functorium/Evidence.hs) projects each component
onto its original method and cell identities.

| Projection | Result |
| --- | --- |
| `methodMatches` | Each cell receives the set of methods in its component, possibly empty. |
| `cellMerges` | All groups with at least two cells, even without methods. |
| `restatements` | All groups with at least two methods, even without cells. |

A restatement concerns signatures. It makes no claim that implementations
agree. Check declared and derived witnesses against the shared graph.
Keep `normalise` for inspecting terminal forms and `matches` for isolated
two-root comparisons. Disconnected components leave isomorphism open.

#### Coverage gaps

[Fiore, Di Cosmo & Balat](REFERENCES.md#remarks-on-isomorphisms-in-typed-lambda-calculi-with-empty-and-sum-types)
supply [independent coverage tests](TESTING.md#test-a-reduction).
Search has no general Wilkie–Gurevič exchange (Lemma 2.5), comparison
of negations (Proposition 2.7) or emptiness decision (Corollary 2.8).
Individual instances can follow from the structural laws.

Folding requires an explicit layer. Search cannot discover a route
that first needs fresh unfolded syntax absent from all reachable forms.
A candidate outside its rule's progress classification is also excluded.

Search does not compute coherence, standard reduction or characteristic
(CSL §6). Proposition 17 establishes termination for the directed tree
rules. It gives no termination guarantee for additional steps.

### Study evidence

The [study renderer](web/study.js) uses the same source string for a
signature and its copy action. Diagram paths express obligations. Proof
sketches, finite tests and counterexamples carry different evidence.
Section and retraction equations are independent at each arity. Reversing
an arrow alone establishes neither. See the Haskell records for the
assumptions, including totality and naturality.

## Shared presentation

[style.css](web/style.css) defines the neutral palette, accent, four type
sizes, safe-area insets, application header and inspector rhythm. The
same tokens are available to the graph, comparisons, catalogue search,
guide and generated licences page. [operations.css](web/operations.css)
owns projection-specific contrast, geometry and responsive sheet rules.
The stage can tint its background within the current theme.

[Markup](web/markup.js) renders source text, syntax spans and copy actions
from the same string. [Icons](web/icons.js) supplies the shared glyphs.
Native disclosures own keyboard behaviour and open state. Preserve the
reader's open sections across subjects, independently of nested examples.

[Sheet gestures](web/sheet.js) handle dragging, keyboard steps and transfer
from scrolling. Each view supplies the stops and decides how settling
affects its inspector. Opening details preserves the diagram camera.

[appearance.js](web/appearance.js) runs synchronously before styles in
both documents. It resolves system appearance, migrates the legacy light
flag and persists explicit overrides only. [app.js](web/app.js) binds
the theme button and owns selection, history, dialogs and page transitions.
The graph inspector and comparison columns use the same section definitions.
Use the catalogue kind to choose headings, including when a class and a
presentation appear side by side. A focused search field exposes
its active result with `aria-activedescendant`.

## Hierarchy graph

| Concern | Owner | Invariant |
| --- | --- | --- |
| Identity | Haskell `ConceptId` | A presentation has its own stable ID even when it shares a position with a class. |
| Page membership | `pages` and `locate` in [model.js](web/model.js) | A page contains all declared prerequisites of its slots. Shared prerequisites can appear on several pages. |
| Selection | `readRoute`, `writeRoute` and `choose` | The selected ID drives details. A separate flag controls focus. |
| Presentation | `slotOf` and the presentation map passed to `project` | Equivalence records resolve a form to a class slot. Selecting a form adds a ≃ badge and updates the inspector while preserving the class name. |
| Hierarchy | `ecosystem` | A directed edge records an explicit declaration and its original constraint, including quantified constraints. |
| Visibility | `project` | Package exclusions come from the class occupying the slot. A form retains its own bibliographic source. |
| Highlighting | `prerequisites` | Traverse all incoming hierarchy edges. Keep every edge even when two paths share a parent. |
| Coordinates | `layoutFor` in [graph.js](web/graph.js) | Only page and viewport class determine the coordinates. |
| Viewport | [app.js](web/app.js) | Frame the selected branch on entry to a dense graph. Fit shows the whole plane. Revealing an offscreen target pans only as far as needed. |

[model.js](web/model.js) keeps conceptual links separate from the declared
superclass traversal. A presentation can share a class slot without
participating in a GHC constraint. New packages supply provenance and
declarations through the catalogue. Only new concepts require checking
page membership, prerequisite closure and placement.

[Functors](src/Functorium/Functors.hs) contributes unary classes and
their pinned sources to [Catalogue](src/Functorium/Catalogue.hs).
Include declared prerequisites from supporting packages, such as
`indexed-traversable`. A construction via a wrapper belongs among
analogies. It does not add a superclass to the declaration.

`conceptName` keeps colliding names distinct in JSON keys, references and
routes. For example, `Zip` in `semialign` and `Key.Zip` in `keys` have
different parents. Only the Haddock anchor drops the qualifier.

The [Functor layout](web/branches.js) defines one plane for each aspect
ratio class. Branches are named groups of slots used to frame the camera.
A branch jump preserves selection, filters and history. Fit and branch
framing share the same toolbar clearances. If the initial branch would
be too small to read, frame the selection with a nearby relative when
one fits.

The [renderer](web/graph.js) places siblings by rank and uses separate
portrait layouts where needed. Each label has a fixed height and a width
derived from its monospace identifier. Trim straight lines and the tangent
of each curved endpoint to the label outline. The surrounding hit area
does not affect arrow placement. Draw a connection when both labels fit
inside the viewport. Filters retain slots in the DOM so a focused path
can show excluded prerequisites without relayout. Comparison suspends
the graph and restores the viewport if its dimensions still match.

### Route compatibility

`#page=composition&selected=Unit+%26+join&hide=comonad` selects the
presentation `Unit & join`. Repeat `hide` for additional packages. A URL
with a selection focuses its path unless `focus=0`. Compare adds
`compare=1`, `a` and `b`. Pan, zoom and the theme are local.

The legacy `view` numbers 0 through 5 provide page and default selection
hints. An explicit valid concept wins over a stale hint. Old `mode=standard`
and `mode=fine` links use the unified ecosystem with all packages enabled.
A link to a former Monoidal forms entry opens its class slot directly.

## Duality

[`Dual`](src/Functorium/Dual.hs) records the action of passing to the
opposite category. The type determines that action. Passing to the
opposite twice gives `dual . dual = id`. A type may admit several
involutions. Give each other involution a name that identifies the
choice it makes. For example, `flipAxis chart axis` selects one of
several involutions on `Operation`.

Arrow reversal exchanges polarities and swaps the entries of `VarianceF`.
On variances, `dual v = after Contravariant v`. Reversing either factor
reverses the composite. Reversing both restores it. Invariant and phantom
are fixed. Applying `dual` to both operands preserves `subsumes`.
Quantifiers exchange universal with existential. Fixed points exchange
least with greatest. A kind can describe several argument positions.
Reversing all of their variances would be a separate choice.

Dualise the coordinate of a paired judgment, as in `Yoneda (dual v)` or
`TensorUnit (dual t)`. There is no `Dual Rule` instance. The absence of a
counterpart does not establish self-duality. A pair of laws also implies
nothing about reversing a reduction.

## Operations and identity

An empty hash or `#operations` opens the default operation.
[space.js](web/space.js) keys each vertex by domain then codomain,
orientation before tensor. For example, `#operations=dual-sum.id-product`
selects Decide. The optional `system` and `projection` change the view.
An `edge` joins two sorted keys with `~` and survives chart changes even
when the pair ceases to be adjacent.

For domain tensor C and codomain tensor D, the lax binary arrow is
`F a ⊗D F b → F (a ⊗C b)` and the unit is `ID → F IC`. Codomain Dual
reverses both. For orientation bits d and c, the operational bits are
variance d XOR c and direction c. The inverse takes variance XOR direction
for d and direction for c. Each signature is closed by a universal
quantifier whose binder for `f` carries the coordinate variance. Display
and syntactic reversal use the body, so vertices with different mapping
requirements can share a displayed signature.

The charts index domain tensor, variance or domain orientation, direction
or codomain orientation, then codomain tensor. [`flipAxis`](src/Functorium/Edges.hs)
applies `dual` to the selected coordinate. The browser complements the
corresponding corner bit. X, Y and W flips commute with the chart change.
A Z flip corresponds to flipping both Y and Z in the other chart.
A one-bit difference gives
32 edges per chart among 120 unordered pairs. The charts share 24 edges.
Wire slots sort by axis and corner. Changing charts exchanges the mapping
positions of oplax pairs along opposing quadratic arcs with fixed midpoint.

[coordinates.js](web/coordinates.js) measures unwrapped chart steps u.
The nearest integer selects the chart. The blend (1 − cos πu)/2 drives
the marker exchange. Track travel and gesture distance are independent.
Release velocity supplies the tangent of the [switch spring](web/toggles.js)
without changing the destination. Wheel bursts and compatibility clicks
are coalesced to avoid repeated commits. One shared heading pair changes
rows at zero opacity. Signed chart choices map to compass tips only for
the three spatial axes.

### Camera and projection

[camera.js](web/camera.js) maps signed chart values to the right-handed
world frame (mapping, domain tensor, −direction). Screen Y is negated.
The compass uses the same quaternion and the projection derivative at the
origin. Upright orbit constrains yaw and elevation, using the horizontal
basis to recover yaw at a pole. Free orbit composes screen-axis turns.

At home a level lens keeps the denominator constant along world verticals.
Write a = cos(yaw) + sin(yaw), b = cos(yaw) − sin(yaw), q = p/(2+p)
for the design near-to-far height growth p.
The nearest and furthest edge heights scale with 1/(1 ∓ q). At home the
four projected horizontal positions, in order, are −a/(1+qb/a),
−b/(1−q), b/(1+q), a/(1−qb/a). Bisect yaw until the first interval
is half the width of the last two combined. Solving for top-face height
gives tan(elevation) = ((1+q)/3 + q)/a.

Let s be the sine of elevation, s₀ its value at home, d the physical
camera depth and Y the world height. With t = clamp((|s| − s₀)/(1 − s₀), 0, 1)
and w = 10t³ − 15t⁴ + 6t⁵, the perspective divisor is
1 − k(d − (1 − w)sY). The level lens holds through the home elevation.
The blend has zero slope and curvature at both ends and recovers full
perspective at either pole. Vertical lock constrains orbit only. At k = 0
the projection stays orthographic. Projected winding determines visible
faces. Edge splitting and picking use the same endpoint divisors while
ordering and fading retain physical depth.

### Single-cube eversion

The turn clock in [space.js](web/space.js) counts requested half-turns
independently of selection. At each start it locks the signed normal most
aligned with the view, retaining the previous axis on near ties. A burst
accelerates the clock without skipping crossings.

The displayed cube starts centred at w = 0. Product to Sum advances
from 0 to π and Sum to Product from π to 2π. Rotating the signed face
coordinate s = ±1 through θ
in the s,w plane produces (s cos θ, −s sin θ). With inverse eye distance k, projection
onto w = 0 scales spatial coordinates by 1/(1 + sk sin θ).

Subtract the midpoint of the projected face centres,
−k sin θ cos θ/(1 − k² sin² θ), along the signed axis. The resulting
half-separation is h = cos θ/(1 − k² sin² θ). Its derivative is
−sin θ (1 − k²(1 + cos² θ))/(1 − k² sin² θ)², strictly negative
on (0, π). The faces cross exactly once at π/2 with scales 1/(1 ± k)
for the supported range 0 ≤ k ≤ 1/2. At π the cube occupies the initial footprint with the axial
coordinate reflected. At π the camera-facing face therefore starts at
s = −1. Together with the negative sine on (π, 2π), this gives the
same shrinking near face and expanding far face on both toggles.

Each physical corner follows this rotation continuously. At the crossing
the renderer flips the axial bit and the codomain tensor bit of each
corner's identity. It applies the same permutation to both ends of
every comparison. The identity reflection cancels the geometric
reflection at π, so Apply and SumApply occupy exactly the same canonical
corner. This exchange does not rotate the camera or the compass.

The renderer samples the crossing even between frames. Label opacity
carries a cos² θ factor, so the permutation is invisible. The tint follows
the displayed phase while the route retains the requested destination.
Nested mode fixes Product outside and Sum inside. Layer transfer changes
emphasis without rebuilding corners. A temporary hold previews both
layers without committing either a selection or a comparison.

### Rotation-independent fit

The bounding sphere covers the entire 4D turn. On each of 32 intervals
of |sin θ|, a secant bounds the convex squared transverse radius. Taking
the smallest axial denominator on that interval gives a quadratic upper
bound. The largest maximum covers every turn, including a camera change.

For radius R, camera depth d and lens coefficient k, horizontal depth
is at most (R + d)/2. Reflecting the point across the horizontal plane
gives depth at most R, and averaging the two depths removes the vertical
component. Full depth d obeys the same bound, hence so does every blend.
Maximizing √(R² − d²)/(1 − k(R + d)/2) gives R/√(1 − kR).
Each layer contributes its own radius and measured label bounds to
`viewportRadius`. The tighter fit wins. Nested mode excludes the turn
allowance. The default inner scale uses the unzoomed fit and measured
Sum names, independent of camera pose, selection and active chart.
In short two-column layouts the drawing spans the stage. The fit uses
the nearest points on the toolbar rectangles and the projected reach of
both compass legends toward the centre. Local anchor limits keep names
below each control without reserving that strip across the whole stage.
Boundary anchors use a quadratic shoulder. Compass proportions
and the measured extents across both charts determine a fixed hub.
Resize, type and relevant preference changes invalidate these measurements.

### Visibility, rendering and input

[surfaces.js](web/surfaces.js) enumerates six quadrilaterals per layer.
In view space the plane normal dotted with a face vertex gives the
outward sign relative to the enclosed origin. Applying this sign to
projected winding accounts for the shifted lens and for orientation
reversal during eversion. At a flat crossing use the positive-volume
limit. An edge is hidden exactly when neither incident face faces the
viewer. Nested cubes are classified separately. Translucent surfaces
use a common camera-relative light and paint behind the wires.

[Depth bands](web/surfaces.js) interleave wire segments, dots and native
label buttons without changing tab order. At equal depth they paint in
that order. A crossing at spatial fraction t projects to screen fraction
t d₁ / ((1 − t) d₀ + t d₁), where d₀ and d₁ are the endpoint divisors.
[edges.js](web/edges.js) inverts this mapping to break pointer ties by
depth. Nested wires skip a plane only if conservative bounds exclude
every marker and label on that plane. Reusable SVG paths preserve dash
phase and carry their styles directly for Firefox compatibility.
For incident wires, each painted interval excludes the selected radius
and a small gap. Dash offsets still use distance from the original
endpoint. Picking and pulse propagation use the entire projected edge.

[labels.js](web/labels.js) scores sampled directions against incident rays,
projecting the measured text rectangle onto each ray normal. A regularised
mean blends angular gaps and discounts foreshortened edges. During chart
exchange the offsets blend at the two physical corners. Compass names use
a radial anchor with a regularised denominator near zero length.

Depth z normalised per layer gives ordinary radius r(1 + z/6).
The Visible faces filter takes the union of corners on camera-facing
faces. Those corners span different depths. Both All and Visible faces
apply the same depth fade to ordinary labels, independently of rear edge
classification.
Labels share the outer depth range and interpolate from the configured
rear opacity to full contrast by t(2−t), t = (depth/√3+1)/2. Projected
edge length and transverse camera span suppress aligned rear labels.
A front-to-back pass attenuates residual overlaps using the nearer label's
remaining visibility. Each nearer dot also contributes independently of
its name. Subtract the painted radius from the distance between its centre
and the text rectangle. Weight the fade by depth separation and dot ink.
Compass text yields to visible cube text using the distance between their
rectangles. Both calculations use stage-centred coordinates.
Glyph strokes replay the viewport colour and projected translucent fills
in paint order. Half-plane tests discard unrelated faces. Only boundaries
need a polygon clip. All tests reuse projected geometry and cached metrics.

Dot and label share a keyboard stop. Transparent targets keep picking
independent of visual radius. Overlapping targets use nearest visible
centre, with compass text taking priority over invisible tips.
[Inspection](web/edges.js) owns its endpoint pair until replaced or closed.
Camera movement clears previews. Hidden paths lose pointer targeting
while keyboard comparison remains available.

## Frame and layout boundaries

[operations.js](web/operations.js) advances camera, projection, turn and
light clocks before drawing one frame. Selection reuses the projection,
face classification and depth bands. A light-only frame updates only
pulses and arrivals. [light.js](web/light.js) visits every shortest path
by keeping vertices whose endpoint distances sum to the Hamming distance
and edges between successive levels. A replacement selection cancels the
previous wave. Elapsed time is weighted by the motion preference.

[sheet.js](web/sheet.js) chooses layout from the grid's measured space
inside safe areas. CSS consumes the same compact and stacked flags.
A fixed handle track isolates stage fitting from sheet movement. The
registered `--opening` property on the sheet drives translation and the
interpolation of the native heading and formula.

In the stacked layout the preview meets the bottom of the stage. Each
pixel of opening beyond preview covers one pixel of the stage. Dragging
supplies this distance directly. A snap supplies the endpoints and eased
progress of its native transition, including on reversal. The renderer
compares the moving edge with the lower bounds of projected compass and
operation labels in stage-centred coordinates. Only changes in clearance
opacity write styles. A fully covered name releases its pointer target.
Moving the sheet requires no projection pass or per-frame layout reads.
Side-by-side layouts leave the diagram untouched.

The selector grid supplies the collapsed arrow position and the space
available for a persistent summary on resize. In landscape, subtract the
collapsed handle height from that space to find the opening at which the
sheet meets the selector gutter. Travel past this point drives the corner
radius, shadow and separator contrast for the inspector, comparisons and
all settings stops. While the inspector is inert the handle carries the
formula as its accessible description.
Opening the inspector removes that description so the native text is
exposed exactly once.
Only downward gestures at the scroll boundary transfer to the sheet.
Controls retain their gestures. The compact settings index measures its
own content up to the half-height stop. The drag calculation and the
resting position use this same height. A single group uses the fixed
preview stop. Scroll and resize events update both scroll shadows.
The preview and full editor share native inputs with the desktop editor.
On desktop, settings replace the inspector below the selectors. Both surfaces retain
independent scroll offsets. Compact navigation temporarily borrows the
disclosures and restores their desktop state when it ends.
A direct diagram activation can request opening after the last wave and
turn. A newer selection or camera input cancels that request.

[formula.js](web/formula.js) keeps one selectable Unicode destination
in logical order. The copy action uses the same text. Decorative terms
align with monospace cells around the native right arrow. Tensor steps
rotate by 45° and direction steps advance a half ellipse. Each adds a
smooth response with zero endpoint velocity to the current phase.
Completed steps wrap at eight tensor turns or two exchanges. Changes of
chart or variance alone leave the expression unchanged.

### Appearance and persistence

[Settings](web/settings.js) defines the fields, defaults and portable
format. Geometry reads defaults without loading the editor. The
[editor](web/preferences.js) renders one set of DOM controls in both
desktop disclosures and compact sheets. Projection and effective settings determine which rows apply.
Hide the entire dependent row, including its reset action, without deleting
its override. Viewport changes can affect automatic values and presentation.
When a system preference hides the focused control, move focus to the
first field in the same group before disabling it.

The editor shows fade and vertex diameter. Rendering and version 1 JSON
use opacity and radius. Convert in both directions at the input boundary.
Storage and imports share one reader. Validate the whole record before
applying it. Translate older values at this boundary and discard retired
fields. Only current settings reach the editor, renderer and next export.
Unknown keys and ambiguous records fail.

Local storage at `functorium.view.v1` contains only overrides. An omitted
face fill follows the theme and an omitted inner size follows the viewport.
Explicit adaptive values stay fixed until reset, including those in older
full snapshots. Portable exports include fixed defaults for readers that
require a nonempty settings object. Camera and route state stay outside
the record. Storage failure leaves the current tab usable.

Previews borrow the turn and propagation clocks without writing a route.
Sum temporarily switches the displayed layer. Eversion travels to the
opposite layer and back. A selection trace starts at the opposite corner
of the current layer and ends at the selected operation. Dismissal, navigation or a new selection
restores the committed view. One effective motion policy drives controls,
CSS transitions and animation clocks.

Operations derives the selection accent for controls from the page theme
and for diagram marks from the current canvas brightness. Both use the
same colour preference. The diagram mixes its canvas colours in sRGB from
the displayed Sum fraction. The face tone and optional shading reverse
together. Nested layers use their own tensor. Dense surfaces narrow the
material range independently of alpha to retain contrast.

## Build and verification

[Development reload](dev.mjs) serves loopback only. The exporter checks
source and output digests before rebuilding. [Nix](flake.nix) filters
Cabal inputs and caches the exported data separately from the frontend.
Include Haskell test sources by extension so new modules reach the
packaged build without making it depend on browser fixtures.
For local build commands see the [README](README.md).

[Testing](TESTING.md) covers local commands and regression design.
The Playwright runner owns one browser per engine and isolates groups
in fresh contexts. The coordinate matrix uses a new document per size
and projection to keep URL writes within WebKit's history limit.

[CI](.github/workflows/ci.yml) tests the Linux x64 Pages archive in
parallel browsers before serialised deployment. It checks main again
immediately before publishing. ARM Linux and both macOS builds run
independently. Apple Silicon also checks installed Chrome typography.
The Nix package records the clean source revision in `revision.txt` and
uses `local` for unversioned sources. Check the publish step and the
served revision separately from the overall workflow result.
