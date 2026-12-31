# Functorium

[Open Functorium](https://bumbleblym.github.io/functorium/), an interactive
atlas of Haskell typeclasses, operations and laws. [Explore](#explore)
a connection in the browser. [Project documents](#project-documents)
explain what lies behind it. [Commands](#commands) cover running,
developing and publishing the project. [Licence](#licence) gives the
terms of use.

## Explore

In [Functorium](#functorium) · Next [Project documents](#project-documents)

Start with an operation in **Atlas**. Use the chart picker to try
[Composition](https://bumbleblym.github.io/functorium/#slice=composition)
or explore the cube. Select a class to follow its operations across
charts. Search also reaches methods outside the charts.

Open [Orion](https://bumbleblym.github.io/functorium/#orion) to trace
prerequisites. Select a class and open **Laws**. Tap **Source** or hover
over a law to see the quotation, the reasons for any difference and the
source at its edition. **Source readings** includes passages that state
no law.

Compare neighbouring structures in **Gemini**. Visit **Frontier** for
findings and open questions. [Polaris](https://bumbleblym.github.io/functorium/polaris.html)
is a reading in Frontier, also linked from its Bifrost milestone. The build renders this
standalone article from [Philosophy](PHILOSOPHY.md).

## Project documents

In [Functorium](#functorium) · Previous [Explore](#explore) · Next [Commands](#commands)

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

In [Functorium](#functorium) · Previous [Project documents](#project-documents) · Next [Licence](#licence)

[Run locally](#run-locally) with Nix. From a checkout, use
[Development](#development) for a component, [Law review](#law-review)
for a reading or [Journeys](#journeys) for the findings index.
[Verification](#verification) and [Publication](#publication) cover
the path from a working tree to Pages.

### Run locally

In [Commands](#commands) · Next [Development](#development)

On Apple Silicon or Linux x64 or ARM64 with Nix flakes enabled, run

```sh
nix run github:bumbleblym/functorium
```

Open [localhost on port 8000](http://127.0.0.1:8000/). Use `nix run .`
from the repository root to serve a checkout.

### Development

In [Commands](#commands) · Previous [Run locally](#run-locally) · Next [Law review](#law-review)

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

In [Commands](#commands) · Previous [Development](#development) · Next [Journeys](#journeys)

Before a review, inspect the package versions and enter the locked
development environment. The comparison queries current nixpkgs and
Hackage without changing the lock. See [Run a completeness pass](LAW.md#run-a-completeness-pass)
for the reading procedure.

```sh
python3 versions.py
nix develop --no-update-lock-file
```

In that shell, start from a passing book.

```sh
ghc-pkg list
cabal repl lib:functorium-laws
```

After saving a change to [the readings](src/laws/readings.json), reload
the dependent module in GHCi. Check that `Functorium.Laws` recompiles
and its reading audit passes. Force the projection and inspect the
observation count.

```haskell
:reload
:module *Functorium.Laws
bookRecord `seq` length lawCases
```

Repeat after each edit. Leave GHCi with `:quit`. To check the changes
and review the diff, use

```sh
cabal build lib:functorium-laws
python3 -B test/module-inventory.py
nix build .#sources -L
nix build .#catalogue -o result-catalogue
git diff -- src/laws src/evidence/Functorium/LawNames.hs
```

For a changed catalogue, prepare the pin in
[Catalogue publication](#catalogue-publication) before testing the new
edition in the site.

### Journeys

In [Commands](#commands) · Previous [Law review](#law-review) · Next [Verification](#verification)

For a newly reached milestone, record the file and marker of its
first appearance in [the journey](src/Functorium/journey.json).
With that appearance in the first-parent history, refresh the index
before building the catalogue.

```sh
python3 -B test/predecessor.py --index
```

Reserve new planets for milestones and new modules for findings or
changes of kind or status. Run the relevant allocation in the web shell
with the matching export. Keep existing reservations.

```sh
node build.mjs --planets
node build.mjs --modules
```

For an intentional editorial or design change, regenerate the review
against the built site. Inspect and commit the changes together.

```sh
npm run build
node test/review.mjs > test/reviewed.mjs
git diff -- src/Functorium/journey.json web/planets.json web/modules.json test/reviewed.mjs
```

### Verification

In [Commands](#commands) · Previous [Journeys](#journeys) · Next [Publication](#publication)

Use [Browser checks](#browser-checks) for a change to the built site
and [Linux checks](#linux-checks) for the local release run.
[Testing](TESTING.md) explains what each result establishes.

#### Browser checks

In [Verification](#verification) · Next [Linux checks](#linux-checks)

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

List the available groups and exercise the affected ones together
with the count walk. For example, to cover the journey controls, run

```sh
python3 -B test/render.py --help
python3 -B test/render.py chromium --group counts --group frontier_controls
python3 test/browser.py --viewport 390x844 google-chrome
```

Run focused motion and loading probes separately on an idle host.

```sh
python3 -B test/mobile.py
python3 -B test/load.py webkit
```

For a full local browser investigation only, use a disposable shell
with the environment activated and a fresh log directory.

```sh
exec python3 -B test/browsers.py ../browser-logs --chrome google-chrome
```

#### Linux checks

In [Verification](#verification) · Previous [Browser checks](#browser-checks)

For individual builds use `nix build` for the packaged site and
`nix flake check` for the current system's flake checks. To focus the
supervisor on one component, use a clean checkout and a fresh log path.

```sh
python3 -B test/linux.py --arch X64 --component core --logs ../core-logs
```

For a settled candidate, start the full local run in a disposable shell
alongside [Pages publication](#pages-publication). Replace `REV` with the
commit ID and use a fresh directory outside the checkout. Check the
process exit and the final `result.json` there.

```sh
exec python3 -B test/linux.py --arch both --logs ../check-REV
```

### Publication

In [Commands](#commands) · Previous [Verification](#verification)

Only changes to the exported data need [Catalogue publication](#catalogue-publication).
[Pages publication](#pages-publication) uses an existing download.
Follow [Release workflow](TESTING.md#release-workflow) for the gates.

#### Catalogue publication

In [Publication](#publication) · Next [Pages publication](#pages-publication)

Use a checkout with complete history and tags, GitHub CLI access,
Node and Nix. Keep the same shell for the commands in this section. Before changing the current pin, verify the public release
and record it as the predecessor. Generate the new pin and seed the
local store with the uncompressed payload.

```sh
node pin-previous.mjs
nix build .#publication -o result-publication
cp result-publication/export.json published/export.json
payload=$(mktemp -d)/functorium-export.json
gzip -dc result-publication/export.json.gz > "$payload"
nix-store --add-fixed sha256 "$payload"
git diff -- published
```

Commit both reviewed pins with the catalogue change. After local
checks, verify the predecessor and publish a lightweight tag on that
commit.

```sh
python3 -B test/predecessor.py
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

In [Publication](#publication) · Previous [Catalogue publication](#catalogue-publication)

For WebKit timing changes, send a clean development commit to the
[hosted probe](.github/workflows/probe.yml). Keep this separate from candidate verification.

```sh
rev=$(git rev-parse HEAD)
git push origin "$rev:refs/heads/probe/$rev"
```

After inspecting the reports, delete the probe branch only at that revision.

```sh
git push --force-with-lease="refs/heads/probe/$rev:$rev" origin ":refs/heads/probe/$rev"
```

With a clean, settled commit, start the hosted candidate at the same
time as [Linux checks](#linux-checks).

```sh
rev=$(git rev-parse HEAD)
git push origin "$rev:refs/heads/candidate/$rev"
```

After both gates pass on that revision and the remote base is still
the inspected main, fast-forward main.

```sh
git push origin "$rev:refs/heads/main"
```

Verify the deployed files against the tested site and confirm the
[served revision](https://bumbleblym.github.io/functorium/revision.txt).
Remove the temporary branch only while it still points at that commit.

```sh
test "$(curl -fsSL https://bumbleblym.github.io/functorium/revision.txt)" = "$rev" &&
  git push --force-with-lease="refs/heads/candidate/$rev:$rev" origin ":refs/heads/candidate/$rev"
```

## Licence

In [Functorium](#functorium) · Previous [Commands](#commands)

[MIT](LICENSE) · [Third-party notices](THIRD_PARTY_NOTICES.txt)
