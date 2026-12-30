# Testing Functorium

## Admission and rejection

Organise tests around **judgments**. Each judgment decides whether a rule
applies to a particular input and what result it permits.

1. **Name the judgment.** Give each judgment a constructor in a closed type, such as
   [`Rule`](src/core/Functorium/Normal/Rule.hs) or [`DerivationCheck`](test/evidence/Derivation.hs).
   Cover the constructors exhaustively so adding one exposes missing examples.
2. **Cite the basis and state the assumptions.** Link to the equation,
   declaration or project rule that justifies the judgment. Distinguish
   assumed properties from premises the implementation can check.
3. **Admit an example.** Satisfy every premise and specify the exact
   result independently of the implementation.
4. **Isolate the rejection.** Change exactly one checked premise, keeping
   the others fixed. Assert that the named judgment rejects it. Repeat for
   each independent premise. An unrelated failure cannot stand in for
   the intended rejection.

Tests exercise the implementation. They provide no formal proof and do
not establish the stated assumptions.

### Involutions and isomorphisms

Use [`universe`](src/core/Functorium/Universe.hs) for a bounded enumeration.
Build composite domains from their coordinates, as in `variances`.
Keep independently specified expectations explicit, including reference
tables, fixed points and pairs.

The [law helpers](test/Laws.hs) take functions directly. Choose the
check that matches the claim.

| Claim | Check |
| --- | --- |
| A composite returns its input | `roundTrip f g` checks `g . f` on the source. The other composite is a separate claim. |
| Two maps are inverses | `checkIsomorphism` checks both composites over independently supplied domains. |
| A map is its own inverse | `involutive f` checks `f . f`. Use `checkOrbits` to check the intended pairs and fixed points too. |
| A map transports an action | `equivariant s t f` checks `f . s = t . f`. Use `id` as the target action for an invariant observation. |

### Dual pairs

Use [`dual`](ARCHITECTURE.md#duality) for the action of the opposite
category. Check its orbits and the equivariance of maps between dualities.
For a cube flip, pass `flipAxis chart axis` to `involutive`. Check its
coordinate differences independently and transport the flip across charts.

When a judgment is indexed by a two-sided type, dualise **both** examples
and run all four cases. Within each side, vary one premise. Across sides,
dualise the input, the premise under test and the expected result together.
Check each side independently so a shared mistake cannot pass by symmetry.
Apply `dual` to the index. Never assign a fixed point to an unpaired rule
just to make the collection of judgments an involution.

For example, [both directions of Yoneda](REDUCTION.md#single-step-theory)
use equations (1) and (2) of [Pistone and Tranchini](REFERENCES.md#the-yoneda-reduction-of-polymorphic-types).
Assume total, parametric functions and a lawful mapping in the declared
direction. Keep `a` independent of `x` and change only the declared variance
of `F` within each row.

| Judgment | Fixed input | Admitted | Rejected |
| --- | --- | --- | --- |
| `Yoneda Positive` | `∀x. (a → x) → F x` | Covariant `F` gives `F a` | Contravariant `F` |
| `Yoneda Negative` | `∀x. (x → a) → F x` | Contravariant `F` gives `F a` | Covariant `F` |

## Choose the evidence

[Design](DESIGN.md) defines the behaviour to protect. [Architecture](ARCHITECTURE.md)
identifies the owner. Put each regression in the smallest check that can
observe the failure, then run the affected integration paths.

| Question | Start with |
| --- | --- |
| Does a declaration, law, constraint or codec agree with its source? | Check the pinned Haddock and add a typed example to [Cabal tests](test/Main.hs). |
| Does a class supply a cube operation or unit? | Run `cabal test evidence`. Compare each cell’s declared witnesses with the [index of reified methods](src/evidence/Functorium/Reification.hs) from every catalogue class, including methods omitted from examples. |
| Are routes, projections, relationships and geometry consistent? | Exercise the pure modules through [Node checks](check.mjs). |
| Can a user complete a journey across views? | Exercise real controls through [Chrome](test/browser.py) and its [page harness](test/browser.html). |
| Do layout, paint, keyboard, touch and motion work across engines? | Add an isolated group or case to [Playwright](test/render.py). |
| Are the executable, exports and development cache consistent? | Run the [launcher](test/serve.py) and [reload](test/dev.py) checks. |

For a superclass edge, compare a declared constraint with a similar
conceptual link. For label visibility, cover and uncover the same target
while holding selection and camera settings fixed.
Identify the subject independently of the effect being tested. For example,
use projected depth to find foreground labels before measuring their
contrast. Reproduce the failure on the previous revision where practical.

Give each claim an independent check at the layer that can disprove it.
Compare guide providers with the compiled witnesses, check exported links
against the catalogue and open the corresponding signature in the browser.
Avoid copying the same list of expected names into every layer.

## Check the atlas

Require exactly one native slot per declared method. Check every pair
and the laws naming both endpoints. Exercise application and lifting
as pairing adapters, and separate choice and alignment. Check the actual
list measurements against independent tables for all four count functions.
Reject incomplete and unmatched tables. Distinguish an instantiated
law from a linked law and an observation. Try a choice law at a different
choice method and exclude a pairing. In the phone and desktop checks,
switch count families, compare `mzip` with `liftF2`, then with `>>=` in
Compare. Check the missing identity dictionary on Crosswalk.

The [core checks](src/core/test/Main.hs) exercise unification independently
of GHC. Reject two equally mistyped sides, a bad third side, an invalid
application, a constructor mismatch, a bad assumption, self-reference
and an infinite type. Keep positive cases for local polymorphism.

Check every seed position against the compiled graph and keep the exact
cube merge fixtures. The [evidence check](test/evidence/Atlas.hs) reifies
each class method, locates its normal form in the compiled graph and
resolves its route from public anchors. Compare all declared and witnessed
edges, including signatures and owner arguments, with the exported JSON.
Reify each compiled derived witness and identify its owner by the class
in its constraint. Match each direct parent and its applied constraint,
including quantified parameters. Keep Bifunctor’s quantified constraint
in the declaration and exclude it from class traversal. Check Category’s
`id` and `(.)` both locally and in Arrow, and builtin notation elsewhere.
Read the arrow arguments of GHC declarations separately to test inferred
coordinates both before and after merging equivalent methods.
Require a distinct node for every component and a provision or a slice
for every node. Check superclass edges and exclude redundant derivations,
including Functor’s product strength. Verify both the shape and component
of every inferred coordinate. Vary binder order, currying, extra
constraints and the owner of the required predicate.

Use [export tests](test/atlas.mjs) to require peek, trace, both covariant
index methods and the exchanges by identity. Reject keyed lists, NonEmpty,
contravariant index and tabulate, and indexed traversals. Require
traverse, mapM, traverse1, crosswalk, collect and collectM to meet their
respective exchange methods. Keep Applicative and Monad distinct.
Resolve namesakes by class and reject ambiguous inherited methods.
When changing core optimisation flags, check the GHC interface cache.
Compile private copies of Law.Syntax and Name together with `ghc --make
-O1 -dynamic-too -fforce-recomp -no-link`. Give the syntax module a
name sorting before Name, then after it. Compare the ABI hash of Name
from `ghc --show-iface` with one and two jobs. On GHC 9.12.4.20261102,
`-O0` alone on the syntax module yielded three different hashes. Keeping
interface pragmas gave one hash and the same Name object as uniform
optimisation. Repeat the full Nix comparison, including documentation.

Check both orders of the builtin and inherited `id` in Arrow. Compare
the method and function uses of `first` and `left`. Require GHC origins
for quoted functions and constructors. Check local definitions against
their actual methods. Reject malformed names, unbound variables, scope
leaks, unused or duplicate binders, recursive or unused definitions,
incorrect constructor arities, functions used as pattern constructors,
unknown references, duplicate identities and singleton conclusions.
Check that the transformation premises resolve to complete law sets,
including Apply for Traversable1. Test both nestings of an associative
operator and unrelated quotes with identical spelling. Traverse each tree independently in
Node, including premises, patterns and nested pairs. Check the ordered
references and inverse tag. [Printer tests](test/Printer.hs) cover
application, both sections, variable capture, mixed and non-associative
fixities, overapplication, lambda patterns and equality chains. In one
conclusion contrast both groupings of the same operator, including
a lambda body. Keep deeper chains, different operators and premises
at ordinary minimal grouping. Reassemble every equation from its spans
and compare the multiset of references to the tree. Check in the
browser that the two spellings of `id` in Arrow identity have distinct
owners.
Exercise quoted subtraction and an unrelated minus of the same spelling.

Follow [LAW.md](LAW.md) to review the sources at the built versions.
Delete an empty method reading, move a class to a different module,
change a version, duplicate a citation and remove a written link.
Create a dangling reference, a self-reference and a cycle through another
source. Remove a transitive module reached through an instance and an
unread target from the register. Repeat with an unused pending pin.
Move a passage to a different line in a fixture, edit the quote, and remove
its quoted equation from the passage. Independently change the stored
rendering and printed term, even by one space. Supply reasons for matching forms, remove
them for differing forms and try a blank explanation. Each mutation
must fail. Check that only whitespace and `≡` versus `=` compare alike.
In particular `==`, `≣`, grouping, qualifiers and variable names remain
distinct. Accept a reviewer’s explanation without interpreting it.
Reject two links to the same law in one passage. Accept separate links
from distinct sites. Keep editorial laws free of quotation links.

Derive module sections and document locations from the tree and compare
the flat projection with it. Exercise cycles through different locations
in a single document, through a module’s See also section and through a
class’s methods. Keep the URL fixed and change the authors or the
location of a published presentation. Both changes must fail.

Check the module headers and named blocks, including `$divisible`.
Delete a whole module derived from the declarations, including one with
empty readings. The combined shell compares exported names with GHCi
using [module-inventory.py](test/module-inventory.py). Keep pending
reviews distinct from reviewed sources with no claims.
Round-trip a changed release with unfamiliar class, presentation, law-set
and package names. Require the publisher to reject it and the decoder to
reject a dangling identity. Mutate each printer role in turn, including
duplicate, unknown and missing tags. Check that a reference at another
instance cannot cover the owner's declaration in either Haskell or Node.
Verify a section with a new anchor and resolve the cited section when
several in one module contain equations. Accept pages with and without an archive.
Reject missing and malformed hashes on pages and papers.
Try incompatible forces, an unread package file with a parent traversal,
a floating repository revision and a reference cycle via a section.
Remove an editorial assertion, blank the support of each observation,
and independently change a documented input, output or its link to the
witness. Include a shorter substring of the correct input. Require
each mutation to fail. Distinguish function and method references even
when the source uses the same spelling. Require generated counterexamples
for both suggestions and requirements, and reject missing trial coverage.
Check the reported violations independently against the typed head keys.
Compare the pair instances of Apply and Applicative in both directions.
Require the Monoid gap only from Apply. Check the Semigroup gaps
independently on pairs and functions. Exercise repeated declarations at
one head and distinguish both reasons for declining a comparison. Change argument positions, repeat
a variable, vary a bare assumption and introduce a quantified constraint.
Reject a nonassociative operation and a monoid as separating models. On
mobile, swap the comparison and open both candidate lists. The confirmed
model stays attached only to its original head and direction.
Check public re-exports, including `Solo`, and distinguish the public
and private `Max`. Keep both in evidence and export only the public one.
Reject internal units or modules anywhere in instance keys, displayed
prerequisites, builtin references and supporting statement identifiers.
Keep a public key while injecting a private prerequisite and require
both the reader and the publisher to reject it. Also change a class's
module in memory without changing its encoded declaration. Publication
must catch the difference on reconstruction.
Compare incremental, clean and reading-only
exports with `bash test/reading.sh` after changes to instance discovery.
Drop an exclusion, change its constructor or promote a private head. All
must fail. For a deliberate dependency update, regenerate the private
register from the new GHC reading with `cabal repl lib:functorium`.
At the prompt run `import Functorium.InstanceAudit` and `writeExclusions`.
Review the diff of `src/evidence/exclusions.jsonl` before accepting it.
Each entry records the class, ordered arguments and names lacking a
public export. Publishing never updates this file.

Check that the typed Foldable term prints the concrete receiver in
`List.foldr`. In the browser open a source by hover and keyboard, follow
the pointer from the term to the link, and dismiss with Escape. Check
the exact passage and versioned line target, including a law with
several sources. Check each kind of pin independently in Node.
Require agreements and failures
for Alt conventions, the IO violation of Alternative agreement and the
two declared Zip results. Delete a case and require decoding to fail.
Relabel an agreement as a proof. Reject prose, a proof of another
equation, a missing link in a chain and a reference to an absent
hypothesis. Check both directions of a chain under congruence. Verify
that a counterexample dominates a check only on its own head. Include
a conjecture with both outcomes. Repeat an interaction link across its
ordinary and round-trip obligations. An old unscoped agreement must
remain a sample. Round-trip a proved presentation with the dictionary
of its corresponding class and reject a different proof or an unknown
head. Remove a passing or failing carrier from a download and relabel a
failure as untested. Each mutation must fail in the Haskell decoder. Give the
browser structurally valid variations of the same data. Require the
published levels to render without inspecting proofs or rechecking trials.

Check a constant predicate on repeated and distinct inputs. Only the
second domain provides a contrast. Reject an authored pair substituted
for the trial, and count comparisons beyond the first difference.

In a private tree change the right side of `Plus_AgreementWithAlternative`
to `method "zero"`. Run `cabal build lib:functorium-laws` and require
the record splice to reject the well-typed equation `zero ≡ zero`.
Restore the reviewed `zero ≡ empty` before continuing.

Iterate on equations with `cabal build lib:functorium-laws`. As a negative
control in a private tree, replace the right side of Functor identity
with `fn QUnit`. For type-error probes change the expected printout
in the private audit too, so the text check can pass first. Require a type error in `_law_Functor_Identity` even on a
warm build. Also substitute `method "id"` for `fnId` inside `arr`.
Expect an error in `_law_Arrow_Identity` because the arrow parameter
is rigid. A fictitious version on the `base` package in the record must fail the library
build. Restore the book and run both suites. Compare every
class with its package version, check that the documented and editorial
keys partition the laws and require notes on corrections. Mutate the
source links, passages, versions, document pins, observations and
correction notes independently. Check coverage against GHC declarations and against
declared provisions in Node. Remove an exception, leave a blank reason,
add a stale exception and replace Category identity by the builtin.
Keep citations and assertion scopes in the semantic hash. Check the actual
structure before projecting a record.

For each direction of Representable’s inverse laws, substitute a
variable for the identically spelled identity reference. Separately
add a condition that leaves the ordered references unchanged. The atlas
must lose its strong pair in each case. Require both Aeson round trips.
Change symbol references and the tree independently. Decoding must
reject a changed formula, an unused symbol or an injected display field.
Check the derived inverse tag, identifiers and spans in Node.

Check disagreement keys in both orders and require an open result on a
different instance.
Distinguish free units from unanswered cells.
Keep the standalone downloads consistent with the atlas. Check every
binary and unit label against its own provider set in Node and Chrome.
Assert the component names for every binary and unit cell. The catalogue
pin includes each operation’s key, name and signature in key order.
Permute the methods and conversions independently. Require choice even
when the unit comes first. Reject a different owner, a different method,
empty documentation and a mix of symbolic and alphabetic operations.

Run `python3 -B test/render.py --group catalogue` for the selection journey.
Trace Apply to pairing and exclude choice while changing cells and
reloading. Follow the list disagreement from the cube through Closed to
Orion, then search for an unsliced method and reload the route.
Check the native chart name, icon hit areas and table heading on
phone and desktop layouts. Exercise focus, the projection buttons,
the pill at intermediate widths and reduced motion in both directions.

## Check declarations against GHC

Build the signature language alone with `cabal build lib:core`. Build the
GHC reading with `cabal build lib:functorium-evidence`. Run
`cabal test catalogue-test evidence` to check the public projections.

The [catalogue checks](test/Signatures.hs) require one row per class,
distinct methods, well-kinded declarations and exactly the direct
superclass edges from the [GHC reading](src/evidence/Functorium/Reify.hs).
Exercise the bound application in `forall a. Functor (p a)`, including
substitution and higher-rank rejection. Kind-check every projected method
in an empty scope.

The splice compares the entire reading against a fresh query in reverse
source order. Keep the queries in the supplied order and sort their
results. Check that the encoded bytes decode to the same reading.
Exercise instances from exposed modules outside the class selection,
including `ListF` and the quantified constraint on `PostT`. Require
the transitive Free applicative and the prerequisite of `Monoid (Dict a)`.

Run `nix develop .#haskell -c sh test/reading.sh` to compare the normal
Cabal export byte for byte with a fresh full build in a private tree.
Touch Reading and change only a comment so Cabal cannot skip the splice
on a content hash hit. Require exactly one recompiled module, one splice
report and a third identical export. Check for instances leaking from core
and test a foreign installed unit separately in the head and context.
The Linux launcher check independently compares the Nix package against
the combined shell’s exports. The ARM job also rebuilds the library
and documentation with Nix’s byte comparison.

Compare the exported instance count of each class with its reading.
Check a concrete index, a shared context variable, several descriptions
on the same instance and an unmatched description. For a different
package set, inspect `packages` in the export before diagnosing a changed
prerequisite path. In particular, check both semialign hierarchies and
the indexed filtering superclass introduced by witherable 0.5.

Use `NonEmpty`, `Predicate` and `Endo` for positive, negative and mixed
field paths. Check both directions for a phantom parameter and preserve
nominal arguments through every phase of reduction. The
[compile-time checks](test/evidence/ConstructorWitnesses.hs) require exactly one matching
instance from the class reading for each available abstract direction.
Visible types such as `Maybe` obtain their actions from fields.
Use independent positive fixtures for `IO` and `Maybe`. Reject a missing,
duplicate or extra direction, an incorrect class or head, a conditional
instance, an instance for a visible constructor, a wrong kind and a wrong
source. Check the specific reason for each rejection.

## Test a kind judgment

Use the [named steps and their assumptions](ARCHITECTURE.md#kinds-and-variance).
[Kind examples](test/Kinds.hs) exercise `KRefl` and `KSub` separately.
For `KSub`, vary the input, result and mapping action independently.
For each `KindRule`, pair an inferred kind with a rejection that identifies
both the rule and the exact diagnostic. An unbound argument fails `KTVar`
even inside an application. A bound argument of the wrong kind fails
`KArrowEA`. Run both quantifiers and both fixed points. Check predicate-only
occurrences under `KClass` and a kind mismatch between equality operands
under `KEqual`.

Check the complete variance order and Steffen’s multiplication table
against independent rows. Use all triples to test associativity and the
defining bounds of join and meet. Test the opposite category by reversing
one factor at a time. Check [duality](test/Duality.hs) of `subsumes`
on every variance pair. For `subkind`, put every pair in both the
input and the result of a higher-order kind. Only the input reverses
the comparison.

Run these checks alone with
`ghc -isrc -itest -itest/common -e 'Kinds.checkKinds >> Duality.checkDuality' test/Kinds.hs test/Duality.hs`.

## Test a reduction

Start by [checking membership](test/Signatures.hs) in the
[catalogue grammar](REDUCTION.md#catalogue-signatures). Test every
boundary, including a vacuous universal erased by factorisation and a
bad later seed in a mixed batch. A rejection must identify the input
and boundary. Keep higher-rank paper examples as explicit local
`candidates` judgments. Never traverse their reduction graphs.

Test the published laws independently of catalogue usage. Require a
failing example for each Functorium extension. When checking whether
extensions are still needed, run every combination, keeping both
directions of a paired rule together. Preserve the underlying laws
such as product annihilation when omitting absorption. Compare the
structural laws, components, matches and witnesses
separately. An unchanged catalogue can still hide a failed law.

Start with the [rule and its assumptions](REDUCTION.md#assumptions).
Check each [example](test/Reduction.hs) at the point where its result is
observable. A subsequent reduction can hide a mistake.

| Judgment | Admission | Rejection |
| --- | --- | --- |
| Canonicalisation | Both sides have equal `factorise` results. | The changed pair remains distinct. |
| Branching | `oneStep` returns the exact immediate targets for that label. | The label has no target, even when another rule fires. |

Check each rule's [progress classification](REDUCTION.md#progress)
alongside admission and rejection. Compare the factored sides for a
level law. For a contraction, require the named edge, a strict decrease
and no reverse step. Cover deferred result and universal splitting at
their competing redexes. Check both directions of exposure on shared
inputs that become independent and a Yoneda substitution that duplicates
a subtree. Check every edge in the catalogue graph against its cached
measure.

Give each step one name across the [vocabulary](src/core/Functorium/Normal/Rule.hs),
[theory](REDUCTION.md#single-step-theory) and examples. Cite the specific
equation, figure or theorem using the [edition correspondence](REFERENCES.md#the-yoneda-reduction-of-polymorphic-types).
When a later paper restates a law, cite the earlier source for the law
and cross-reference the later presentation. Count the law once.
For a composition, give the constituent laws and their directions. Record
narrower implementation limits separately from the premises of the law.
Where a step enables a catalogue match, test the step directly and check the
real method through the evidence index.

Pattern match exhaustively on `Rule` and run every entry in `rules`.
Share the tensor examples across product and sum.
For polarity-indexed rules, specify both expected
tensors independently of `representingTensor`. Run just those checks in the
development shell with `ghc -isrc -itest -itest/common -e 'Reduction.checkSteps' test/Reduction.hs`.
Use `matches` for end-to-end comparisons. Keep executable counterexamples
separate from syntactic rejections.
They demonstrate the consequences of `seq` and an unlawful mapping without
establishing parametricity or lawfulness for any class of programs.

Distinguish a law's validity from the current search's coverage.
Keep [Fiore et al.](REFERENCES.md#remarks-on-isomorphisms-in-typed-lambda-calculi-with-empty-and-sum-types)
as [reference cases](test/Finite.hs). Fail on incorrect matches and
report the fraction of valid pairs recognised. For Lemma 2.5 check the
two premises separately, including distribution and an exponent product
beyond commutativity. Break one premise at a time. For Proposition 2.7
and Corollary 2.8 calculate emptiness on the source types while varying
the base types independently. Include ordinary types with equal finite
cardinalities that lack an isomorphism.

For `Absorption`, require the exact labelled step before comparing keys.
Vary the shared input, its multiplicity and the result of the witness.
Reject an indirect chain even if composing its maps could give a witness.

For changes to [scope handling](REDUCTION.md#scope-depth), exercise
`strengthenAt` on used and unused slots at different depths. The type
`Fin n` excludes out-of-range indices. Include both a bare variable and
an applied head. Substitution under a binder must preserve its nearest slot.
Check identity renaming and the weakening then strengthening round trip
on intermediate forms as well as on the original type.

For [binder translations](REDUCTION.md#binder-translations), write the
target independently in named syntax, including an outer variable that
could be captured. Check the explicit form before translating. Use
asymmetric bodies to expose order and scope errors. Adjacent witnesses
share one result variable in the translation and may exchange. Test an
unused witness beside a used one. Keep witnesses together across product
factors and separate from universal groups. Verify that neither fixed
point contracts as a universal. Vary the polarity of an outer variable
independently of the recursive slot. The identity family distinguishes
the two carriers in the finite model, with zero elements for `μx. x`
and one for `νx. x`.

Run both Yoneda directions on `F (G x)` for every pair of declared
variances. Compare the immediate steps with the tested composition table.
A phantom head must allow both directions of `ExposeRepresentingMaps`.
Keep checking the positivity of a recursive slot inside a phantom argument.

Check both fixed points with an unused slot, a genuinely recursive
occurrence and a reference shadowed by a nested binder. Exercise
vacuity after rebuilding as well as on entry. Write one unfolding in
named syntax, then test substitution, the directed fold and connectivity
in both directions. Include repeated slots, an outer variable, a local
witness and a curried context. Reject a wrong layer, negative recursion
and an opaque recursive action. Check the exact reachable forms from
several written layers and the absence of a self-loop for the identity.

Check distribution at the root and under constructors and binders.
When result splitting or universal distribution would discard a choice,
assert both immediate steps. Use an independent divergent example for
the method index so convergence of a structural law cannot mask a
missing lookup.

Check that the traversal visits every reported successor exactly once,
including when two paths converge. Compare the cardinality of the original
type with every reachable form, including intermediate steps.
Use [independent interpretations](test/Finite.hs)
and match constructors explicitly so GHC flags missing cases. For small
polymorphic examples, count families that respect all maps between the
sample sets. Hold the chosen functor fixed. Finite checks can expose
mistakes, but cannot establish parametricity or prove soundness.

Test quantified laws with both fresh names and potential capture. Isolate
exchange inside a single factor when comparing against permutations of
open variables. Separate product factors can exchange independently.
Use an invariant head to isolate exchange from Yoneda. Test both mapping
directions on empty, constant and recursive families. Check local witnesses
and both fixed points under an arrow input as well as at the root.
Preserve repeated family members, including nullary ones. Distinguish
two independent maps from two arguments of one map. Reject a residual
negative occurrence for the affected direction only. Check published
examples step by step with their stated labels and expected results,
including [Figures 1–2](REFERENCES.md#the-yoneda-reduction-of-polymorphic-types).
For competing reductions, check each branch against the source. Include
disjoint outcomes and independent choices under nested constructors.

## Check evidence

Check the [reading prism](test/evidence/Prism.hs) before structural
expansion. Generate well-kinded types over the supported GHC surface
syntax, encode them independently and require `fromTH (toTH t) == Right t`.
Cover higher-kinded parameters, applied predicates, equality and classes
with the same short name. Reject unbound variables and unread constructors.

Compare methods by declaring class and GHC name. The declared provisions
and the evidence suite share the compiled index. Keep hand-written
[lower bounds](test/evidence/Check.hs) on the witnesses and provider
classes at pairing, choice, zero and split. A missing witness must fail
even if the index and its projection agree. Allow additional witnesses.

Test an omitted method
even when another method of that class remains. For a method shared by
several cells, remove each canonical provider in turn and require the
index check to fail. Keep instance indices fixed and additional constraints
visible in Orion. Reify `Foldable.foldMap` with both its owner and
its method constraint, then check that projection retains `Monoid m`.
Inspect the equality operands of the reindexed zip independently of
witness rejection. The [fold and unfold examples](REDUCTION.md#folding-and-unfolding-lists)
check the labelled edge, reject the opposite fixed point and observe
a productive unfold through a finite prefix.

Test [all three projections](REDUCTION.md#search-and-matching) on the
same fork. Start with its disjoint branches, then add the source once as
a method and once as a cell. Require the connection through the source.
Permuting and duplicating roots must preserve edges, components and
projections. Include groups with only methods or only cells. Check real
merged cells independently of the declarations attached to them.

For [derived provisions](ARCHITECTURE.md#derived-provisions), first resolve
a well-typed witness. Assert the exact set of failed checks, including
the empty set for an admitted case. A resolution error must fail the
test even when the derivation should be rejected.

- For `NoChosenValues`, hold competing providers fixed. Compare an
  approved construction with a literal such as the message in `fail ""`,
  a named constant, a helper hiding the choice and an unrelated method.
  Under MonadPlus, Alternative is an ancestor. Require a parameter
  mismatch for `empty` at Maybe, as well as for inherited `fmap` and
  trusted `<$>` there. Reject trusted `liftR2` when its Representable
  constraint falls outside the witness’s class and ancestors.
  Admit `distribute` with both dictionaries at the witness constructor.
  Keep the declaring dictionary correct and require a failure specifically
  for Functor Maybe in `distribute Nothing` and Applicative Maybe in `wither`.
  Require the same quoted body that GHC compiles.
  For representable zip, admit both `liftR2 (,)` and its pointwise expansion.
  Check the extra `Rep f ~ Bool` constraint and the choice of `not i` in
  the body separately. Identity inputs expose the positions at both booleans.
- For `Minimality`, keep the witness fixed. Add a competing method of the
  same class, a direct or transitive superclass, or an inherited derivation.
  Check a distinct cell in the same component as a near miss.
- Include a case that fails both checks to catch early exits.

## Time the Haskell checks

```sh
cabal test catalogue-test evidence --test-show-details=direct
```

Both suites report [monotonic elapsed milliseconds](test/common/Timing.hs).
Time a generated law once for all its cases. A group includes its nested
checks, so adding every printed row double-counts work. The evidence
splice records graph validation, witness and control times at
compile time. Its test executable prints the samples from the last build
and measures the reading prism and position check afresh. Rebuild the evidence
suite to remeasure the splice. Measure the initial reification and
index construction in the library build of `Functorium.Evidence`.

### Profile the reading

In the Haskell shell, use a fresh build directory for each measurement.

```sh
cabal build lib:functorium-evidence --builddir=dist-newstyle/profile \
  --ghc-options="-ddump-timings -ddump-splices -ddump-to-file"
find dist-newstyle/profile -name 'Reading.dump-timings' -exec cat {} \;
find dist-newstyle/profile -name 'Reading.dump-splices' -exec wc -c {} \;
```

Compare the same GHC version, optimisation and build mode. The splice
reports the payload size. The dump includes escaped bytes and generated
syntax. Inspect code generation separately from typechecking, which
includes splice execution. Measure full build wall time separately.

With GHC 9.12.4.20261102 on Linux x64, the following measurements compare
the previous declaration splice at `eac8c98` with the single literal.
The latter also reads every exposed evidence module and checks reversal.

| Measurement | Declarations | One literal |
| --- | ---: | ---: |
| Instances | 2,766 | 3,358 |
| Splice dump, bytes | 8,967,697 | 1,389,308 |
| Renaming and typechecking, ms | 18,127 | 6,970 |
| Code generation, ms | 9,358 | 79 |
| Sum of reported phase times, ms | 38,084 | 9,466 |

The Cabal payload was 440,286 bytes. Reversing the source list in a
separate compilation emitted identical bytes. The Nix package uses a
different Cabal unit ID in its GHC names, so compare exported JSON across
build environments. These are diagnostic figures.
Rerun the comparison on the same machine before drawing conclusions
about another compiler or package set.

### Catalogue regression

On Ubuntu x64, the Cabal interval from `RUNNING` to `PASS` increased
from [5.83 s at f9604b0](https://github.com/bumbleblym/functorium/actions/runs/51552178671/job/159326655048)
to [22.61 s at 35e3e71](https://github.com/bumbleblym/functorium/actions/runs/51559314134/job/159350323011)
with GHC 9.10.3 and `-O1`. That is 3.88×. The evidence executable
took under 10 ms in both jobs. Its splice had already run during compilation.
The [documentation-only rerun](https://github.com/bumbleblym/functorium/actions/runs/51583172470/job/159430006173)
took 15.68 s for the same catalogue code. Compare like builds and keep
timings diagnostic.

The generated structural and Yoneda laws repeatedly compare **two**
signatures. The graph change built all reachable vertices, prepared
copying paths for progress, looked for folds at each subtree and
computed components for every pair. Local runs isolating fold discovery,
progress and component construction each reduced the cost. The fold
scan was particularly expensive for the generated Yoneda examples,
which usually have no carrier at all.

[Pair comparison](REDUCTION.md#search-and-matching) now stops at a
witness shared by the two roots. A single carrier check skips fold
discovery throughout a carrier-free form. Compare this path against
the full two-root graph on positive and negative cases. Keep the
joint graph for indexing and verify every vertex against the grammar
and every edge against its cached measure.

For a local comparison, build the three `catalogue-test` executables
with the same GHC and run them sequentially with `+RTS -s`. A Linux
x64 run with GHC 9.6.6 and `-O1` gave the following results, excluding
compilation. The revised run includes the new signature tests and timers.

| Revision | Elapsed | Heap allocated |
| --- | ---: | ---: |
| Before graph indexing, `f9604b0` | 14.32 s | 12.48 GB |
| Shared graph for every query, `bd95c45` | 37.36 s | 17.13 GB |
| Early pair witnesses and carrier check | 10.49 s | 9.70 GB |

### Separating build and runner costs

Compare the same GHC, package set, cache state and number of cores.
In the Haskell shell, time a clean build of both suites in a new directory.
Inspect the module dumps separately from the elapsed wall time because
independent phases can run concurrently.

```sh
time cabal test all --builddir=dist-newstyle/timed --test-show-details=direct \
  --ghc-options="-ddump-timings -ddump-to-file"
```

On a four-core Linux x64 workspace with GHC 9.12.4.20261102 the
`0144046` run took 48.9 s. Limiting optimisation of Identifiers and
Model and reading just the directional classes against the initial kinds
gave 41.4 s. Two GHC jobs per component gave 36.8 s. The codec check
rose from 39 to 60 ms. Both readings contained 3,358 instances in
440,286 bytes. A packaged CI run also builds Haddock. Count the
`Reading:` lines separately for the package build, Haddock and the
Haskell shell. The combined shell should reuse the Haskell build.

To compare test compilation, keep the libraries warm and rebuild both
test components. Time a second run with the test executables already
built. On four local cores the two components compiled and ran in
11.8 and 12.0 s with default optimisation and 8.6 and 8.5 s with
`-O0` on both drivers, Reduction, Signatures, Check and the independent
Atlas assertions. The finite models alone rose from about 0.23 to
0.63 s when compiled with `-O0`, so Finite keeps normal optimisation.

For a library comparison, keep core and evidence built and rebuild
the public library and exporter. With the same compiler on four cores
this took 14.91 and 15.01 s with the earlier flags, then 9.48 and
9.39 s with `-O0` on Guide, Operations, ClassEntry, Edges, Interactions,
Catalogue and Functors in an alternating trial. Six consecutive exports
went from 0.93 to 0.99 s on average. Compare the bytes as well as the
time. Keep the reducer and index at their usual optimisation level.

Check the library separately from the site. Nix compares all outputs,
including installed interfaces, Haddock indexes and HTML. Use
`--keep-failed` to compare retained outputs with `diff -qr` and use
`ghc --show-iface` for paths and hashes of Template Haskell dependencies.

```sh
nix build --no-link .#functorium
nix build --rebuild --no-link -L .#core .#evidence .#laws .#functorium
```

To isolate link costs, keep sources, packages and core count fixed.
Time the Cabal Setup link and the three executable links separately.
Compare the installed exporters’ output bytes and the complete
documentation trees. In fresh Cabal build directories compare
`cabal build all --disable-executable-dynamic` with
`cabal build all --enable-executable-dynamic`. Use each directory’s
link setting for its test run and exporter. Check that the combined
shell reuses the Haskell shell’s build on the release configuration.

To isolate interpreter costs, time the package build phase on the same
revision with the same core count. Measure Haddock, setup, checks and
the extra ARM rebuild separately. In the combined shell the splice
timings printed from the Haskell shell’s cached test executables repeat.
Look for actual compilation lines before counting another graph search.

Measure time inside the four Haddock processes separately from
Cabal’s setup and cleanup. In a private build, compare the size of
`dist/build` with the object and interface copies that `Setup haddock
--keep-temp-files` retains. Allow enough space for two copies per
component. Compare the installed file lists and the ordinary `.a`
files from the same sources with and without standalone bundles.
Check that the installed exporter still produces identical bytes.
For the bytecode comparison, keep the target list and build directory
fixed and alternate the order of the two modes. Count each splice in
both modes.

To profile the documentation heap, add `-s` inside Haddock’s RTS
options in a private build. Compare the same four library targets with
and without the heap settings in alternating order. Record bytes copied,
major collections, maximum memory, GC time and wall time for each process.
Include Cabal setup and cleanup when reporting total elapsed time.

When tuning Haddock compare the full documentation trees, including
hyperlinked sources and the binary interfaces. Reading existing GHC
interfaces alone lost instance source line numbers in Haddock 2.32.
Keep one module worker within each renderer. Compare all four libraries'
documentation byte for byte between concurrent and serial scheduling.
[Check local anchors](test/haddock.py) with
forward references and shadowing. Reordering GHC’s unique numbers must
leave the same links. Reject missing, duplicate and cross-page local
binders. Compare the entire installed output including every source
annotation after renumbering. Compare CPU time and peak memory as well
as elapsed time.

Profile `node --cpu-prof --cpu-prof-dir=/tmp check.mjs` in the web
shell with the pinned publication. Keep all 101 samples per segment, both
layouts, every package mask and every label integration direction.
Check each unordered pair of nodes once per layout.

## Iterate locally

Run `npm test` in `nix develop .#web` against the pinned release. Use
`nix develop .#haskell` for individual Cabal suites. The web shell supplies
the decompressed export from CI through `FUNCTORIUM_EXPORT`. After `nix build`, use
`nix develop .#web -c python3 test/publication.py` to exercise both
digests and all downloads without a Haskell build. Mutate the pinned
quotation, rendering, reasons, dates, editions and pending targets
independently. Install only the published downloads. Both browser
harnesses serve the current `dist/`.

```sh
python3 test/browser.py --viewport 320x568 --viewport 844x390 google-chrome
python3 -m venv /tmp/functorium-tests
. /tmp/functorium-tests/bin/activate
python -m pip install -r test/requirements.txt
python -m playwright install chromium firefox webkit
python -B test/render.py --help
python -B test/render.py chromium --viewport 844x390 --viewport 1362x900
python -B test/render.py webkit --group selectors --group sheets
python -B test/render.py --group catalogue --group branches
```

Repeat `--viewport` to add sizes to the Chrome harness. With no viewport
arguments it runs every size. Pass browser flags after the executable.

Use Python 3.11 or later. Run `python3 -B test/workers.py` to check
failure reporting and the order of items in uneven batches. The harness
prints the failing case, worker PID, cause and reproduction command
immediately. It retains the full tracebacks for the final report of all
failed batches, independent groups and viewport runs. Ordered gestures within one failing group stop at the failing step.

Run the full local matrix in a disposable shell with Chrome and Playwright.
Replace the outermost shell, including inside a wait loop. In a Bash login
shell with `set -e`, even explicit `exit 0` can turn into 1 if a logout hook
like `clear_console` fails without a terminal.

```sh
exec python3 -B test/browsers.py ../browser-logs --chrome google-chrome
```

Use `--playwright-python` to select a separate Playwright environment.
When the full matrix needs an environment launcher, pass it as
`--launcher PATH` to the supervisor. It must accept Python's arguments.
This keeps its actual exit visible to the parent. Use a separate log
directory for each simultaneous run.

Read `result.json` for the launcher's PID and exit alongside the wrapper's
record. A missing final status indicates interruption. The wrapper also
checkpoints `matrix.json` as engines run. A failed or unfinished worker
identifies its batch and PID. The wrapper reports an unfinished or failed
load or motion budget separately and retains simultaneous worker failures.
A missing harness completion or a nonzero process exit after the last
worker is a harness failure. A spawn or log
error belongs to the wrapper. A launcher that fails after a successful
matrix still fails verification. The controls run the documented command
under an isolated failing logout hook and inject a late launcher error.
Each engine keeps a full log, elapsed time and exit code. Match worker
starts and finishes by engine, ordinal and PID. Case reports can precede
a teardown error. Check for a missing worker finish, a failed harness
or an exit after harness completion. The wrapper runs every engine and
reports all failures together.

CI runs one job per engine. On Linux the installed Chrome uses a single
process tree with one fresh browser context, window and loopback origin
per worker. Use Chrome’s private debugging pipe to create those windows.
Count all six viewport reports, including failures. Compare elapsed
time to the first request separately from time to the last report.
Playwright distributes independent groups
round-robin across four workers and keeps ordered gestures together.
The count audit and three Frontier groups start on separate workers.
When rebalancing, compare the sum of case durations on the slowest
worker in each engine using several existing runs. Keep the watchdog
per case and verify that every case still runs exactly once.
Each Playwright worker owns its browser and server. Separate processes isolate the
Playwright driver and timeout watchdog. Run with one worker (the default)
to profile without contention. Optional `--shard I/N`
selects a subset of groups before work is divided. New groups are included
automatically. Playwright’s `--only-shell` skips full Chromium, since its
default headless launch uses the shell. The Chrome harness still runs the
installed browser.

On Ubuntu 24.04 x64, CI uses the runner’s pip to install into an empty
Python 3.12 environment. [The Linux lock](test/requirements-linux.txt)
pins the five wheels by digest and includes the portable requirements.
For an upgrade, review the wheels on that platform and refresh the pins.

```sh
wheels=$(mktemp -d)
python3.12 -m pip download --only-binary=:all: -d "$wheels" -r test/requirements.txt
python3.12 -m pip hash "$wheels"/*.whl
```

Verify the installation with `--require-hashes`. The [Ubuntu
installer](test/ubuntu.py) starts the wheel installation alongside
the signed Ubuntu index refresh. It reads the pinned Playwright CLI’s
`install-deps --dry-run` output and checks the count and package names.
Review that format on Playwright upgrades. APT downloads the full plan,
including upgrades and fonts, then installs it from the checked archives.
Once a plan needs packages, overlap advisory readahead of dpkg’s `.list`
files with the downloads. Issue it once across mirror retries. If the
kernel declines the hint, dpkg still reads and checks its own database.
Once the first plan needs packages, [the browser helper](test/prepare-browser.cjs)
starts alongside the archive download. It uses the locked wheel’s own
Node executable, registry and `--only-shell` selection. A mirror retry
reuses that download. Review the internal API and wheel path on upgrades.
After native installation, the second dependency probe must report no
missing packages. Run this read-only check concurrently with the normal
Playwright install CLI, which requires both downloads and native installation
to succeed before it confirms the selection and validates the host.
A ready host goes straight to that CLI. System package versions still
depend on the Ubuntu image and repositories.

The first WebKit attempt at `2a5069a` spent 97 s fetching indexes and
755 s fetching packages. The retry took 1 and 5 s. A connection that
continues to transfer slowly can outlast a socket timeout. Limit each
download phase to 45 s on the runner mirror. On timeout, refresh the
signed indexes, recalculate the plan and try Ubuntu’s primary archive
once with 90 s per transfer phase. Keep dpkg, browser checks and all
other failures outside that retry. Run `python3 -B test/ubuntu_test.py`
to exercise fallback, malformed plans, download overlap and failure
propagation without installing packages.

The log separates the Pages archive, environment, wheel, index, package
download, native installation, dependency probe, browser download and
Playwright validation times. Count concurrent downloads only once.
The Pages archive download overlaps installation. Measure setup from the start
of the job to the first Chrome harness request or Playwright case. Compare
the same set of case names, including each coordinate viewport, and
look for duplicate names. Compare the slowest job for elapsed time and
sum the job durations for runner time. The full four-worker schedule
uses the same round-robin order on each engine. Keep each group intact and
leave selected groups and shards in their original order. Worker timings
overlap, so adding them measures neither of those costs. Separate setup
and browser launch from time in the page. For example, from `0144046` to
`6adaad1` Chrome’s first request moved from 0.9 to 8.0 seconds after
starting the harness, while the six viewport checks took 49.8 and 50.0
seconds. Firefox’s two jobs ran the same 49 cases once in total. Combined
setup and teardown grew from 33.5 to 63.0 seconds.

For example, Firefox took 153.4 s at `198910e` and 199.9 s at `0144046`
on hosted runners. The added atlas journey took 2.9 s on CI. On the
same local machine the coordinate and camera groups together took
41.5 s and 41.6 s respectively across those revisions. Reproduce with
`python -B test/render.py firefox --group coordinates --group camera`
against each revision's site. Use these samples for diagnosis only.

Omitting the engine runs all three Playwright engines. A viewport alone
selects the coordinate matrix, including every operation, chart, projection
and theme. Reuse a clean tab for the coordinate matrix, with a fresh
document for each viewport and projection and a fresh context on failure. Apply the same rule within the provider and Orion sheet
matrices. Change the query string, require a fresh document response and
check that the case leaves both storage areas empty. Keep independent
contexts for storage tests. Other groups own their resize and gesture sequences. Combine
them explicitly with `--group coordinates` to restrict only that matrix.
Run `python -B test/render.py` and `python3 test/browser.py google-chrome`
without filters for full coverage. Installed Chrome can be selected with
`CHROMIUM=/path/to/chrome python -B test/render.py chromium --typography`.

## Write reliable checks

- Give each group a fresh context. Keep dependent gestures in one sequence.
  Verify a group in isolation and in the complete suite. Keep default CI
  coverage when adding a faster invocation.
- Split independent dimensions before multiplying a matrix. For graphs,
  test every package mask once, exercise focus across package boundaries
  and check each distinct layout and wire separately. Keep a browser
  journey that combines selection, navigation and filtering.
- Exercise both sides of a layout transition and a representative real
  device size. Derive clearances from actual text and painted bounds.
  Check hit areas separately. Use pixel evidence for paint failures.
- Set the viewport and motion preference before navigation when testing
  a gesture. For resize tests, let layout settle before measuring the new
  geometry. An existing vertex can remain visible across both layouts.
- Open each enclosing disclosure before measuring its contents or using
  the keyboard inside it. Engines can disagree on which descendants of
  a closed disclosure match a visibility filter.
- Wait for the application state or a frame boundary with a deadline.
  For formula and preview crossings, advance Playwright’s clock in
  batches that run every 16 ms frame. A busy runner can skip the peak
  in just six display frames. Check the actual DOM at every step,
  then resume time and verify the uninterrupted exchange too.
  Exercise reversal, cancellation and reduced motion. At the wheel’s
  halfway point check which name is visible on the front for each drag
  direction, as well as its size, position and correspondence to the fields. Check the committed
  URL, selection, focus and camera after temporary interactions.
- Exercise every live preference at its limits. Reject obsolete fields even
  when the rest of a settings record is valid. Failed imports must leave both the visible view and storage intact.
- For catalogue changes, review the generated content, package versions,
  examples, all prerequisite paths and duplicate names before refreshing
  [the publication pin](LAW.md#verify-the-changes).
  The hash pins authored material and the heads carrying notes.
  Check generated signatures and instances against GHC and the
  version-dependent prerequisite paths in [model tests](test/model.mjs).
- Include enough context to reproduce a failure. Keep assertions on
  observable results when changing implementation or timing.

## Diagnose and publish

Playwright prints each start, elapsed time and the rerun command on failure.
If a check stalls, the watchdog prints its stack. Inspect that case before
adjusting deadlines. Use [pacing.py](test/pacing.py) on the same host to
compare motion costs. Keep machine-specific timings diagnostic.

CI exercises the packaged archive in every browser. The publish step and
[served revision](https://bumbleblym.github.io/functorium/revision.txt)
identify what users can see. A newer push can cancel platform jobs after a
successful deployment, or leave an older build live. Check the affected
view against the served revision before diagnosing a repeated report.

### Hierarchy layers

Run `node test/slots.mjs` on the built site. The reviewed matrix has a
column per carrier and a row per law and assignment. Distinguish missing,
prefix and bounded trials and each kind of difference. Replace list mzip
with the cartesian verdict, remove invariant agreements, and require
the checks to fail independently of the publication pin. Check exception
mismatches and both IO unit candidates. Compare the repaired Cofree
Apply and its projections with monadic application and reject the
reversed repair with the same point. Exercise the actual HTML for
restatements, parallel bags and tables with canonical substitutions
as controls. Reject transfers from a fixed list or across owner kinds.

Run `node test/inflection.mjs` on the built site. Test regular, irregular
and invariant nouns, including phrases. Pass an already plural noun at
zero, one and two and require rejection. Check that the verb agrees with
the total when a part is also shown.

Focus search on the first and a later landing in each journey. Reduce
the viewport height as a phone keyboard does, then restore it. Verify the
same landing stays in view and the ship stays off its pad. Check a hit,
an empty result, clearing by touch and Escape, and returning to the stop
where the search began.

Run `node test/findings.mjs` on the built site. Enumerate expected keys
from the notes, counting each placement once. Inject an unplaced note
and a duplicate, remove a context and try an empty exclusion reason.
Check coverage in both directions including
the Errata and Bifrost subsets, the rendered links and each shareable
route. Delete a finding, invent one, substitute its status, break its
citation and move it to the wrong page. Each mutation must fail.
Compare the Frontier controls across both journeys in portrait, landscape
and on desktop. Compare the station’s centre with the title and measure the gaps to its
description and the cab. Measure both corners against the safe viewport, including
on screens wider than the readings. Check Key and the selector fit
the shaft or planet column as they appear opposite search. Scroll a
reading link to the bottom between the controls and hit-test it there.
Check the selector’s centred label and chevron. Mondrian extends the
level above Key without resizing either button. Check the wheel order,
the key’s two columns, the slash shortcut and search focus and blur.
Sample search as it opens and closes. The magnifier rolls with the
left edge, the text fades in, and the right edge stays fixed. Hide the floating controls while the wheel is open and restore them on exit. Check Bifrost still labels the cards
without offering a status filter.
Test each rendered reading independently with `test/reviewed.mjs`.
The test names missing rows and dependencies before comparing the visible
words, including every level subtitle and milestone introduction. Add a
full citation to a partially anticipated result and require its novelty
to change. Verify every folded claim, badge and link. Count each carrier
once per law and give failures precedence over passes.
Run `python3 -B test/render.py --group counts` against the built site.
Each browser follows the app's routes and opens lazy disclosures, search,
quotations and individual findings. A DOM observer reads text nodes and
accessible labels after HTML parsing, including hidden panels, source
passages and dates. Each inflector call gets a unique marker for this walk.
An identical marked phrase elsewhere cannot excuse a raw count. Mutations
exercise escaped spaces, markup splits, attributes and edited output.

The other Playwright groups also observe their page changes. They check
phrases against calls in that document without inserting markers into
gestures or text assertions. The isolated frame and load budgets run on
the uninstrumented site.

Review each note's use of its premises in `test/citations.mjs`. Replacing
a citation with a valid unrelated equation must fail.
For an intentional editorial change, run `node test/review.mjs > test/reviewed.mjs`
on the new build and review the named changes. For a newly reached stop,
choose a file and marker whose first appearance demonstrates the feature.
Record these in `first`, then run `python3 -B test/predecessor.py --index`
before publishing. It sorts reached stops in first-parent order and fills
`views` from each changed historical `findingViews` declaration. Review
the order, prerequisites, revisions, dates, views, paths and declaration
index. The predecessor check recomputes them from Git and rejects a
later revision, a wrong date, reversed same-day pins, a missing file
or view and an invented view or definition. Node checks
the dated headings west of UTC, undated plans and links to introduced
pages. A later pin with an earlier calendar day must pass. Recompute
under a failing external diff driver to ensure the index is independent
of user configuration.
The catalogue suite also breaks the proof chains and their hypotheses,
alters the experiment expectations, drops a citation target and supplies
an unrelated mixed law.

Exercise `#orion=functor&layer=proposed` and the current layer with
`python3 -B test/render.py chromium --group branches`. The journey checks
history, focus, search by alias and proposed removal on wide and narrow
screens. It also exercises Composition.

Run `python3 -B test/render.py chromium --group frontier_phone --group frontier_desktop --group frontier_controls`
for Frontier. Keep each viewport’s complete journey and the independent
control checks in separate groups with their own pages. The combined case
exceeded WebKit’s two-minute watchdog. Each group retains that deadline
and runs on a different worker in the full four-worker schedule.
The journeys exercise status filtering, rediscovery badges,
centred launch, intermediate animation frames, cabin height, cable alignment, level and milestone jumps, the separate scenery layers, the
next-planet bearing, proof links, pinned corrections and
the return to Orion. Freeze each flight, climb and return. Each layer
must pass more slowly than the one below it. Keep the figures in the
rail and check that fresh scenery enters as the first stretch goes out
of sight. With the cab at rest, sample each flight from edge to edge.
Check the paint order on the shaft and flatten the layers to confirm
that the nearer flight falls behind it. Check a meteor’s
drawn streak against the direction of travel at several points along the
curve, in both directions. Check reduced motion across every layer.
Keep the selector, Key and search hidden and out of the tab order on
the pad. Check that / opens the first stop and focuses search.
Check its menu position in flight and return to the pad with it open.
During departure
check that the title clears before the reading appears. Regenerate
the planets in reverse order and vary prerequisite and completion data.
When adding a finding or changing its kind or status, run
`node build.mjs --modules` in the web shell and commit the new
reservations in `web/modules.json`. Keep old entries. Check first-parent
history for slot changes and render the complete inventory again with a
colliding, earlier identifier to verify that every drawing stays the same.

When adding milestones, run `node build.mjs --planets` to reserve permanent
slots in `web/planets.json`. Commit the generated additions. Keep old slots,
including those of any removed milestones. The Node review reads each
rendered body's shape, ring orientations, moons and surface alongside
its slot. Regenerate the review in the same commit as new reservations.
The predecessor check compares every first-parent change to either the
registry or the review, then the working tree. Only new designs may be
added. Regenerating the review cannot replace an existing design, even
for a retired milestone.
Extend the road across multiple blocks and compare each pair’s silhouettes,
rings, moons and surface markings independently of colour or SVG spelling.
Reject even a pair differing only in silhouette. Compare the partial curves
with samples along the finished route. Measure the alternating bows on
the SVG at mid-hop. Check the bank on both sides of every join, linear
altitude under scroll, clearance of rings and moons, and planet spread.
The ship must stay at the tip through launch, jumps and scrolling both ways
inside a stage. A jump across the full journey must finish within three seconds.
Test both selectors with adjacent and distant stops, in both directions.
Measure the close-up against the projected vehicle at both ends, align
the names to the pointer, and check the current name travels out of
the button as adjacent options unfold. Compare the held selector with
its idle image. A drag away and back, pointer cancellation or lost
capture must clear the tint and suppress a trailing click. Check the
parked selection and craft before opening. Instrument the anchors and
the selection so remeasuring or reselecting on that tap fails. Check
that the hull, track, neighbouring row and fades move on the document
timeline. Cancel mid-zoom and check continuity at the reversal.
Check both buttons across their touch targets and clip one to a narrow
strip to exercise the check. Scroll the list in both directions.
The selected option must change while the reading and committed stop
stay put. Check the dates and compare the star fill and text contrast
with each milestone’s status, independently of the distance fade.
Confirm by touch and Enter. The thrusters fire briefly on a change
of stop during the return from close-up. Require the individual fills
to ignite and go dark on the prepared transform layer without a group
opacity blend. Check cancellation by button
and Escape, focus restoration and both ends of the wheel. Press Escape
with focus on the theme control, the current tab and the page itself.
Leave Mondrian for Atlas, Orion and Gemini with the wheel open. Allow
resize notifications to run before returning and fail on page errors. The selector
opens a named nonmodal dialog containing a listbox. Tab and Shift+Tab
reach the actions and the headers. Change theme while previewing a
destination and check that the sky changes without losing the preview.
Use the book, both searches, status and navigation from the open wheel. Attempt to focus and activate a link
in the reading during the zoomed view. The reading must stay locked
without changing the whole stream's inert state. Closing, switching views
or using a search shortcut must release the guard. With reduced
motion the picker opens and closes immediately without firing.
For links in the reading, sample the actual scroll in both directions. Bound each step as a fraction
of the trip, and check the halfway position against the full distance.
Check milestone prerequisites, planet placement and
all three fields of every open corner. Derive branch membership in
reverse by asking whether a class or an ancestor supplies a method.
Injecting an unrelated member must fail. Derive slot identities from
the reading and check both list pairings, both points and the pairing
of each left and right unit test with its own dictionary. Node checks complete parent sets, shared paths, every proposal's
source, old bookmarks, menu coverage and distinct arrowheads. For every
rename, open the previous bookmark and check the canonical URL. Recover
each previous level using the inverse relation and the original claim keys.
Remove each rename in turn. Check for a dropped and a new identity. Reject double dispositions, collisions and unknown endpoints. In WebKit,
Firefox and Chromium, compare screenshots with and without SVG markers.
The painted centre of each sampled head must follow the final segment,
including the three incoming paths to `Phantom`.
An automatic marker can point right in WebKit when its path ends with
a zero tangent even though the path itself looks correct.

Reverse the order of a synthetic chain and introduce a cycle. Reverse a nested
diamond with arbitrary labels and break one of the two alternative paths.
Recompute the longest parent paths from covers on every page in both
densities. Only `Phantom` uses the closing rank. Check
the separation between rank bands even when their labels are staggered.
Check the reflected pairs, the three arrows into `Phantom`, the smaller
`Zip` diamond and the empty space below `Phantom`. Separate interleaved
forks in a synthetic graph. Check the spacing of departures from `Functor`
and sample every SVG line and quadratic as well as the routing waypoints.
A pair of visible paths must never cross twice in either layer. On a
live layer switch check the centred axis, every label's position and
the path data of every wire, including hidden wires. Keep the
`Semialign → Union → Align` path and distinguish `TotalLookup` from `Indexable`. Haskell rejects
stale withdrawals, missing paths and unwarranted evidence promotions.
Reject unbacked models and contradictory expectations. Reverse the
expectations of witnesses and contrasts and require refutations. Keep a
declared instance violation visible independently of model checks.
Remove a failing search's observation and carrier result together and
require the producer to reject the remaining sample. Substitute an
out-of-domain value or change the count on a finite trial. The producer
must reject it. A singleton trial cannot make even a correct derivation
non-vacuous. Exercise adjoined classes in both directions, weaker effect
traversals on empty and occupied shapes, and the same book terms at
both declared application and zip.

### Release workflow

Budget 20–30 minutes through the live check. Front-load focused work and
allow the local and hosted matrices to overlap on one settled commit.
Keep the full checks even if the iteration exceeds the target.

Start from the remote main tip. Use independent worktrees for parallel
development and keep the commit graph linear. During development run
targeted checks, including the controls for each change. Use the pinned
tools and the same inputs as the release where applicable. Reuse a result
only for identical inputs. Always perform deliberate rebuild comparisons. For catalogue changes first publish the [reviewed
pin](LAW.md#verify-the-changes). Keep a tag's commit immutable.

During a UI change, exercise the affected groups and the count walk
on the integrated site while other work continues. Repeat the affected
checks after a late markup or style change. A focused run can catch
bad input early, but does not certify a candidate.

For WebKit timing changes use the [hosted probe](.github/workflows/probe.yml)
during development. Push a clean revision on its own temporary branch.

```sh
rev=$(git rev-parse HEAD)
git push origin "$rev:refs/heads/probe/$rev"
```

It builds the same locked web package and installs the release browser
in parallel on one Linux x64 runner. After both finish it checks the
revision and runs the same motion and load budgets, cold motion first.
Inspect both reports, including when motion fails. The probe runs no
functional workers and publishes no artifact. Its result cannot promote
any revision. Delete the temporary branch after reviewing its log.

GitHub Actions decides whether measured browser timings meet the release
budgets. Always run the local probes and report their diagnostics. A local
timing miss alone needs no retry and does not prevent promotion. Every
other local check remains mandatory. Require successful local Linux and
browser results, including all non-timing checks within the probes.

Reserve the full matrix for a settled candidate. Review the integrated
diff and freeze the clean tree once focused checks pass. For a failure,
preserve the logs, reproduce with the relevant probe, correct the cause
and settle the revised candidate before full verification. Never run the
whole matrix solely to collect timings. As soon as the pinned inputs are
available on GitHub, run the same commit through Actions in parallel
with local verification.

```sh
rev=$(git rev-parse HEAD)
git push origin "$rev:refs/heads/candidate/$rev"
```

On a shared CPU, build the pinned site first with
`nix build --no-update-lock-file .#web`. Check its revision and run the
local browser matrix on a private copy. WebKit, Chrome, Firefox and
Chromium take turns timing the site, each waiting at the worker barrier.
Keep the cold WebKit motion probe ahead of every multi-page load probe.
The last engine to finish its budgets starts workers first. A harness
that dies before its barrier must still leave the remaining engines
able to run. Start the full
[local Linux workflow](#local-linux-workflow) once the budget process
has exited (look for `Budget finished chromium` or `Budget failed chromium`
in the new log). The remaining browser checks can overlap it. Keep both
exit statuses. Compare the served copy with the final package since shell
checks write to `dist/`. With separate runners start both jobs immediately.

Verify native and site checks on both Linux architectures and every
browser. Wait for both local and hosted success before fast-forwarding
main. Check that remote main is still the inspected base. If the base or
candidate changes, integrate and verify the new revision. Keep all
rebuilds, browser cases and independent shell checks. Preserve the logs.

```sh
git push origin "$rev:refs/heads/main"
```

Confirm that the main workflow verified the candidate archive or ran all
checks itself. Verify the Pages deployment and compare the served files
including `revision.txt` to the tested site. Delete the temporary branch
only if it still points to the candidate. No macOS result gates Pages.

The release procedure requires the local Linux run. GitHub cannot attest
that it happened. The public record for a promoted release is the linked
candidate run with native and site checks on Linux x64 and ARM, Chrome,
Chromium, Firefox and WebKit against its x64 Pages archive. Main checks
the candidate identity, digest, revision and predecessor before deploying
that exact tar. The promotion summary links the two runs.

The verification job always runs, including on pull requests. Keep the
browser job's status function explicit. GitHub's default `success()`
includes skipped ancestors. Both the live gate and promotion inspect the
Actions jobs report for one successful job per engine. Require checkout,
archive preparation and UI verification in order, and a successful result
for every reported step. One unconditional UI step runs the Chrome harness
or the Playwright suite for that engine.

Run `python3 -B test/promote_test.py`. The [controls](test/promote_test.py)
shrink the matrix, skip the gate or a step, allow failures, and remove a
test command. With the matrix result still green they also drop or duplicate
an engine and remove, skip or fail individual steps. Promotion additionally
rejects an incomplete gate, wrong repository, event, workflow, branch or SHA,
partial attempts, skipped or failing jobs, missing or ambiguous artifacts,
changed bytes and a stale revision.

### Local Linux workflow

From a clean checkout run `exec python3 -B test/linux.py --logs /tmp/check-REV`
in a disposable shell, prefixing Python with the private Nix launcher if needed.
Choose a fresh log directory outside the checkout. Both local branches use the host toolchain. The ARM64 schedule owns
the common builds, source checks, native comparisons and integration
suites. The X64 schedule then runs its site job including development
reload. Both site rebuilds run. The supervisor checks the revision after
each branch. Nothing carries over between invocations except ordinary
build caches. CI chooses its native branch with `RUNNER_ARCH` and runs
each architecture’s full checks independently.
Use `--component native` for the shared native job or select an individual
`core`, `evidence`, `laws`, `catalogue`, `integration`, `web` or `sources` check.
The native job runs the integration checks alongside the four native targets.
The supervisor reads the check inventory from the flake. The source check
shares the x64 toolchain and the web has its own runners. Locally the web and combined shell
checks take turns writing `dist/`.

Use [the dependency check](test/components.py) to verify that Nix resolves
the component checks and their dependencies to the same derivations.
[Supervisor controls](test/linux_test.py) simulate failures in a build,
two comparisons and the combined shell together. They compare the local
commands with both standalone schedules, counting each deliberate
rebuild even when the commands match. Check the job summary
and each labelled log. On a fresh runner expect one ordinary build per
library, plus all four deliberate ARM comparisons. Count exact Nix build
starts separately from Cabal compilations and Haddock splices. Overlapping
task durations are useful for diagnosis. Sum whole job durations when
reporting total runner time.

For the catalogue, compare the wall interval from `checkPhase` through
the start of `installPhase`. Tests and Haddock overlap on Linux and each
reports its own time. [Phase controls](test/haddock.py) require both to
start, fail each in turn and together, and forbid installation on failure.
For the law splice, compare the intervals from `Law.Typed` to
`Law.Examples` separately in serial GHC and Haddock logs. Those are whole
module intervals, including the original laws. Use unchanged compilation
stages on the same architecture to gauge runner variance. A rebuild in
parallel with the next library only delays deployment if it finishes later.

Use `exec` or a non-login shell to keep a failing logout hook (such as
`clear_console` without a terminal under `set -e`) from replacing the result.
Each level writes `result.json` and task logs. A missing result indicates a
wrapper interruption. The branch logs include elapsed seconds and child exit
statuses, including concurrent failures.

### Browser performance budgets

The timing limits below apply to live measurements in GitHub Actions.
The runner sets `GITHUB_ACTIONS=true`. Locally, [the timing policy](test/timing.py)
reports each breach in the engine log and under `timingDiagnostics` on its
engine in `result.json`. Use `GITHUB_ACTIONS=true` on a focused command to
reproduce the hosted policy. The local matrix still fails if a probe exits
unsuccessfully or fails to complete. Never ignore a failed process.

Only measured time, CPU work and real refresh rates are diagnostic locally.
Cold isolation, deliberate stalls, trace validity, payload size, transfer
integrity, watchdogs, trajectory, controlled frame delivery and pixel
checks remain mandatory everywhere. [The worker controls](test/workers.py)
exercise both policies and check that failures survive alongside diagnostics.

Every full engine job runs [the load probe](test/load.py). Time Atlas,
a table, Orion, Gemini, Mondrian, Bifrost and Errata separately. For a
focused check use `python3 -B test/load.py webkit`, another Playwright
engine, or `python3 -B test/load.py chrome google-chrome`. Use a cold
origin per 390 × 844 frame. Charge every compressed body to the same
1.6 Mbit/s link for that phone, including concurrent preloads, with
60 ms request latency. Overlap independent transfers and stagger their
starts so expected completions are at least 600 ms apart. Keep both
the first-byte window and the expected paint of each navigation clear
of the other phones’ expected paints through their rendering allowance. Retire each frame
after measurement. Measure navigation through two consecutive refreshes with
populated content visible. Reject a missing catalogue transfer or
implausibly short network time. Allow 500 ms over the grouped cold costs in the [load probe](test/load.py)
both from navigation and separately from receipt of the catalogue.
Use the current bootstrap’s hosted traces and group similar transfer
and rendering costs. The same second refresh ends both measurements. Limit navigation
to the first byte of `views.json` to 700 ms. Overlapping transfers can
hide a late response even when the content is on time. Report time to
first byte, transfer time, time from receipt to visible content and the
following refresh separately. Inject 600 ms
delays at each boundary. Limit total gzip transfer to 615,000 bytes.
The site keeps the complete publication for download. Load the shared
view data once, then load the Frontier code and findings only for its
three routes. Check the requests on cold origins. Reassemble both JSON
projections and compare every field with the pinned catalogue in Node.

The full WebKit, Firefox and Chromium commands run `test/mobile.py`,
`test/firefox.py` and `test/performance.py` respectively in fresh
interpreters before starting their render workers. Running the pool first puts the timing
sample immediately after sustained parallel load, even though all the
workers have exited. The standalone command `python3 -B test/performance.py`
uses the same browser selection, including `CHROMIUM`. Use the same packaged
site and Playwright environment for all three. The budget runs once on the first
shard and stays out of focused group, viewport and typography checks.
Workers still run if the probe fails. Both phases must complete successfully.
Chromium must supply a complete trace. Count a shortfall in draws as a
timing diagnostic locally only when Chromium records the missing frames
as dropped in the same interval. Missing draws without that evidence or
a missing pair of actual draws still fail. On hosted runners require
25 draws per phase and 12 per wheel direction regardless of drops.

Compare the elapsed time of a slow frame with its input handler time.
For Frontier, the existing trace also records the elapsed and thread CPU
time between successive main-thread frames and between compositor draws.
Completed phases also report these clocks if an in-page assertion fails.
Compare timestamps only within the same process and thread. A long interval
with little CPU use can include waits for other threads, the GPU, display
refresh or scheduling. Check independent runner activity before attributing
a stall to contention. Bound each launch and wheel frame to less than
30 ms of work. In Chromium use the union of recorded renderer tasks
between frame starts, including the frames containing the input and
completion marks. Separately bound compositor CPU between draws.
Enforce the existing elapsed-time checks independently.

Use a fresh browser context for each view. On loopback the second
animation callback following load must arrive by 1,500 ms. Check that
the view is ready. At 1280 × 800 measure actual intervals across 48
consecutive pan frames and 48 view switches. The 90th percentile must
stay within 35 ms for panning and 50 ms for switching. Handler time is
diagnostic. A skipped gesture, unchanged tab or slow synthetic trace
must fail. Compare profiles with browser, viewport and machine load held
constant. Keep budgets independent of architecture-specific runner totals.

On the same uninstrumented site, time both Frontier departures, opening
the picker through confirming each last stop and zooming back out, an idle meteor crossing and a scroll past moving
scenery. Require a 90th percentile of
35 ms or better, real motion and arrival. Count landing geometry reads
during a jump to catch measuring the whole document per frame. Resize a
stage without scrolling and require the ship to move and return. During
launch, compare the dimensions and offsets of the vehicle, cable and pad
relative to the expanding horizon. Each must follow the same scale.
Measure the projected centres through both directions of the launch, including
the handoff at full zoom. On a fixed clock, require motion in the first
100 ms and a sustained pan at peak scale. Compare the top of the
projected planet camera with the speed of the first reading. Through the zoom, check
that equal pan distances give equal changes in magnification until
the lens slows. Compare the vehicle’s translation with the planet camera
centre in CSS pixels throughout, so normalising each by its own distance
cannot hide a 3% divergence. A title can disappear during a steady pan.
Reject a lurch, pause or reversal of the pan, projected camera top or
scroll at either fade. Freeze each channel to exercise this check.
Bound changes in the projected hull’s height per frame and check both
dimensions for rebound as the ship banks.
Verify the cab stays on its gantry until it reaches
the left rail with Carriers visible, including after Start the ascent settles.
Check the gantry’s foot against the projected horizon through the pan and on
departure. Probe the lower cable above and below that horizon. Scroll to lift off. Time that leg independently, including compositor draws.
Check the observed acceleration and deceleration against elapsed time.
Compare the scheduled launch with the packaged journey’s duration
for one screen of travel. Check full trace coverage against the same
duration. Exercise faster and slower paces and reject a launch-only
delay even when every individual frame arrives on time.
All three engines allow 1.6 seconds including presentation. Sample
the launch geometry at 8 ms intervals on the fixed clock. On controlled
refreshes bound each step relative to the mean speed of the flight
and inject a double step at both durations.
On a fixed clock require fractional pan to continue through the last
pixel of travel, ending at the rail on the final frame. Interrupt at
partial reading opacity. Require the scroll offset to take over at the
projected altitude with no jump in craft, reading position or fade.
Keep the sky clips stationary in opacity. Only the small silhouettes
fade in and out as levels change. Require the two depths to tint the
strokes directly. Keep the lower rail on the fading cable rather than
requesting a second layer for it.
Sample the planet and the first landing through departure. Keep the
reading stream and its ancestors visible at full opacity throughout.
Intersect the reading column with the viewport and all scroll clips.
It must span the sky even behind the wheel. Translate it off screen or
clip it or its parent to verify the check. Sample the reading, planet
and active hull on departure, handoff, manual return, direct travel and
wheel transitions. Advance by at most 16 ms even on the three-second
trip. Inject a one-frame jump between progress checkpoints. Reject a displacement over three CSS pixels
from the midpoint of adjacent samples. Verify the checks by hiding the
stream for a sample and moving each drawing by twelve pixels. Interrupt
with both wheel and touch, including an unrelated wheel event outside
the reader. Before first use allow at most one viewport-sized wheel
surface. Reject an oversized reservation, whichever artwork gets
the hint. Check
that the halo paints one radial gradient with adjacent, non-overlapping
halves. Rasterise it at the original 256 × 256 texture budget. Require
that it has ink at its centre, is transparent at its top and
bottom, and fades in step with the sky. Dim it separately to exercise
the check. Its centre must stay on the vehicle as the stars scroll. Check
that closing frees every wheel layer hint. At each size
and in both themes measure violet strength and continuity from the
screen edge to the vehicle, clearance at the selected row and contrast
along both ends of Mondrian’s shaft. Only the first landing can
enter the viewport during launch, and that landing fades in gradually.
Reserve the controls’ layout while keeping them hidden and unfocusable.
Require hidden controls to stay out of paint and hit testing until
their reveal. Check the controls and the backdrop separately.
Check that Bifrost fades its prepared, cropped planet directly, with no
filter on the camera or the planet. Require half opacity midway through
the fade and measure the effective opacity through all ancestors.
Mondrian’s planet stays opaque.
Compare painted pixels with and without the planet at both lower corners
and below the dock to catch clipping by the scrollport or the controls.
Repeat in both orientations with phone safe areas and a hard clip on
the station frame, at rest and through the first half of each launch.
In Mondrian continue through the second half and the arrival at Carriers.

Check that both depths of each active sky contribute pixels. Compare
the figure with and without its paint, including the opacity of its
ancestors. From each selector, visit the stars and return to a reading.
At the top, keep the terminal module clear of the floating buttons.
Check a phone in portrait can still use the full width for questions.
In landscape, tap the stars and check the camera stays at the top.
Check the question marker at rest, in transit along the segment, and
at each destination. With reduced motion it moves immediately.
Check every three-question shuffle in Node. Require every Question
headline to ask a question and reject a topic heading. Check the progress stars,
every question and wraparound against the catalogue in each browser, and the constellation
against the actual planets and trail, including the unfinished last leg.

The journey probes share a rule for **isolated wall-clock peaks** in
`test/outliers.py`. Keep the deadlines below. A miss at a Chromium
draw transition or wheel, a Firefox frame or movement deadline, or a WebKit
frame or press deadline requires two other clean visits for that action.
Count overlapping limits on the same interval once. Fail on two distinct
misses in one action, a miss in that action on a second visit at any
position, a changed set of actions, or any peak of 120 ms or more.
Check new misses during confirmation too. Never pool journeys or cold
and warm visits. Each cold confirmation starts a new process with empty
caches. Compare smaller delays by the midpoint of each interval from
the start of its action. Allow three 60 Hz periods of displacement. Two
lost refreshes can move the same work, and a different duration or
timestamp rounding can move its midpoint by another refresh. Compare distinct visits only, including the two
confirmations with each other. Stop on conclusive evidence.
The exception never covers CPU work, averages, percentiles, load or
action durations, missing motion or pixels. Inject a severe peak, two
peaks, a shifted repeat and a repeat after a clean visit. Also verify
that one isolated miss needs both clean observations.

Use Chromium’s compositor trace to check the same 35 ms budget between
draws, even when the animation callbacks arrive on time. Also mark when
the launch title retires, the first reading appears, the controls become
active and Mondrian’s level name starts to appear above Key. Check the interval spanning each change and the
next three. The previous pose can still be in flight before the new
pose is committed, rasterised and presented. Apply a 30 ms transition limit.
Remove draws through the last interval and require the control to fail
even though launch p90 passes.

Across the whole Chromium launch, watch callbacks and compositor
draws independently, including the first and last partial intervals.
Watch the draws for wheel opening and closing separately. A 30 ms
gap approaches two 60 Hz refreshes. Reject a repeat at the same phase
on any two visits. Also apply a 60 ms per-draw deadline to the wheel.
Use a fresh page for confirmation, including the wheel in each visit.
Inject a single repeated late draw at the beginning, middle and end.

Keep the full travel budget and apply the same 35 ms draw p90 separately
to each wheel opening and closing. Include the first and last partial
intervals. A slow direction can disappear in a combined sample. Inject
a pair of stalls at each end and check both cases. On the browser clock,
compare the craft and label with their starting anchors and delay the
first callback by 144 ms. Expect the eased pose at that time. Dropping
the first interval in the test clock would hide a stalled start. Check the same native list survives
the trip and that only the rows fade at its edges.

The Chromium budget also runs [the phone compositor check](test/smoothness.py).
Use the pinned headless shell at 390 × 664 CSS pixels with a separate
browser per journey. Pace BeginFrame at 60 Hz and wait for the compositor
to finish each requested refresh. Include the press, first launch and
opening, selection, confirmation, reopening and cancellation. Require
damage, a draw and a complete presentation for that layer tree and frame
number. A late swap acknowledgement can arrive in the next command.
Require a swap for each capture and reject a swap with missing content.
Check the hull against
the complete easing curve, including its first and last steps. Require a
different captured image at every wheel step and on the press itself.
Test the old search-icon selector in a separate invalidation trace. It
must detect the extra style work on Mondrian’s offscreen artwork.

On this controlled timeline require press feedback within one refresh,
motion within two, p95 within 1.2 periods and each gap below 1.5.
Every launch and wheel refresh must be present. Charge the renderer main thread
one period per frame for measured work, including input, style, layout
and paint. Count the union of nested task spans once. Exercise
the deadlines at 60 and 120 Hz with missing frames, delayed feedback,
frozen and repeated poses and excessive rendering work.

Keep the wall-clock checks. The controlled ticks measure delivery for
given inputs and CPU cost. They cannot certify a physical display.
The logged swap intervals include scheduling of the external driver,
browser, software compositor and frame capture. Report late dispatch and
the longest tasks of any over-budget frame. Compare those with the ordinary
unpaced Chromium trace and real-clock WebKit samples on the same build.

Run `python3 -B test/firefox.py` to measure both journeys on Firefox.
Use a fresh browser per journey at phone width and 2× scale. Retain
Firefox’s own user agent with touch enabled. Measure launch, opening,
selection, confirmation, reopening and cancellation independently.
Require a mean at most 21 ms, p90 at most 25 ms, a frame deadline of
60 ms, distinct poses and prompt motion. As on Chromium, watch
every 30 ms interval for recurrence. Inject a 45 ms stall one
and two refreshes later on another visit, plus individual stalls,
sustained delays, late zoom and missing poses.

Run `python3 -B test/mobile.py` for the standalone mobile WebKit budget.
Measure Mondrian and Bifrost cold first. Each journey starts a separate
WebKit process with empty private Mesa and XDG caches. Use four llvmpipe
threads and request four CPU and two GPU painting threads from Skia.
Keep both rendering paths enabled and fix the pool sizes independently
of machine affinity. Use 768 × 768 backing tiles. This covers a
1170 × 1992 surface in six tiles. Larger tiles cut the number of draws
but cost more on first upload. Keep all the pixels on each
density run. Report whole-process CPU per buffer alongside the timing
of individual gaps to distinguish changes in steady raster cost.
Compare the host CPU models and available CPUs in both logs. The same
image can run on different hardware. Neither value changes the gate.
Clear `GALLIVM_PERF` so cold and warm visits both use Mesa’s normal
optimising compiler. The quick JIT saved time on first use but cost
more on every subsequent draw. Pay the full cost of shader compilation
in each cold process. Load only the
landing page, record its idle intervals and time the first launch, wheel
opening, selection and confirmation. Include any shader compilation
during motion. A cold failure must survive a successful warm run.

Compare the callback wall intervals with the animation clock, the
sampled movement, and the buffers submitted to WPE's Wayland server.
The server log records a commit with an attached buffer once, even
when several frame callbacks are requested. A delivery can occur
between callbacks during native motion. A submitted buffer does not
certify changed pixels or physical display on a phone. Keep the
independent pixel checks and the cold, wall and CPU limits.

Use a third process with its own empty caches to check the pixels of
successive launch, wheel, selection and return poses. Advance the
page clock and the native launch and wheel animations together. A repeated image
must fail. Close those pages before measuring both
journeys warm, including reopening the wheel and cancelling. Run all
independent visits even after a failure. The isolation control injects
a single 201 ms gap in a cold launch and in a first opening. Require
both failures even though the warm samples pass.

After the warm budgets, withhold application frame callbacks on a
fresh launch. Require the moving hull, surface, camera, stars and
reading to advance together on actual browser refreshes. Withhold
scroll notifications while stepping back to the pad. Require each
layer to move on each step and check the reading fade independently.
Freeze each measured channel in turn to check these probes. These
checks expose mismatched clocks even when callback timings look good.
They cannot establish a physical phone’s display refresh rate.

Each primary timed trip starts in a fresh 3× iPhone 13 context with a real
clock. Count intervals from the tap through the first refresh after
settling. When callbacks share a millisecond timestamp, give the extra
callback no frame or pose credit. Keep its raw callback index for the zoom
deadline, report the count, and preserve every positive interval. Replay a
burst around a 201 ms stall and require the stall to fail the check.
Apply the same limits to each cold and warm action. Require the full
one-screen launch and at least 30 samples per second.
A constant count penalises shorter flights and accepts a clipped
recording at a high frame rate. Require a mean at most 35 ms for each
opening, confirmation, reopening and cancellation. Apply an 80 ms
deadline on individual intervals throughout. Require the launch camera to move
within two callbacks and 100 ms. Limit the interval into the first
visible reading and the three following intervals to 75 ms each.
Inject a 77 ms wait at each position with an idle page thread.

For Linux WebKit, sample the content thread’s `/proc` scheduler counters
outside the page. Interpolate cumulative CPU and runnable wait at the
callback boundaries. Keep the click and final refresh. Reject missing
measurements. A gap with little foreground work can include software
compositing or other waits. For the longest interval also report
approximate CPU time summed over all web-process threads and time the
hypervisor took from the whole machine. These coarser counters include
parallel activity. Neither measures the delay of this page. Only the
thread’s run-queue counter measures how long it was runnable but waiting.
Charge every frame independently against the 30 ms
work limit. Replay single 30 and 60 ms overruns and inject a real 60 ms
stall at the first reading and in the wheel after warm measurements.

Log every interval. At 3×, fail a 45 ms or longer gap matched on a
second visit, including at the press and the final handoff. A matching
gap in the zoom cruise need only reach 30 ms. A 30–44 ms cruise
callback can confirm another cruise stall. If the pose advanced and
two submissions inside it and all overlapping native intervals prove
continuous delivery, it cannot confirm a tap or handoff delay. Require
both other visits to stay clear at that boundary. Keep matches across
phases for gaps of 45 ms or more and for every display check. Replay
the 49 ms tap against a 40 ms third callback and break the pose, the
delivery and the second tap independently. Keep the tighter peak
limit below 60 ms there. Replay the observed 74 and 54 ms pair in both
orders with zero page CPU. Apply the individual and recurring wall
limits independently to callbacks and WPE delivery, including both ends
of the recording. Reject missing, unordered or mixed-surface recordings.
For native zooms compare successive **buffer** intervals from tap to
handoff. Two late callbacks with an intervening sequence of on-time
frames need not mean two slow paints. Replay both this case and a stall
in delivery despite smooth callbacks.

Use the same cruise phase on each clock, from the second callback to
the penultimate pair, classified by interval midpoint. A buffer queued
before the tap cannot move the start of cruise. During native zoom only,
distinguish a late callback from a missing paint. Require at least two
submissions strictly inside the callback and every intervening gap,
including both ends, below 30 ms to establish continuous delivery.
In that case retain the four-refresh callback recurrence check, the
three-visit warnings, cross-density comparisons and every hard limit.
The 45 ms delivery check always applies. A single submission, a 30 ms
hole, the tap, the return handoff and script-driven scrolling receive
no such attribution.

Require 30 callbacks and 30 submitted buffers per second of launch.
During native flight, compare a 45–59 ms callback with both the sampled
camera and buffer clock. Only a moving camera with two interior
submissions and **all** overlapping delivery intervals below 30 ms
can account for a late callback. Exclude the first and last two gaps.
An unexplained repeat still fails, as do three matching late callbacks
even with timely buffers. Replay a 46 ms gap and a 45 ms gap. Break
the camera, the timing, the tap, the delivery rate and each bracket.

When both consecutive native intervals take at least
30 ms, use their shared boundary as the time of the pair. A repeated
pair fails even if the third interval speeds up. Exercise the 35, 41,
40 ms opening against its 34, 40, 19 ms replay.

Retain the three-visit check for a single 30 ms cruise onset. Report
a repeated 30–44 ms callback gap as continuous native delivery only
if **every** matching warning on **all three** visits has two submissions
inside it and every full buffer interval it overlaps is under 30 ms.
Include both intervals straddling the endpoints. A missing bracket or
a single slow delivery on any visit fails this test. Replay the 38 ms
callback spanning the 49 and 68 ms commits and break each visit in turn.
Keep the independent callback limits, the 45 ms recurrence trigger and
the cross-density check. For a shorter isolated cruise delay recurring
on two visits, also compare
with the same CSS viewport at 1×, a ninth of the raster area. Match
against either original midpoint, using the same drift window each time.
A match here is an additional failure. Exercise visits two refreshes
apart with the comparison a further two refreshes along, in both orders.
A cold comparison starts another fresh process with empty caches.
No lower-density result can clear a phone-density failure.

**Compare marginal callbacks on the same hosted machine**

A hosted candidate or probe push can refer two marginal misses to
[the comparison](test/comparison.py). The first is a launch averaging
over two refreshes per callback but still reaching 25 callbacks per
second. The second is a recurring callback delay during a launch or
zoom where every matching interval is 30 ms to under 60 ms. Keep all
other checks absolute, including all WPE delivery limits, page CPU,
consecutive gaps, cold isolation, peak limits, cross-density failures,
movement, presses, loads, functional checks and controls.

Finish the candidate before preparing a reference. A clean job or a
hard failure needs no reference. For a marginal miss only, [build
main](test/reference.py) once in that job. Require its SHA to match
published Pages, the locked build and a strict ancestor of the
candidate. Use the same browser, scale and viewport. Each affected
cold visit gets a new process and empty caches. Warm visits follow
the same keyframes in a separate process. Pair visits in order.
Require the published launch mean to be at least as slow, or a
distinct published callback at least as late within three refreshes
of each matching midpoint, on the same action and in the same zoom
phase (start, cruise or handoff). Reject missing or
invalid comparisons. Report the measured values and added time.
Never transfer timings between runners, even at the same revision.
Promotion reuses the exact candidate and runs no new comparison.

For every opening, require the first animation callback within 55 ms
of the click, including its handler. Test a single 56 ms first interval
with a 1 ms handler on the cold
opening, warm opening and warm reopening independently. Each must
trigger confirmation even when the mean, p90 and general maximum pass. Limit the
launch to 1.6 s and each wheel transition to 900 ms. Require distinct
camera or craft poses. During each opening and return, sample the
computed craft transform. Measure from the click to the first callback
showing more than half a CSS pixel of translation from the parked pose.
Reject both a stationary craft and one that first moves after 130 ms,
even with a full sequence of timely callbacks. Also require a measurable
change in the scale of the hull within two callbacks, independently of
how far the vehicle translates during that zoom.

After each trip, dispatch a touch pointer press without opening the
wheel. Check its highlight through computed opacity. It must appear
synchronously within 16 ms, remain through the next callback within
50 ms, and disappear on cancellation. Test delayed and missing feedback
and a highlight stuck after cancellation. These clocks measure style
and callback availability. The painted poses are checked separately.

The short row selection has its own 50 ms mean and 600 ms limit.
Also bound warm callback p90 to 50 ms for each journey’s ascent,
its two openings together and its two returns together. Never subtract
idle time, discard slow samples or retry a failure.
Inject a 225 ms input stall after measurement and require the sampler
and budget to catch it. Inject a failing subprocess in `test/workers.py`
to check propagation through the harness and wrapper.

When profiling mobile WebKit, record the device scale, idle intervals
and elapsed time of stalls on the same viewport. Compare the same input
sequence and inspect the launch at the first reading and control reveal.
Use the phone tests to guard the planet texture size, the persistent rail
fade and the two independent control layers. Real WebKit runs on a
software renderer can include long waits for pixels even with short
input handlers. Chromium draw events and WebKit callback times measure
different parts of the frame.

Check layer paint counts too, including the title, start button and cable. Check
the title and control fades against the camera position. Inspect styles at rest, during
launch, travel and scenery motion, through the pullback and at the
ending. Run mask and transform mutations outside the timed samples.
Restoring the sky mask or dropping the transform hint on the cab or
map frame must fail even under budget. Keep the planet texture within
40% of a full-height sky (60% for short skies). Check the visible drop
of the horizon towards the edge and reject a flattened globe even
when the texture has the right dimensions.
Keep both axes below the Chromium tile replacement threshold through
full zoom. Restoring the old texture size must trip that guard.
Check the ink at both lower corners and the bottom edge throughout the pan. Leave distant
flights and the final map caption out of layout during launch. Fade
the planets together and the two corners separately. Check that the camera zoom stays local to its layer,
the hidden flights pause and distant milestones stay outside the wheel
as it unfolds. In both journeys, opening must preserve the scene's
stacking order and reuse the parked folds and fades. Rows beyond the
rim must stay transparent without an animation. Check the committed
row stays centred when native snapping resumes, including on short
screens. Moving the cab, planet and star field must reuse their
pixels, and Bifrost may repaint the trail only within the rail until the
pullback. Check that entering the questions never reads pixels back to
prepare the lettering. To investigate a hitch, run the journeys in a
headed browser and compare dropped frames, draw gaps and raster tasks
over the same route and viewport.

#### Which timing checks pay for themselves

Review the complete trace when a candidate fails, including warnings on
other journeys. A smaller drawing surface reduces both the page’s work
and the software renderer’s work. A faster 1× trip cannot distinguish
the two. For example, Bifrost’s second callback took 56 ms twice at 3×
and 41 ms at 1× in [#441](https://github.com/bumbleblym/functorium/actions/runs/52711429678).
It later reached 64–66 ms. Preparing the sky reduced it to 22 ms twice
in [#444](https://github.com/bumbleblym/functorium/actions/runs/52715417979).
Keep the second frame inside the budget. Treat a narrow margin as a
reason to investigate the scene.

Across those four candidates the seven 3× cold Mondrian launch traces
averaged 17.7–28.8 ms per callback. The slowest left 4.5 ms to the
two-refresh mean limit. Keep that floor for sustained motion. Count
visible first use, including shader compilation, against the cold trip.
The renderer determines the cost of a shader, but the page determines
when to introduce it. Paused poses may prime only the separate warm run.
These measurements describe Linux WebKit. Measuring an actual phone
requires a separate device trace.

The table covers all 22 [CI](https://github.com/bumbleblym/functorium/actions/workflows/ci.yml)
candidates on 30 December 2026 through #444. Exclude promotions and
count a candidate once per failing bound in its browser logs. Checks
can fail together and an earlier failure can prevent a later verdict.
The 18 rejected revisions used 6h32m26s summed over non-skipped jobs.
Since [#434](https://github.com/bumbleblym/functorium/actions/runs/52684635542)
made hosted timing authoritative, six of nine candidates failed,
costing 2h11m05s across jobs. All six included recurring WebKit delays.
A rejected matrix's entire cost cannot be attributed to any one check.

| Observed bound | Rejections | Decision and regression caught |
| --- | ---: | --- |
| WebKit recurrence | 10 | Keep. Five were the only failing category. Include tap sequences that disappear in an average. |
| WebKit 80 ms frame and 59 ms zoom cruise | 8 and 3 | Keep. A large peak at any phase and a hitch in steady motion warrant independent confirmation. All eight absolute frame rejections predate the isolated-peak rule. |
| WebKit 50 ms directional p90 and launch mean | 5 and 2 | Keep. They catch sustained unevenness or low throughput across a whole action. All five p90 misses preceded [#432](https://github.com/bumbleblym/functorium/actions/runs/52678326939). |
| WebKit pose floor and fixed frame count | 2 and 1 | Keep actual motion. Replace a fixed count with completion and samples per second. The old count rejected 46 timely samples of the shorter flight. |
| WebKit lower-density confirmation | 1 | Keep as extra evidence for short, isolated cruise gaps. The Classes confirmation recurred even on the smaller surface. |
| WebKit navigation and Firefox first byte | 5 and 2 | Keep. A late response and a late reading are separate reader costs. |
| Chromium transition | 1 | Keep. It alone caught a handoff freeze. |
| Other load and interaction limits | 0 | Keep transfer size, time after receipt, overall load, pan and switch checks. A fast server can mask late content or expensive interaction. |
| Other callback, draw, CPU, press, movement and action limits | 0 | Keep. Delivery, visible movement, input feedback, work per frame and time to finish can each regress independently. Exercise with injected stalls, missing draws and stationary poses. |
