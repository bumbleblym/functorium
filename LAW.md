# Reviewing the law book

The [record](src/laws/readings.json) is a human reading of published sources.
The [book](src/laws/Functorium/Law/Book.hs) gives the equations in a typed
language. The build checks the two against each other and against GHC’s
declarations. Only a reader can tell whether a quotation is accurate,
a hypothesis has been missed or a source states another law.

## The contract

* Each package occurs once, with the version used by the build. Under it
  put each declaring module once. Record its `header` and each public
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
* Register each work in `documents` with a unique `documentId`, a
  citation (title, authors in order, optional year and URL) and a `pin`.
  Choose `Paper`, `Report`, `Wiki`, `Proposal`, `LawLibrary`, `PackageDocs`
  or `Readme`. A DOI or versioned arXiv identifier can pin a paper.
  Use a package and release, an HTTPS repository with full commit and
  relative path, or the retrieved page’s URL and date.
  A `retrieved` pin carries the HTTPS URL, ISO date, optional HTTPS archive
  URL and optional 64-digit hexadecimal SHA-256 digest. Use `null` separately
  for each missing optional value.
  Group passages by section, page or equation label. Keep `#page=` out
  of citation URLs. For example, Monoidal cites section 7 of McBride
  and Paterson.
* Record every reference using `refers`. It targets a class ID, a module
  or a document ID. Follow the containment edges to find the package
  version or document pin. Either reading kind may refer to the other.
  Check for cycles across all methods of each class and all locations
  of each document, including indirect returns to the same work.
  Use `within` to add a section, page or equation to any target.
  An unread target is still a reference. Use `packageFile` with a
  package key and relative path for a distributed file. For material
  outside the distribution use `pinned` with its own precise locator.
  Witherable’s release omits the two Markdown files it cites. Both
  references use the revision containing the matching module source.
  Add a reading and switch to a document ID when the work is reviewed.

The [interchange](src/Functorium/LawExchange.hs) is generated.
`catalogue.json` schema 7 carries the `lawBook` index. The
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
Read documentation comments in the source. Rendered pages can erase
qualifiers and lambda backslashes. Remove the comment and Haddock markup
while retaining the source spelling, including the names in links. The class links in the inspector lead to the versioned
module pages. Follow re-exports back to the method documentation as needed.

Start at the module header. Check the published release source for named
blocks in the export list, including those with names other than `$laws`.
For instance, `$divisible` gives `divide delta m conquer = m`. Follow each
public block to its definition. Read each class, method and function description.
Include nested headings, default-method agreements, implications
and conditions in prose. Follow references to papers and read the cited
locations in context. For
example, check the direction of `assoc` in McBride and Paterson, and how
their product and pairing symbols correspond to `***` and `pair`.

Record each passage once in `quotationText`, preserving words, symbols,
punctuation and any mistakes. Give it one or more `assertions`. Each one
links the passage to a disposition and carries its own optional correction
and quoted `equation`. It must occur in the passage. Keep the original hypotheses in
the quotation. A description of what a method computes can motivate a book
proposal without stating a law. In that case leave the reading empty unless
there is a separate claim to record.

| Disposition | Obligation |
|---|---|
| `written` | Give `lawOwner` exactly one of `class`, `presentation` or `set`. Supply `lawName` and the force of this statement. Include every expressible law, even when another class owns it. |
| `refers` | Name another source and say what it supplies. Resolve each local target or supply an independent pin. Following references must terminate. |
| `omitted` | Explain which claim is `Deprecated` or `InstanceSpecific`. |
| `outside` | Explain the gap in terms of `Leastness`, `Operational`, `Totality` or `Complexity`. Still write any expressible part. |

For example, Monad points to Applicative for the inherited laws. The two
fixed-point equations for `some` and `many` belong in the book, while
leastness requires an order.

## Check the text and the types

The printer must match the quoted equation, ignoring whitespace and treating
`==` and `≡` (U+2261) as `=`. Thus `fmap id == id` needs no correction.
Declare each qualified source name that may abbreviate in `imports`.
Only a complete occurrence like `Control.Monad.return` or `T.traverse`
can lose its prefix. The checker rejects unused or duplicate imports and
clashes with concrete instance qualifiers anywhere in the module path.
For example, `Data.List.foldr` would hide the receiver in `List.foldr`.
An exact public builtin such as `Data.Functor.Identity.runIdentity` may
share a path component if it cannot hide a concrete method. Variable names,
direction, parentheses and the number of equalities matter.

* For `restated` supply a reason and the missing context. An
  `underHypothesis` adds a premise, `withDefinitions` scopes a nonempty
  sequence of name and body pairs, and `defaultOf` supplies the left side
  of a quoted definition. The checker constructs the result around the
  quotation. It checks the full rendering and requires the quote to survive
  intact after normalisation. For example, the naturality equation for
  `traverse` gets the premise `t is an ApplicativeTransformation`.
* Use `notation` only for a checked change of spelling. Parentheses
  may highlight an existing subexpression. They must preserve the
  application tree, operator precedence, associativity and lambda scope.
  For example, `(f g) x` and `f g x` have the same structure. Correcting
  `f g x` to `f (g x)` requires an `erratum`.
  For `infixNotation` assign source glyphs to
  unambiguous builtin or presentation references, such as `⋆` for
  `pair`. Both checkers print the original expressions with those
  operators. Haskell applies any further steps to the quotation and Node
  reverses them on the rendering. A `localDefinitions` step checks each
  definition against the book. An `unusedBinder` step may turn `\f ->`
  into `\_ ->` only if `f` occurs just once in the equation.
* A transcription has no separate replacement text. Record a change of
  instance or expression structure as an explicit `erratum`. For example,
  the book spells out the inner `Maybe.wither`.
  Use the method directly where the type determines
  the instance, as in traversal at `Const`.
* When a source states a law in words or as a diagram, leave `equation`
  absent. Use `formalised` with a reason, a verbatim phrase or diagram
  label, and an independently written equation including its premises.
  The splice requires the phrase in the passage and compares the complete
  printed law with this equation. For Plus, “zero should equal empty”
  requires `zero = empty`.
* [Jaskelioff and Rypacek](https://arxiv.org/pdf/1202.2919) give three
  diagrams in Definition 3.3 on printed page 45. The record translates
  naturality, unitarity and linearity into Traversable’s naturality,
  identity and composition laws using section 2.4. Retain the module’s own
  credits for those laws alongside the paper credit.
* Only `erratum` permits a replacement equation. Record the reason, the
  original faulty expression and the repair. Verify the original against
  the passage and the repair against the book. If a spelling rule or a
  reprint with the source’s operators explains the difference, the build
  rejects the erratum even when its replacement matches the book. Use
  `notation` in that case. Explain actual errors in the article notes too. For example, the three-argument operation in the
  symmetry law of `Key.Zip` is `zipWith`.

Never regenerate expected text from the printer.

Each book entry is a signature and a statement. Link each documented
law to its quotations with `written`. Record our own claims separately
as passages in `ours` with `original` assertions, their provenance (`Derived`, `Proposed` or `Corrected`)
and kind (`Structural` or `Coherence`). For example, the fold defining
`null` is our proposal. The union must cover the book exactly. Each link
must resolve and a law cannot have both kinds of authorship. Use `ForLaw`
to select a recorded sentence for an article. Explain unused methods in
`lawless` and provide notes for repairs.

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
keys as GHC’s inventory. The Haskell projection reports each violation
once, even if multiple inputs fail.

Use `List.foldr` where the source does. This distinguishes the concrete
list operation from the class method. In `arr id = id` the first `id`
is a quoted function and the second a method. Their reference spans
carry that distinction without inventing a module name.

Author all editorial material as passages. Use `summary` for an article
excerpt, `explains` for a note and `supports` for a named statement about
an observation. Each support link fixes the law and expected outcome.
One explanation can support several observations.

In [Examples.hs](src/laws/Functorium/Law/Examples.hs) select a signature
for `experiments`. The splice generates both sides of the law and
supplies its reference, argument names and instance parameter.
Give the typed input an expected outcome and a statement ID. A
`denial` names its witness and three ordered source spans, one for the
input and one per result. Count Unicode code points from zero and give
each length. Construct the displayed bindings from the evaluated values.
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
      bytes <- BS.readFile "src/laws/readings.json"
      record <- either fail pure (eitherDecodeStrict' bytes)
      either (fail . Text.unpack) pure (validateReadings record bookClaims)
      either (fail . Text.unpack) pure (validateArticles record [(c,articleSource record c) | c <- [minBound..maxBound]])
      either (fail . Text.unpack) pure (validateEvidence knownHead record lawCases)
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
cabal test --test-show-details=direct
python3 -B test/module-inventory.py
npm run build
node test/atlas.mjs
git diff -- src/laws src/evidence/Functorium/LawNames.hs
```

The tests exercise a quotation with the wrong right-hand side, a false
correction, missing declarations, version drift, dangling references and
cycles. Inspect the changed claims, credits, article excerpts and notes.
After review, refresh the content pin and run the full tests.

```sh
node test/semantic-hash.mjs dist/catalogue.json > test/catalogue.sha256
npm test
```

Follow [TESTING.md](TESTING.md) for the separate shells and reproducibility
checks. Open **Laws → Source readings** on a phone and a desktop. Check an
empty reading, a reference, a correction, a limitation and the transformation
disclosures.
