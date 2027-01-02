# Architecture

In the [Pipeline](#pipeline), reading takes sources into the record,
judgement adds claims and reasons, and interpretation projects both into
views. Each stage adds information by reference. An interpretation can
change without changing what a source said or how it was judged.

[Core](#core) supplies the languages shared by [Evidence](#evidence) and
[Laws](#laws). The [Catalogue](#catalogue) joins their results.
[Publication](#publication) fixes an edition that the [Web reader](#web-reader)
can use independently of the compiler.

## Pipeline

[Architecture](#architecture) › Pipeline

[Sources](#sources) supply the [Record](#record). [Judgements](#judgements)
attach to its entries. [Interpretation](#interpretation) takes both to
[Views](#views).

The stages are append-only with respect to their inputs. A downstream
stage can add a result at an address in the preceding stage. It cannot
revise the object at that address.

### Sources

[Architecture](#architecture) › [Pipeline](#pipeline) › Sources

One locked package set supplies the declarations and package
sources for a release. An external work has its own edition pin. These
pins give names and passages a context even when another edition uses
the same words.

### Record

[Architecture](#architecture) › [Pipeline](#pipeline) › Record

The [record](src/laws/readings.json) preserves what was read. Each
passage belongs to a pinned edition, a location and a subject. A module
can contain a header, named sections, class, method, function and
instance documentation. A document can be a package description,
README, repository file, issue, page or paper. A file can be located
by path. An unread reference retains its target and pin. An empty
reading records a visit even when the source states no law.

The [address](src/laws/Functorium/Law/Source.hs) of a quotation is the
SHA-256 of its source slot, any re-export and its exact UTF-8 words.
The slot identifies the source edition and the subject or location.
A verification digest, archive URL or source line can change without
changing that identity. The proof supplies a first line for citation
links. It must find exactly one occurrence with the reviewed context.
If two occurrences have the same two-line context, retain that digest
and also review a wider window that distinguishes them. Archive older
editions under their own slots.

A local [source proof](src/laws/Functorium/Law/Locate.hs) finds each
quotation in its pinned edition. The [reviewed windows](nix/windows.json)
bind the surrounding lines. An absent or changed window blocks release.
The catalogue gets only [line numbers](nix/positions.json) for links.
CI checks the [source proof checksum](nix/source-proofs.json) against the
current inputs without fetching publishers’ texts. The prover hash
combines the Nix derivation paths for the source executable and GHC
lexer on every supported system. Each system builds its own tools and
checks the same hash. Collection and compiler changes rebuilt the executable
that proves quotations. After replaying all 98 proofs, the [flake](flake.nix)
retains the earlier proof identity for that exact set of derivations.
Any other set gets its own hash. Reading data enters each proof separately.

The [local proof command](nix/prove.py) chooses which sources to
prove again and writes the checksums and link positions. The
[proof derivation](nix/sources.nix) uses a locked package source or
checks the external edition’s SHA-256 before matching the passages.
The prover hash excludes the planner and the [collection tools](LAW.md#verify-a-source).
Their output is pinned independently.

A checksum records a maintainer’s run. The [hosted audit](nix/source_proofs.py)
recomputes checksums from committed inputs and checks coverage. Anyone
can compute those checksums by hand. CI cannot tell whether the proof ran
or attest the positions against the source. The maintainer’s independent
[recheck](README.md#law-review) supplies that assurance.
The judgement log separately records what the reader concluded.
[Live source review](LAW.md#verify-a-source) compares current upstream
texts on explicit request.

### Judgements

[Architecture](#architecture) › [Pipeline](#pipeline) › Judgements

The [judgement log](src/laws/judgements.json) preserves what a reader
understood. Each judgement names one passage by address and contains
one or more statements. The review supplies the reviewer, date and
reason. Its statements can assert a proposition, follow a reference or
explain a coverage decision. A law reference reaches its typed term in
the book. A type or instance fact addresses a compiler declaration.
An edge retains its source through the same judgement.

Each passage has exactly one current judgement. The first is revision
1. A later judgement must name the current revision it supersedes.
The chain belongs to the passage, independently of the order in which
other passages were reviewed. Retain superseded judgements. The local
observation log has its own chronology. Correct a published observation
by appending a dated entry.

Each current statement in the selected edition yields exactly one
interpreted item. Each item must lead back to its judgement. Several
items may credit the same proposition. The inverse projection must
recover every attribution, reference and coverage note. Preserve empty
source slots too. Each inherited receipt identifies the earliest
repository evidence of a judgement whose original reviewer is unknown.
Every new decision names its judge and records its own UTC time.
The [history check](review/Review/History.hs) preserves the published
record and receipts when new readings or judgements are added.

A public reference pairs the first 16 hexadecimal digits of the passage
address with the active judgement revision. Every quotation uses its
content address directly.

The build rejects ambiguity before export. Corrections in the stored log
cite the full address. Every research finding, carrier verdict and
proposal model follows its cited laws and observations to these
references, including claims that have no Frontier card. Inserting an
earlier passage cannot redirect them.

### Interpretation

[Architecture](#architecture) › [Pipeline](#pipeline) › Interpretation

Interpretation is a pure function of the record and judgements. Its
results are never written back into either input. For example, a new
counterexample adds an observation and its assessment. Each view can
then recompute the support for an edge.

The [catalogue review](TESTING.md#laws-and-observations) compares the
three layers by address. A slot and its visit are separate facts, as
are a source and its later archival. Revisions coexist. Interpretation
facts identify law symbols, carriers, verdicts, edges and findings
independently of presentation, traversal order and symbol numbering.
Ordering within a term or an argument list carries meaning. Each
edition must survive printing and reading back. The guard decodes the
publication and catalogue with the exporter’s types. Where it splits a
record, it matches the whole constructor. An added field therefore needs
a place in the projection or an explicit decision to leave it out.
The lossless export layer retains the entire value.

### Views

[Architecture](#architecture) › [Pipeline](#pipeline) › Views

A view selects and arranges results by identity. A published
projection saves readers work. It has no authority to amend the record.
An edition can discard and regenerate its projections. Internal passage
numbers belong to that edition alone. [Release comparison](#release-comparison)
uses the claims and their sources across editions.

## Core

[Architecture](#architecture) › Core

Core accepts explicit signatures and bindings without requiring a compiler
session or a particular package universe. [Types and actions](#types-and-actions)
determine which reductions a signature admits. [Terms](#terms) use the
same types to check equations.

### Types and actions

[Architecture](#architecture) › [Core](#core) › Types and actions

A closed signature must be well scoped and have kind `Type`. A higher
kind records the actions available on each argument. A constructor can
fill a position when it supplies every direction that position requires.
Directions compose down a path. An action on a shared parameter has to
work at every occurrence.

Passing to the opposite category reverses arrows and doing it twice
recovers the input. Other symmetries of a chart have their own meanings.
None supplies a witness for an inverse operation.

The reducer exposes a labelled graph on types. The contract for the
types it accepts is [Catalogue signatures](REDUCTION.md#catalogue-signatures).
The scope of a negative result is bounded by
[Coverage gaps](REDUCTION.md#coverage-gaps).

### Terms

[Architecture](#architecture) › [Core](#core) › Terms

A law term refers to values by identity. Given their signatures, the
checker respects lexical scope, instantiates polymorphic uses independently
and requires the sides of an equation to agree in type. Free type
parameters stay fixed. [Laws](#laws) supplies the bindings and the
additional checks that require GHC.

## Evidence

[Architecture](#architecture) › Evidence

[Declarations](#declarations) give the [Instance inventory](#instance-inventory)
and the [Signature index](#signature-index) a common vocabulary.
[Derived provisions](#derived-provisions) extend the operations a class
can supply beyond its declared methods.

### Declarations

[Architecture](#architecture) › [Evidence](#evidence) › Declarations

GHC determines which class a method belongs to, the scope of its
parameters and the prerequisites of the dictionary. Re-exports preserve
identity. A class head carries its compiler identity. Grouping the
quoted classes by occurrence reveals which ones need a namespace.
An export key, a link anchor and a base name serve distinct purposes.
The catalogue identifies a dictionary by package, public module and
occurrence, including in signature requirements. The installed unit
of a quoted import must expose that module, and GHC must resolve the
import to the exact declaration. A second unit with the same package
name cannot supply its exposure. No module spelling implies visibility.

For predicates outside the catalogue every exposed export of the same
GHC name is eligible. Prefer packages already supplying classes, then
the defining package and module. Break ties by the fewest additional
components beyond an existing import path in that package, then by
length and lexical order. A local requirement has its own namespace.
Source and proposal addresses stay stable.
For display, the shortest module path wins, with an eponymous module
preferred on ties. The nearest distinguishing component supplies a
qualifier, abbreviated to six letters when unique. Associated families
inherit the owner's qualifier. Changing an import alias has no effect.
A reader can follow a link and print a declaration without splitting
a name. The class page shows inferred kind binders in braces.

Superclass and instance constraints share a scope of local binders and
premises. Class identities distinguish homonyms. GHC supplies the
kinds of predicates outside the catalogue, inferred kind binders and
associated families. A note on an instance matches its quoted head.
Method defaults use quoted names and expressions. Wrapping and
alignment belong to the renderer.
Only unquantified links on variables admit ordinary inheritance for
method lookup. For example, knowing `Functor (p a)` for every `a`
does not give a `Functor p` dictionary.

The actions passed to Core respect roles and accessible definitions.
An abstract representation stays abstract even when the compiler can
see its fields. A directional instance can justify an action on the
whole last parameter only when generally available without conditions.

### Instance inventory

[Architecture](#architecture) › [Evidence](#evidence) › Instance inventory

Discovery includes the exposed modules of the selected packages and
their dependency closure, identified by structured unit and module
records. Cabal reads the evidence dependencies. GHC's package
database supplies package names, installed units, dependencies and
exposed modules. Every exposed module participates in discovery,
regardless of spelling. Discovery must be independent of import order.
Completeness is relative to that environment.

An instance head, a quoted value and a data constructor all need an
exposed import resolving to the exact GHC name in its own namespace.
A name like `Internal` says nothing about exposure. Prefer the defining
package and a direct definition in a package supplying catalogue classes.
For compiler primitives prefer the standard library facade and a distinct
module root. For dependencies minimise the length of the import and
its final qualifier. Break ties lexically. A recognised defining path
cannot displace the selected export in a wire address.

Public heads identify constructors by exported names and preserve
argument order and variable sharing. A head without a public spelling
remains compiler evidence. Every such exclusion has a reviewed reason.
The public rows and exclusions together account for every declaration,
including repeated heads.

Context comparison aligns arguments on superclass and relationship
edges. It asks in each direction which constraints follow by declared
superclasses. It does no instance resolution. Quantified constraints and
variables outside the head leave a comparison undecided. A missing
entailment suggests a separator. Confirming one takes a concrete model.

### Signature index

[Architecture](#architecture) › [Evidence](#evidence) › Signature index

The catalogue and evidence checks share one reduction graph over method
signatures and the closed types sought by the atlas. The index preserves
each occurrence even when roots coincide. Every method supplies each
matching cell of its weakly connected component. This is a claim about
types. Two implementations in the component can disagree.

### Derived provisions

[Architecture](#architecture) › [Evidence](#evidence) › Derived provisions

A derived provision is a checked construction at an exact closed type.
The witness's class constraint identifies its owner, and binder position
carries that identity into the catalogue signature. The constructions
give a curated lower bound. Absence of a witness leaves the question open.

Besides type correctness, two conditions apply within the admitted
fragment.

- **No chosen values.** The construction must be uniform in the supplied
  parameter. Every dictionary use counts, including extra constraints
  on methods and trusted combinators. A structural argument must be
  justified by the signature itself.
- **Minimality.** After removing the candidate, no other provision of
  the owner or its ancestors may supply that exact type.

The atlas keeps one derived link per class and component and prefers a
declaration when present. Every construction still owes both checks.
The reasoning assumes [Totality and parametricity](REFERENCES.md#totality-and-parametricity).

## Laws

[Architecture](#architecture) › Laws

[The book](#the-book) supplies the terms. [The reading](#the-reading)
records who says what about them. [Observations](#observations) let the
catalogue compare those statements with evaluated cases. For authors,
[The contract](LAW.md#the-contract) describes what a reading must cover.

### The book

[Architecture](#architecture) › [Laws](#laws) › The book

An owner and a local name identify one law across all of its citations.
The owner supplies the context in which methods are used. A presentation
can refer to a law inherited through the same dictionary and owns the
equations for its own primitives. A law set can state a requirement once
for several instantiations.

Core checks the term against its signatures. GHC checks the corresponding
bindings, including constraints and the scope of quantified variables.
Both checks establish that the claim is meaningful. Its truth remains
a separate question.

### The reading

[Architecture](#architecture) › [Laws](#laws) › The reading

Authors group judgements by review. The exchange groups assertions by
proposition. The address of each assertion's passage connects the two.
A law proposition fixes its extent and precision. Reordering a set of
heads preserves it. Reordering arguments inside a head can change it.

The source's attitude and the sign of the claim belong to the attribution.
Opposite signs on the same proposition expose a conflict. A report about
another version remains attributable to that version. Interpreting prose
and explaining a difference between a quotation and the book are
reviewed judgements. The build can check the quotation and the term
independently of that interpretation.

### Observations

[Architecture](#architecture) › [Laws](#laws) › Observations

An observation links a witness, the inputs it records and their outcomes
to a claim on a particular carrier. A report can cite that evidence by
identity. A difference found by evaluation must survive as a failure
at that head, even when other trials passed.

The producer owns domain membership, coverage, distinguishable inputs
and proof checking. A sample can expose a counterexample. Agreement on
a finite domain reaches only that domain. Vacuous agreement supplies no
positive support. A proof must establish the referenced claim from its
hypotheses. No carrier's success settles another's case.

## Catalogue

[Architecture](#architecture) › Catalogue

[Operations](#operations) relate signatures up to the admitted reductions.
[Parallel slots](#parallel-slots) ask where a particular operation can be
substituted. [Proposed prerequisites](#proposed-prerequisites) interpret
these results alongside the declared hierarchy. [Findings](#findings)
link conclusions to the claims that justify them.

### Operations

[Architecture](#architecture) › [Catalogue](#catalogue) › Operations

Each component has one operation. A chart gives coordinates to
occurrences of that operation, so it can have several cells or none.
A qualified method still locates its component after a merge. A
provision keeps the method or construction, its own signature and the
arguments at which its class supplies it.

Binary operations and their units have separate evidence. To claim a
strong pair requires both round trips for the same provider. A comparison
that cites a law inherits the results at its carriers. Silence about a
pair leaves their agreement unknown.

### Parallel slots

[Architecture](#architecture) › [Catalogue](#catalogue) › Parallel slots

A slot groups methods by normalised operation type, respecting owner
parameters, local scope and predicates. A common component can contain
several slots. Matching a slot makes a law instantiation a question.
Only an evaluation can supply its measured result. A count of positions
or a comparison of their maps retains the domain on which it was made.

A parameterised claim asks for the weakest provider of the operation
and the dictionary required by the methods its laws use. Supplying an
operation separately does not require the carrier's own implementation
of a stronger interface. An explicit slot survives even when another
prerequisite already provides an operation of that type.

### Proposed prerequisites

[Architecture](#architecture) › [Catalogue](#catalogue) › Proposed prerequisites

The proposed hierarchy reads the declarations and active claims. It has
no influence on instance discovery, method resolution or reduction.
A replacement gives a complete direct parent set. Other classes retain
their parents subject to explicit amendments. Losing a prerequisite
requires a withdrawal. Losing a direct edge while retaining a path
can preserve the prerequisite.

The graph must be acyclic. Its covering edges preserve reachability
with the same argument substitutions.
Filling a slot is separate from inheriting a dictionary. A mapping of
laws must justify the relationship between the terms as well as the
shared operations. A model states whether agreement or a separating
case is expected. The producer rejects a failing witness.
Model results stay separate from the level of the general claim.

### Findings

[Architecture](#architecture) › [Catalogue](#catalogue) › Findings

Research notes cite existing claims and experiments by identity.
A derivation must yield the stated conclusion under its stated
hypotheses. Evidence for a consequence alone cannot establish a
stronger claim. Related work and a source already stating the result
have distinct roles in the assessment.

## Publication

[Architecture](#architecture) › Publication

[Release comparison](#release-comparison) relates two editions.
[Export](#export) closes the current edition over the information
its readers need.

### Release comparison

[Architecture](#architecture) › [Publication](#publication) › Release comparison

Review compares the live edition at the branch point with the final
candidate. Only these endpoints matter. If the catalogue changes,
publish it once with that live edition as its predecessor. An unchanged
catalogue retains both its publication and its original predecessor.

The predecessor’s tag, revision and content identify the comparison input. The
published prefix of Functorium's observation log must survive, including
the claims credited to each entry, independently of passage numbering.
Only active conclusions contribute to today's proposals.

An explicit rename carries identity and introduction history across
editions. A missing claim is a drop. Retirement takes a statement of
its own. A lower level can be attributed to a change of rule only when
the relevant passing witness or mapped failure survives at the same
claim. A contrast cannot establish that continuity.

### Export

[Architecture](#architecture) › [Publication](#publication) › Export

The exporter loads authored data at run time. It rejects unknown
fields before interpretation. Changing a reading, judgement, finding,
review or journey leaves the compiled code reusable and invalidates
the checks that consume that input. The guards on the record share its
Haskell types. Checks of published facts start from the catalogue.

Build the exporter separately from the catalogue and evidence suites.
Editing those tests or the README leaves the publisher's inputs
unchanged. The publisher derives the bytes and digests from the
catalogue alone. The release check compares the result with the pin.

The producer must be able to read back what it writes. References in
the exchange resolve within the edition, independently of the exporting
compiler's private names. Standalone downloads are projections of the
same catalogue. Signature terms retain their binders, constraints and
application structure. Slot comparisons use these fields independently
of the rendered signature. Guide examples come from compiled constructions.

The uncompressed publication has a content digest and its catalogue
has a semantic digest. The site builds from that pinned publication
without running the compiler. [Release workflow](TESTING.md#release-workflow)
describes how verification ties the deliverable to its inputs.

## Web reader

[Architecture](#architecture) › Web reader

The reader and its catalogue ship together. The site may partition the
catalogue for loading provided the parts recover the complete data.
The reader checks the shape it consumes and projects references through
the published identities. It relies on the producer for the validity of
trials and certificates. The build also renders the [Philosophy](PHILOSOPHY.md)
tree directly into the standalone Polaris article.

A class key names the package, exposed import module and occurrence.
The package database decides module exposure, including re-exports.
A proposal uses the hierarchy’s namespace until it has a declaration.
A signed judgement, article or review addresses the class by key.
A bare label cannot introduce an external dictionary. A newer publication
may supply a qualified dictionary unknown to the local compiler.

The ClassId and ConceptId encoders mark class references, including map
keys. This is the sole distinction between a class reference and identical
text in a quotation. The site build resolves references to public anchors once.
The startup data keeps the identity for every anchor. Replacing each
anchor with that identity must recover the complete catalogue, even
for classes that share a name. A carrier label comes from the exported
arguments of its head.

Each distinct operation type travels once in the shared page data.
Operations, provisions, method bags and slice entries refer to it by
index. Unpacking must reproduce the complete published type trees,
including the units and all local binders. Comparisons follow the
arrow structure and class predicates in those terms. The catalogue
orders operations by public identity. Decoding and encoding the same
release must recover identical bytes.

The web build uses the locked esbuild to shorten local JavaScript names
and whitespace. Each module keeps its URL, exports and import boundaries.
Start the JSON import before adding competing script preloads, including
in engines whose preload scanner skips JSON modules. A second import
must use the same module map entry.

The initial route determines which renderers load. A direct Frontier
visit loads its complete reading and leaves the cube, hierarchy layout
and comparisons until the reader requests them. A visit to Atlas
likewise defers both the journey code and its stylesheet. The shared
navigation keeps its phone layout on either route. Load the requested
styles before measuring the journey.

Pointer entry or keyboard focus on Frontier can start fetching the
renderer, stylesheet and reading together. Only navigation displays the
result. Share the pending request across those paths. When the reader
leaves Frontier for a diagram, suspend the flight, listeners and resize
observer. Keep the last reading mounted, with its filters and open
disclosures. Returning to the same journey starts at its launch pad
and measures the retained layout at the current viewport size. Selecting
a different journey or finding replaces that reading.

A route names the selection shared across views. Layout, camera and
temporary input state can change independently. A delayed result may
only update the view that still requests it. The [View rules](DESIGN.md#view-rules)
govern how readers interpret these projections.
