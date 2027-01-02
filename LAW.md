# Reviewing the law book

A reader should be able to start from an equation, find the exact words
that motivated it, see how the two differ and judge the evidence for a
particular instance. A completeness pass follows the same path in reverse.
It starts with a source and ends with a claim whose limits are explicit.

[The contract](#the-contract) ·
[Run a completeness pass](#run-a-completeness-pass) ·
[Verify a source](#verify-a-source) ·
[Review each assertion](#review-each-assertion) ·
[Check the term](#check-the-term) ·
[Record the verdict](#record-the-verdict) ·
[Correcting an observation](#correcting-an-observation) ·
[Verify the changes](#verify-the-changes)

## The contract

[Reviewing the law book](#reviewing-the-law-book) › The contract

The [book](src/laws/Functorium/Law/Book.hs) gives a law one owner and
one typed statement. The [reading](src/laws/readings.json) gives each
passage a home in a particular edition. A reviewer takes responsibility
for the connection between them. Several passages can state the same law.
One sentence can state several laws without being quoted twice.

Every law has a source. Give a law of Functorium’s own a dated rationale
and say what is being derived, proposed or corrected. Keep that judgement
distinct from a claim that another author wrote the law. Both kinds of
claim admit independent tests. See [Pipeline](ARCHITECTURE.md#pipeline)
for how they reach the catalogue.

## Run a completeness pass

[Reviewing the law book](#reviewing-the-law-book) › Run a completeness pass

Set the boundary from the release under review. For an upgrade, keep the
previous reading available. Start with the declaring modules of the
catalogued classes and each package’s description and top-level README.
Follow references from modules and documents until the set of modules
stops growing. Every reached module needs a reading.

For each module, read the header and follow every public named block
to its definition. A section headed `$divisible` can state an equation
as easily as one headed `$laws`. Read each declaration in context,
including nested headings and defaults. Compare the class and method
inventory with the declarations. Give each declared method exactly one
place under its class, even when a re-export points there from elsewhere.
Include other classes and their methods, exported functions and selectors,
and instance documentation identified by head.

An empty review means someone looked and found no claim. Mark unfinished
reviews as pending. Record every cited target, down to the
location within the work when available. Follow references in either
direction between kinds of source. A reference through another method of
a class or another section of a work still counts when checking cycles.
Keep the pin and identity of an unread document so that completing its
reading leaves references intact. Beyond the package roots, every unread
document needs a referring passage.

## Verify a source

[Reviewing the law book](#reviewing-the-law-book) › Verify a source

Read the source at the release’s package version. Follow a re-export to
the package and module that contain the comment. For a re-export record
the defining pin in `site.via`. Leave out the line number and address.
Copy the comment body as GHC sees it, preserving line
breaks, spaces, markup and mistakes, omitting delimiters and continuation
prefixes. Check this against the source files independently of compilation.
The [address](ARCHITECTURE.md#record) follows the words and their slot.
The [locator](src/laws/Functorium/Law/Locate.hs) counts lines from one
for citation links. Review the context of the occurrence you mean.
When multiple occurrences share the default context the locator suggests
a wider window. Keep both digests. A moved quotation keeps its address
and must still match exactly one reviewed window.

A citation identifies the work. Its pin identifies exactly what was read.
For a file in a release, include the relative path. For an unpublished
file, include the repository, full revision and path. Identify a paper
by DOI or versioned arXiv identifier and a retrieved page by URL and
retrieval date, with an archive link when available. Keep the SHA-256 of
the reviewed bytes for papers and pages. Review these quotations directly
when a pin changes. Keep page, section, file, issue, comment or
equation locators separate from the citation. For a GitHub comment use
its numeric comment ID or its permalink with the issue comment fragment.

The [local proof](nix/prove.py) uses the package sources in the lock,
including the compiler tree for boot modules. Each other
[edition](nix/editions.json) pins a separate fixed-output file in the
local Nix store. The [source wrapper](nix/sources.nix) supplies both
commands to the locator. `FUNCTORIUM_FETCH` uses [curl](nix/fetch.sh)
for text, binary downloads and DOI metadata. The locator selects the
cited issue entries and checks the published digest where specified.
Only after verifying the PDF bytes does it call `FUNCTORIUM_EXTRACT`.
The [MuPDF command](nix/extract.sh) reads the local file and removes
the writer’s block and page separators. The [offline control](nix/source-tools.mjs)
changes only the extracted text and requires the proof to reject it.
Keep the edition digests and reviewed context hashes in Git. Never put
the editions in Git or an Actions artifact.

Use the source identifier printed by the source proof check. For a new
external pin, first run `python3 -B nix/prove.py SOURCE --pin`. For an
issue with several entries, give one `--url` per selected permalink in
the order covered by the digest. To inspect the observed windows and
then prove the source after review, use

```sh
python3 -B nix/prove.py SOURCE --observed
```

Read the surrounding lines. Add the accepted digests to the
[window index](nix/windows.json) by content address. A proposed digest
alone never authorises a quotation.

```sh
python3 -B nix/prove.py SOURCE
nix build .#sources -L
```

Omit `SOURCE` from the proof command to prove all stale inputs. Each
source gets its own derivation and a GC root under `result-proofs/`.
The [proof checksum](nix/source_proofs.py) commits to the source’s pin,
edition digest, passages, reviewed windows, proved link positions and
prover. CI recomputes those commitments without fetching editions. See
[Law review](README.md#law-review) for who verifies a contribution.

Only when explicitly asked for a source review, compare the current
reading with live upstream texts. This extra network check can alert
a reviewer to a moved quotation, changed context or unreachable source.

```sh
nix develop .#sources -c functorium-sources --external
```

Append `--observed` to that command to include the live digests.
In the live report `checked` counts passages. Each `awaitingReview` entry
identifies a passage by address. Read the surrounding lines again.
Only after review, add the accepted context digest at the pinned edition
to the [window index](nix/windows.json). Neither check edits the index.

## Review each assertion

[Reviewing the law book](#reviewing-the-law-book) › Review each assertion

Read the surrounding sentences before assigning force to an equation.
Does the source require it, recommend it, or simply report it? A popular
definition can be a report. A counterexample to a required equation can
be real without changing the obligation.

Keep the [record](ARCHITECTURE.md#record) and
[judgements](ARCHITECTURE.md#judgements) separate. For a new source,
preserve the edition and place each quote under its subject. Use
`functorium-sources --locate` in the sources shell to inspect the
derived positions and addresses. A judgement links to that address.
Historical observations retain their original allocation. New ones
take their address from the local date and words. Retain the earlier
edition in the archive when upgrading a source. Append a review in the
[judgement log](src/laws/judgements.json) with your name, date and
reason. Give each judgement its own `recorded` receipt with kind
`judged` and the pair of reviewer name and UTC timestamp. Keep
existing repository receipts intact. A new one fails the release check. To revise an
interpretation, cite the passage address and set
`supersedes` to its current revision. Supply the complete replacement
judgement, including the statements you intend to keep.

Separate attributions from references and coverage notes. State every
expressible part of a claim, even if the rest needs a stronger logic.
For instance, fixed-point equations can describe solutions for `some` and
`many`. Saying *least* solution also needs an order. Explain any deliberate
omission and any boundary the logic imposes.

For each link store `excerpt` as a zero-based start and a positive
length in Unicode code points within the passage. Keep the reasons
with it. The build derives three forms for the reader.

* **Raw** is a nonempty substring quoting the equation, or the passage itself
  when the source uses prose.
* **Rendered** is the exact plain text of the Haddock fragment for a
  module. For other documents it is the raw text unchanged.
* **Printed** is the exact book equation with all its premises.

Compare rendered and printed forms after collapsing whitespace and
reading `≡` as `=`. Preserve every other distinction. In particular,
`==` tests Boolean equality. Supply a nonempty explanation exactly when
the forms differ. Say what changed and why, including any change of
assumption. For an erratum the printed law is the proposed repair.
Reasons record a decision and never rewrite the source. A reference
without a law has no printed equation.

## Check the term

[Reviewing the law book](#reviewing-the-law-book) › Check the term

Choose the owner whose assumptions and operations the equation uses.
A presentation inherits a law where it shares the implementation. Check
the equation afresh when a primitive comes from a different dictionary,
even if it has the same spelling.

Bind the variables, define local names and state the hypotheses before
the conclusion. Resolve every occurrence at its intended type and
instance. In `arr id ≡ id` the first `id` denotes a function, the second
a class method. In `foldr f z ≡ List.foldr f z . toList` the qualification
keeps the list operation distinct from the method under review. Account
for any method left without a law. Typing gives meaning to the comparison.
Equality, strictness and termination need their own arguments.

## Record the verdict

[Reviewing the law book](#reviewing-the-law-book) › Record the verdict

State exactly where the claim applies. Distinguish a universal obligation
from an existence claim or a claim about specific public instance heads.
Attach an allowance for laziness only to the heads it qualifies. Keep
affirmations and denials of the same proposition together. A report about
a different package version cannot refute the release being tested.

Link an experiment by identity. Let evaluation give its inputs, results
and failures. A report can stand alone. Call a reported difference
reproduced only when an observation at the same proposition and edition
actually differs. A newly discovered difference needs a statement backing
it, even when the source never mentioned it. Keep a failing declared
instance on its law.

A proposal model has an expectation fixed before the trial. A witness
should satisfy the claim. A contrast should violate it. A result against
either expectation requires investigation. Assess each model and each law
carrier separately. When the same experiment bears on two claims, link
both to the same observation.

[Scope of evidence](#scope-of-evidence) ·
[Limits of observation](#limits-of-observation)

### Scope of evidence

[Reviewing the law book](#reviewing-the-law-book) › [Record the verdict](#record-the-verdict) › Scope of evidence

A single difference can refute a universal equation. A passing sample
covers only the observations made. For an exhaustive result, specify
the finite domain and account for every input. A proof must justify each
adjacent equality in the resolved conclusion by a checked derivation.
A citation alone supplies no such derivation. Extract distinct values
from the evaluated inputs. Agreement on an empty or singleton carrier
provides no support.

### Limits of observation

[Reviewing the law book](#reviewing-the-law-book) › [Record the verdict](#record-the-verdict) › Limits of observation

Compare the number of positions, the shape and where each value came
from. Distinct labels reveal a permutation even when the payloads happen
to coincide. Allow an effectful action to choose a different result at
each position. Check component actions independently before trusting a
composition. Testing a constant action alone can hide an implementation
that ignores its argument.

Record the observation boundary. A prefix can distinguish two folds
without proving them equal. A bound on nested shapes limits all layers
together. Finite actions cannot exhaust arbitrary functions or partial
inputs. Compare effects and exceptions separately on each side. Review
the first difference at every tested head. An unobserved case remains unknown.

## Correcting an observation

[Reviewing the law book](#reviewing-the-law-book) › Correcting an observation

Keep the published local reading intact. Append the full correction on
a later day and set `supersedes` to the full passage address of the
latest entry in that chain. Only the active revision contributes conclusions.
A correction to other claims in an introduction preserves the introduction.

Give each introduction its own date and preserve it through renames.
Use `firstCommit` only for a repository record, citing the first commit
that states the proposal. For a date supplied by the designer,
cite [Personal notes](REFERENCES.md#personal-notes) instead.
A statement can mention only classes introduced by its date. Date the
statement independently of the package set used to rerun a trial.

## Verify the changes

[Reviewing the law book](#reviewing-the-law-book) › Verify the changes

Use [Commands](README.md#commands) for a focused review. Recheck all
links from the edited passage and all other quotations of the affected
law. Compare the new article with its sources, including credits,
qualifications and any repairs. Make sure a reader can tell an empty
review from a pending one, a proposed law from a documented one, and an
untested report from a reproduced failure. Follow the
[Release workflow](TESTING.md#release-workflow) for publication.
