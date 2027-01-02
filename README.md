# Functorium

[Open Functorium](https://bumbleblym.github.io/functorium/), an interactive
atlas of Haskell typeclasses, operations and laws. [Explore](#explore)
a connection in the browser. [Project documents](#project-documents)
explain what lies behind it. [Commands](#commands) cover running,
developing and publishing the project. [Licence](#licence) gives the
terms of use.

## Explore

[Functorium](#functorium) › Explore

Start with an operation in **Atlas**. Use the chart picker to try
[Composition](https://bumbleblym.github.io/functorium/#slice=composition)
or explore the cube. Select a class to follow its operations across
charts. Search also reaches methods outside the charts.

Open [Orion](https://bumbleblym.github.io/functorium/#orion) to trace
prerequisites. Select a class and open **Laws**. Tap **Source** or hover
over a law to see the quotation, the reasons for any difference and the
source at its edition. **Source readings** counts the locations read and
the locations stating laws for the selected class. A location counts
once even when it states several laws. The bounded search summary
lists laws it could not instantiate. Individual laws show how many
instance declarations the search covered.

Compare neighbouring structures in **Gemini**. Visit **Frontier** for
findings and open questions. [Polaris](https://bumbleblym.github.io/functorium/polaris.html)
is a reading in Frontier, also linked from its Bifrost milestone. The build renders this
standalone article from [Philosophy](PHILOSOPHY.md).

## Project documents

[Functorium](#functorium) › Project documents

Start with [Philosophy](PHILOSOPHY.md) for the principles,
[Architecture](ARCHITECTURE.md) for component contracts and
[Design](DESIGN.md) for the rules of the views.

[Law](LAW.md) explains the book and its readings.
[Reduction](REDUCTION.md) explains when operation types coincide.
[References](REFERENCES.md) points to the sources.

See [Testing](TESTING.md) for verification and [Agent instructions](AGENTS.md)
for work in this repository. The [Haskell library](src/Functorium.hs)
and [Cabal package](functorium.cabal) are the entry points for the code.

## Commands

[Functorium](#functorium) › Commands

[Run locally](#run-locally) with Nix. From a checkout, use
[Development](#development) for a component, [Law review](#law-review)
for a reading or [Journeys](#journeys) for the findings index.
[Verification](#verification) and [Publication](#publication) cover
the path from a working tree to Pages.

### Run locally

[Functorium](#functorium) › [Commands](#commands) › Run locally

On Apple Silicon or Linux x64 or ARM64 with Nix flakes enabled, run

```sh
nix run github:bumbleblym/functorium
```

Open [localhost on port 8000](http://127.0.0.1:8000/). Use `nix run .`
from the repository root to serve a checkout.

### Development

[Functorium](#functorium) › [Commands](#commands) › Development

Use `nix flake show` to discover the available packages, checks and
shells. Build a component with `nix build .#NAME`. For example, on
Linux x64 try the core library and its check.

```sh
nix build .#core
nix build .#checks.x86_64-linux.core
nix develop .#core -c cabal test --project-file=cabal.core.project all
```

Use the corresponding Cabal project for a component in isolation.
To run the catalogue and evidence suites on a local edition before
pinning it, use `nix build .#testedCatalogue -L`. For the complete
Haskell project or the site, run the appropriate command from the root.

```sh
nix develop .#haskell -c cabal test all
nix develop .#web -c npm test
```

The web shell uses the [published export](published/export.json).
Within `nix develop .#web`, use `npm run dev` for live reload,
`npm run build` to populate `dist/` or `npm start` to serve that directory.
The default `nix develop` shell includes both toolchains.

### Law review

[Functorium](#functorium) › [Commands](#commands) › Law review

**Contributing a source.** Add its pin and passages to the reading.
[Verify the source](LAW.md#verify-a-source) locally, review its windows
and run the proof. Commit the pin, reading, window hashes, resulting
link positions and source proof checksum together. Pull request CI
checks the commitments and runs the other checks without the editions.

**Maintainers.** A checksum records a proof run. Anyone can compute the
hash. Before submitting a candidate, review the source and independently
recheck each source whose checksum a contributor added or changed. Use
`python3 -B nix/prove.py SOURCE --recheck` on the reviewed checkout.
This fetches the pinned edition for an external work and checks the
result against the submission. Only the maintainer’s proof vouches
for the source. Main advances only after this proof and the
[hosted release gates](TESTING.md#release-gates) pass.

For a completeness pass, inspect the package versions and enter the locked
development environment. The comparison queries current nixpkgs and
Hackage without changing the lock. See [Run a completeness pass](LAW.md#run-a-completeness-pass)
for the reading procedure.

```sh
nix develop .#sources -c functorium-sources --versions
nix develop --no-update-lock-file
```

Build the exporter in that shell and run it from the checkout root.

```sh
ghc-pkg list
cabal build exe:functorium-catalogue
exporter=$(cabal list-bin exe:functorium-catalogue)
"$exporter" > /dev/null
```

After editing the [record](src/laws/readings.json) or
[judgements](src/laws/judgements.json), repeat the last command. Each
invocation loads the current data and audits the book. Rebuild the
executable after changing Haskell. To check the inventory, sources
and resulting export, run

```sh
"$FUNCTORIUM_SOURCES" --inventory
nix build .#sources -L
nix build .#catalogue -o result-catalogue
git diff -- src/laws src/evidence/Functorium/LawNames.hs
```

[Catalogue publication](#catalogue-publication) describes how to preview
a change and publish the final edition. The web reads the pinned download.

### Journeys

[Functorium](#functorium) › [Commands](#commands) › Journeys

[The journey](src/Functorium/journey.json) follows the
[Frontier design](DESIGN.md#frontier). Mark a milestone reached with the
full Git `revision` of the gain and its committer’s UTC `date`. Group
later gains under `extensions`, each with a full revision and a one-line
summary. The commit links lead to the diffs on GitHub. To check those
revisions and dates in a full checkout, run

```sh
nix run --no-update-lock-file .#history
python3 -B test/reservations.py
```

The web build reads the permanent [planet](web/planets.json) and
[module](web/modules.json) reservations. It allocates unreserved designs
from the pinned export in `dist/` only. Review the proposed additions
in the web shell with

```sh
npm run build
diff -u web/planets.json dist/planets.json
diff -u web/modules.json dist/modules.json
```

An addition is an editorial choice. [Check the change](AGENTS.md#check-the-change)
before adopting the new slots. Add the approved entries to the relevant
reservation file, retaining every existing entry, including retired ones.
The release checks require all new designs to be reserved and reject
changes to any issued slot. Review the reservations and drawings together.

```sh
npm run build
node test/review.mjs > test/reviewed.mjs
git diff -- src/Functorium/journey.json web/planets.json web/modules.json test/reviewed.mjs
```

### Verification

[Functorium](#functorium) › [Commands](#commands) › Verification

Choose [focused checks](TESTING.md#focused-checks) for the change.
[Browser checks](#browser-checks) exercise the built site and
[Linux checks](#linux-checks) can reproduce a component build.
Check document structure and links with `python3 -B test/documents.py`.

#### Browser checks

[Functorium](#functorium) › [Commands](#commands) › [Verification](#verification) › Browser checks

Build the site with `nix develop .#web -c npm run build`. The
[locked browser environment](nix/browsers.nix) supplies the Playwright
driver, browsers, Node and Python bindings. On Linux it includes Google
Chrome for the separate native harness. CI selects one engine per job.
Enter the combined environment to run the examples below.

```sh
nix run --no-update-lock-file .#browsers -- bash --noprofile --norc
```

Run a deterministic [Node group](TESTING.md#browser-checks) from the
repository with the same built `dist/` as its input. For example, run
the entire WebKit coordinate matrix through Nix, or just one viewport
directly in the browser environment.

```sh
nix build -L --no-link -f nix/browser-check.nix --argstr engine webkit --argstr group coordinates
node test/coordinates.mjs webkit --viewport 320x568
```

Use `test/render.py` to select the remaining Python groups.
For example, check the journey controls in WebKit or a change to
quantities and label layout in Chromium.

```sh
python3 -B test/render.py --help
python3 -B test/render.py webkit --group frontier_controls
python3 -B test/render.py chromium --group counts --group layout
```

When the count walk and several other groups apply, `test/focus.py`
runs both harnesses as needed. It always includes `counts`. Preview with
`--plan`. Use
`--engine` for Playwright and put the native Chrome command last.

```sh
python3 -B test/focus.py text startup --group formula --plan
python3 -B test/focus.py text startup --group formula --chrome google-chrome
```

A Chrome viewport, WebKit motion and cold loading can also be checked
individually.

```sh
python3 -B test/browser.py --viewport 390x844 google-chrome
python3 -B test/mobile.py
python3 -B test/load.py webkit
```

For a WebKit regression that needs the [hosted probe](TESTING.md#hosted-probe),
push the development commit to its probe branch.

```sh
probe=$(git rev-parse HEAD)
git push origin "$probe:refs/heads/probe/$probe"
```

Delete the probe branch after the run.

```sh
git push --force-with-lease="refs/heads/probe/$probe:$probe" origin ":refs/heads/probe/$probe"
```

#### Linux checks

[Functorium](#functorium) › [Commands](#commands) › [Verification](#verification) › Linux checks

Use [component commands](#development) for ordinary development.
The [Linux supervisor](TESTING.md#local-linux-workflow) can reproduce
a particular check. Both schedule names use the local host. For example,
choose the core check or a deliberate rebuild of the catalogue producer
and test executables. Give each run a fresh log directory.

```sh
python3 -B test/linux.py --arch X64 --component core --logs ../core-logs
python3 -B test/linux.py --arch ARM64 --component catalogue --logs ../catalogue-logs
```

To check whether the combined shell produces the same site as the
package, compare their files. CI checks the revision stamp separately.

```sh
nix build --no-update-lock-file
nix develop --no-update-lock-file -c npm run build
diff -qr --exclude=revision.txt dist result/share/functorium
```

### Publication

[Functorium](#functorium) › [Commands](#commands) › Publication

[Catalogue publication](#catalogue-publication) creates a pinned download.
[Pages publication](#pages-publication) builds the site from it.

#### Catalogue publication

[Functorium](#functorium) › [Commands](#commands) › [Publication](#publication) › Catalogue publication

If catalogue inputs are unchanged, keep both pins and go straight to
[Pages publication](#pages-publication). For changed inputs, follow
[the review rules](TESTING.md#laws-and-observations) with full history,
tags, GitHub CLI access, Node and Nix. Publish once if the export changes.

Before the first catalogue change, verify the live release and record it
for the [release comparison](ARCHITECTURE.md#release-comparison).

```sh
git fetch origin main --tags
node pin-previous.mjs
```

Stage new source files so Nix sees them. For an optional preview,
commit the source changes and `published/previous.json` and run
`nix develop .#review -c node review/compare.mjs result-review --preview`.
If the changes cancel out, restore the original predecessor and leave
the publication pin in place.

When the catalogue is settled, check it and build the publication from
locked inputs. Seed the local store so the web can verify the bytes
before upload. Keep the same shell for the remaining commands.

```sh
nix build --no-update-lock-file .#testedCatalogue --no-link
nix build --no-update-lock-file .#publication -o result-publication
cp result-publication/export.json published/export.json
git add published/previous.json published/export.json
payload=$(mktemp -d)/functorium-export.json
gzip -dc result-publication/export.json.gz > "$payload"
nix-store --add-fixed sha256 "$payload"
git diff --cached
git commit -m "Prepare the catalogue for publication"
python3 -B test/release_range.py --publish
nix develop .#review -c node review/compare.mjs result-review
```

Inspect `result-review/review.md` and `result-review/catalogue.diff`.
Tag only the final pin on local main. Push the tag **before** advancing
remote main so main always pins an existing download. The publication
job checks the range from `origin/main` to the tagged commit, rebuilds
it and checks both hashes. Advancing main first would empty that range.

If the candidate fails after publication, leave the immutable release
and its tag in place. It stays marked as a non-latest release. Commit
the fix on top of the tagged commit and submit the corrected candidate.
The tagged commit remains the only commit in the range advancing the
pin. The candidate must still reproduce that exact publication.

```sh
digest=$(node -p "require('./published/export.json').sha256")
tag="catalogue-$digest"
git tag "$tag" HEAD
git push origin "refs/tags/$tag"
```

Once [Publish catalogue](.github/workflows/publish.yml) succeeds, verify
the released payload against the local one before using it in hosted CI.

```sh
download=$(mktemp -d)
gh release download "$tag" --pattern export.json.gz --dir "$download"
gzip -dc "$download/export.json.gz" > "$download/export.json"
cmp "$payload" "$download/export.json"
```

#### Pages publication

[Functorium](#functorium) › [Commands](#commands) › [Publication](#publication) › Pages publication

Follow [Deliver the release](AGENTS.md#deliver-the-release). Submit the
reviewed commit to [CI](.github/workflows/ci.yml).

```sh
rev=$(git rev-parse --verify HEAD)
git push origin "$rev:refs/heads/candidate/$rev"
```

Wait for [complete verification](TESTING.md#promotion) of that candidate.
If main or the candidate changes, verify the new integrated revision.
Otherwise fast-forward main to the verified commit.

```sh
git push origin "$rev:refs/heads/main"
```

After **Deploy GitHub Pages** publishes that revision, check the
[served revision](https://bumbleblym.github.io/functorium/revision.txt)
and remove the matching candidate branch.

```sh
site=https://bumbleblym.github.io/functorium
served=$(curl -fsSL "$site/revision.txt?revision=$rev") &&
  test "$served" = "$rev" &&
  git push --force-with-lease="refs/heads/candidate/$rev:$rev" origin ":refs/heads/candidate/$rev"
```

## Licence

[Functorium](#functorium) › Licence

[MIT](LICENSE) · [Third-party notices](THIRD_PARTY_NOTICES.txt)
