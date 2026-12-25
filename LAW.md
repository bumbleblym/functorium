# Reviewing the law book

A completeness pass answers two questions. What does each installed source
ask of an instance? Where does the book account for each of those claims?
It takes a reader to recognise a law in prose. The build checks the
inventory, quotations, references, types and printed equations.

## Run a pass

Use the combined shell at the revision under review. Keep the dump outside
the checkout. For a change of dependencies, first save the old dump and
catalogue so the two releases can be compared.

```sh
nix develop --no-update-lock-file
npm run build
python3 test/law-docs.py --dump > /tmp/functorium-haddock.txt
less /tmp/functorium-haddock.txt
```

[The reader](test/law-docs.py) takes the package versions and module
names from the build, locates installed HTML with `ghc-pkg dump`, and
runs a single GHCi session with `:doc` for each class and each of its
methods. It prints the responses, the rendered text at each declaration,
separate module Laws sections and the paper link. The fast mode without
`--dump` checks quotations in the installed HTML. Both Linux jobs run it.
A missing page, changed version or unmatched quote fails the check. The
paper requires a manual check against the cited pages.

For a package upgrade the compiler can reject the old review before a
new export is available. Use the saved `dist/catalogue.json` with
`--dump` in the new shell. Expect a drift report. Inspect changed and new
declarations directly in GHCi. For example,

```haskell
:set -XPackageImports
import qualified "semigroupoids" Data.Functor.Contravariant.Divise
:info Data.Functor.Contravariant.Divise.Divise
:doc Data.Functor.Contravariant.Divise.Divise
:doc Data.Functor.Contravariant.Divise.divise
:doc Data.Profunctor.Unsafe.#.
```

Use the declared package when modules overlap. The two Profunctor casts
are documented in `Data.Profunctor.Unsafe`. Check the module headings
even when `:doc` has no text. Register new module sections in
[Reading.hs](src/laws/Functorium/Law/Reading.hs) and in the independent
[Node inventory](test/atlas.mjs). Rerun with a fresh export after the
review. This catches additions missed in the old inventory.

## Work through the sources

1. Read the class, including nested headings, then *each* declared method.
   Read module law sections in full. At this revision there are 80 classes,
   204 methods, `Data.Foldable#laws` and `Data.Traversable#laws`. For
   Monoidal read [McBride and Paterson, section 7](https://www.staff.city.ac.uk/~ross/papers/Applicative.pdf#page=10).
   Check the direction of `assoc`. The paper's product of functions and
   star are spelt `***` and `pair` in the book.
2. Edit [readings.json](src/laws/readings.json) by hand. Keep one record
   per source, including `entries: []` when there is no claim. Use the
   catalogue identity, e.g. `Key.Zip` or `Contra.Representable`, and the
   declared method spelling. Keep the package and reviewed version
   explicit. Record them independently of the package database.
3. Include required equations, implications, default-method agreements,
   documented variants and constraints expressed in prose. Read the text
   around each display for hypotheses, including strictness and
   non-emptiness. Examples of using an API and type signatures alone
   impose no law. A definition specific to one example instance does
   not constrain other instances.
4. Copy the sentence or displayed law into `passage`. Use the visible
   Haddock text, preserving punctuation, names and mistakes. Collapse
   whitespace to single spaces. Put the original code span, when present,
   in `code`. A passage can state several laws or combine an equation with
   a condition outside the logic. Give each claim its own entry.
5. Choose a disposition using the table below. Add new signatures and
   [book entries](src/laws/Functorium/Law/Book.hs) for all expressible
   claims. Review the class summary, notes, `reviewed` version and method
   coverage exceptions as well.

| Disposition | What to record |
|---|---|
| `written` | An owner and law name. Use the same pair for every source stating that law. The owner may be another class, a presentation or a transformation set. |
| `omitted` | A specific explanation of `Deprecated` or `InstanceSpecific`. A general expressible law belongs in the book. |
| `outside` | A reason and one of `Leastness`, `Operational`, `Totality` or `Complexity`. Still write the expressible part. For example, record the two fixed-point equations for `some` and `many` separately from leastness. |

## Write and link an equation

`equation` is the independently reviewed **expected printout** for a
written claim. Preserve the documented direction, grouping, variables
and chain of equalities. The printer uses `=` for equality, Haskell
fixities and its own spacing. Make implied left sides, local definitions
and premises explicit. In the original passage retain, for example,
`fmap id == id`. The expected equation is `fmap id = id`. When the source
is ill-typed or has an apparent transcription error, keep its code and
explain the repair in `correction` and the article's notes. For example
`Key.Zip` prints `zipWith (flip (,)) x y = zip y x`. Never update the
expectations mechanically from the printer.

In the book, `Cited (ClassDoc Functor :| [])` is the reverse citation
for the identity law. List every distinct location once. The same law
can have several passages at one location. Only `Own` equations have a
kind (`Structural` or `Coherence`) and provenance (`Derived`, `Proposed`
or `Corrected`). An empty reading and an explicit `lawless` method
exception are independent decisions.

Write a unique signature synonym, quantify arguments in binder order,
and use the term constructors in [Author.hs](src/laws/Functorium/Law/Author.hs).
GHC supplies the owner constraint. Specify other instances with `at` and
quote globals through [LawNames.hs](src/evidence/Functorium/LawNames.hs).
The checks compile every equation at its claimed generality. They do
not prove the equality, strictness or termination.

## Verify

```sh
cabal build lib:functorium-laws
npm run build
python3 test/law-docs.py --dump > /tmp/functorium-haddock.txt
git diff -- src/laws src/evidence/Functorium/LawNames.hs
node test/atlas.mjs
```

Check both directions in the export. `lawReadings` contains the audit.
`lawSources[id].status` and `lawCredits` hold the reverse citations
for classes and for the other owners. Exact printouts are checked during
compilation, catalogue decoding and Node tests. To exercise the guard,
temporarily change only the expected equation for Functor identity.
A warm library build must fail. Restore the file and rebuild.

After reviewing the changes, refresh the authored-content pin and run

```sh
node test/semantic-hash.mjs dist/catalogue.json > test/catalogue.sha256
npm test
python3 test/law-docs.py
```

Follow [TESTING.md](TESTING.md) for all shells and the reproducibility
checks. In Graph, open **Laws → Source readings** on a phone and a desktop.
Inspect an empty reading, a cross-reference, a correction, a limitation
and both transformation disclosures for Traversable.
