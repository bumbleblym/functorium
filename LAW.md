# Reviewing the law book

The [record](src/laws/readings.json) is a human reading of published sources.
The [book](src/laws/Functorium/Law/Book.hs) gives the equations in a typed
language. The build checks the two against each other and against GHC’s
declarations. Only a reader can tell whether a quotation is accurate,
a hypothesis has been missed or a source states another law.

## The contract

* Each package occurs once, with the version used by the build. Under it
  put each module once. Its `doc` holds the module’s Laws section. The
  projection derives the `#laws` locations from nonempty module docs.
* Each catalogued class belongs under the module given by its declaration.
  Use the full catalogue ID, including qualifiers such as `Key.Zip`. Keep
  the class `doc` separate from the list of method pairs. Include **every**
  declared method exactly once, with its declared spelling. An empty list
  means the reader found no law there. Never infer missing reviews from GHC.
* Give each paper one citation with its presentation ID, title and link.
  Pair every passage with its location in that paper. Passages at the
  same location form one reading.
* The catalogue ships this tree as `lawRecord`. The [Haskell](src/laws/Functorium/Law/Reading.hs)
  and [web](web/data.js) projections recover flat readings with source
  addresses. A reference uses an address, so it never repeats the package
  version, citation or the target passage.

## Run a completeness pass

Start in `nix develop --no-update-lock-file`. Compare the record to the
release versions from `ghc-pkg list` and the class and method inventory
from the build. For an upgrade, keep the old record available for the diff.
Use the published documentation for the exact package version and the
original articles. The class links in the inspector lead to the versioned
module pages. Follow re-exports back to the method documentation as needed.

Read each class, its method descriptions and the surrounding module’s law
sections. Include nested headings, default-method agreements, implications
and conditions in prose. Read the cited paper locations in context. For
example, check the direction of `assoc` in McBride and Paterson, and how
their product and pairing symbols correspond to `***` and `pair`.

Record each claim in its own `passage`, preserving the words, symbols,
punctuation and any mistakes. Put the source’s code span, when present, in
`equation`. It must occur in the passage. Keep the original hypotheses in
the quotation. A description of what a method computes can motivate a book
proposal without stating a law. In that case leave the reading empty unless
there is a separate claim to record.

| Disposition | Obligation |
|---|---|
| `written` | Name the owner and local law name. Include every expressible law, even when another class owns it. |
| `refers` | Name another source and say what it supplies. Every target must exist. Following references must terminate. |
| `omitted` | Explain which claim is `Deprecated` or `InstanceSpecific`. |
| `outside` | Explain the gap in terms of `Leastness`, `Operational`, `Totality` or `Complexity`. Still write any expressible part. |

For example, Monad points to Applicative for the inherited laws. The two
fixed-point equations for `some` and `many` belong in the book, while
leastness requires an order.

## Check the text and the types

The printer must match the quoted equation, ignoring whitespace and treating
`==` and `≣` as `=`. Thus `fmap id == id` needs no correction. Variable
names, direction, parentheses and the number of equalities matter. Where
the rendering must differ, keep the original and give an explicit correction.

* `equivalenceSign` translates the separate symbol `≡` to `=` and changes
  nothing else.
* `restated` gives a reason and the required rendering when expanding
  prose, a definition, an implicit premise or a different notation.
* `erratum` explains a source error and supplies the corrected equation.
  Explain it in the article notes too. For example, the three-argument
  operation in the symmetry law of `Key.Zip` is `zipWith`.

Check the corrected text by hand. A reason alone cannot satisfy the
printer check. Never regenerate expected text from the printer.

In the book use `Cited (ClassDoc Functor :| [])` for Functor identity.
List each distinct source of a law once. The reverse credits in
`lawSources[id].status` and `lawCredits` must agree exactly with the
written claims. Only `Own` laws have provenance (`Derived`, `Proposed` or
`Corrected`) and a kind (`Structural` or `Coherence`). For example, the
fold defining `null` is our proposal. A method with no documented laws
can still occur in a book law. Explain unused methods in `lawless`.

Give each law a signature synonym, quantify arguments in binder order
and use the term constructors in [Author.hs](src/laws/Functorium/Law/Author.hs).
GHC supplies the owner constraint. Specify other instances with `at` and
quote globals through [LawNames.hs](src/evidence/Functorium/LawNames.hs).
Type checking establishes that the statements are well typed. Equality,
strictness and termination still require mathematical justification.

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
