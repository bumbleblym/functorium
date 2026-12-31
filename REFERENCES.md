# References

These sources give the definitions, models and bounds used in
[Structure](PHILOSOPHY.md#structure) and [Signature reduction](REDUCTION.md).
[The contract](LAW.md#the-contract) explains how to trace a claim to
its passage. The design sources give precedents for the exploration tools.

[Observation and composition](#observation-and-composition) ·
[Generative effects](#generative-effects) ·
[Recursion and navigation](#recursion-and-navigation) ·
[Type structure and binding](#type-structure-and-binding) ·
[Totality and parametricity](#totality-and-parametricity) ·
[Type isomorphisms](#type-isomorphisms) ·
[Kinds and variance](#kinds-and-variance) ·
[Qualified signatures](#qualified-signatures) ·
[Checking witnesses](#checking-witnesses) ·
[Design sources](#design-sources) ·
[Personal notes](#personal-notes)

## Observation and composition

In [References](#references) · Next [Generative effects](#generative-effects)

These precedents ask what a representation preserves and what we can
learn about a part from the settings in which it appears.

Heinrich Hertz (1899, English translation),
[The Principles of Mechanics Presented in a New Form](https://en.wikisource.org/wiki/Page%3AThe_principles_of_mechanics_presented_in_a_new_form_%28Hertz%2C_1894%29.pdf/35),
introduction, opening page. For Hertz, reasoning from an image of a
physical system should give an image of what follows in that system.

Robert Rosen (2012),
[The Modeling Relation](https://doi.org/10.1007/978-1-4614-1269-4_3),
in the second edition of *Anticipatory Systems*, chapter 3. In Rosen’s
modelling relation, encoding an observation, drawing an inference and
decoding the result should agree with following the natural system itself.

Richard Montague (1970),
[Universal grammar](https://doi.org/10.1111/j.1755-2567.1970.tb00434.x),
§3, p. 378. The meaning assignment is a homomorphism. Interpreting a
compound expression in the disambiguated language gives the same result
as applying the corresponding operation to its parts’ meanings.

Tai-Danae Bradley, John Terilla and Yiannis Vlassopoulos (2021),
[An enriched category theory of language: from syntax to semantics](https://arxiv.org/abs/2106.07890v2),
equation (12). They propose to represent a word’s meaning by the contexts
that contain it, each weighted by the conditional probability of extending
the word to that context.

## Generative effects

In [References](#references) · Previous [Observation and composition](#observation-and-composition) · Next [Recursion and navigation](#recursion-and-navigation)

Brendan Fong and David I. Spivak (2018),
[Seven Sketches in Compositionality: An Invitation to Applied Category Theory](https://arxiv.org/abs/1803.05316v3),
§§1.1.1–1.1.2, especially equation (1.8).

Ask whether two points are connected. One system connects the first point to
a third, the other connects that third point to the second. Each observation
is false, yet observing the join gives true. The inequality
`Φ(A) ∨ Φ(B) ≤ Φ(A ∨ B)` can be strict. This failure to preserve the join
is the generative effect behind the decomposition principle in
[Structure](PHILOSOPHY.md#structure).

## Recursion and navigation

In [References](#references) · Previous [Generative effects](#generative-effects) · Next [Type structure and binding](#type-structure-and-binding)

A hylomorphism describes how to build and consume a tree. A zipper
describes how to keep a place in it.

Erik Meijer, Maarten Fokkinga and Ross Paterson (1991),
[Functional Programming with Bananas, Lenses, Envelopes and Barbed Wire](https://doi.org/10.1007/3540543961_7),
“Splitting Hylomorphisms”. An unfold builds the tree of recursive
calls and a fold combines the results.

Gérard Huet (1997),
[The Zipper](https://doi.org/10.1017/S0956796897002864),
§§2.1–2.2. A location pairs the subtree in focus with the path that
records its surroundings. Moving up reconstructs the parent.

## Type structure and binding

In [References](#references) · Previous [Recursion and navigation](#recursion-and-navigation) · Next [Totality and parametricity](#totality-and-parametricity)

These works distinguish a type’s structure from the names chosen for its
binders. The distinction matters as soon as a substitution crosses a scope.

[Function types](#function-types) ·
[Universal types](#universal-types) ·
[Polymorphic application](#polymorphic-application) ·
[Renaming](#renaming) ·
[Bound occurrences](#bound-occurrences)

### Function types

In [Type structure and binding](#type-structure-and-binding) · Next [Universal types](#universal-types)

Alonzo Church (1940),
[A formulation of the simple theory of types](https://doi.org/10.2307/2266170).

On pp. 56–57, Church writes `(αβ)` for `β → α`. Either side of the arrow can
itself be a function type.

### Universal types

In [Type structure and binding](#type-structure-and-binding) · Previous [Function types](#function-types) · Next [Polymorphic application](#polymorphic-application)

Jean-Yves Girard (1986),
[The system F of variable types, fifteen years later](https://doi.org/10.1016/0304-3975(86)90044-7).

Definition 3.1 introduces universal types in System F. The polymorphic
identity function has type `∀a. a → a`.

### Polymorphic application

In [Type structure and binding](#type-structure-and-binding) · Previous [Universal types](#universal-types) · Next [Renaming](#renaming)

John C. Reynolds (1974),
[Towards a theory of type structure](https://doi.org/10.1007/3-540-06859-7_148).

On p. 410, Reynolds applies the polymorphic identity to a function type. The
resulting identity takes a function and returns it unchanged.

### Renaming

In [Type structure and binding](#type-structure-and-binding) · Previous [Polymorphic application](#polymorphic-application) · Next [Bound occurrences](#bound-occurrences)

H. P. Barendregt (1984),
[The Lambda Calculus: Its Syntax and Semantics](https://shop.elsevier.com/books/the-lambda-calculus/barendregt/978-0-444-87508-2).

Definition 2.1.11 explains α-conversion. In `∀a. a → b`, renaming `a` to `b`
would capture the free `b`.

### Bound occurrences

In [Type structure and binding](#type-structure-and-binding) · Previous [Renaming](#renaming)

N. G. de Bruijn (1972),
[Lambda calculus notation with nameless dummies](https://lawrencecpaulson.github.io/papers/deBruijn-nameless-dummies.pdf).

Sections 4–5 replace a bound name by the distance to its binder. Section 6
defines substitution under a binder. See [Scope depth](REDUCTION.md#scope-depth) for the convention here.

## Totality and parametricity

In [References](#references) · Previous [Type structure and binding](#type-structure-and-binding) · Next [Type isomorphisms](#type-isomorphisms)

These sources describe when an equation transfers to a Haskell program
and how a partial argument can invalidate that transfer.

[Total maps](#total-maps) ·
[Relational parametricity](#relational-parametricity) ·
[Naturality](#naturality) ·
[Strictness](#strictness)

### Total maps

In [Totality and parametricity](#totality-and-parametricity) · Next [Relational parametricity](#relational-parametricity)

Nils Anders Danielsson, John Hughes, Patrik Jansson & Jeremy Gibbons (2006),
[Fast and Loose Reasoning is Morally Correct](https://www.cs.ox.ac.uk/jeremy.gibbons/publications/fast%2Bloose.pdf).

In §7, equation (46) transfers an equality in the total language to a
partial equivalence relation in the partial language. Section 8 constructs
a bicartesian closed category using equivalence classes of total maps.
This gives a model for our product, sum and arrow laws. Applying those
laws to a particular Haskell program still requires a totality argument.

### Relational parametricity

In [Totality and parametricity](#totality-and-parametricity) · Previous [Total maps](#total-maps) · Next [Naturality](#naturality)

John C. Reynolds (1983),
[Types, Abstraction and Parametric Polymorphism](https://people.mpi-sws.org/~dreyer/ats/papers/reynolds.pdf).

Section 8, rule R5, relates two polymorphic values by testing their
instances at every pair of types and every relation between them.

### Naturality

In [Totality and parametricity](#totality-and-parametricity) · Previous [Relational parametricity](#relational-parametricity) · Next [Strictness](#strictness)

Philip Wadler (1989),
[Theorems for free!](https://doi.org/10.1145/99370.99404).

Section 1 derives a naturality equation from the type of a list
transformation. For a parametric `r :: forall a. [a] -> [a]` and a total
`h`, mapping before or after `r` gives the same result.
Section 3.4 explains how a class constraint restricts the relations
that a polymorphic function must respect. This limits which dictionaries a witness may assume.

### Strictness

In [Totality and parametricity](#totality-and-parametricity) · Previous [Naturality](#naturality)

Patricia Johann & Janis Voigtländer (2004),
[Free Theorems in the Presence of seq](https://janis-voigtlaender.eu/JV04.html).

Sections 5–7 show how `seq` breaks unrestricted free theorems. Restricting
the instantiating functions to strict, total maps alone does not repair
the argument. The authors derive inequalities using an asymmetric relation.
Recovering an equality requires checking the conditions in both directions.

For [Assumptions](REDUCTION.md#assumptions), consider two inhabitants
of `forall x. (Bool -> x) -> x`. Both `\k -> k True`
and `\k -> seq (k False) (k True)` return `True` at `id`. Only the second
forces `k False` when that branch diverges. Evaluation at `id` alone loses that distinction.

## Type isomorphisms

In [References](#references) · Previous [Totality and parametricity](#totality-and-parametricity) · Next [Kinds and variance](#kinds-and-variance)

These papers connect library search to reversible maps. The edition
notes identify the exact hypotheses behind each family of maps.

[Search keys](#search-keys) ·
[Provable isomorphisms of types](#provable-isomorphisms-of-types) ·
[Polymorphic isomorphisms](#polymorphic-isomorphisms) ·
[Remarks on isomorphisms in typed lambda calculi with empty and sum types](#remarks-on-isomorphisms-in-typed-lambda-calculi-with-empty-and-sum-types) ·
[The Yoneda reduction of polymorphic types](#the-yoneda-reduction-of-polymorphic-types)

### Search keys

In [Type isomorphisms](#type-isomorphisms) · Next [Provable isomorphisms of types](#provable-isomorphisms-of-types)

Mikael Rittri (1991),
[Using types as search keys in function libraries](https://doi.org/10.1017/S095679680000006X).

Section 4.1 shows how to give `(a, b) → c` and `a → b → c` the same search
key.

### Provable isomorphisms of types

In [Type isomorphisms](#type-isomorphisms) · Previous [Search keys](#search-keys) · Next [Polymorphic isomorphisms](#polymorphic-isomorphisms)

Kim B. Bruce, Roberto Di Cosmo & Giuseppe Longo (June 1992),
[Provable isomorphisms of types](https://doi.org/10.1017/S0960129500001444).

The [proof of Theorem 2.6](https://www.di.ens.fr/users/longo/files/Provable_isomorphisms_of_types.pdf#page=6)
gives inverse maps for product commutativity (1), product associativity
(2), currying (3), splitting product results (4), the product unit (5),
terminal results (6) and terminal domains (7). [Structural theory](REDUCTION.md#structural-theory)
uses this numbering. Pistone & Tranchini also list axioms 1–3, 5 and 7
in CSL Figure 10 (extended Figure 4b).

### Polymorphic isomorphisms

In [Type isomorphisms](#type-isomorphisms) · Previous [Provable isomorphisms of types](#provable-isomorphisms-of-types) · Next [Remarks on isomorphisms in typed lambda calculi with empty and sum types](#remarks-on-isomorphisms-in-typed-lambda-calculi-with-empty-and-sum-types)

Roberto Di Cosmo (1995),
[Isomorphisms of Types: from λ-calculus to information retrieval and language design](https://doi.org/10.1007/978-1-4612-2572-0).

Chapter 5 studies isomorphisms of polymorphic types. Pairing with `()` and
projecting back work for every `a`, so `∀a. (a, ()) → a` and `∀a. a → a` are
isomorphic.

### Remarks on isomorphisms in typed lambda calculi with empty and sum types

In [Type isomorphisms](#type-isomorphisms) · Previous [Polymorphic isomorphisms](#polymorphic-isomorphisms) · Next [The Yoneda reduction of polymorphic types](#the-yoneda-reduction-of-polymorphic-types)

Marcelo Fiore, Roberto Di Cosmo & Vincent Balat (2006),
[Remarks on isomorphisms in typed lambda calculi with empty and sum types](https://doi.org/10.1016/j.apal.2005.09.001).

Use the journal numbering. Section 2 relates E1–E11 and D1–D2 to type
isomorphisms and gives `A × (A → 0) ≅ 0`. Lemma 2.5 gives the
generalised Wilkie–Gurevič exchange behind equations (6) and (8).
In [LICS 2002, Lemma 4.5](https://www.dicosmo.org/Articles/2002-BalatDiCosmoFiore-Lics.pdf#page=7)
the second premise is witnessed by swapping the two factors.
The journal version allows any isomorphism of the exponent products.

Write `A^U` for `U → A`. Given `A × D ≅ C × B` and `U × V ≅ X × Y`,
Lemma 2.5 establishes the following isomorphism.

```text
  (A^U + B^U)^V × (C^X + D^X)^Y
≅ (A^X + B^X)^Y × (C^U + D^U)^V
```

Proposition 2.7 compares negations by the interpretations where their
arguments are empty. Corollary 2.8 characterises isomorphism to zero.
These correspond to Proposition 4.7 and Corollary 4.8 in the
[LICS 2002 version](https://www.dicosmo.org/Articles/2002-BalatDiCosmoFiore-Lics.pdf#page=8).
Section 2.3 also gives counterexamples to extending finite-set equality
to arbitrary types. See [Coverage gaps](REDUCTION.md#coverage-gaps).

### The Yoneda reduction of polymorphic types

In [Type isomorphisms](#type-isomorphisms) · Previous [Remarks on isomorphisms in typed lambda calculi with empty and sum types](#remarks-on-isomorphisms-in-typed-lambda-calculi-with-empty-and-sum-types)

Paolo Pistone & Luca Tranchini (2021),
[The Yoneda Reduction of Polymorphic Types](https://doi.org/10.4230/LIPIcs.CSL.2021.35).

[CSL 2021](https://drops.dagstuhl.de/storage/00lipics/lipics-vol183-csl2021/LIPIcs.CSL.2021.35/LIPIcs.CSL.2021.35.pdf)
is the baseline for [Single step theory](REDUCTION.md#single-step-theory).
References marked CSL use the published numbering. Other equation and figure
numbers follow the [extended version](https://arxiv.org/pdf/1907.03481v3).

| Subject | CSL 2021 | Extended version |
| --- | --- | --- |
| Repeated inputs and the six-inhabitant example | [§1, Figs. 1–2](https://drops.dagstuhl.de/storage/00lipics/lipics-vol183-csl2021/LIPIcs.CSL.2021.35/LIPIcs.CSL.2021.35.pdf#page=2) | [§1.1, Figs. 1–2](https://arxiv.org/pdf/1907.03481v3#page=3) |
| Yoneda schemas, Eqs. (1)–(4) and existential encoding | §2, Definition 1 | [§2, Definition 2.1, Fig. 3](https://arxiv.org/pdf/1907.03481v3#page=5) |
| Structural isomorphisms for arrows and quantifiers, products and sums, fixed points | Appendix A, Figs. 9–11 | [Fig. 4a–c](https://arxiv.org/pdf/1907.03481v3#page=6) |
| Arrow and universal normal form, polynomial trees | §4, Definitions 5–7 | [§§4.1–4.2, Lemma 4.1, Definitions 4.1–4.3](https://arxiv.org/pdf/1907.03481v3#page=9) |
| Modular occurrences and eliminability | §5, Definitions 9–10 | [§5.1, Definitions 5.1–5.2](https://arxiv.org/pdf/1907.03481v3#page=11) |
| Four tree rewrites and the three-step example | Proposition 13, Definition 14, Example 15, Figs. 4–6 | [Proposition 5.2, Definition 5.3, Example 5.2, Figs. 6–8](https://arxiv.org/pdf/1907.03481v3#page=12) |
| Termination, coherence and standard reduction | §6, Proposition 17, Definitions 18, 20, 22, Theorem 23 | [§5.2, Proposition 5.4, Definitions 5.4–5.6, Theorem 5.6](https://arxiv.org/pdf/1907.03481v3#page=13) |
| Alternating paths and characteristic | §6, Definitions 25–26 | [§5.3, Definitions 5.7–5.8](https://arxiv.org/pdf/1907.03481v3#page=16) |
| Naturality and justification of the schemas | Appendix B, Definition 37 | [§6, Definition 6.2](https://arxiv.org/pdf/1907.03481v3#page=19) and [Appendix A](https://arxiv.org/pdf/1907.03481v3#page=32) |

The extended version gives the [fixed-point encodings in Fig. 13a](https://arxiv.org/pdf/1907.03481v3#page=21).
[Lemma 7.2](https://arxiv.org/pdf/1907.03481v3#page=22) gives uniqueness
for convergent uniform reductions with the same skeleton.

## Kinds and variance

In [References](#references) · Previous [Type isomorphisms](#type-isomorphisms) · Next [Qualified signatures](#qualified-signatures)

These sources distinguish the shape of a constructor, the directions in
which it admits maps and the equalities that allow coercion.

[Constructor classes](#constructor-classes) ·
[Polarized Higher Order Subtyping](#polarized-higher-order-subtyping) ·
[Directional actions](#directional-actions) ·
[Roles](#roles)

### Constructor classes

In [Kinds and variance](#kinds-and-variance) · Next [Polarized Higher Order Subtyping](#polarized-higher-order-subtyping)

Mark P. Jones (1995),
[A system of constructor classes: overloading and implicit higher-order polymorphism](https://doi.org/10.1017/S0956796800001210).

On pp. 6–7, Jones explains why `f` in `Functor f` has kind `* → *` and `f a`
has kind `*`.

### Polarized Higher Order Subtyping

In [Kinds and variance](#kinds-and-variance) · Previous [Constructor classes](#constructor-classes) · Next [Directional actions](#directional-actions)

Martin Steffen ([1998](https://martinsteffen.github.io/publications/), PhD thesis),
[Polarized Higher-Order Subtyping](https://martinsteffen.github.io/assets/download/theses/diss/diss.pdf#page=60).

- [§4.4, pp. 51–53](https://martinsteffen.github.io/assets/download/theses/diss/diss.pdf#page=59) orders the four polarities and gives K-Refl and K-Sub.
- [§5.3, Table 5.1, p. 63](https://martinsteffen.github.io/assets/download/theses/diss/diss.pdf#page=71) gives negation on polarities.
- [§5.3, Table 5.2, p. 64](https://martinsteffen.github.io/assets/download/theses/diss/diss.pdf#page=72) gives composition of polarities (×). [Lemma 5.22, p. 72](https://martinsteffen.github.io/assets/download/theses/diss/diss.pdf#page=80) establishes associativity and commutativity of × and ∨.
- [§5.4, Lemmas 5.10 and 5.12, p. 68](https://martinsteffen.github.io/assets/download/theses/diss/diss.pdf#page=76) relate comparable kinds to their erased shape and give the lattice for each shape.
- [§5.4, Definition 5.16, pp. 69–70](https://martinsteffen.github.io/assets/download/theses/diss/diss.pdf#page=78) gives algorithmic kinding. See K-TVar, K-Arrow-E-A, K-Arrow and K-All.

### Directional actions

In [Kinds and variance](#kinds-and-variance) · Previous [Polarized Higher Order Subtyping](#polarized-higher-order-subtyping) · Next [Roles](#roles)

Andreas Abel (2006),
[Polarized Subtyping for Sized Types](https://doi.org/10.1007/11753728_39).

On p. 381, Abel shows why covariance is safe for a read-only list and unsafe
for an array that also allows writes.

### Roles

In [Kinds and variance](#kinds-and-variance) · Previous [Directional actions](#directional-actions)

GHC User’s Guide (9.10.3),
[Roles](https://downloads.haskell.org/ghc/9.10.3/docs/users_guide/exts/roles.html).

The role of a parameter constrains the equality needed to lift a
coercion. Type family arguments are nominal. Roles alone do not establish
the direction of a mapping.

## Qualified signatures

In [References](#references) · Previous [Kinds and variance](#kinds-and-variance) · Next [Checking witnesses](#checking-witnesses)

These papers separate an operation’s type from its assumptions and the
evidence used to discharge them.

[Class dictionaries](#class-dictionaries) ·
[Predicates and entailment](#predicates-and-entailment) ·
[Multiparameter classes](#multiparameter-classes) ·
[Associated data](#associated-data) ·
[Open type functions](#open-type-functions)

### Class dictionaries

In [Qualified signatures](#qualified-signatures) · Next [Predicates and entailment](#predicates-and-entailment)

Philip Wadler & Stephen Blott (1989),
[How to make ad-hoc polymorphism less ad hoc](https://users.csc.calpoly.edu/~akeen/courses/csc530/references/wadler.pdf).

Section 3 illustrates how an overloaded operation can take an explicit
dictionary in the translation. Figure 5 keeps the class predicate in the
source type. This distinction matters to reduction. Turning `Monoid m`
in `foldMap` into an ordinary input would let the arrow rules manipulate
the evidence as part of the operation.

### Predicates and entailment

In [Qualified signatures](#qualified-signatures) · Previous [Class dictionaries](#class-dictionaries) · Next [Multiparameter classes](#multiparameter-classes)

Mark P. Jones (1992), Oxford technical report PRG-106,
[Qualified Types: Theory and Practice](https://www.cs.ox.ac.uk/files/3432/PRG106.pdf).

Sections 2.2 and 3.1–3.2 separate the predicates qualifying a type from
the relation that entails them. Chapter 5 studies evidence for predicates.
A variable occurring only in a predicate is still in scope. See [Qualified types](REDUCTION.md#qualified-types).

### Multiparameter classes

In [Qualified signatures](#qualified-signatures) · Previous [Predicates and entailment](#predicates-and-entailment) · Next [Associated data](#associated-data)

Simon Peyton Jones, Mark Jones & Erik Meijer (1997),
[Type classes: an exploration of the design space](https://www.haskell.org/haskell-symposium/1997/hw1997.pdf#page=5).

Section 2 motivates classes with several parameters and discusses
ambiguity. A predicate retains every argument type in parameter order.
In `RepeatWithIndex i f`, the chosen instance fixes `i`. Treating that
index as a universally selectable method argument would allow a spurious
Yoneda reduction of `irepeat`.

### Associated data

In [Qualified signatures](#qualified-signatures) · Previous [Multiparameter classes](#multiparameter-classes) · Next [Open type functions](#open-type-functions)

Manuel M. T. Chakravarty, Gabriele Keller, Simon Peyton Jones & Simon Marlow (2005),
[Associated Types with Class](https://www.microsoft.com/en-us/research/publication/associated-types-with-class/).

Sections 3 and 4 describe associated data types. The class declares a
family and instances supply its data definitions. A class application
alone therefore supplies no particular representation. For equations
involving associated type synonyms such as `Rep`, see
[Open type functions](#open-type-functions).

### Open type functions

In [Qualified signatures](#qualified-signatures) · Previous [Associated data](#associated-data)

Tom Schrijvers, Simon Peyton Jones, Manuel Chakravarty & Martin Sulzmann (2008),
[Type Checking with Open Type Functions](https://www.microsoft.com/en-us/research/wp-content/uploads/2008/01/icfp2008.pdf).

Section 3 distinguishes equality constraints from proving them under
given equations. Open type functions need not be injective. In particular,
`Rep f ~ Bool` alone does not determine `f`. Isomorphic operands
need not be nominally equal.

## Checking witnesses

In [References](#references) · Previous [Qualified signatures](#qualified-signatures) · Next [Design sources](#design-sources)

Tim Sheard and Simon Peyton Jones (2002),
[Template meta-programming for Haskell](https://doi.org/10.1145/581690.581691).

Section 8.1 describes reification, the basis for comparing a witness’s
declared constraints and type with the operation it purports to supply.

For the report in [comonad issue 45](https://github.com/ekmett/comonad/issues/45),
the reviewed source joins the issue body and
[the relevant comment](https://github.com/ekmett/comonad/issues/45#issuecomment-414116551)
with one LF, preserving their original line endings and encoding the result
as UTF-8. The pin covers those bytes independently of the surrounding page.

## Design sources

In [References](#references) · Previous [Checking witnesses](#checking-witnesses) · Next [Personal notes](#personal-notes)

These precedents inform [Interaction](DESIGN.md#interaction) and
[View rules](DESIGN.md#view-rules).

[Switch feedback](#switch-feedback) ·
[Orientation](#orientation) ·
[Class diagrams](#class-diagrams)

### Switch feedback

In [Design sources](#design-sources) · Next [Orientation](#orientation)

Studio Nine (2026),
[Toggle Switch Design, Built Layer by Layer](https://studionine.agency/insights/the-switch).

The demonstration “Wait for the let-go” separates feedback on contact
from commitment on release. Dragging away cancels the pending change.

### Orientation

In [Design sources](#design-sources) · Previous [Switch feedback](#switch-feedback) · Next [Class diagrams](#class-diagrams)

Blender Manual,
[3D Viewport navigation](https://docs.blender.org/manual/en/latest/editors/3dview/navigate/introduction.html).

The navigation gizmo shows the orientation of the scene and lets a
reader align the view with an axis in the same frame of reference.

### Class diagrams

In [Design sources](#design-sources) · Previous [Orientation](#orientation)

Brent Yorgey,
[The Typeclassopedia](https://caiorss.github.io/Functional-Programming/papers/Typeclassopedia.pdf#page=3).

Figure 1 on p. 19 shows relationships among standard Haskell classes.
Its labelled nodes and branching paths are the precedent for Orion.

## Personal notes

In [References](#references) · Previous [Design sources](#design-sources)

The project’s designer supplied dates from personal notes kept across
devices and notebooks. Each date is an upper bound on when an idea was
proposed. It follows the idea through changes of name. The exact day
of inception may be earlier, and the first commit may be later.
