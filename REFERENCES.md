# References

These works inform how Functorium represents, compares and checks
signatures. The explorer cites the sources for each class, construction
and law where it appears.

## Type structure and binding

### [A formulation of the simple theory of types](https://doi.org/10.2307/2266170)

Alonzo Church (1940)

On pp. 56–57, Church writes `(αβ)` for `β → α`. Either side of the arrow can
itself be a function type.

### [The system F of variable types, fifteen years later](https://doi.org/10.1016/0304-3975(86)90044-7)

Jean-Yves Girard (1986)

Definition 3.1 introduces universal types in System F. The polymorphic
identity function has type `∀a. a → a`.

### [Towards a theory of type structure](https://doi.org/10.1007/3-540-06859-7_148)

John C. Reynolds (1974)

On p. 410, Reynolds applies the polymorphic identity to a function type. The
resulting identity takes a function and returns it unchanged.

### [The Lambda Calculus: Its Syntax and Semantics](https://shop.elsevier.com/books/the-lambda-calculus/barendregt/978-0-444-87508-2)

H. P. Barendregt (1984)

Definition 2.1.11 explains α-conversion. In `∀a. a → b`, renaming `a` to `b`
would capture the free `b`.

### [Lambda calculus notation with nameless dummies](https://lawrencecpaulson.github.io/papers/deBruijn-nameless-dummies.pdf)

N. G. de Bruijn (1972)

Sections 4–5 replace a bound name by the distance to its binder. Section 6
defines substitution under a binder. [Our representation](REDUCTION.md#scope-depth)
counts from zero and preserves the names of free variables.

## Totality and parametricity

### [Fast and Loose Reasoning is Morally Correct](https://www.cs.ox.ac.uk/jeremy.gibbons/publications/fast%2Bloose.pdf)

Nils Anders Danielsson, John Hughes, Patrik Jansson & Jeremy Gibbons (2006)

In §7, equation (46) transfers an equality in the total language to a
partial equivalence relation in the partial language. Section 8 constructs
a bicartesian closed category using equivalence classes of total maps.
This gives a model for our product, sum and arrow laws. Applying those
laws to a particular Haskell program still requires a totality argument.

### [Types, Abstraction and Parametric Polymorphism](https://people.mpi-sws.org/~dreyer/ats/papers/reynolds.pdf)

John C. Reynolds (1983)

Section 8, rule R5, relates two polymorphic values by testing their
instances at every pair of types and every relation between them.

### [Theorems for free!](https://doi.org/10.1145/99370.99404)

Philip Wadler (1989)

Section 1 derives a naturality equation from the type of a list
transformation. For a parametric `r :: forall a. [a] -> [a]` and a total
`h`, mapping before or after `r` gives the same result.
Section 3.4 explains how a class constraint restricts the relations
that a polymorphic function must respect. This motivates checking which
evidence a [derived provision](ARCHITECTURE.md#derived-provisions) uses.

### [Free Theorems in the Presence of seq](https://janis-voigtlaender.eu/JV04.html)

Patricia Johann & Janis Voigtländer (2004)

Sections 5–7 show how `seq` breaks unrestricted free theorems. Restricting
the instantiating functions to strict, total maps alone does not repair
the argument. The authors derive inequalities using an asymmetric relation.
Recovering an equality requires checking the conditions in both directions.

For the [reducer's assumptions](REDUCTION.md#assumptions),
consider two inhabitants of `forall x. (Bool -> x) -> x`. Both `\k -> k True`
and `\k -> seq (k False) (k True)` return `True` at `id`. Only the second
forces `k False` when that branch diverges. The [executable example](test/Reduction.hs)
marks the limit of identification by evaluation at `id`.

## Type isomorphisms

### [Using types as search keys in function libraries](https://doi.org/10.1017/S095679680000006X)

Mikael Rittri (1991)

Section 4.1 shows how to give `(a, b) → c` and `a → b → c` the same search
key.

### [Provable isomorphisms of types](https://doi.org/10.1017/S0960129500001444)

Kim B. Bruce, Roberto Di Cosmo & Giuseppe Longo (June 1992)

The [proof of Theorem 2.6](https://www.di.ens.fr/users/longo/files/Provable_isomorphisms_of_types.pdf#page=6)
gives inverse maps for product commutativity (1), product associativity
(2), currying (3), splitting product results (4), the product unit (5),
terminal results (6) and terminal domains (7). The [structural laws](REDUCTION.md#structural-theory)
use this numbering. Pistone & Tranchini also list axioms 1–3, 5 and 7
in CSL Figure 10 (extended Figure 4b).

### [Isomorphisms of Types: from λ-calculus to information retrieval and language design](https://doi.org/10.1007/978-1-4612-2572-0)

Roberto Di Cosmo (1995)

Chapter 5 studies isomorphisms of polymorphic types. Pairing with `()` and
projecting back work for every `a`, so `∀a. (a, ()) → a` and `∀a. a → a` are
isomorphic.

### [Remarks on isomorphisms in typed lambda calculi with empty and sum types](https://doi.org/10.1016/j.apal.2005.09.001)

Marcelo Fiore, Roberto Di Cosmo & Vincent Balat (2006)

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
to arbitrary types. [Finite models](test/Finite.hs) track coverage of
these results independently of the active reduction rules.

### [The Yoneda Reduction of Polymorphic Types](https://doi.org/10.4230/LIPIcs.CSL.2021.35)

Paolo Pistone & Luca Tranchini (2021)

[CSL 2021](https://drops.dagstuhl.de/storage/00lipics/lipics-vol183-csl2021/LIPIcs.CSL.2021.35/LIPIcs.CSL.2021.35.pdf)
is the baseline for the [directed reduction](REDUCTION.md#single-step-theory).
References marked CSL use the published numbering. Other equation and figure
numbers follow the [extended version](https://arxiv.org/pdf/1907.03481v3).

| Subject | CSL 2021 | Extended version |
| --- | --- | --- |
| Repeated inputs and the six-inhabitant example | [§1, Figs. 1–2](https://drops.dagstuhl.de/storage/00lipics/lipics-vol183-csl2021/LIPIcs.CSL.2021.35/LIPIcs.CSL.2021.35.pdf#page=2) | [§1.1, Figs. 1–2](https://arxiv.org/pdf/1907.03481#page=3) |
| Yoneda schemas, Eqs. (1)–(4) and existential encoding | §2, Definition 1 | [§2, Definition 2.1, Fig. 3](https://arxiv.org/pdf/1907.03481#page=5) |
| Structural isomorphisms for arrows and quantifiers, products and sums, fixed points | Appendix A, Figs. 9–11 | [Fig. 4a–c](https://arxiv.org/pdf/1907.03481#page=6) |
| Arrow and universal normal form, polynomial trees | §4, Definitions 5–7 | [§§4.1–4.2, Lemma 4.1, Definitions 4.1–4.3](https://arxiv.org/pdf/1907.03481#page=9) |
| Modular occurrences and eliminability | §5, Definitions 9–10 | [§5.1, Definitions 5.1–5.2](https://arxiv.org/pdf/1907.03481#page=11) |
| Four tree rewrites and the three-step example | Proposition 13, Definition 14, Example 15, Figs. 4–6 | [Proposition 5.2, Definition 5.3, Example 5.2, Figs. 6–8](https://arxiv.org/pdf/1907.03481#page=12) |
| Termination, coherence and standard reduction | §6, Proposition 17, Definitions 18, 20, 22, Theorem 23 | [§5.2, Proposition 5.4, Definitions 5.4–5.6, Theorem 5.6](https://arxiv.org/pdf/1907.03481#page=13) |
| Alternating paths and characteristic | §6, Definitions 25–26 | [§5.3, Definitions 5.7–5.8](https://arxiv.org/pdf/1907.03481#page=16) |
| Naturality and justification of the schemas | Appendix B, Definition 37 | [§6, Definition 6.2](https://arxiv.org/pdf/1907.03481#page=19) and [Appendix A](https://arxiv.org/pdf/1907.03481#page=32) |

The extended version gives the [fixed-point encodings in Fig. 13a](https://arxiv.org/pdf/1907.03481#page=21).
[Lemma 7.2](https://arxiv.org/pdf/1907.03481#page=22) gives uniqueness
for convergent uniform reductions with the same skeleton.

## Kinds and variance

### [A system of constructor classes: overloading and implicit higher-order polymorphism](https://doi.org/10.1017/S0956796800001210)

Mark P. Jones (1995)

On pp. 6–7, Jones explains why `f` in `Functor f` has kind `* → *` and `f a`
has kind `*`.

### [Polarized Higher-Order Subtyping](https://martinsteffen.github.io/assets/download/theses/diss/diss.pdf#page=60)

Martin Steffen ([1998](https://martinsteffen.github.io/publications/), PhD thesis)

- [§4.4, pp. 51–53](https://martinsteffen.github.io/assets/download/theses/diss/diss.pdf#page=59) orders the four polarities and gives K-Refl and K-Sub.
- [§5.3, Table 5.1, p. 63](https://martinsteffen.github.io/assets/download/theses/diss/diss.pdf#page=71) gives negation on polarities.
- [§5.3, Table 5.2, p. 64](https://martinsteffen.github.io/assets/download/theses/diss/diss.pdf#page=72) gives the operator × used for `after`. [Lemma 5.22, p. 72](https://martinsteffen.github.io/assets/download/theses/diss/diss.pdf#page=80) establishes associativity and commutativity of × and ∨.
- [§5.4, Lemmas 5.10 and 5.12, p. 68](https://martinsteffen.github.io/assets/download/theses/diss/diss.pdf#page=76) relate comparable kinds to their erased shape and give the lattice for each shape.
- [§5.4, Definition 5.16, pp. 69–70](https://martinsteffen.github.io/assets/download/theses/diss/diss.pdf#page=78) gives algorithmic kinding. See K-TVar, K-Arrow-E-A, K-Arrow and K-All for [the fragment used here](ARCHITECTURE.md#kinds-and-variance).

### [Polarized Subtyping for Sized Types](https://doi.org/10.1007/11753728_39)

Andreas Abel (2006)

On p. 381, Abel shows why covariance is safe for a read-only list and unsafe
for an array that also allows writes.

### [Roles](https://downloads.haskell.org/ghc/9.10.3/docs/users_guide/exts/roles.html)

GHC User’s Guide (9.10.3)

The role of a parameter constrains the equality needed to lift a
coercion. Type family arguments are nominal. Functorium uses this
information to guard transport and derives the direction of a mapping
separately from occurrences in fields.

## Qualified signatures

### [How to make ad-hoc polymorphism less ad hoc](https://users.csc.calpoly.edu/~akeen/courses/csc530/references/wadler.pdf)

Philip Wadler & Stephen Blott (1989)

Section 3 illustrates how an overloaded operation can take an explicit
dictionary in the translation. Figure 5 keeps the class predicate in the
source type. This distinction matters to reduction. Turning `Monoid m`
in `foldMap` into an ordinary input would let the arrow rules manipulate
the evidence as part of the operation.

### [Qualified Types: Theory and Practice](https://www.cs.ox.ac.uk/files/3432/PRG106.pdf)

Mark P. Jones (1992), Oxford technical report PRG-106

Sections 2.2 and 3.1–3.2 separate the predicates qualifying a type from
the relation that entails them. Chapter 5 studies evidence for predicates.
A variable occurring only in a predicate is still in scope. Functorium
renames the context with the body and compares contexts up to ordering.
It preserves repeated predicates and performs no entailment.

### [Type classes: an exploration of the design space](https://www.haskell.org/haskell-symposium/1997/hw1997.pdf#page=5)

Simon Peyton Jones, Mark Jones & Erik Meijer (1997)

Section 2 motivates classes with several parameters and discusses
ambiguity. A predicate retains every argument type in parameter order.
In `RepeatWithIndex i f`, the chosen instance fixes `i`. Treating that
index as a universally selectable method argument would allow a spurious
Yoneda reduction of `irepeat`.

### [Associated Types with Class](https://www.microsoft.com/en-us/research/publication/associated-types-with-class/)

Manuel M. T. Chakravarty, Gabriele Keller, Simon Peyton Jones & Simon Marlow (2005)

Sections 3 and 4 describe associated data types. The class declares a
family and instances supply its data definitions. A class application
alone therefore supplies no particular representation. Keep the family
head and its arguments visible in a signature. The next paper addresses
equations for type functions such as the associated type synonym `Rep`.

### [Type Checking with Open Type Functions](https://www.microsoft.com/en-us/research/wp-content/uploads/2008/01/icfp2008.pdf)

Tom Schrijvers, Simon Peyton Jones, Manuel Chakravarty & Martin Sulzmann (2008)

Section 3 distinguishes equality constraints from proving them under
given equations. Open type functions need not be injective. The
[signature representation](REDUCTION.md#qualified-types) retains both
operands of `Rep f ~ Bool`. It neither infers the argument from a family
result nor treats an isomorphism between two types as nominal equality.

## Checking witnesses

### [Template meta-programming for Haskell](https://doi.org/10.1145/581690.581691)

Tim Sheard & Simon Peyton Jones (2002)

Section 8.1 describes reification. Functorium asks GHC for each witness’s
type to check its class constraint and compare its signature with the
operation or unit.
