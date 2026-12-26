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
* In `documents` give each work a citation with its title, ordered authors,
  optional year and unique URL. Choose `Paper`, `Report`, `Wiki`, `Proposal`,
  `LawLibrary` or `PackageDocs`. Group passages by named section, positive
  page number or equation label. Give each location once. Both a book
  reference and a published presentation resolve to the
  complete citation and location. Keep `#page=` fragments out of the URL.
  For example, Monoidal cites section 7 of McBride and Paterson.
* The catalogue ships this tree as `lawRecord`. The [Haskell](src/laws/Functorium/Law/Reading.hs)
  and [web](web/data.js) projections recover flat readings with source
  addresses. A `refers` target identifies a class, a module or a complete
  citation. Check for cycles across all methods of each class and all
  locations of each document, including indirect returns to the same work.

## Run a completeness pass

Start in `nix develop --no-update-lock-file`. Compare the record to the
release versions from `ghc-pkg list` and the class and method inventory
from the build. For an upgrade, keep the old record available for the diff.
Use the published documentation for the exact package version and the
original articles. The class links in the inspector lead to the versioned
module pages. Follow re-exports back to the method documentation as needed.

Start at the module header. Check the published release source for named
blocks in the export list, including those with names other than `$laws`.
For instance, `$divisible` gives `divide delta m conquer = m`. Follow each
public block to its definition. Read each class and every method description.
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
| `written` | Use `lawClass` and `lawName`. Qualify presentation and transformation names within their owning class. Include every expressible law, even when another class owns it. |
| `refers` | Name another source and say what it supplies. Every target must exist. Following references must terminate. |
| `omitted` | Explain which claim is `Deprecated` or `InstanceSpecific`. |
| `outside` | Explain the gap in terms of `Leastness`, `Operational`, `Totality` or `Complexity`. Still write any expressible part. |

For example, Monad points to Applicative for the inherited laws. The two
fixed-point equations for `some` and `many` belong in the book, while
leastness requires an order.

## Check the text and the types

The printer must match the quoted equation, ignoring whitespace and treating
`==` and `≡` (U+2261) as `=`. Thus `fmap id == id` needs no correction.
Variable names, direction, parentheses and the number of equalities matter.

* For `restated` supply a reason and the missing context. An
  `underHypothesis` adds a premise, `withDefinitions` scopes a nonempty
  sequence of name and body pairs, and `defaultOf` supplies the left side
  of a quoted definition. The checker constructs the result around the
  quotation. It checks the full rendering and requires the quote to survive
  intact after normalisation. For example, the naturality equation for
  `traverse` gets the premise `t is an ApplicativeTransformation`.
* Use `notation` only for a checked change of spelling, such as grouping
  at a different fixity or translating the paper’s product notation.
  Haskell translates the quotation forward. Node checks it in reverse.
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
  the passage and the repair against the book. Explain the error in the
  article notes too. For example, the three-argument operation in the
  symmetry law of `Key.Zip` is `zipWith`.

Never regenerate expected text from the printer.

In the book use `Stated` for Functor identity. Each `written` assertion
links a passage to a law. Compute the inverse index from these links.
Every documented law must have a link and every link must resolve. Only `Own` laws have provenance (`Derived`, `Proposed` or
`Corrected`) and a kind (`Structural` or `Coherence`). For example, the
fold defining `null` is our proposal. A method with no documented laws
can still occur in a book law. Explain unused methods in `lawless`.

Give each law a signature synonym, quantify arguments in binder order
and use the term constructors in [Author.hs](src/laws/Functorium/Law/Author.hs).
GHC supplies the owner constraint. Specify other instances with `at` and
quote globals through [LawNames.hs](src/evidence/Functorium/LawNames.hs).
Type checking establishes that the statements are well typed. Equality,
strictness and termination still require mathematical justification.

## Record the verdict

Keep requirements, instance-dependent conventions and refuted equations
distinct. `Stated` requires the law under its premises. Use `Convention`
for an optional property and `Refuted` for a quoted non-law. A proposal
remains a conjecture. If a method refers to a particular instance of the
same method, name it in the rendering. For example, `QualifyList` admits
`foldr f z = List.foldr f z . toList` and rejects a circular rendering.

Add concrete inputs and expected agreement to `observeBook` in
[Typed.hs](src/laws/Functorium/Law/Typed.hs). Evaluate the generated
sides, with independent effects when necessary. Match the instance head
to GHC’s inventory. Check the quoted results of a counterexample. Keep
failures of requirements visible against the instance as violations.
A matching input is an example, never a proof for the whole instance.
A missing observation leaves the instance untested.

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
