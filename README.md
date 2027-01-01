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
For the complete Haskell project or the site, run the appropriate
command from the root.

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

Before a review, inspect the package versions and enter the locked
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

For a changed catalogue, review each draft as described in
[Catalogue publication](#catalogue-publication). The web uses the
released edition until the final pin advances.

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

[Browser checks](#browser-checks) exercise the site.
[Linux checks](#linux-checks) run the local release workflow.
See [AGENTS](AGENTS.md#check-the-change) for which checks to run and
[Testing](TESTING.md) for what each result establishes.

#### Browser checks

[Functorium](#functorium) › [Commands](#commands) › [Verification](#verification) › Browser checks

Build the site with `nix develop .#web -c npm run build`. For Playwright,
use Python 3.11 or newer in a separate environment with the native
browser dependencies installed. The Chrome harness uses an installed
Chrome executable.

```sh
python3 -m venv ../functorium-browsers
. ../functorium-browsers/bin/activate
python3 -m pip install -r test/requirements.txt
python3 -m playwright install chromium firefox webkit
```

Combine [focused checks](TESTING.md#focused-checks) for the behaviours
affected by a change. Preview the commands with `--plan`. Run against the
same built site without rebuilding it during the checks. The default
Playwright engine is Chromium. Use `--engine webkit` or `--engine firefox`
for engine-specific work. Put `--chrome` and its executable and flags last.

```sh
python3 -B test/focus.py text startup --group formula --plan
python3 -B test/focus.py text startup --group formula --chrome google-chrome
python3 -B test/focus.py motion --engine webkit --group frontier_controls
```

List the groups, run a selection and check a Chrome viewport with

```sh
python3 -B test/render.py --help
python3 -B test/render.py chromium --group counts --group frontier_controls
python3 test/browser.py --viewport 390x844 google-chrome
```

The WebKit motion and load probes also run individually.

```sh
python3 -B test/mobile.py
python3 -B test/load.py webkit
```

The full browser supervisor takes a new log directory and a Chrome executable.

```sh
exec python3 -B test/browsers.py ../browser-logs --chrome google-chrome
```

#### Linux checks

[Functorium](#functorium) › [Commands](#commands) › [Verification](#verification) › Linux checks

For individual builds use `nix build` for the packaged site and
`nix flake check` for the current system's flake checks. To check one
component, give the Linux supervisor a new log path.

```sh
python3 -B test/linux.py --arch X64 --component core --logs ../core-logs
```

For release rules, see [Deliver the release](AGENTS.md#deliver-the-release).
The [local workflow](TESTING.md#local-linux-workflow) and
[Pages publication](#pages-publication) share these shell variables.

```sh
rev=$(git rev-parse --verify HEAD)
verification=$(mktemp -d)
tree="$verification/candidate"
git worktree add --detach "$tree" "$rev"
```

Start the local checks in the background.

```sh
(
  cd "$tree" || exit 1
  exec python3 -B test/linux.py --arch both --candidate "$rev" --logs "$verification/linux"
) >"$verification/linux.log" 2>&1 &
linux_pid=$!
```

### Publication

[Functorium](#functorium) › [Commands](#commands) › Publication

[Catalogue publication](#catalogue-publication) creates a pinned download.
[Pages publication](#pages-publication) builds the site from it.

#### Catalogue publication

[Functorium](#functorium) › [Commands](#commands) › [Publication](#publication) › Catalogue publication

Use a checkout with complete history and tags, GitHub CLI access,
Node and Nix. Publish once if the iteration changes the catalogue. If
it leaves the catalogue unchanged, keep both release pins and go straight
to [Pages publication](#pages-publication) after the [review](TESTING.md#laws-and-observations).

Before the first catalogue change, verify the live release and record it
for the [release comparison](ARCHITECTURE.md#release-comparison).

```sh
git fetch origin main --tags
node pin-previous.mjs
```

For each change, stage the source files so Nix sees new files too. Build
the draft and include its expected hashes in the same commit as the change.

```sh
nix build --no-update-lock-file .#publication -o result-publication
cp result-publication/export.json review/draft.json
git add published/previous.json review/draft.json
git diff --cached
```

After committing, inspect both the commit and range diffs with
`nix develop .#review -c node review/compare.mjs result-review --draft`.
The web shell still reads the published download. If you revert all
drafts, restore the original predecessor and remove the draft pin in
the reverting commit. The review still checks the intervening changes.

When the catalogue is settled, build the same edition once more from
the locked inputs. Check it against the reviewed draft, stage the release
pin and seed the local store so the web can verify its bytes before upload.
Keep the same shell for the remaining commands.

```sh
nix build --no-update-lock-file .#publication -o result-publication
cmp review/draft.json result-publication/export.json
git mv -f review/draft.json published/export.json
payload=$(mktemp -d)/functorium-export.json
gzip -dc result-publication/export.json.gz > "$payload"
nix-store --add-fixed sha256 "$payload"
git diff --cached
git commit -m "Prepare the reviewed catalogue for publication" \
  --trailer "Catalogue-Change: refactor" --trailer "Catalogue-Base: $(git rev-parse origin/main)"
python3 -B test/release_range.py --publish
nix develop .#review -c node review/compare.mjs result-review
```

Inspect `result-review/review.md`. Only the final pin gets a tag and
download. Commit the release on local main before tagging it. Push the
tag **before** advancing remote main. The publication job checks the
change from `origin/main` to the tagged commit, rebuilds it and checks
both hashes. Once remote main reaches the commit, that range is empty.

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

The [hosted WebKit probe](.github/workflows/probe.yml) runs on a temporary
branch named after the development commit.

```sh
probe=$(git rev-parse HEAD)
git push origin "$probe:refs/heads/probe/$probe"
```

Delete that branch at the same revision with

```sh
git push --force-with-lease="refs/heads/probe/$probe:$probe" origin ":refs/heads/probe/$probe"
```

In the shell from [Linux checks](#linux-checks), submit the hosted
candidate and wait for the local checks.

```sh
git push origin "$rev:refs/heads/candidate/$rev"
wait "$linux_pid"
```

Before promoting the candidate, follow
[Deliver the release](AGENTS.md#deliver-the-release).
The push to main starts deployment.

```sh
git push origin "$rev:refs/heads/main"
```

The local site is in `$tree/result/share/functorium`. The cleanup
command checks the [served revision](https://bumbleblym.github.io/functorium/revision.txt)
before removing the candidate branch and worktree.

```sh
test "$(curl -fsSL https://bumbleblym.github.io/functorium/revision.txt)" = "$rev" &&
  git push --force-with-lease="refs/heads/candidate/$rev:$rev" origin ":refs/heads/candidate/$rev" &&
  git worktree remove "$tree"
```

## Licence

[Functorium](#functorium) › Licence

[MIT](LICENSE) · [Third-party notices](THIRD_PARTY_NOTICES.txt)
