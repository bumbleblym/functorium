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

## Parametricity

### [Types, Abstraction and Parametric Polymorphism](https://people.mpi-sws.org/~dreyer/ats/papers/reynolds.pdf)

John C. Reynolds (1983)

Section 8, rule R5, relates two polymorphic values by testing their
instances at every pair of types and every relation between them.

### [Theorems for free!](https://doi.org/10.1145/99370.99404)

Philip Wadler (1989)

Section 1 derives a naturality equation from the type of a list
transformation. For a parametric `r :: forall a. [a] -> [a]` and a total
`h`, mapping before or after `r` gives the same result.

## Type isomorphisms

### [Using types as search keys in function libraries](https://doi.org/10.1017/S095679680000006X)

Mikael Rittri (1991)

Section 4.1 shows how to give `(a, b) → c` and `a → b → c` the same search
key.

### [Provable isomorphisms of types](https://doi.org/10.1017/S0960129500001444)

Kim B. Bruce, Roberto Di Cosmo & Giuseppe Longo (1992)

Section 2 gives inverse maps for currying, splitting a pair of results and
removing the unit type.

### [Isomorphisms of Types: from λ-calculus to information retrieval and language design](https://doi.org/10.1007/978-1-4612-2572-0)

Roberto Di Cosmo (1995)

Chapter 5 studies isomorphisms of polymorphic types. Pairing with `()` and
projecting back work for every `a`, so `∀a. (a, ()) → a` and `∀a. a → a` are
isomorphic.

### [The Yoneda Reduction of Polymorphic Types](https://doi.org/10.4230/LIPIcs.CSL.2021.35)

Paolo Pistone & Luca Tranchini (2021)

Equations (1) and (2) on p. 35:4 eliminate a quantifier using variance.
For covariant `F`, `∀x. (a → x) → F x` reduces to `F a`. For contravariant
`F`, reverse the arrow inside the parentheses.

In the [extended version](https://arxiv.org/pdf/1907.03481#page=13),
§5.2 shows how eliminating either of two variables can block the other.
Coherence ensures standard reductions eliminate all quantifiers. It does
not select a unique result. Lemma 7.2 gives uniqueness for convergent
uniform reductions with the same skeleton. See §6 and Appendix A for
the naturality assumptions behind the isomorphisms.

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
