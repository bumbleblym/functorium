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
defines substitution under a binder. [Our representation](ARCHITECTURE.md#scope-depth)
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

For the [reducer's assumptions](ARCHITECTURE.md#signature-reduction),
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

Kim B. Bruce, Roberto Di Cosmo & Giuseppe Longo (1992)

The [proof of Theorem 2.6](https://www.di.ens.fr/users/longo/files/Provable_isomorphisms_of_types.pdf#page=5)
gives inverse maps for currying (axiom 3), splitting product results
(4) and removing the terminal object from products and arrows (5–7).

### [Isomorphisms of Types: from λ-calculus to information retrieval and language design](https://doi.org/10.1007/978-1-4612-2572-0)

Roberto Di Cosmo (1995)

Chapter 5 studies isomorphisms of polymorphic types. Pairing with `()` and
projecting back work for every `a`, so `∀a. (a, ()) → a` and `∀a. a → a` are
isomorphic.

### [The Yoneda Reduction of Polymorphic Types](https://doi.org/10.4230/LIPIcs.CSL.2021.35)

Paolo Pistone & Luca Tranchini (2021)

The conference paper gives Eqs. (1)–(4) on pp. 35:4–35:5. The
[reducer](ARCHITECTURE.md#single-step-theory) and its tests use the
section, equation and figure numbers of the extended version (arXiv v3).

- [§2, p. 5](https://arxiv.org/pdf/1907.03481#page=5). Eqs. (1)–(2)
  eliminate a quantifier using a representable or corepresentable input.
  Eqs. (3)–(4) use least and greatest fixed points of a positive type.
  Definition 2.1 and Fig. 3 combine families of inputs and introduce a
  fixed point only when the eliminated variable occurs in the family.
  Definition 2.1 also gives the [existential encoding](ARCHITECTURE.md#binder-translations).
- [Fig. 4, p. 6](https://arxiv.org/pdf/1907.03481#page=6). Parts a–c
  group the structural isomorphisms for arrows and quantifiers, products
  and sums, and fixed points. [§4.1, Lemma 4.1](https://arxiv.org/pdf/1907.03481#page=9)
  describes the normal form for the arrow and universal fragment.
- [§5.1, Figs. 6–8](https://arxiv.org/pdf/1907.03481#page=12).
  Proposition 5.2 and Definition 5.3 describe reduction on polynomial
  trees. Example 5.2 supplies the three-step example in the tests.
- [§5.2, pp. 13–15](https://arxiv.org/pdf/1907.03481#page=13).
  Eliminating either of two variables can block the other. Theorem 5.6
  relates coherence to convergence under standard reduction.
  [Lemma 7.2](https://arxiv.org/pdf/1907.03481#page=22) gives uniqueness
  for convergent uniform reductions with the same skeleton.
- [§6, Definition 6.2](https://arxiv.org/pdf/1907.03481#page=19) and
  [Appendix A](https://arxiv.org/pdf/1907.03481#page=32) give the
  naturality assumptions and justification of the schemas.
  [Fig. 13a](https://arxiv.org/pdf/1907.03481#page=21) gives the
  polymorphic encodings of both fixed points.

## Kinds and variance

### [A system of constructor classes: overloading and implicit higher-order polymorphism](https://doi.org/10.1017/S0956796800001210)

Mark P. Jones (1995)

On pp. 6–7, Jones explains why `f` in `Functor f` has kind `* → *` and `f a`
has kind `*`.

### [Polarized Higher-Order Subtyping](https://martinsteffen.github.io/assets/download/theses/diss/diss.pdf#page=80)

Martin Steffen (1998)

Fix the shape of a kind and vary the polarities on its arrows. Lemma 5.12
shows that the resulting kinds form a lattice.

### [Polarized Subtyping for Sized Types](https://doi.org/10.1007/11753728_39)

Andreas Abel (2006)

On p. 381, Abel shows why covariance is safe for a read-only list and unsafe
for an array that also allows writes.

## Checking witnesses

### [Template meta-programming for Haskell](https://doi.org/10.1145/581690.581691)

Tim Sheard & Simon Peyton Jones (2002)

Section 8.1 describes reification. Functorium asks GHC for each witness’s
type to check its class constraint and compare its signature with the
operation or unit.
