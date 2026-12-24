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
term it supplies and a named Haskell witness. Index a method under every
irreducible form and union the hits for every form of a cell. Count each
method once per cell. A method may match multiple cells, even through
different forms, only if all are canonical. A cell is canonical when its
variance’s base class (`Functor` or `Contravariant`) supplies its closed
term. Link each class once, with the base class first. State the laws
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
| `Minimality` | Remove the candidate once. Reject it if another provision of the class or any direct or transitive superclass supplies the exact same closed term. | Both declared and derived provisions count. An overlapping reduction key alone cannot make another cell redundant. |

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

A term applies a head to ordered arguments, quantifies over a body or
forms a least or greatest fixed point.
Binders assign kinds to distinct, nonempty names in each scope. A variable
refers to the nearest enclosing binder of its name or is free if none exists.
Each argument consumes one kind arrow. Partial applications can serve as
constructors. Quantified bodies, fixed-point bodies and complete signatures
must have kind `Type`. A fixed point binds one variable of kind `Type`.

Each kind arrow records its argument's variance. `subsumes available required`
compares mapping capabilities. Phantom supports both directions. Either
direction suffices for invariant mapping when given both maps. Subkinding
requires at least the promised capabilities and result, and reverses the
comparison for inputs so the constructor accepts every required argument.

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
to that slot. A direct representing object therefore lives outside the
eliminated scope before substitution begins.

Following [de Bruijn §§4–6](REFERENCES.md#type-structure-and-binding),
`normaliseIn` resolves bound heads by position before sorting. Free heads
keep their names. `rename`, `weaken`, `strengthenAt` and `substitute` share
the capture-avoiding traversal `walk`. At a binder, `liftAction` preserves
the new local variable and weakens outer replacements. An applied head
must remain a slot. A bare variable can be replaced by an entire term.
Exchange and absorption can inspect adjacent universal binders together.
An existential keeps one witness shared across its entire body. Neither
an existential nor a fixed point can enter a universal binder group.

#### Binder translations

Keep `∃`, `μ` and `ν` explicit in reduction keys. Search may reduce inside
their bodies. Only a universal binder is a candidate for Yoneda elimination.
The separate `churchEncode` traversal translates binders on request and
retains native sums, products and units. It uses the same scope machinery
as substitution. In the existential encoding the result variable is fresh
and sits immediately outside the witness.

| Binder | Translation | Basis |
| --- | --- | --- |
| `∃x. A` | `∀r. (∀x. A → r) → r` | [§2, Definition 2.1](https://arxiv.org/pdf/1907.03481#page=5) |
| `μx. A` | `∀x. (A → x) → x` | [Fig. 13a](https://arxiv.org/pdf/1907.03481#page=21) |
| `νx. A` | `∀r. (∀x. x → (x → A) → r) → r` | Fig. 13a, equivalently `∃x. (x, x → A)` |

The fixed-point interpretations assume a positive family with an initial
algebra or final coalgebra respectively. `kindOf` checks kinds alone. When
mapping through a fixed point, `respects` checks the recursive slot for
covariance alongside the required action on the enclosing variables.
The recursive slot starts positive even in a negative context.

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

Use [Pistone & Tranchini](REFERENCES.md#the-yoneda-reduction-of-polymorphic-types)
as the baseline. Their Definition 1 specifies isomorphisms. Definition 14
specifies a directed reduction on polynomial trees. Functorium implements
a [subset](#coverage-gaps) directly on factored signatures. A published
equation can justify a transformation even when the paper's directed
procedure would never take that step.

The [rule vocabulary](src/Functorium/Normal/Rule.hs) follows the extended
version's numbering. The Yoneda cases specialise Fig. 3. The structural
laws follow Fig. 4, then two laws from Bruce, Di Cosmo & Longo. Document
any further step by giving its derivation and the assumptions it uses.
Overlapping laws can explain the same result. Neither presentation order
nor `Ord` gives a step priority.

Structural laws and absorption assume total, extensional equality. Congruence
under opaque heads requires transport of isomorphisms. The Yoneda family and
exposure additionally require parametricity and lawful mapping. The recursive
case uses the initial algebra of the positive family.

In `∀x. (a → x) → B x`, the remainder `B x` includes every input left
after collecting the representing maps. Following [§2, Notation 2.1](https://arxiv.org/pdf/1907.03481#page=4),
`maps` reverses polarity in arrow inputs. For constructor arguments it
also composes the declared variances. An invariant or unknown
argument cannot justify dependence on `x` in one direction alone.
Only binders of kind `Type` can be eliminated this way.

| Rule | What the implementation recognises | Basis |
| --- | --- | --- |
| `Yoneda Covariant` | Remove maps `aᵢ → x` and substitute the sum of the sources in covariant `B x`. | §2, Eq. (1), Fig. 3 |
| `Yoneda Contravariant` | Remove maps `x → aᵢ` and substitute the product of the targets in contravariant `B x`. | §2, Eq. (2), Fig. 3 |
| `LeastFixedPoint` | For inputs `Dᵢ x → x`, substitute `μx. Σᵢ Dᵢ x` in a covariant remainder that uses `x`. | §2, Eq. (3), Fig. 3 |
| `EmptyFamily v` | With no representing maps, the same substitution uses the unit of `representingTensor v`. The empty sum is `Void`, the empty product `()`. | Fig. 3 at zero inputs, Eqs. (1)–(2) with the unit laws of Fig. 4b |

[Figure 3 and Definition 2.1](https://arxiv.org/pdf/1907.03481#page=5)
give two generalised Yoneda schemas. Eqs. (1)–(4) are their single-map
instances without local quantifiers. The two rows below are the schemas.
The last two columns show what replaces `x` in the remainder `B(x)`.

| Required variance of `B` | Family of inputs | Combined type `A(x)` | `x` absent from `A` | `x` occurs in `A` |
| --- | --- | --- | --- | --- |
| Covariant | `∀zᵢ. Dᵢ(x,zᵢ) → x` | `Σᵢ ∃zᵢ. Dᵢ(x,zᵢ)` | `A`, Eq. (1) | `μx. A(x)`, Eq. (3) |
| Contravariant | `∀zᵢ. x → Dᵢ(x,zᵢ)` | `Πᵢ ∀zᵢ. Dᵢ(x,zᵢ)` | `A`, Eq. (2) | `νx. A(x)`, Eq. (4) |

Each `zᵢ` stands for the parameters local to that input. Curried fields
form a product in the source. Both rows require `A` to be positive in
`x`. The direction determines how to combine inputs even for an empty
family. Only a recursive family needs a fixed-point binder. The same
direction then determines whether to take the least or greatest fixed point.

`Yoneda` and `EmptyFamily` handle non-recursive families. A covariant
source can already contain an explicit existential. A contravariant
target can retain its local universals when `removeInput` removes `x`.
`LeastFixedPoint` handles recursive covariant families with bare recursive
fields and a remainder that uses `x`.

For example, eliminating `x` before splitting `(x × (a + b)) → x` gives
`μx. x × (a + b)`. Splitting first gives `μx. (x × a) + (x × b)`.
The two families remain distinct in the current representation because
distributivity acts only in arrow domains.

Two labels may explain one result. For example, `∀x. x → b` reaches
`b` by `Yoneda Covariant` with source `()` and by `EmptyFamily Contravariant`
with remainder `x → b`. Keep both explanations in `oneStep`.

#### Structural theory

[Structure](src/Functorium/Normal/Structure.hs) builds a sorted product of
arrows with atomic results on entry and after substitution. The table
follows [Figure 4](https://arxiv.org/pdf/1907.03481#page=6). Each row
names the law separately from the helpers that implement it.

| Law | Operation and boundary | Basis |
| --- | --- | --- |
| `ArgumentExchange` | Collect arrow inputs in a sorted product. | Fig. 4a, row 1 |
| `QuantifierExchange` | Exchange adjacent universal binders with their kinds. | Fig. 4a, row 2 |
| `VacuousQuantification`, `QuantifierMovement` | Drop unused slots. Weaken inputs before moving them under a result binder. | Fig. 4a, row 3, §4.1, Lemma 4.1 |
| `TensorUnit Product`, `TerminalDomain` | Remove `()` as a product factor or arrow domain. | Fig. 4b, row 1 |
| `Associativity Product`, `Commutativity Product` | Flatten and sort factors. | Fig. 4b, row 2 |
| `Currying`, `UniversalProduct` | Flatten curried inputs. Quantify each product factor independently. | Fig. 4b, row 3 |
| `TensorUnit Sum`, `ProductAnnihilation`, `EmptyDomain` | Drop `Void` summands, collapse products containing `Void` and reduce `Void → a` to `()`. | Fig. 4b, row 4 |
| `Associativity Sum`, `Commutativity Sum` | Flatten and sort summands with multiplicity. | Fig. 4b, row 5 |
| `Distributivity`, `SplitSumDomain` | Distribute products over sums within an input. Split a map out of a sum into a product of maps. | Fig. 4b, row 6 |
| `SplitProductResult`, `TerminalResult` | Split a map into a product into its components. A map to `()` is unique. | [Bruce, Di Cosmo & Longo, Theorem 2.6](REFERENCES.md#provable-isomorphisms-of-types), axioms 4 and 6 |

#### Derived rules

These steps combine existing isomorphisms. Their names describe the
combinations used by Functorium.

**`Absorption`** removes a map determined by a map into `Void`. Curry
the extra inputs, apply `SplitProductResult` backwards and use
`ProductAnnihilation` (Fig. 4b, rows 3–4 and Bruce, Di Cosmo & Longo,
Theorem 2.6, axiom 4).

```text
(u → Void) × ((u × v) → a)
  ≅ (u → Void) × (u → (v → a))
  ≅ u → (Void × (v → a))
  ≅ u → Void
```

Compare inputs under aligned universal binders. Taking the second map to
be another `u → Void` also explains why that factor can be deduplicated.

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
cell by currying. Consume the fresh maps in the same step, skip mere
renamings and retain direct alternatives.

#### Search and matching

`factorise` applies deterministic structural laws and absorption.
`domainCases` performs distributivity only when splitting an input.
Only alternative steps get labels in `oneStep` — Yoneda contractions,
`Structural EmptyDomain`, `Structural SplitSumDomain` and
`Derived (ExposeRepresentingMaps v)`. Rebuilding a surrounding term can
apply several deterministic laws without changing the step's label.

[Reduction order matters](REFERENCES.md#the-yoneda-reduction-of-polymorphic-types).
A case split can change the representing object. Eliminating one binder can
block another. Explore one occurrence at a time, including nested choices.
Ignore self-loops and visit each target once regardless of how it was reached.

The key is the set of reachable irreducible forms. Two types match when
their sets intersect. This relation need not be transitive. Disjoint sets
leave isomorphism open.

#### Coverage gaps

Search enumerates every branch admitted by `oneStep`. These rules from
the extended paper remain unported in whole or in part.

| Source | Rule | Missing coverage |
| --- | --- | --- |
| [Fig. 3, upper schema](https://arxiv.org/pdf/1907.03481#page=5) | Covariant family elimination | Existentially close each source over its local parameters before taking the sum. Allow general positive recursion under μ. Currently a recursive field must be exactly `x`. |
| Fig. 3, lower schema | Contravariant family elimination | Eliminate recursive families by taking ν of the product of universally closed targets. This includes Eq. (4). |
| [Fig. 4b, row 6](https://arxiv.org/pdf/1907.03481#page=6) | Product distributivity over sums | Apply `a × (b + c) ≅ (a × b) + (a × c)` outside arrow domains. |
| Fig. 4c, row 1 | Vacuous fixed-point elimination | `μx. A ≅ A ≅ νx. A` when `x` is absent from `A`. |
| Fig. 4c, row 2 | Least and greatest fixed-point unfolding | `μx. A(x) ≅ A(μx. A(x))` and `νx. A(x) ≅ A(νx. A(x))`. |

The [polynomial-tree procedure](REFERENCES.md#the-yoneda-reduction-of-polymorphic-types)
is a separate coverage gap. Functorium does not construct the trees (§4),
test modularity and eliminability or implement the four tree rewrites
(§5.1, Fig. 6a–d). The tests reproduce Example 5.2 on factored types.
Search explores alternatives without computing coherence, standard reduction
or characteristic (§§5.2–5.3). Proposition 5.4 establishes termination for
the paper's directed tree rules. It gives no termination guarantee for
additional steps or unrestricted unfolding.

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

[`Dual`](src/Functorium/Dual.hs) names an involution, `dual . dual = id`.
Choose the coordinate before dualising a value with several axes.
Maps that preserve the action satisfy `f (dual x) = dual (f x)`.

The [two mapping directions](src/Functorium/Variance.hs) exchange under
arrow reversal. Their embedding into [term variance](src/Functorium/Term.hs)
preserves this exchange. Invariant and phantom are fixed because they
offer neither action or both. Quantifiers exchange universal with
existential. Fixed points exchange least with greatest.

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
