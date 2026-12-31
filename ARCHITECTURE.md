# Functorium architecture

[Run and build](README.md) · [Design rules](DESIGN.md) · [Testing](TESTING.md)

## Data flow and ownership

The [Cabal library](src/Functorium.hs) owns stable identifiers, declarations,
operations, laws and references. [The exporter](catalogue.mjs) produces
four static JSON documents. The browser needs no application server.
Keep pixel layout, camera and interaction state outside this interchange boundary.

Identify each work by a distinctive title-based key and credit all authors
in publication order. Match reading notes and page numbers to the linked
edition. Keep section links with their source. Derive a study’s sources
from its providers, laws and constructions. Keep implementation background
in [References](REFERENCES.md), outside the exported catalogue.

| Document | Source and interpretation |
| --- | --- |
| `catalogue.json` | Class declarations, packages, presentations, law index and operation atlas. The complete publication stays available as a download. |
| `operations.json` | Standalone projection of the cube cells in the atlas. [Operations](src/Functorium/Operations.hs) derives signatures from coordinates. [Ty](src/core/Functorium/Ty.hs) defines and renders the syntax. A bare operation encodes structural fields. [Model](src/Functorium/Model.hs) selects the first binary provider as the primary link to Orion. |
| `guide.json` | [Guide](src/Functorium/Guide.hs) links each operation and unit to all its providers, sources, diagram paths and examples. The build embeds marked definitions from [Constructions](src/evidence/Functorium/Constructions.hs) so the displayed code is what Cabal compiles. |
| `comparisons.json` | Standalone projection of the atlas pairs and interactions. [Edges](src/Functorium/Edges.hs) enumerates differences. [Interactions](src/Functorium/Interactions.hs) attaches evidence to groups of operations independently of adjacency. |

The web build separates the findings in `frontier.json` from the common
model in `views.json`. Repeated instance, trial and context columns use
dictionaries. One table holds the instances of all classes, keyed by owner.
Split the display text on the owner’s spelling and join with the same string
on decode. This shares repeated type fragments without interpreting them. [The decoder](web/columns.js) preserves row order and
distinguishes absent fields from explicit nulls. Reassembling both assets
must reproduce the entire catalogue. [The application](web/app.js) loads
the Frontier module on entry and checks the route again before drawing.
A direct link starts those downloads with the common model.

[Evidence](src/Functorium/Evidence.hs) records a class, the exact closed
type it supplies and a named Haskell witness. Seed one [reduction graph](REDUCTION.md#search-and-matching)
with every reified method, cube operation and unit and the additional closed roots in [Shapes](src/Functorium/Shapes.hs). At build time,
[project each component](src/evidence/Functorium/SignatureIndex.hs) onto
its cells. The [index splice](src/evidence/Functorium/SignatureIndex/Compile.hs)
reifies the method signatures and runs the catalogue search once. It
stores the seeds, labelled graph, measures, component IDs and projections
in separate literals. The exporter reads the methods, matches and seed positions without
decoding the graph. The component position vector follows the method,
sorted cell and shape roots, including duplicate types. The evidence
suite reads the same index and checks every vertex and edge. Graph
references use positions in the sorted vertex table. Decoding a bound
variable checks its position against the enclosing scope. Each literal
must round trip during compilation.

Each method in the component supplies each of its cells.
For example, `Alt` and `Alternative` both provide choice. The inspector
lists them at that operation. The graph retains curated extensions with
their reasons and curated analogies between classes.

A method may
match multiple cells in its component only if all are canonical.
A cell is canonical when its variance’s base class (`Functor` or
`Contravariant`) supplies its closed type. Link each class once, with
the base class first. State the laws
that force coincidence without inferring agreement between implementations.

### Atlas

[Atlas](src/Functorium/Atlas.hs) gives each weak component one operation ID.
The public key uses a categorical cell, qualified method or shape name.
Each qualified method remains a route to the component even after
a merge changes the public key. A node has a display signature. Each provision edge also keeps the class,
witness, declared or derived basis and its own signature. Its `owner`
maps each class parameter to the corresponding argument in that
signature. For example `irepeat` fixes the index and maps the constructor
parameter to the second variable. Read a derived owner from the class
constraint on the [quoted witness](src/evidence/Functorium/Witnesses.hs).
Find that parameter in the explicit `forall` and take the binder at the
same position in the catalogue signature. Witness names are local. For
example, `zip'Representable` calls its constructor `h` and the pairing
signature calls it `f`. The evidence suite independently reifies the
compiled declaration and pairs up its binders with the signature.
Keep all declared methods in a component. Omit a derived edge if that class already declares
a method there. For example, Functor supplies product strength through
fmap. Its separate construction still passes the evidence checks.
Class nodes live in `concepts`. Orion reads direct GHC constraints
from `atlas.superclasses`. Each edge carries the local binders and
ordered arguments as well as the rendered constraint. A `classParent`
has no local binders and only bare variables as arguments. Follow only
these edges in the class view and when resolving inherited methods.
For example, Bifunctor retains `forall a. Functor (p a)` in its header
and the atlas. This says nothing about a Functor instance for `p` itself.
Only authored links appear in `relationships`.
Preserve the reason on each extension. Each interaction links its
obligations and both round trips to book laws at the specified carrier.
The decoder checks the references. A disagreement is a projection of
a shared equation and its failed observation at that head. In either
order a missing observation leaves the comparison open.

### Parallel slots

[Slots](src/evidence/Functorium/Slots.hs) groups methods by the value
type with owner parameters aligned by position, locals by first use,
and residual predicates retained. The owner's kind includes the variance
entailed by its dictionary. Local arrows keep only their arity. Adapter
selection can forget direction, but the resulting roles remain indexed
by variance. Subkinding relates the roles. Running a Functor trial for
an invariant operation needs independent evidence on that carrier. Each declared method has
one native bag. An adapter may offer it again at another type. Applying
a binary lift to `(,)`, or mapping `(,)` before application, exposes
a pairing. Choice and These-valued alignment have different outputs.
Each cube coordinate names its actual methods in witness order. The
reader projects their classes once per cell, including derived witnesses.

[The report](src/Functorium/Parallel.hs) takes direct references from
the checked book, including mixed equations across slots. Each pair
has zero or more such laws, independently of any substitutions. The
checker transfers a method at its law owner's parameter only. It keeps
fixed and local receivers distinct, checks surviving dictionaries and
emits a Haskell binding at the destination class. The report consumes
only the transfers checked by both the term checker and GHC.
The checker also checks operation-valued arguments of law sets against matching
method signatures. This supplies typed questions. A result needs a
separate experiment, linked by the existing model or slot-run identity.

The list experiment uses GHC's actual methods and all pairs of lengths
from zero through four. The classifier requires exactly one matching
table among addition, multiplication, minimum and maximum. The first
two are arithmetic and the last two idempotent on counts. An abstract
slot has no unique count. A method without an applicable list dictionary
or a binary list interpretation stays unclassified. Counts describe
the measured carrier and do not prove a law about elements.

Compare traversal signatures by varying the effect predicate. A family
law of the form `walk C ≡ C` also requires the effect at `C`. In
particular `crosswalk` at Align shares the traversal shape, but the
identity law cannot be inherited unchanged. Identity lacks an Align
instance and no total `nil :: Identity a` exists for arbitrary `a`.

The [book](src/laws/Functorium/Law/Book.hs) groups pure statements
and type signatures by class, presentation or transformation set.
A name is local to exactly one owner. Class equations use methods.
A presentation owns an equation exactly when the equation constrains
a primitive it supplies. The identity of a primitive includes the
dictionary that implements it. The same term at a different
dictionary needs its own typed witness and provenance. An extension
that inherits a primitive unchanged inherits its obligations too.
Only the additional equations belong to the extension.

The [record](src/laws/readings.json) has one reading per public module or pinned document.
Package descriptions and READMEs are roots alongside the modules.
The declaring modules from GHC seed the inventory. References from
readings add modules transitively. A cited document awaiting review has
a pin and an ID in the unread register. A passage belongs to a specific
site in a reading, including instance documentation. A re-export may
give the original module and version where the words occur.

The [GHC projection](src/laws/Functorium/Law/Check.hs) elaborates the
book. Only the term supplies operators, fixities and reference spans.
The printer uses `≡` for equality. Changing a reading reruns the audit
without regenerating the type witnesses.

An independent source check finds the verbatim passage at its line in
the package set’s sources. Cabal supplies the source directories. Both
base and ghc-internal come from the compiler tree. GHC supplies comment
bodies and the start lines of quoted instance implementations. The
splice checks the raw equation against that passage, the stored
rendering against haddock-library for module docs or the literal
quotation for documents, and the
stored printing against the typed term. Each quoted law attribution
records its attitude and needs reasons exactly when rendered and printed
differ after collapsing whitespace and reading `≡` as `=`. Boolean
`==` stays distinct. [LAW.md](LAW.md) describes the review process.

Functorium's own laws have editorial provenance (`Derived`, `Proposed`
or `Corrected`) and a kind (`Structural` or `Coherence`). They have no
quotation links. The browser shows each documented law once. Hover,
keyboard or touch reveals its quotations and the links derived from
their pins.

[LawExchange](src/Functorium/LawExchange.hs) produces the portable
`lawBook`. Owner blocks hold terms indexed into the symbol table.
A symbol carries its fixity and any special role determined by quoted
identity. Only law sets need an explicit context mapping. A presentation’s
class comes from its equivalence. Modules use the catalogue package
versions. The only authored records are readings. Each Functorium passage
owns its date. The whole release observes one package set, identified by
the nixpkgs revision resolved from the root input in `flake.lock`. Historical
testimony can specify which release it concerns. An introduction may
predate package discovery.
Its date follows the class through renames. Split later claims from that
entry when they depend on newer classes. Check the referenced identities
in every claim against their introduction dates. Sort sets of heads before interning,
preserving the order of arguments within each head. A source owns its words,
links and coverage notes. In `lawBook.facts`, one canonical row per
ground proposition carries its signed attributions by passage number and
the producer’s witness results. The same traversal numbers module, document
and local passages in both readers. Polarity is a coordinate on the row.
Opposite polarities at the same proposition and edition conflict. Different
attitudes need not conflict. A requirement for every instance and a report
about a named instance answer different questions.
The semantic hash pins the index, trial coverage, assessment and
release versions. The decoder checks symbols and method uses against
the declarations and fixities in the exchange. Class, presentation,
package and law-set identifiers are open on input. Unknown names must
resolve inside the incoming release. Local identifiers stay available
for typed declarations. Only the publisher requires the local versions,
vocabulary, GHC witnesses and results. It encodes the model once, runs
the public decoder on those bytes and requires the reconstructed model
to equal the original before writing them. Printer role tags and uniqueness
checks come from the same typed role inventory.

[Model](src/Functorium/Model.hs) projects the book onto the hierarchy.
The browser renders excerpts, credits, equations and reference spans.
A separate Haskell projection derives obligations from the wording.
Support and failure belong to a law at a carrier. Each law has a default
justification for unobserved heads and a result for each observed or
explicitly named head. A counterexample overrides agreement at that
head, whether or not the wording makes it a violation. A check on a
different head cannot raise or lower its level. Only a general
justification can back a general law mapping.

A head key uses the ordered arguments
of a GHC declaration with bound variables renamed by position. Resolve
each constructor by GHC identity through the closure's public exports,
including public `GHC.*` modules. Prefer the defining package or a base
re-export for compiler types. A private constructor has no public address.
Keep all declarations for inference. Only instances with publicly
nameable heads can appear in the catalogue or support an observation. Distinguish same-named public constructors
by package and module, without unit hashes. The same import environment
resolves instance prerequisites and quoted values by GHC identity. Built-in
syntax constructors without a lookup entry require reification and a
public export of their parent in the defining module. The core law checker instantiates each referenced method's declared
`Ty` at its receiver, and each builtin at its reified signature. It unifies
applications, patterns, premises and every side against the law signature,
with rigid outer parameters, fresh uses of universals and lexically scoped
definitions. The splice also compiles the terms under their original GHC
names. GHC checks kinds, qualified constraints (including numeric literals),
higher-rank generality and skolem escape. [The exclusion register](src/evidence/exclusions.jsonl) records each
private head and every unresolved constructor by its diagnostic GHC name.
Those names stay outside the public interchange. The build checks the
register against discovery and accounts for the public and excluded
declarations of each class separately. The declaration label remains available for display
and for locating authored notes. Experiment lookup uses the actual
`Typeable` identity and the same type translation as the declaration.
The search takes its effect carrier from the type of the observation kit.

An observation evaluates the exact proposition named by its witness link.
A report of failure can be reproduced, still unconfirmed, or scoped to
another version. A failure without a matching external report is displayed
as unreported. Evidence at another head or on a different law cannot
reproduce a report. Only evaluations count towards checked support.

[Search](src/laws/Functorium/Law/Search.hs) generates typed probes from
the signature and intersection of eligible class dictionaries. The
splice evaluates them and the authored witnesses separately. Unknown
cases remain outside the measured coverage. See [LAW.md](LAW.md) for
the observation limits and how to review new failures.

Every method in GHC’s
declaration must occur at the class parameter in its own article, or
have a reason in `lawless`. Stale exceptions fail the build too.
Explain repairs, extra instance assumptions and limitations in the notes.
For example, the Alternative equations describe fixed points while
leastness requires an order. A missing law is no evidence of agreement.

A named Haskell type gives the types of the quantified arguments in
order and the common result. [GHC checks](src/laws/Functorium/Law/Check.hs)
each resolved tree against that type in the library build. The signature’s
leading parameters correspond positionally to GHC’s class binders. Derive
the class constraint from the declaration and retain extra hypotheses
such as `Functor t` for some Foldable laws. Instantiate method references
at those parameters using visible type applications. Follow bare
superclass arguments, so `ComonadStore s w` supplies `Comonad w`.
Name any additional instance with `at`, including those in transformation
laws. The inner `id` in `arr id ≡ id` must be the quoted function.
The checker applies a homogeneous function across the sides of an equality, including
equality premises. This works for functions without an `Eq` instance.
The evidence library supplies [types](src/evidence/Functorium/LawTypes.hs)
and resolved method and builtin names. Keep signatures as ordinary
Haskell type synonyms so the compiler need not build a quotation action
for every type node. Type checking establishes well-typedness. Truth,
strictness and leastness still require separate arguments.

The
[core syntax](src/core/Functorium/Law/Syntax.hs) is independent of
GHC, Aeson and the type reducer. A `LawF ref` has a name, a list of
premises and a `Conclusion` with two mandatory terms and any
number of additional terms. Adjacent terms are equal.
Reject duplicate law names within each class, presentation or law set.

For instance, Arrow’s identity law is
`Law "Identity" [] (method "arr" :@ fnId =:= method "id")`.
A term is a variable, natural number, reference, application or lambda.
`ForAll` binds the law variables. `Define` binds a local name after
checking its body, so `both`, `route` and `none` carry their actual
definitions. `Assuming`, `Strict` and `Transformation` record
conditions. Premises scope from left to right. A lambda binds only
its body, including through lazy constructor patterns. Reject unbound
variables, duplicate binders, unused variables and definitions, and
out-of-scope local references. Use wildcards for unused pattern fields.

A transformation premise gives a law set ID and the transformation
term. The catalogue declares each set once. Substitute the
term for the quantified `t` in each condition. Both sets require
naturality. `ApplicativeTransformation` preserves `pure` and `<*>`.
Traversable1 uses `ApplyTransformation`, which preserves `<.>`.

[Law.Author](src/laws/Functorium/Law/Author.hs) resolves each `Reference`
to a `LawIdentifier`. Shared laws resolve in each presentation’s scope.

- `Method` names a GHC declaration of the class or its ancestors.
  Prefer the class itself. Multiple paths to one declaration are
  harmless. Reject unknown and ambiguous names.
- `Qualified` names a declaration explicitly. `At` also selects the
  instance parameter when the default scope cannot supply it, as in
  Lookup’s reference to Indexable.index.
- `Presented` names an operation of this presentation. Its class comes
  from the equivalence link, including when its source is a paper.
- `Function` selects a [GHC quotation](src/evidence/Functorium/LawNames.hs).
  Key each quote by its defining module and occurrence, and each
  method by its class and occurrence. Reject duplicate identities.
  GHC supplies constructor arity. Matches require the exact field
  count. Terms allow partial application. In `arr id ≡ id` the argument denotes function identity
  and the result denotes Category.id. In `first (arr f) = arr (first f)`
  only the first occurrence denotes a method at the abstract arrow.
- `LocalName` refers to a preceding definition.

The core printer uses GHC’s declared fixities and default fixity for
symbolic names. It renders saturated operator applications infix and
partial applications as left sections. A lambda that supplies only the
left operand can render as a right section if its variable is absent
from the right operand. Equal precedences require compatible associativity
on the appropriate side. At the root of a conclusion side, group a
nested use of the same operator when another side nests it in the
opposite operand. Look through a lambda in that slot, as in the bind
law. Leave deeper chains and premises at ordinary fixity. Exclude quoted subtraction from right sections.
Match subtraction, tuples, function composition and function identity
by their quoted references, including when checking for inverse laws.

The [codec](src/laws/Functorium/Law.hs) exports `premises` and `terms`.
Each node has a `kind` and its children or value in `contents`. Derive
`equation` by rendering and `identifiers` by folding in tree order,
including repeated references, constructors and local uses. In an
application the operator precedes its operands. In display order, `spans`
contains literal strings and `[identifier index, token]` pairs. This
lets the web view label methods, constructors, functions and local
definitions by identity even when two printed names coincide. A tuple
can use a comma for its constructor. The Aeson decoder checks binding,
references and the dictionary against the exchanged owner blocks. The web projection
also derives `leftInverse` from the tree.

The atlas recognises a left inverse only in an unconditional equality
whose left side composes two references with function composition and
whose right side is function identity. The strong pair requires both
directions with the right class and methods. No phase reads names or
mathematical evidence back from the displayed equation.

Resolve display names separately from route keys. A cube method named
for its class can name a cell with the same normal form. Guide conversions
identify the class and method separately from the rendered title. Only a
method in the binary component can supply its conversion name. Its class
must document at least one operation and every documented operation must
be symbolic. This excludes unit conversions even if a class provides both
maps. Coordinates select the guide examples. Provider order still controls
the primary link to Orion. Rank the remaining presentations by structural
name, mapping action, other slice coordinate, unit and method, preferring
introductory methods. Break ties by name and type together.

A slice owns its layout. Cube cells reference two nodes independently,
one for the binary map and one for the unit. They keep the ordered
providers of the exact types. The two charts contain signed-axis choices
encoded as bits and undirected flips between cell occurrences. Retain
every occurrence, even when several refer to one component. The
operational Y flip is the polarity mirror. The Z flip at fixed variance
is the converse. A strong example needs both round trips for both the
binary maps and units. Units with source `Void` or target `()` are free.
Their construction needs no class dictionary.

The other six slices have one row per component with a signature in the
stated shape. For example application and pairing share an ID, as do
product strength and fmap. Two tables discover coordinates from methods
via the [shared graph](REDUCTION.md).

- Distributive laws exchange `t (g a)` with `g (t a)`. The class owns
  `t` and some residual class predicate must constrain `g`. Additional
  constraints and binder order do not affect membership. The element
  stays unchanged. A mapping argument can contract, as in traverse or
  collect. An additional index in itraverse prevents this contraction.
- Fixed functors admit a constant `e`, a reader `k → a`, or `[a]`.
  The index may depend on the class, including `Rep f`, `Key f` and
  `s → s` for peeks. Both peek and trace have the reader shape of index
  after argument exchange. The contravariant index and tabulate take
  `a` as reader input, so neither qualifies. The list must carry `a`
  directly. `toKeyedList` carries pairs and `toNonEmpty` uses another
  constructor. Lax points into the functor, oplax points out.

In Composition, join and pure are lax. A provider of opposite coordinates
in two components qualifies as strong when it declares both inverse
directions for those methods. Representable supplies those laws for index and
tabulate. Base uses the columns for forward, backward and two-direction
actions. A constructor supporting both polarities requires both mapping
dictionaries together, as in phantom.

[The browser](web/data.js) indexes every provision in both directions
before applying any filter. [The inspector](web/atlas.js) draws the
selected class’s outgoing provisions alongside the stable superclass
plane, including operations with no slice. Select an operation to see
all its providers across pages and highlight the visible ones. The
`slice` and `op` parameters retain a table and component. Cube points
still use their original categorical routes. A `selected` class can
accompany a slice, independently of its current camera. Changing cells
preserves this selection and the highlighted provisions across reloads.

### Class declarations and instances

The [Cabal project](cabal.project) builds four packages in dependency order.

| Component | Responsibility |
| --- | --- |
| `functorium-core` | Signature syntax, kinds, variance, finite scopes and reduction. Uses only `base`, `containers` and `text`. |
| `functorium-evidence` | Imports the ecosystem, reads GHC declarations, projects signatures and quotes witness definitions using the compiled guide constructions. |
| `functorium-laws` | Owns the law book, source readings, resolution, type checking and law codecs. |
| [`functorium`](functorium.cabal) | Combines those declarations with teaching material, operations, witnesses and JSON codecs. Re-exports the signature API. |

The [class selection](src/evidence/Functorium/Identifiers.hs) records
each quoted GHC name with its public module and package. From those
resolved names [generate](src/evidence/Functorium/ClassNames.hs) both
`ClassId` and the input to the [reading](src/evidence/Functorium/Reading.hs).
Distinguish homonyms by GHC identity, including re-exports.

Before any instance query, [generate imports](src/evidence/import-modules)
from one `ghc-pkg dump` of the build database. Import every exposed
module in the dependency closure of the [evidence roots](src/evidence/functorium-evidence.cabal).
Sort the imports and retain the exact installed unit IDs from the same
walk, including GHC’s unversioned names for wired-in units. Check every
global name in each instance head and context against this set before
collecting constructor roots. Loading an interface for the implementation
can otherwise introduce its own instances, such as `Functor VarianceF`.
Package qualifiers distinguish
duplicate module names. Cabal hides transitive dependencies, so the
evidence library declares import access to the closure as well. When
updating the lock file, check for new packages in that closure.
Explicit imports
select the public constructor spellings and representations available
for variance inference.

For each class,
[read](src/evidence/Functorium/Reify.hs) its parameters, quantified
superclasses, functional dependencies and all method signatures with
`reify`. Ask `reifyInstances` for the same class with a distinct fresh
variable at every parameter. An [instance declaration](src/evidence/Functorium/Inventory.hs)
keeps the complete argument list and its context in one scope. For example,
`Monad m => Arrow (Kleisli m)` shares `m` between the prerequisite and
the head. A quantified prerequisite binds its own variables locally.

Freshen each local binder against its outer scope before reading
occurrences. Preserve variable prerequisites such as `a => Monoid (Dict a)`.
For a projected method, combine the directions supplied by all catalogued
predicates on the same bare constructor, including local parameters.
The first reading must already contain every instance in scope.
Sort declarations, superclasses and instance heads by qualified GHC
names before comparing with a second reading in reverse source order.
Orphan instances outside the imported environment remain out of scope.

[Context comparison](src/evidence/Functorium/Contexts.hs) groups public
instances by head key. The same first-occurrence substitution renames
each context across the entire argument vector. An assumption or equality
can match itself. A declared dictionary also supplies its superclasses,
with arguments projected along each plain parent path. Compare both directions
on direct superclass and class relationship edges only. Each row names
the head, endpoint classes and declaration occurrences within the head,
and gives the missing requirements or the reason it was not compared.
This is superclass entailment only. It performs no instance resolution
and reports quantified constraints and variables outside the shared head as not compared.

A candidate does not establish a separation. A model must match that
head, direction and contexts. For pairs, exhaust the two-element
left-projection semigroup and run the pair application at that carrier.
Failure to find an identity for this operation rules out a compatible
monoid. This says nothing about an unrelated application on the same type.

[Encode](src/evidence/Functorium/Encoding.hs) the complete reading into
one byte string at compile time. The splice checks the round trip and
emits one shared value decoded on demand. Constructor tags are local
to the build. Only the catalogue JSON is a public interchange format.

[Catalogue projection](src/Functorium/ClassEntry.hs) emits one edge per
direct superclass and renders the class header, selected methods and all
publicly nameable instances. The documentation supplies examples and notes. Match a note
by class and ordered head arguments after renaming variables in order of
first occurrence. Report a missing or ambiguous match. Two examples of
`Kleisli m` can annotate one general instance. Preserve its constraint.
Show annotated instances first and keep the remainder available in the
inspector and in search. Mathematical presentations keep their own examples.

The build records the installed package versions for source links. The
lock file pins the published build. A local build can expose different
declarations, such as `Zip` as the parent of `Unzip` in semialign 1.3
and `Functor` in 1.4. Lay out the corresponding graph.

### Derived provisions

The derived provisions form a curated lower bound. Keep at most one
derived edge for each class and component, preferring the first curated
construction. Check every underlying witness at its exact cell.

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
| `NoChosenValues` | Inspect the declaration GHC compiles. Allow its arguments, methods of the class or its superclasses instantiated at the witness’s own constructor, and explicitly trusted constructors and polymorphic combinators. | A literal, arbitrary constant or unapproved helper can introduce a choice outside the inputs. A type alone cannot exclude that choice. |
| `Minimality` | Remove the candidate once. Reject it if another provision of the class or any direct or transitive superclass supplies the exact same closed type. | Both declared and derived provisions count. Sharing a component alone cannot make another cell redundant. |

Recover each method’s instantiation from the quoted definition using
fresh variables for polymorphic uses and rigid variables for the
witness. Solve the application equations before checking the owner.
Each constraint of a method or trusted combinator contributes a use,
including predicates on method-local variables. Solve the predicate
and the occurrence’s type with the same fresh variables. Require an
allowed unary class at the witness parameter. For the local Functor
of `distribute`, also check two structural instantiations against the
witness signature. Function strength carries its domain `c` unchanged
in `(->) c`. The unit construction carries the supplied `()` in `Const ()`.
These cases do not license a general Functor dictionary. Reject other
constraints, unsupported syntax and undetermined parameters. For
example, `distribute Nothing` requires Functor Maybe even when the
Distributive dictionary is correct.

For example, [`liftR2 (,)`](https://hackage.haskell.org/package/adjunctions/docs/Data-Functor-Rep.html#v:liftR2)
reads both inputs at the same position. Reading the second at `not i`
is still parametric in the elements, but requires `Rep f ~ Bool` and
chooses a permutation that `Representable f` does not supply.

The structural check trusts the listed primitives. Minimality is relative
to the recorded provisions and superclass graph. Parametricity alone
proves neither minimality nor coherence with a unit.

### Guide and signatures

The guide keeps `operationClasses` and `unitClasses` separate. Only an
operation provider can be the primary link to Orion. The mapping class
supplies variance even where neither list contains it. Keep a graph
extension distinct from a class that supplies a unit. Scope compiled
examples to one signature using the canonical operation name or the
unit construction key selected by the guide.

### Kinds and variance

A type applies a head to ordered arguments, quantifies over a
[context and body](REDUCTION.md#qualified-types) or forms a least or
greatest fixed point. A name is free when no enclosing
binder declares it.

[Polarity](src/core/Functorium/Variance.hs) chooses one direction, `Positive` or
`Negative`, for an operation or reduction. Each kind arrow records a
`Variance` (`VarianceF Bool`). `index` asks whether a direction is available
and `tabulate` builds both entries from one function. `toVariance` selects
exactly one action. The catalogue keeps the variance names. When
indexing a method, follow each unary class parameter through superclass
applications that pass it unchanged. Reaching `Functor` supplies the
positive action and reaching `Contravariant` supplies the negative one.
A parameter with both actions has variance `Phantom`.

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

Collect named constructors from the types in the class and instance
declarations, including method constraints and instance contexts.
[Identify](src/evidence/Functorium/Constructors.hs) them by GHC name.
For display, prefer an unambiguous public spelling and qualify collisions
by module or package. [Read kinds and roles](src/evidence/Functorium/Constructor/Infer.hs)
once per head. Specialise polymorphic kind variables to `Type`. Promoted
indices in instance listings remain rigid syntax.

For data constructors visible at the splice, compose paths from fields
to each parameter and join across occurrences. Start recursive references
at `Phantom` and iterate to stability in the finite variance order.
Arrow domains reverse the path. Thus `Predicate a` is negative and
`Endo a` is mixed. Unsupported field shapes give no directional guarantee.

[GHC roles](REFERENCES.md#roles) constrain transport. A phantom parameter
can be ignored. A representational role leaves the actions to field
analysis. A nominal role blocks even structural rewriting of its argument.
Keep associated families nominal and distinguish the two `Rep` families.

For an abstract constructor, inspect the same instance declarations.
Each action on its final representational parameter requires one general
instance, `Functor` for positive and `Contravariant` for negative. The
prefix arguments must be distinct variables and the context must be empty.
For example, `Functor IO` supplies a positive action. A conditional
instance remains visible with its prerequisites and grants no
unconditional mapping. The reader queries every class in source order.
It elaborates just the two directional classes against the initial kinds,
then elaborates every declaration against the solved kinds. The reverse
reading repeats both stages independently.

[Kind inference](src/core/Functorium/Ty.hs) uses binder declarations, named
constructors and built-in formers. Each application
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
| `KClass` | Infer every type argument in scope. With a class table, require a known class, the declared arity and a subkind of each parameter kind. | Functorium’s predicate syntax |
| `KEqual` | Both operands have the same inferred kind. | Functorium’s equality syntax |
| `KQuant q` | Check the predicates in the extended scope and the body at `Type` under the group of binders. Return `Type`. | Def. 5.16, K-All for unbounded universals. Functorium extends this check to existentials. |
| `KFix fp` | Bind one recursive variable at `Type` and check the body at `Type`. Return `Type`. | Functorium’s rule for μ and ν. The reducer checks positivity separately. |

`subkind` accepts a comparison when either rule admits it. Equal kinds
satisfy `KRefl`. For different arrow kinds, `KSub` can still admit the
argument. For example, a covariant constructor can fill an invariant
slot. The function former has a negative input and positive result.
Applying it twice implements K-Arrow through the ordinary argument check.

### Signature reduction

[Signature reduction](REDUCTION.md) describes the representation, rules
and assumptions behind signature comparison. It explains why
[the copying rules terminate](REDUCTION.md#termination-of-the-copying-rules)
on catalogue signatures and how [search](REDUCTION.md#search-and-matching)
connects methods to cells.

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
same tokens are available to Orion, comparisons, catalogue search,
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
both documents. It resolves system appearance and persists explicit overrides only. [app.js](web/app.js) binds
the theme button and owns selection, history, dialogs and page transitions.
The [article renderers](web/articles.js) share section definitions across
the Orion inspector and Gemini columns. They take their selections and
disclosure state as arguments and can render the complete text without
a browser. Build every numeric noun phrase through `prose.count` in
[markup.js](web/markup.js), including the verb and any part of a total.
Supply a singular noun phrase with the head last. The total determines
both the noun form and agreement of the optional regular verb. Reject
plural inputs even for totals other than one. Invariant nouns keep their
shared form. The [English rules](web/pluralize.js) ship with the site.
Keep code, quotations and dates in their semantic elements so each keeps
its own notation.
Use the catalogue kind to choose headings, including when a class and a
presentation appear side by side. A focused search field exposes
its active result with `aria-activedescendant`.

The count check follows the same URL reader as a visitor. It observes
each page's DOM, including labels and lazy content. Browser parsing
resolves character references before the check. Source passages keep
their original text, including literal values from witness inputs.

## Findings

[Research](src/Functorium/Findings.hs) records a subject, proposition
kind, basis and dependencies for each additional explanation. The exporter
resolves citations and checks derivations and [experiments](src/evidence/Functorium/Experiments.hs).
Infer each conclusion, its free generators and its required hypotheses
from the proof tree. Match the whole list against the note’s statements.
Word cancellation consumes an equality with a nonempty common prefix.
Pointwise choice splits on every subset of present variables and compares
the selected variables themselves. A finite experiment or a prose argument
cannot promote a note to proved. Experiments
report domains and case counts, including the first separating input
when disagreement is expected.

Each note owns exactly one placement. A fold or context names its headline.
An exclusion gives its reason. Corrections belong to Errata. There is no
second inventory of cards. The [review](src/Functorium/review.json)
identifies corroborating trials and two different citation relations.
A source stating the result makes it a rediscovery. Related work supplies
only part of the argument. The [index](web/findings.js) adds observed
refutations once per law, grouping carriers by head and connecting a
reproduction to its report. The strongest direct evidence determines
the status of each claim. Evidence for a consequence cannot establish
a stronger headline. A passing sample describes only those inputs.

Errata project the correction reasons at the pin and the linked prose
clarifications. All equations, methods and edges remain available as
context even without cards. Neither their identity nor the spelling
of an identifier determines novelty.

A signature has two projections. Matching keeps the canonical Ty.
Display restores owner names by dictionary position or witness binding,
including rigid parameters, then names local variables by kind in order
of occurrence. Preserve lexical scope across nested quantifiers. One
bag can therefore have several display signatures.

The two Frontier journeys share a [camera](web/elevator.js) and
[selector](web/transit.js). A single altitude determines the
vehicle’s pose, its surroundings and the reading. During a button launch
the browser interpolates their paths on one document timeline. Commit
the native scroll position once at landing or interruption. During a
manual return the reading scrolls natively. Project the same path onto
its scroll timeline, with a direct scroll handler for engines without
that API. Script callbacks may update control availability and scenery
without pacing the launch. Keep the dock and
horizon together through the launch. The cab reaches Carriers still
on its gantry. The ship leaves its pad for the first milestone. A
single camera projection drives title, rail, planet, landing and controls.
Measure the reading and the control anchors on reflow. Project the hull
from the same pose for the close-up, including during a partial ascent.
The monotone star road can pass through a window at the ship. Only the
final constellation needs a new curve. Keep the moving scene on separate
layers so advancing one element never requires repainting the entire sky.

The selector names the current stop. Its native list stays in layout
between visits, on a plane above the readings. Opening it leaves the
journey's stacking order intact. Prepare the row folds and fades before
the tap. Before the first zoom reserve one surface per itinerary,
Bifrost’s small ship or Mondrian’s backdrop including its shaft.
Keep the fading sky composited through the open list and release
both hints on return. Only the hull and track depend on the live scroll pose.
Run all effects on the same document timeline so reversal and resize
preserve elapsed progress. A parked wheel owns no animations or active
controls. Previewing another stop changes
neither the reading nor the committed selection. Confirm places the
camera at the destination under the close-up. Cancel restores the
original view. The wheel and the reading agree on milestone status
even when a future milestone is in focus. Search restores the original
stop on clearing and keeps that stop available on a miss. Preserve
these behaviours for touch, keyboard and reduced motion.

Mondrian groups by claim kind. Within each kind and status, reserve
[module slots](web/modules.json) by finding identifier. Keep every
reservation, even after retirement or a change of status. For new
findings, the level, universe, stance, subject and identifier seed a
choice of end caps. Resolve collisions in identifier order among the
new findings, skipping all reserved slots. Adding an earlier finding,
reordering a page or filtering it preserves existing designs. Derive
arm angles from both caps so distinct assignments differ in at least
two features. Draw the legend with the same parts as the modules.
The hull encodes the kind, the fittings encode support and a star
credits rediscovery. At the top, draw each Question headline once
per shuffle before repeating.

Bifrost uses the same ascent and takes
its stops from the [journey](src/Functorium/journey.json). Each reached
milestone names the topics and views it introduced. A reviewed path and
marker identify the first commit on main that reached the milestone.
Stops follow first-parent history, even on the same day. Prerequisites
come first. The commit date appears beside the name. The revision pins
the full change and the internal definition index, computed from postimage
line spans with external diff and text conversion disabled. Each view
belongs to the first pinned stop whose changed view registry includes it.
This credits Star Chart with the three pages as a group, including Errata,
which also appeared in an earlier, unpinned prototype. Planned stops have
no date and link to the open questions and empty cells they address.
Reserve each planet by milestone identity. Any pair must differ in
at least two of silhouette, rings, moons and surface markings. The ship
follows the tangent at the tip of the travelled path. Pulling back
preserves milestone order and the same constellation throughout
a visit, including resizes and reversals.

An IO observation records each action's trace and result or exception
independently. Two thrown exceptions agree only with matching traces,
types and messages. A partial pure operation outside that observer is
still a failure. A checked contrast establishes its separation on the
stated domain. It cannot upgrade the whole proposal.

## Orion

| Concern | Owner | Invariant |
| --- | --- | --- |
| Identity | Haskell `ConceptId` | A presentation has its own stable ID even when it shares a position with a class. |
| Page membership | `pages` and `locate` in [model.js](web/model.js) | A page contains all declared prerequisites of its slots. Shared prerequisites can appear on several pages. |
| Selection | `readRoute`, `writeRoute` and `choose` | The selected ID drives details. A separate flag controls focus. |
| Presentation | `slotOf` and `graphLayer` | Equivalence records resolve a form to a class slot. Selecting a form adds a ≃ badge and updates the inspector while preserving the class name. |
| Hierarchy | `ecosystem` | A directed edge records an explicit declaration and its original constraint, including quantified constraints. |
| Visibility | `graphLayer` | Package exclusions come from the class occupying the slot and apply to every incident wire. A form retains its own bibliographic source. |
| Highlighting | `prerequisites` | Traverse all incoming hierarchy edges. Keep every edge even when two paths share a parent. |
| Coordinates | `unionLayout` in [graph.js](web/graph.js) | Only page and viewport class determine the coordinates. |
| Viewport | [app.js](web/app.js) | Frame the selected branch on entry to a dense graph. Fit shows the whole plane. Revealing an offscreen target pans only as far as needed. |

Page membership fixes the ordered wire list. A new page or layout rebuilds
the SVG geometry and titles. Focus, selection and package filters update
the existing paths and node states in place.

[model.js](web/model.js) keeps conceptual links separate from the declared
superclass traversal. A presentation can share a class slot without
participating in a GHC constraint. New packages supply provenance and
declarations through the catalogue. Only new concepts require checking
page membership, prerequisite closure and placement.

[Functors](src/Functorium/Functors.hs) contributes unary class notes and
examples to [Catalogue](src/Functorium/Catalogue.hs).
Include declared prerequisites from supporting packages, such as
`indexed-traversable`. A construction via a wrapper belongs among
analogies. It does not add a superclass to the declaration.

`conceptName` keeps colliding names distinct in JSON keys, references and
routes. For example, `Zip` in `semialign` and `Key.Zip` in `keys` have
different parents. Only the Haddock anchor drops the qualifier.

[The layout](web/graph.js) starts with the longest parent paths in the
proposed covering relation. A diamond has a common parent, two arms at
the same rank and a common child. A root fork may close through
several longer paths to a common terminal. Prefer the pair with the
most shared sibling forks. Keep this frame centred and put its terminal
below the other ranks. The Functor page starts at `Invariant` and ends
at `Phantom`. Only actual covering arrows get routes. Retiring labels
use their current parents.

Reflect the two arms around the vertical axis. Reverse the inner siblings
and continue the reflection through uniquely matching parent sets.
Pack each pair using the wider label. On narrow screens stagger a pair in
a crowded rank, keeping both labels between the adjacent ranks. Reserve
outside lanes for long arrows into the join. The initial
camera frames the outer diamond and keeps the entry row in view on short
screens. Explicit selections still frame the selected neighbourhood.

Order the remaining branches in alternating sweeps, using parents on
the way down and children on the way up. Temporary points give long
edges a vote in each intermediate rank. Move a label past its neighbours
only when the move removes more crossings than it adds across the two
adjacent ranks. Leave the mirrored family fixed during these moves.
Place disconnected components in their own columns beyond the outer
diamond and its branches. This keeps the ends of large fans inside
the overview when the reader zooms in slightly.
Diamond endpoints prefer the midpoint of their arms.
Shared endpoints balance the competing midpoints. An unambiguous diamond
such as `Zip` through `Repeat` and `ZipWithIndex` to `RepeatWithIndex`
gets priority over adjacent whitespace. Packing uses actual label widths
and merges overlapping intervals.

Cache one geometry per page and density. Route the union of both edge sets
around the same label boxes. Pack incoming arrowheads in order of
approach angle. Give the longest arrows in a wide fan the highest lanes,
so shorter arrows can turn down first. Route detours through visible
corners, preferring unused corners. Round bends with quadratic Béziers,
subdividing each curve to check clearance and shortening the bend when
necessary. Leave a straight final segment under the marker so WebKit
can determine its direction.

Current shows its own edges and omits proposed-only labels. A toggle
preserves positions, paths and the camera. Clip wires at the viewport even
when one endpoint is outside it. Filters retain slots in the DOM so a focused path can reveal
excluded prerequisites. Comparison suspends Orion and restores the
viewport if its dimensions still match.

Libraries filter by declaring package. Page ownership follows the kind
of the subject parameter, using the largest arity in a multi-parameter
declaration. Algebra has rank zero, Functor one and Profunctor two.
A prerequisite drawn in context keeps its home page.

[Branches](web/branches.js) frame families of operations. Normalised method
signatures, including the slot adapters, seed families. Composition starts
from nested functor applications in method types and takes their entire
reduction components. Close downwards to collect classes that inherit a
member operation. Only then close upwards to draw their prerequisites.
Prerequisites do not seed more members. Framing a branch preserves
selection, package filters and history. A small viewport initially frames
the neighbourhood of the camera anchor.

### Names in the proposed hierarchy

Use a capability name without a `Functor` suffix. Start zip refinements
with `Zip`. `ZipPair` adds the diagonal law to `Product`, the natural pairing shared with `Apply`. `ZipRetract` preserves information on equal shapes,
`ZipAssociative` adds associativity and `ZipIsomorphism` adds the reverse
law. These laws constrain the zip slot alone. Associativity gives an
application via `zipWith ($)`. That application agrees with the one on
`ZipList` and differs from the cartesian application on lists. A mixed
class can still require `Apply` through an independent prerequisite
such as `Bind`.

End position bounds with `Shape`. `AffineShape` has at most one
position per value and `SingletonShape` exactly one. A `Phantom` functor
is constant at `f ()`. Its parents are Contravariant, Witherable and
AffineShape. Mapping to unit and contramapping back derives
`phantom :: f a -> f b`. The projection links this construction to the
existing atlas operation without adding a GHC dictionary. Proxy and
VoidF are the terminal and initial constant functors. The former cannot
extract a value and the latter cannot supply pure. Left projection is a
choice of construction, so it creates no prerequisite for either
constant or representable functors.
`TotalLookup` returns a value for every key. The existing `Indexable` in
`keys` retains its partial operation and its current parents. `Union`
requires `Semialign` so `Align` still inherits it through `Union`.

### Proposed prerequisites

Hierarchy propositions share the same reading and evidence index as laws.
`ParentsOf` is a complete replacement. `RequireParent` records a published
requirement that may already be implied. A missing prerequisite needs
`Withdraw` and a retired class needs `Retire` with its replacements.
`Restate` and `WorksAs` are separate from class constraints. The latter
identifies the missing prerequisite for an optics conversion.

An `OperationSlot` identifies a signature family. A slot has a
`slot/` assessment, a prototype and method incidences in `atlas.parallel.slots`.
It has no instance list. Its edges live in `slotEdges`, separately from
added superclasses. Published statements survive changes of role. A class can fill a slot through
several methods, including typed adapters. Count observations follow the
supplying method. A two-sided identity or diagonal equation constrains a
filler and earns a refinement. Naturality alone leaves the slot open.

A `FillSlot` chooses a binding. The build identifies the operation by
its declared type and distinguishes the different methods in the same
component. Mixed laws mention both the operation and its prerequisite.
A binding without mixed laws reduces to a conjunction. An application
and a zip compatible with the same structure share a join that abstracts
over their pairing. The zip refinement requires diagonal recovery. It
does not require the dictionary for associative application.

A slot incidence identifies an explicit parameter, including when a
different parameter already entails its type. Preserve both Product
incidences when reducing class edges. Both joins own equations with a
rank-two pairing argument. Keeping a point, acting as a unit under both
projections, and commuting with join are separate tests.

[Slot trials](src/Functorium/SlotTrials.hs) select declarations by normal
type and solve dictionary prerequisites at each [ground realisation](src/evidence/Functorium/Domains.hs).
Each domain enumerates shapes and labels their positions. A bind input
chooses an inner shape independently at each outer position, with up to
four inner positions altogether. Distinguish the two inputs of a choice
even at equal shapes. Compare counts, structure and position maps in
that order, recording the first input for the earliest failing criterion.
For total parametric operations, substitution of arbitrary values commutes
with these maps. The conclusion is local to the enumerated shapes.
The ordinary law probes still sample values.

State and reader observations tabulate both Boolean inputs. Writer and
IO use words of length zero or one over two events. IO failure is observable.
For potentially infinite results mark prefix comparisons explicitly.
An infinite outer cartesian product on an empty argument can diverge,
so restrict that left projection trial to occupied arguments and publish
the restriction. A partial operation throwing on total data counts as
a difference. These trials confer no general support. The nearest choice
within the unit’s dictionary supplies its sum operation.

The producer substitutes each available candidate in every mixed
application equation and evaluates the conjunction over its domain.
The resulting matrix belongs to the binding. When a model already
observes a cell, the matrix links the trial by identity. The build checks these links. The web shows the split from the published results.
A failing candidate remains visible even when nobody proposed it as a
model. An absent dictionary contributes no result.

The signature index supplies the slot shapes and printed signatures.
The build requires one effect per subset retaining mapping. A proposal
law set owns its equations even when GHC checks them in a prerequisite's
dictionary. A failed singleton-duplication trial distinguishes a shape
and leaves the comonad laws intact.

Traversal effects form a lattice under inclusion of the operations they
supply. Mapping is common. Point and application are independent, and
their join has both. The order must agree with reachability through the
atlas and proposed prerequisites. Traversal reverses this order. The
covering relation therefore makes the singleton shape a refinement
of both affine and nonempty traversal. A shape substitution preserves
identity, composition and naturality while changing the required
structure of the transformation.

Crosswalk has a parallel nonempty refinement. Removing nil leaves
Semialign. At an Align effect both operations must agree. Reversing
both nonempty operations tests this independently of their mutual laws.
The affine shape can use empty alignment and the singleton
shape needs only mapping, so their covers meet both families.
Natural choice starts at Sum. The independent refinements are
associativity (Alt), idempotence (IdempotentSum) and a two-sided identity
(UnitalSum). Covering edges add one requirement. Band combines the first
two and UnitalBand combines all three. The tests check every face of
this cube and distinguish all eight combinations on finite domains.

Regular adds the equation xyxzx = xyzx to associativity. Capped
nonempty concatenation satisfies it without idempotence. Free-band tags
satisfy idempotence without regularity. RegularBand requires both.
LeftSidedBand adds xyx = xy. Check the inherited laws
too, since satisfying absorption alone does not establish a band.
Union requires a regular band. First and last success at a single key
satisfy those two laws, but last success refutes left absorption.
Bind already entails Apply. Preservation of a separately supplied zip
needs only natural pairing in addition to Bind. A constantly absent
pairing on Maybe commutes with join but cannot retract. ComonadZip also
consumes only pairing. MonadZip separately asks for information preservation.

`Functorium.Hierarchy` composes substitutions before removing transitive
arrows. It exports only differences from the atlas. The graph projection
never participates in dictionary discovery or operation selection.
Claims use keys such as `edge/Apply/Applicative` across releases.
The common support scale is `Stated`, `ByType`, `ByLaws`, `Checked`
and `Proved`. A sampled pass leaves the level unchanged. An exhaustive
witness names its domain and can establish a finite check. A proof
requires a derivation of each equality from the referenced term's
hypotheses. The publisher checks the certificate during the build. Prose, a status label or agreement on examples cannot
discharge any equality. Both positive levels require two distinguishable
values. A finite trial counts matches and comparisons and retains up to
two distinct inputs from the same enumeration. The domain is an ordered
product of explicit finite axes. The producer checks its size and the first
distinct rows for both proofs and checks. A search result independently
records the evidence identifier of any difference. Removing that evidence
cannot turn a failed search into a passing sample.

Every generated search and every agreeing hand-written sample has a
nonempty generic run for that law and instance head. A run checks free
positions on bounded shapes. It preserves the bound and any prefix cuts.
Agreement supersedes a sample-only label without raising the level of
support. Each generic difference names its own witness. The local reading
judges the failing law and head once, even when several domains expose
the same failure. A binding requirement refutes the instance. Otherwise
the judgement explains a limit of the proposed law or why the class
does not require it.

Law and proposal authors
supply inputs and an evaluator. Only the runner can construct the trial.
Empty and singleton models still run.
A `modelAt` attribution can reuse a law observation by witness ID.
The proposition names the proposal and carrier. Its polarity says
whether the model should pass. The observation stays on the law.
For example, Branch reuses Alt's distribution over function choice.
Distribution over argument choice has a different term and a list
counterexample.
Origin and obligation remain independent. A typed conjecture has type
support. A law with an applicable violation loses higher support.
The hierarchy checks shared operation components for type evidence and
compares mapped equation trees under variable renaming for law evidence.
A mapping depends on the weaker of its two laws. A `Models` statement or
`UsesWitness` link declares the expectation. A witness tests agreement.
A contrast exhibits separation. A single difference establishes separation,
even for a reused observation. An unexpected outcome refutes that model.
A passing sample alone cannot establish agreement. Declared instance
failures remain observations of the relevant book law.
A proposal's general level depends only on its shared operations and
law mappings. The assessment contains one result for each observed
model, including the original instance heads of reused witnesses.
A difference on any trial of a declared witness invalidates the export,
including a trial reused from a law. A contrast requires a separating
input to support the distinction. Without one the model refutes the proposed distinction.
A check or proof on one model cannot change another model's result
or the general level shown on the arrow.
Neither a shared signature nor a finite test proves universal agreement.

### Release comparison

The comparison accounts for every claim in the pinned release and
every current claim exactly once. A kept claim has the same identity.
A renamed claim preserves its meaning through an explicit one-to-one
rename, including at either endpoint of an arrow. A new claim has no
predecessor. A dropped claim has no successor and implies no retirement.
Each side retains its own level and vocabulary. An absent side has no
level. Ambiguous identities are invalid. When the old rule gave a passing
model's support to the whole claim and the model still passes, mark the
fall in general level as a rule change. The pin also records failures of
mapped laws, addressed by their public instance identities. A mapping
demoted for a violation already present on that same head changes by
rule. A newly observed failure alone cannot establish a rule change.

The [baseline](published/previous.json) pins a publication by tag,
its Git reference by hash and the decompressed payload by hash. Derive
the release URL and resolve the exact commit from that tag. The build
projects introduction dates, levels, aliases, passing witnesses and
mapped failures from the verified payload.
A surviving model has the same proposal and carrier identity even when
the description of the domain changes. Bookmarks and claims
share [the rename relation](web/renames.json). Each declared rename
must connect a former class to a live one. A retirement is a separate
proposal about a real class and must name live replacements.

### Route compatibility

`#orion=functor&selected=Unit+%26+join&hide=comonad` selects the
presentation `Unit & join`. Repeat `hide` for additional packages. A URL
with a selection focuses its path unless `focus=0`. A bare `#orion=functor`
opens the hierarchy. Its camera anchor does not select a class. Inspect
opens a separate operation sheet, addressed by `op`. Clearing it keeps
the last operation available for inspection. Pan, zoom and the theme are local.

`#gemini=1&a=Apply&b=Applicative` opens Gemini. The optional `page`
and selection parameters preserve the return path to Orion. Frontier
uses `#frontier=mondrian`, `#frontier=bifrost` or `#frontier=errata`.
Append `&finding=` and the encoded finding ID for a single entry.
Tabs, milestone links and shared cards use the same route writer.

Orion owns the `orion` route key. Unknown routes return to Atlas.
Selecting a presentation in Orion opens its class slot directly.

## Duality

[`Dual`](src/core/Functorium/Dual.hs) records the action of passing to the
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

Atlas keeps the existing URLs. The native slice picker moves between
the cube toolbar and the table heading. Its dock reserves the final
geometry while the pill moves and changes width. Hide the projection
segment when the slice has no coordinate charts. A change within the cube leaves
navigation, the slice picker and the page title alone.
An empty hash or `#atlas` opens the default operation. Keep reading
`#operations` links and write `#atlas` for new cube links.
[space.js](web/space.js) keys each vertex by domain then codomain,
orientation before tensor. For example, `#atlas=dual-sum.id-product`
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
the marker exchange. On the coordinate wheel each name has a vertical
position proportional to cos πδ and depth −sin πδ for its signed offset
δ from the current position. The incoming name travels down the front
during a downward drag. Track travel and gesture distance are independent.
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
depth. Both projections skip a plane only if conservative bounds exclude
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
applying it. Retired and unknown fields invalidate the entire record.

Local storage at `functorium.view.v1` contains only overrides. An omitted
face fill follows the theme and an omitted inner size follows the viewport.
Explicit adaptive values stay fixed until reset. Portable exports include fixed defaults for readers that
require a nonempty settings object. Camera and route state stay outside
the record. Storage failure leaves the current tab usable.

Previews borrow the turn and propagation clocks without writing a route.
Sum temporarily switches the displayed layer. Eversion travels to the
opposite layer and back. A selection trace starts at the opposite corner
of the current layer and ends at the selected operation. Dismissal, navigation or a new selection
restores the committed view. One effective motion policy drives controls,
CSS transitions and animation clocks.

The atlas derives the selection accent for controls from the page theme
and for diagram marks from the current canvas brightness. Both use the
same colour preference. The diagram mixes its canvas colours in sRGB from
the displayed Sum fraction. The face tone and optional shading reverse
together. Nested layers use their own tensor. Dense surfaces narrow the
material range independently of alpha to retain contrast.

## Build and verification

The [flake](flake.nix) builds four Cabal packages in dependency order.
Each has a source filter, test suite, Haddock output and independent
check. [The dependency projection](nix/dependencies.nix) reads each
Cabal file's library, executable, test, common and compiler-conditional
fields during flake evaluation. The evidence preprocessor seeds its
closure from the same Cabal common stanza. The catalogue check compares
the semantic hash with both the reviewed digest and the web publication.
The source check uses the compiler's boot libraries through a separate
[reader](nix/Source.hs). It needs no application library.
[Dependency controls](test/components.py) inspect the actual derivations.

[Development reload](dev.mjs) serves loopback only. The default web
build fetches the CI release named by the SHA-256 of the uncompressed
JSON in the [pin](published/export.json). Gzip is transport only.
Nix verifies the decompressed bytes. Installation checks the same hash
and the catalogue’s semantic digest. Reader and catalogue ship together. A web edit never invokes Cabal. The native catalogue
check requires the same semantic digest. [Publication](publish.mjs)
derives the pin and all four downloads together. A separate set of profiling
objects would repeat both splices, so use the ordinary libraries.

Linux Nix builds already supply shared libraries. Dynamically link
Cabal’s temporary Setup driver, the exporter and both test executables
to avoid copying the same dependencies into each program. Both Linux
development shells with GHC use the same Cabal setting for executables.
The installed library keeps its static and shared forms. For the packaged
exporter, omit Cabal’s temporary build paths at link time.
The installed libraries already have stable paths in the Nix store.
Check the exporter before Nix shrinks its RUNPATH, since shrinking a
temporary path leaves padding that depends on the build root’s length.
The site is still static and contains only the generated data and web assets.

Cabal’s standalone `-staticlib` mode bundles dependencies into separate
archives for foreign callers. The package installs only the ordinary
Haskell archives and shared objects. On Linux skip the unused bundles
and check that each installed shared object has its static counterpart.
Cabal copies the build directory for both objects and interfaces for
each Haddock target. Target the library in each package to avoid
making copies for programs that produce no documentation. Check for
each documentation interface. Use bytecode for temporary dependencies
of documentation splices on Linux. The package, its tests and the
development shells keep their normal native builds.

Each package's [Haddock launcher](nix/haddock.sh) saves its response file,
prologue and private scratch directories. Require exactly one job, a
successful renderer and a nonempty interface per library.

For the Linux catalogue package, the completed build tree supplies two
independent consumers. `Setup haddock` resets the local package database.
Cabal tests therefore run in a snapshot of the completed build tree.
Documentation and installation use the original. The [phase supervisor](nix/catalogue-check.sh)
runs the pinned builder’s test and documentation phases concurrently,
with separate shell state. Installation requires both exit statuses to
be zero. The ordinary build and byte comparison use the same schedule.

On Linux each Haddock process uses an 8 MiB nursery, a 256 MiB minimum
old generation and a heap growth factor of six. These settings reduce
repeated copying of live interfaces and annotations while rendering
the HTML. They apply only to documentation.

The Nix build runs Haddock with one worker to stabilise the order of its
module table. Hyperlinked source still uses GHC’s unique numbers for local
anchors. [Renumber](nix/haddock.py) them in declaration order on each page,
including forward references. Require distinct binders, resolved links and
an exact inverse back to the original bytes. Public links, source text and
binary interfaces stay intact. Leave the runtime’s garbage collector at
its defaults.

Core modules share GHC’s cache of imported interfaces. Law.Syntax
uses `-O0` for the one-shot catalogue traversals and
`-fno-ignore-interface-pragmas` to preserve imported unfoldings.
Otherwise loading Data.Text here before Name can change the optimised
Show instance of Name, its interface and downstream object files.
Keep the ordinary core build parallel and compare the whole library.

GHC 9.12 can assign different generated names to the constants in
`Shapes` when compiling modules in parallel, even with
`-fobject-determinism`. The signature splice hashes those objects.
The installed evidence library also differed between parallel builds
on Linux ARM64 despite matching inventory counts and encoded sizes.
The laws library also differed on a Linux x64 rebuild with the slot
splices. A diagnostic rebuild of that derivation then matched. Compile
the installed evidence, laws and catalogue libraries with one GHC
worker. The wrapper matches Cabal’s library output directory `dist/build`.
Core, tests and development shells retain parallel compilation.
Nix compares the complete installed outputs, including documentation.

Source line pragmas identify the original file across generated imports. GHC also hashes the paths
and contents of the libraries loaded by Template Haskell. Nix changes its
temporary output prefix on a rebuild, including in linker search paths.

Separate packages let splices load dependencies from stable installed
store paths. Darwin continues to use the external interpreter.

The Cabal project keeps tests enabled for exports and uses two jobs, with up to
two independent modules per component. Identifiers and Model use
`-O0` to keep the cost of compiling the generated ID instances and
generic Aeson codecs small. Use the same option for the catalogue data
modules measured in [Testing](TESTING.md#separating-build-and-runner-costs),
both test drivers and the large assertion modules. The reducer, variance inference and
finite interpretation loops retain normal optimisation. The combined
shell runs Cabal and npm independently. The web job compares the packaged
site to the Node build, exercises reload on x64 and tests the launcher.
Include Haskell test sources by extension so new modules reach the
packaged build without making it depend on browser fixtures.
For local build commands see the [README](README.md).

[Testing](TESTING.md) covers local commands and regression design.
Each Playwright process owns one browser per engine and isolates groups
in fresh contexts. The coordinate matrix uses a new document per size
and projection to keep URL writes within WebKit's history limit.

[CI](.github/workflows/ci.yml) tests the Linux x64 Pages archive in
parallel browsers before serialised deployment. Each browser job fetches
the archive once and checks its revision before testing. Playwright
installation overlaps the download. Workers on one runner share the
installation while keeping separate browsers and profiles. The Ubuntu
installer uses the pinned Playwright dependency plan and checks it again
after package installation. Browser downloads overlap the installation
of verified native packages. While downloading archives, queue read-only
kernel readahead for dpkg’s file lists on a cold runner. Validate the host after both finish.
Only index and archive transfers can switch Ubuntu mirrors. See [browser setup](TESTING.md#iterate-locally).

Candidate verification is keyed by the complete Git revision. A push to
main can reuse only the same repository's successful first push run of
this workflow on `candidate/<sha>`, with every verification job successful.
[Promotion](test/promote.py) checks the immutable Actions artifact digest
and the revision inside its tar. Main checks the previous release tag again
and uploads the unchanged tar for Pages. Absent or unverifiable candidates
take the full CI path. An unconditional job verifies the results even
when earlier jobs were skipped. Every matrix must succeed unless a push
to main has verified and carried forward the candidate archive. The live
gate and promotion share a coverage check over the Actions jobs report.
Chrome, Chromium, Firefox and WebKit must each complete exactly once with
all browser steps successful. Each job requires a completed budget
before the worker pool, one successful lifetime per expected worker,
harness completion and a successful process exit. Promotion checks the
completed gate itself as well. Actions attests the full browser suite.
Targeted local checks and full local Linux verification are separate
release requirements that Actions cannot attest. Only the current main tip
may deploy.

Linux x64 and ARM each enumerate the flake checks. CI selects a work
group and the supervisor orders the native checks by Cabal dependencies.
The independent source check shares the x64 compiler store. Each check still targets
its own flake output. The next check sees the same installed store paths.
The development shells share this runner's toolchain and use Cabal's own
build tree. The Haskell shell precedes the combined shell so the latter
can reuse its configuration. The job reports each check separately.

On ARM, a second worker runs one explicit Nix `--rebuild` at a time,
starting each comparison only after the corresponding check succeeds.
This compares each installed library, including documentation, while the
next dependent package can use the original outputs. The catalogue check
also enforces the JSON hash. Its rebuild target is the library and exporter.

Web checks keep their own runners and reproduce the site on both
architectures. Browser jobs start from the x64 web artifact. The source
check runs once on x64. Deployment waits for every check and browser and
rechecks main immediately before publishing.

The [Apple Silicon workflow](.github/workflows/macos.yml) runs weekly
and on manual dispatch, including the installed Chrome typography check.
Push and pull request checks have no dependency on a macOS runner.
The Nix package records the clean source revision in `revision.txt` and
uses `local` for unversioned sources. Check the publish step and the
served revision separately from the overall workflow result.

The catalogue check reconstructs the release comparison input from the
published bytes at the pinned revision and semantic hash. A change of rule
requires the same mapped violation or the same passing witness at the same
claim. A contrast cannot establish continuity. The Haskell producer checks the
domain, input membership, links, failures, certificates and the projections
of carrier and model levels. The browser checks only the shape it renders.
The site ships with the catalogue from the same build. Rebuild from its
locked nixpkgs revision and compare the uncompressed export digest to
verify the data independently.

### Orion at publication and at runtime

The web build computes both densities of every hierarchy page from the
pinned catalogue. It publishes coordinates and final SVG paths together
in `orion.json`. Both layers use the same slots. When rounded wires in
one layer cross twice, the build tries alternate clear lanes between
ranks while keeping the arrival ports fixed. Tests regenerate every
path and check the geometry. Panning changes the camera and clips both
nodes and wires to the same frame. An exposed part of a label remains
interactive. Revisiting an unchanged inspector or comparison preserves
its mounted contents.

A quantified pairing argument is a slot even in a law set. GHC identifies
its binder by the rank-two type. The producer finds the weakest provider
of that operation and the least dictionary covering the used methods.
A stronger requirement in the proposed parents is an error.

Published observations form an immutable prefix. Compare passages and
their recovered proposition credits independently of global numbering.
Corrections append new entries. Only active conclusions determine the
hierarchy. Release verification follows the first-parent history of the
download pin to the last distinct publication and checks its release tag.
