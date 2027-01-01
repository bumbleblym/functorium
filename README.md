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

After changing the [record](src/laws/readings.json) or
[judgements](src/laws/judgements.json), reload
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

[The journey](src/Functorium/journey.json) follows the
[Frontier design](DESIGN.md#frontier). Give each reached milestone a
`first` file and marker for its first appearance. Record later gains
under `extensions` in first-parent order. Each has a summary and its
own `first` marker. The index uses the committing instant in UTC+8
and resolves files, names and line numbers at each revision, even if
the code has since moved. Refresh it with

```sh
python3 -B test/predecessor.py --index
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

In [Commands](#commands) · Previous [Journeys](#journeys) · Next [Publication](#publication)

[Browser checks](#browser-checks) exercise the site.
[Linux checks](#linux-checks) run the local release workflow.
See [AGENTS](AGENTS.md#check-the-change) for which checks to run and
[Testing](TESTING.md) for what each result establishes.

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

In [Verification](#verification) · Previous [Browser checks](#browser-checks)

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

In [Commands](#commands) · Previous [Verification](#verification)

[Catalogue publication](#catalogue-publication) creates a pinned download.
[Pages publication](#pages-publication) builds the site from it.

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

On the commit containing the catalogue change and its pins, check the
predecessor and publish the lightweight tag with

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

In [Functorium](#functorium) · Previous [Commands](#commands)

[MIT](LICENSE) · [Third-party notices](THIRD_PARTY_NOTICES.txt)
