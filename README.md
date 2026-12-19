# Functorium

[Open Functorium](https://bumbleblym.github.io/functorium/) · [CI and deployment](https://github.com/bumbleblym/functorium/actions/workflows/ci.yml)

Explore Haskell typeclasses, follow their superclass constraints and compare
laws, instances and examples side by side. Functorium continues the original
Typeclassopedia frontend. All 38 classes and six alternative presentations run
in the browser. Only external reading links require a connection after loading.

## Run locally

With Nix and the `nix-command` and `flakes` features enabled, run

```sh
nix run github:bumbleblym/functorium
```

Open [127.0.0.1:8000](http://127.0.0.1:8000) in a current browser. The process
serves static files on the loopback interface. Stop it with Ctrl+C. To use
another port, append `-- 9000` and open port 9000.

Try **Monoidal forms** in the family menu. Select **Sum pairing**, then
**Compare** to see how `Alt` is recovered by erasing the tags. The graph uses
three kinds of arrows.

| Line | Relationship | Example |
| --- | --- | --- |
| Solid | A declared superclass points to the class that requires it. | `Functor` → `Applicative` |
| Dotted | Two presentations describe the same structure under the stated laws. | `Applicative` and `Monoidal` |
| Dashed | An extension or compatibility link explains how operations relate. | `Bind` → `Monad` |

Only solid arrows express GHC constraints. **Standard** and **Semigroupoids**
select different views of the same declarations. Use **Relationships** to
follow links outside the current family. **Analogies** appear only in the
details panel.

- Search with `/`, Ctrl+K or ⌘K. Enter a class, operator or instance, then use
  the arrow keys and Enter.
- Drag to pan. Scroll, pinch or press `+` and `-` to zoom. Press `0` to fit.
- Press `?` for the guide and Esc to close it. Copy the URL to share a
  selection or comparison. The theme preference stays in the browser.

## Develop

The flake pins Nixpkgs in [flake.lock](flake.lock) and exposes the same
outputs for ARM64 and x86-64 Linux and macOS.

```sh
git clone https://github.com/bumbleblym/functorium.git
cd functorium
nix develop
npm test
npm start
```

The shell supplies Node.js 24, TypeScript 5.9 and Python 3. No package
installation is needed. With those tools already on your PATH the same npm
commands work without Nix. Run `npm run build` after edits and refresh the page.
Serve the generated `dist/` over HTTP with JavaScript and JSON MIME types.
The browser uses ES modules and JSON import attributes.

From the repository root you can also run

```sh
nix build
nix flake check
nix run
```

`nix build` produces `result/bin/functorium` and the static site under
`result/share/functorium/`. Both the build and flake check type-check the
domain and run [check.mjs](check.mjs). The checks cover lossless JSON export,
relationship endpoints and kinds, superclass cycles, presentation coverage,
entry reachability, node spacing and wire routing in 24 layouts. To evaluate
all four targets without foreign builders, use
`nix flake check --all-systems --no-build`.

For an interactive smoke test, switch hierarchies, visit each family and
verify the three pairs of dotted arrows in **Monoidal forms**. Search for
`<*>`, copy its definition, compare with `Monad`, swap sides and reload.
Check that the comparison and theme persist. On a narrow screen, open and
dismiss the details drawer.

## Continuous integration

[CI](https://github.com/bumbleblym/functorium/actions/workflows/ci.yml) runs
on pull requests, pushes to `main` and manual dispatch. Each native Linux
and macOS runner (ARM64 and x86-64) checks the locked flake, builds the
app and repeats the build with Nix's reproducibility check. The last step
compares every file served by the packaged launcher on an ephemeral loopback
port with a fresh development build.

To reproduce the jobs locally, run these commands from the repository root.

```sh
nix flake check --no-update-lock-file -L
nix build --no-update-lock-file -L
nix build --no-update-lock-file --rebuild --no-link -L
nix develop --no-update-lock-file -c npm test
nix develop --no-update-lock-file -c python3 test/serve.py
```

## GitHub Pages

The x86-64 Linux job uploads the tested static files from
`result/share/functorium/`. The deployment job waits for all four runners
and publishes that artifact to [GitHub Pages](https://bumbleblym.github.io/functorium/).
Only pushes to `main` and manual runs on `main` can deploy. Pull requests
receive read-only repository access. Only the deployment job can write Pages
and request its identity token.

Set **Settings → Pages → Build and deployment → Source** to **GitHub Actions**
when setting up a new repository. To redeploy, run **CI** manually on `main`.
Keep asset URLs relative so the same build works at the project subpath
and on localhost.

## Architecture

- [domain/model.ts](domain/model.ts) defines the tagged data types.
  [domain/concepts.ts](domain/concepts.ts) holds the class and presentation
  records, package versions, definitions, laws, examples and provenance.
  [domain/catalogue.ts](domain/catalogue.ts) derives distinct class and
  presentation ID types from those records and checks every relationship
  and comparison against them.
- [build.mjs](build.mjs) exports the catalogue to `dist/catalogue.json`
  and copies the frontend and notices. The JSON has five fields,
  `schemaVersion`, `packages`, `concepts`, `relationships` and `comparisons`.
  The concept keys are stable IDs used in URLs. Keep them stable when
  changing display text. Bump the schema version for breaking changes.
- [web/data.js](web/data.js) adapts those records for display and assigns
  colors. [web/graph.js](web/graph.js) selects visible links, lays out nodes
  and routes wires. [web/app.js](web/app.js) handles user input, navigation,
  search, comparison and the details panel. No application server, database
  or hosting account is involved.

For a future Haskell package named `functorium`, the versioned JSON is the
interchange boundary. A `Functorium` library can model IDs with newtypes,
concepts and relationships with algebraic data types, and decode each
`kind` with Aeson. A superclass stores both endpoint IDs and the constraint
text, including quantified constraints such as `forall a. Functor (p a)`.
Equivalences carry assumptions, and conceptual links carry a basis and
reason. Definitions and equations are Haskell text for display. The checks
validate the catalogue structure and do not compile examples or prove laws.
No Hackage package is published by this project yet.

## License and sources

[MIT](LICENSE). The browser uses native APIs, inline SVG and system fonts.
There are no npm dependencies. Node.js and TypeScript handle the build and
tests. Python's standard library serves the static files locally. Nix supplies
these tools separately from the web assets.

[Third-party notices](THIRD_PARTY_NOTICES.txt) cover the Haskell mark,
precautionary icon credits and the referenced Haskell packages. The build
includes both license files. The in-app guide links to the versioned Haddock
documentation and McBride and Paterson's *Applicative Programming with Effects*.
