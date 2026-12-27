# Reviewing the law book

The [book](src/laws/Functorium/Law/Book.hs) states laws as typed terms.
The [readings](src/laws/readings.json) record what the sources say.
A reviewer decides whether a passage states a law, and under what
conditions. Independent checks verify the quotation and the printed term,
leaving the interpretation to that reviewer.

## The contract

* Put one entry per module or document in `readings`. For modules, name
  the package beside the module. The build supplies package versions. Record its `header` and each public
  named Haddock block in `sections`, even when empty. Use the source
  name without the dollar sign. Include headings such as See also.
  The header and sections share a module in the reference graph.
* Each catalogued class belongs under the module given by its declaration.
  Use the full catalogue ID, including qualifiers such as `Key.Zip`. Keep
  the class `doc` separate from the list of method pairs. Include **every**
  declared method exactly once, with its declared spelling. An empty list
  means the reader found no law there. Never infer missing reviews from GHC.
* Include exported functions and record selectors in `functions` and
  classes outside the hierarchy in `additional` with their methods.
  A re-export of a catalogue class shares its declaring module’s reading.
  Use `null` for a pending slot. Replace it with an array when reviewed,
  even if the array is empty. GHCi `:browse` supplies only the names.
  No step reads or compares installed Haddock.
* Register each work as a `document` reading with a unique `documentId`, a
  citation (title, authors in order, optional year and URL) and a `pin`.
  Choose `Paper`, `Report`, `Wiki`, `Proposal`, `LawLibrary`, `PackageDocs`
  or `Readme`. Pin a paper by DOI or versioned arXiv ID and SHA-256 of the reviewed bytes.
  Use a package and release, an HTTPS repository with full commit and
  relative path, or the retrieved page’s URL and date.
  A `retrieved` pin carries the HTTPS URL, ISO date, optional HTTPS archive
  URL (or `null`) and required 64-digit hexadecimal SHA-256 digest.
  Group passages by section, page or equation label. Keep `#page=` out
  of citation URLs. For example, Monoidal cites section 7 of McBride
  and Paterson.
* Record every reference using `refers`. It targets a class ID, a module
  or a document ID. Follow the containment edges to find the package
  version or document pin. Either reading kind may refer to the other.
  Check for cycles across all methods of each class and all locations
  of each document, including indirect returns to the same work.
  Use `within` to add a section, page or equation to any target.
  For an unread document, put its ID and exact pin in `unread`. Cite
  the ID in the usual way. Package descriptions and top-level READMEs are roots
  even without a reference. Every other pending pin needs a reference.
  On review move the same ID and pin into a document reading. A `releaseFile`
  identifies a path in a versioned source distribution. Witherable
  omits the two Markdown files it cites from its distribution, so
  their pins use the revision containing the matching module source.
* Start with the declaring modules of all catalogued classes. Include
  each module named by a reference from those readings or a document,
  repeating until no new modules are reached. A missing module fails
  the build. Put instance documentation in `instances`, keyed by head.

The [interchange](src/Functorium/LawExchange.hs) is generated.
`catalogue.json` schema 13 carries the `lawBook` index. The
[Haskell projection](src/laws/Functorium/Law/Reading.hs) and
[web projection](web/laws.js) recover source addresses, equations and
credits. The decoder checks the vocabulary, declarations, internal
links and decisions that travel with this release. The build additionally
requires agreement with this checkout’s compiler and typed witnesses.
`checkBuild` and the exporter share `checkedExport`, which decodes the
actual output and checks it against the model before publication.
Never edit an export to update a reading.

## Run a completeness pass

Start in `nix develop --no-update-lock-file`. Compare the record to the
release versions from `ghc-pkg list` and the class and method inventory
from the build. For an upgrade, keep the old record available for the diff.
Use the source archive for the exact release and the original articles.
Read the source comments, preserving markup and whitespace. Copy
the body as GHC lexes it. Omit the comment delimiter and the continuation
prefixes. Preserve spaces within each chunk and its line breaks.
For a re-export, follow the documentation to the release containing
the comment. A module link includes the release, the line number
and the verbatim quotation as a URL text fragment. This also locates
a passage inside a block comment when the source page anchors only
the first line. No step uses installed Haddock.

Start at the module header. Check the published release source for named
blocks in the export list, including those with names other than `$laws`.
For instance, `$divisible` gives `divide delta m conquer = m`. Follow each
public block to its definition. Read each class, method, function and instance description.
Include nested headings, default-method agreements, implications
and conditions in prose. Follow references to papers and read the cited
locations in context. For
example, check the direction of `assoc` in McBride and Paterson, and how
their product and pairing symbols correspond to `***` and `pair`.

Record each passage once in `quotationText`, preserving words, symbols,
punctuation and any mistakes. `site.firstLine` counts from one in the
pinned source. For a re-export set `site.via` to the actual `moduleSource`
pin. Group all assertions about this passage in `assertions`. A description
of a computation can motivate a proposal without stating a law.

## Verify a source

Run `nix build .#sources -L` independently of the library. The
[check](nix/source-check.py) reads [package-set sources](nix/sources.nix)
directly. Base and ghc-internal come from the same GHC tree. For a package pin give the package name and
module or path as applicable. Both the splice and the checker obtain
versions from the build. Review every moved or missing quotation reported
with package, path, line and excerpt. A package upgrade can build the
library before source positions have been reviewed.

For papers and pages retain the digest of the exact bytes reviewed.
Recheck passages and links manually when changing the pin. Repository
files use their immutable revision. No build downloads these publications.

## Review each assertion

| Disposition | Obligation |
|---|---|
| `written` | Give `lawOwner` exactly one of `class`, `presentation` or `set`. Supply `lawName` and the force of this statement. Include every expressible law, even when another class owns it. |
| `refers` | Name another source and say what it supplies. Resolve each local target or supply an independent pin. Following references must terminate. |
| `omitted` | Explain which claim is `Deprecated` or `InstanceSpecific`. |
| `outside` | Explain the gap in terms of `Leastness`, `Operational`, `Totality` or `Complexity`. Still write any expressible part. |

For example, Monad points to Applicative for the inherited laws. The two
fixed-point equations for `some` and `many` belong in the book, while
leastness requires an order.

A `written` link contains a reference, a force and a review. For example,
this review belongs to the passage `[Identity]    @'fmap' 'id' == 'id'@`.

```json
{
  "reasons": [
    {"kind": "interpretation", "contents": "The source tests Boolean equality. The book states equality of the terms."}
  ],
  "raw": "'fmap' 'id' == 'id'",
  "rendered": "fmap id == id",
  "printed": "fmap id ≡ id"
}
```

Copy a nonempty substring into `raw`, or the entire passage for prose.
The [plain-text fold](src/laws/Functorium/Law/Haddock.hs) over
haddock-library must produce `rendered` exactly for module comments.
For a paper or other document use `raw` unchanged as `rendered`. The law printer must
produce `printed` exactly, including premises. Keep both expectations
under review when either renderer changes.

Compare `rendered` with `printed` after collapsing whitespace and reading
`≡` as `=`. Keep every other difference, including `==` and parentheses.
Use an empty list for a match. Otherwise supply one or more nonblank
reasons. Use `notation` for differences of presentation, `restated`
for a change of context, `formalised` for words or diagrams,
`interpretation` for a reading choice and `erratum` for a correction.
The printed form is the repair. These are reviewed explanations.
No checker applies them as operations on the source.

Give each quotation its own link to the law. One passage can state
several distinct laws. For example, Traversable has both module
and [paper](https://arxiv.org/abs/1202.2919v1) readings. Definition
3.3 gives naturality, unitarity and linearity as commuting diagrams.
An assertion that links no law has no printed form.

For our own laws use a rationale in `ours` with an `original` conclusion,
provenance (`Derived`, `Proposed` or `Corrected`) and kind (`Structural`
or `Coherence`). The documented and editorial laws partition the book.
For example, the fold defining `null` is our proposal. Use `ForLaw` to
select passages for an article, explain unused methods in `lawless`
and provide notes for repairs.

## Check the term

Give each law a signature synonym, quantify arguments in binder order
and use the term constructors in [Author.hs](src/laws/Functorium/Law/Author.hs).
GHC supplies the owner constraint. Specify other instances with `at` and
quote globals through [LawNames.hs](src/evidence/Functorium/LawNames.hs).
Type checking establishes that the statements are well typed. Equality,
strictness and termination still require mathematical justification.

## Record the verdict

Read the force from the wording of each assertion. Use `required` for
all instances under the premises, `ideal` for a desirable property,
`only` with the instance names in the passage for a limited claim, and
`denial` for a documented counterexample. A proposal remains a conjecture.
An ideal can have additional commitments on named heads. A requirement
cannot also be optional, limited or denied. For example, “a popular
definition” does not impose a requirement. Record named heads as a
constructor identity and ordered binders. The decision uses the same positional
keys as GHC’s inventory. Use `failsAt` for a documented failure at named heads and
`upToLaziness` for a qualified equality at named heads. Both require
a nonempty list. The existing `only` makes a positive commitment,
and `denial` requires a concrete counterexample. Neither expresses
a laziness caveat. Only the qualified heads are excluded from strict
support. Evidence about other heads still counts. A general requirement can coexist with reported
failures. Conflicting named commitments and exceptions are rejected.
The Haskell projection reports each violation
once, even if multiple inputs fail.

Use `List.foldr` where the source does. This distinguishes the concrete
list operation from the class method. In `arr id ≡ id` the first `id`
is a quoted function and the second a method. Their reference spans
carry that distinction without inventing a module name.

Give editorial conclusions a rationale. Use `summary` for an article
excerpt, `explains` for a note and `supports` for a named statement about
an observation. Each support link fixes the law and expected outcome.
One explanation can support several observations.

Identify the implementation of each presentation primitive. Recheck its
equations at a new dictionary, even when the terms have the same spelling.
Inherit equations when the implementation is shared unchanged.
An interaction links to a law and its carrier. Give a witness a scope.
A sample can refute a claim. An exhaustive check names the finite domain
and records two distinct values where possible. A proof supplies a
nonempty list of derivations, one per adjacent equality of the resolved
term. The available rules are
reflexivity, a zero-based index into the equality hypotheses, symmetry
and congruence of application. A citation or a passing sample cannot
replace the derivation. Agreement on an empty or singleton carrier
gives no support.
Use `axis` and `cross` to define a finite domain. Both `exhaustive` and
`provedTrial` consume a completed trial. The trial derives all axis
values, comparison counts and distinct inputs together. Record a law
failure at its declared head. A failed search also retains the ID of the
failure beside the count.

Reuse an observation with `usesWitness` when it also tests a proposal.
Choose `Witness` for expected agreement and `Contrast` for an expected
difference. Declare a direct model with `models` and that same choice.
Keep hypotheses independent of results. An unexpected result must be
visible. A counterexample to an installed instance belongs on the law.

In [Examples.hs](src/laws/Functorium/Law/Examples.hs) select a signature
for `experiments`. The splice generates both sides of the law and
supplies its reference, argument names and instance parameter.
Give the typed input an expected outcome and a statement ID. A
`denial` names its witness and declares three literal values, the input
and both results. Construct the displayed bindings from the evaluated values.
A different witness, a dangling support ID or an unevaluated denial
fails the build.

[Search.hs](src/laws/Functorium/Law/Search.hs) independently generates
bounded experiments from signatures and GHC instance heads. It tries
unconditional binary equalities with a unary carrier and an observable
result, including pointwise applications. The domain includes Booleans,
strings, functions, injected values and empty choices. It compares
finite prefixes of folds and observes results and exceptions for IO.
Run each side separately. Review the first difference at every tested
head and record the reason with the reported statement ID. A new
unexplained difference stops publication. Never change a requirement
just because an instance violates it.

The hierarchy uses the same `supports` assertions and observation table.
Each `subject` is a law reference or a proposal key. The evidence scale
in [the hierarchy](ARCHITECTURE.md#proposed-prerequisites) is independent
of who wrote the claim. Even a successful experiment has a limited scope.

`trials` gives the number of inputs actually run per law and head.
A matching sample concerns only that observation. A prefix cannot
prove equality, and generated values do not exhaust arbitrary functions,
effects or partial inputs. Conditional laws, constrained heads and
carriers lacking a suitable observation can remain untested. The
inspector reports the tested fraction. Missing results remain unknown.

## Iterate on quotations

For a series of record edits, keep the typed book loaded. Start
`cabal repl lib:functorium-laws` from a passing tree. At the GHCi prompt
define a check that reads the current file on each invocation.

```haskell
:module *Functorium.Laws
:{
let audit = do
      bytes <- BS.readFile "readings.json"
      record <- either fail pure (eitherDecodeStrict' bytes)
      either (fail . Text.unpack) pure (validateReadings record bookClaims)
      either (fail . Text.unpack) pure (validateArticles record [(c,articleSource record c) | c <- localIds])
      either (fail . Text.unpack) pure (validateEvidence bookTerms knownHead record lawCases)
:}
audit
```

Run `audit` again after each save. This checks every reading against the
same resolved equations as the splice. Restart the session for changes
to the book, declarations or package environment. Finish with the build
below to embed the reviewed bytes and exercise the exported projections.

## Verify the changes

```sh
cabal build lib:functorium-laws
cabal test all --test-show-details=direct
python3 -B test/module-inventory.py
nix build .#sources -L
nix build .#catalogue -o result-catalogue
git diff -- src/laws src/evidence/Functorium/LawNames.hs
```

The tests exercise missing passages and equations, changed renderings,
incorrect reason presence, missing modules, version drift, dangling
references and cycles. Inspect the changed claims, credits, article excerpts and notes.
After review, update the semantic hash. Publishing a new web input is
an explicit release step. The archive includes all four files byte for
byte, and its manifest pins both the archive and the released semantics.
Commit both files in `published/` together to publish them on GitHub.

```sh
node test/semantic-hash.mjs result-catalogue/catalogue.json > test/catalogue.sha256
node publish.mjs result-catalogue
npm test
```

Follow [TESTING.md](TESTING.md) for the separate shells and reproducibility
checks. Open **Laws → Source readings** on a phone and a desktop. Check an
empty reading, a reference, a correction, a limitation and the transformation
disclosures.
