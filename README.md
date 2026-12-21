# Functorium

[Open Functorium](https://bumbleblym.github.io/functorium/) · [CI and deployment](https://github.com/bumbleblym/functorium/actions/workflows/ci.yml)

Explore 16 binary functor operations, follow Haskell superclass constraints
and compare laws, instances and examples side by side. Functorium continues the original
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

## Operations

In **Operations**, the top row controls **Variance** and **Direction** in
Operational mode. Narrow screens abbreviate Covariant and Contravariant
to Co and Contra. Categorical mode replaces that row with **Orientation**
for the domain and codomain. Both modes keep the **Tensor** row in place.
The muted line shows the other two properties. Switch modes beneath it.

| Axis | Operational (default) | Categorical |
| --- | --- | --- |
| X | Domain tensor | Domain tensor |
| Y | Variance | Domain orientation |
| Z | Direction | Codomain orientation |
| W | Codomain tensor | Codomain tensor |

Select a corner to update all four settings, or change a setting to move one
edge. The inspector shows the variance, arrow direction and Haskell signature.
Press **Notation** or `?` for the key. Copy the URL to share a selection.

- [Single cube](https://bumbleblym.github.io/functorium/) is the default.
  Switch the codomain tensor from Product to Sum to turn the cube inside
  out. The face closest to you shrinks and passes through its opposite.
  Each toggle makes a full 4D rotation with two face crossings. At the
  halfway point the faces have exchanged sides. At the end each operation
  occupies its counterpart's original position. The compass stays fixed.
  Switching back retraces the path. Reduced motion skips the animation.
- [Nested cubes](https://bumbleblym.github.io/functorium/#operations=id-product.id-product&projection=nested)
  shows all 16 operations. The outer cube uses Product in the codomain.
  Dashed edges connect its corners to the inner Sum cube. Changing the
  codomain tensor brings that layer into focus while both cubes stay in
  place. Hover or tab to a muted operation to reveal its name and edges.

In Operational, change Direction from Lax to Oplax at Apply to reach [Unapply](https://bumbleblym.github.io/functorium/#operations=dual-product.dual-product).
In Categorical the same move requires changing both orientations.
Switching modes keeps the camera and wireframe fixed. Operations move to
their new corners. In Categorical, Apply connects to Undivise along the
codomain orientation axis. Changing this orientation also changes variance.
The Sum prefix chooses the outer sum. Un reverses an arrow without imposing
either round-trip law. The twelve prefixed names are proposed terminology.

Select an operation by its dot or its monospace name. Names follow the
projected corners and compass tips directly. Foreground names on the active
cube stay opaque. Rear names fade, and compass names fade near the
centre. Names can overlap when you look along an
axis. Rotate a little to separate them or use Tab to focus each one.

At Reset you see the Lax front, Covariant left and Sum top. Their shared
corner is Alt, directly above Apply. Horizontal drags control yaw and
vertical drags control elevation. Perspective keeps vertical edges parallel.
Translucent faces reveal the volume. Rear edges are dashed when both
adjoining faces point away from the viewer. You can still select them.

Drag the cube or the compass at the bottom left with a mouse
or one finger. Both rotate together. Scroll or pinch over either to zoom.
Orbiting keeps the scale fixed. Select an endpoint or its name to
look along that axis. Line brightness and weight indicate depth.
The accent marks selections and interactions. The compass shows the active chart.
Use the codomain tensor setting for W.
Double-click either view or use **Reset** to return home. With focus on
the drawing or an axis endpoint, use the arrow keys to rotate, brackets to roll, `+` or `-` to
zoom and `0` to reset. Camera changes stay local.

Open **View settings** beside Reset to preview changes. The perspective
slider reaches orthographic at zero. For Sum you can invert the canvas,
surface tone and lighting independently. With nested cubes the inner
surface gets the Sum treatment even while Product is selected.

With **Vertical lock** off, dragging rotates around screen axes so you
can roll the cube freely. Inertia is optional. **System** follows reduced
motion preferences. Choose **Off** for instant changes or **On** to
explicitly animate. Eversion perspective adjusts the difference between
the two face sizes during a turn. At zero their sizes stay equal.

**Front** shows names on visible faces. **By codomain** fills Product
dots and leaves Sum dots hollow. A hidden edge can still be focused
with Tab. Its highlight appears while it has focus. On a narrow screen
try **Selected** or enlarge the inner cube to separate crowded names.

Settings persist in this browser. Use **Copy JSON** and **Import JSON**
to transfer them. **Restore defaults** changes rendering preferences
and leaves the camera alone. **Reset** restores only the camera.

Try changing only the variance from Covariant to Contravariant in Operational. Both corners have
type `(f a, f b) -> f (a, b)`. The variance changes from covariant to
contravariant, and the related class changes from `Apply` to `Divise`.
The 16 corners describe possible signatures. A signature alone establishes
neither an implementation nor any laws.

### Inspect an operation

Each vertex URL, such as [Decide](https://bumbleblym.github.io/functorium/#operations=dual-sum.id-product),
opens its own inspector. Read the two signatures or expand the explanations,
laws, worked examples, coherence diagrams, alternative presentations and
sources. An inspector keeps expanded sections open across selections.

The domain tensor chooses the inner unit. Product uses `()` and Sum uses
`Void`. The codomain tensor determines the outer unit. The same arrow
direction applies to both maps. Names such as `one`, `zero`, `unone` and
`unzero` describe these structural maps. They need not coincide verbatim
with the polymorphic methods of a Haskell class.

In either chart, pulses traverse all shortest paths in simultaneous
waves. Camera movement reprojects them. The light visualizes coordinate
changes and makes no claim about which structures imply others.

### Compare two operations

Hover or focus a wire to see its endpoints and changed coordinate.
Click a line to compare its endpoints. The closest line wins at overlapping
targets, with the nearer line taking precedence at a crossing. Tab reaches
each visible wire separately. Press Enter or Space to compare. Switch to
**Nested cubes** for all 32 edges, including the eight dashed links between
codomain tensors. Open **Notation** for a glossary and camera shortcuts.

Try [Apply and Unapply](https://bumbleblym.github.io/functorium/#operations=id-product.id-product&edge=dual-product.dual-product~id-product.id-product).
Switching to Categorical retains this comparison even though the pair now differs in two coordinates.
Read the highlighted signatures, expand the law comparison or choose
an endpoint to return to its study. The comparison selector can also
explore pairs outside the edge set.

For the usual Haskell product operations, take f as pairing or its unit
and g as projection or its counit. The identities hold independently.

| Example | Binary g ∘ f | Binary f ∘ g | Unit g ∘ f | Unit f ∘ g |
| --- | --- | --- | --- | --- |
| Reader, pointwise | Yes | Yes | Yes | Yes |
| Maybe | No | Yes | Yes | No |
| Finite lists, Cartesian pairing | No | No | Yes | No |

Yes assumes total inputs and extensional equality. No indicates a concrete
counterexample in the inspector. These are properties of particular choices.

## Explore the graph

Select **Graph** and choose a page from the tabs above the graph. On narrow screens the same
pages appear in a menu.

| Page | Contents |
| --- | --- |
| [Algebra](https://bumbleblym.github.io/functorium/#page=algebra) | Semigroup and Monoid |
| [Functor](https://bumbleblym.github.io/functorium/#page=functor) | Covariant and contravariant functors, application, choice, folds and traversal |
| [Functor composition](https://bumbleblym.github.io/functorium/#page=composition) | Bind, Monad, Extend, Comonad, their prerequisites and related classes |
| [Profunctor](https://bumbleblym.github.io/functorium/#page=profunctor) | Profunctor, bifunctors, categories and arrows |

Select [MonadPlus](https://bumbleblym.github.io/functorium/#page=composition&selected=MonadPlus).
Follow both highlighted branches through `Monad` and `Alternative` to the
shared `Applicative` and `Functor` prerequisites. **Clear focus**, a click on
the background or Esc restores the whole graph while keeping the details open
on desktop. On phones, dismiss the details drawer first.

| Cue | Meaning |
| --- | --- |
| Solid arrow | A declared superclass points to the class that requires it. |
| Dashed arrow | A conceptual extension, such as adding a compatible unit to Bind to obtain Monad. |
| ≃ on a node | An equivalent presentation occupies the class’s position. The arrows refer to the class. |
| Faint dashed card | A library filter excludes this class. Focused paths retain cross-package prerequisites. |

**Libraries** filters by source package. All five packages start enabled.
Use **Show all** to reset the filters. The graph keeps its coordinates, pan
and zoom as you change filters, selection and presentation.

Choose `Applicative`, then **Monoidal** in its details to switch presentations.
Each form has its own URL, definition, laws and examples. Use **Relationships**
for cross-page links, analogies and compatibility conditions. Only solid
arrows count toward prerequisites.

- Search the whole catalogue with `/`, Ctrl+K or ⌘K. Enter a class, operator
  or instance, then use the arrow keys and Enter. Compare works across pages.
- Drag to pan. Scroll, pinch or press `+` and `-` to zoom. Press `0` to fit.
- Press `?` for the guide. Copy the URL to share selection, filters, focus and
  comparison. Links from the earlier family views still open the corresponding
  concepts. Theme preferences stay in the browser.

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

The shell supplies GHC, Cabal, Aeson, Node.js 24 and Python 3. Its Cabal
configuration uses the packages supplied by Nix, so no Hackage index or npm
install is needed. Outside Nix, use a compatible GHC and Cabal with an
up-to-date package index, Node.js 24 or later and Python 3.

Run `npm run build` after edits and refresh the page.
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
entry reachability, both prerequisite diamonds, legacy URLs, node spacing
and wire routing on all four pages at both layout widths. The tests exercise
every subset of the current packages and check all 16 operation coordinates,
32 hypercube edges and the matching corners of the two layers. To evaluate
all four targets without foreign builders, use
`nix flake check --all-systems --no-build`.

With Chrome or Chromium available, run the browser checks after `npm test`.

```sh
python3 test/browser.py google-chrome
```

Replace `google-chrome` with the local browser executable if needed. The test
opens a temporary copy of the development build on loopback. It exercises
the rendered UI at 1440×900, 1024×768, 660×850, 390×844 and 320×620. It checks
selector synchronization, both cube views, radial labels and fading, search, forms,
filtering, focus, comparison and viewport stability. The test harness
is excluded from the published site.

## Continuous integration

[CI](https://github.com/bumbleblym/functorium/actions/workflows/ci.yml) runs
on pull requests, pushes to `main` and manual dispatch. Each native Linux
and macOS runner (ARM64 and x86-64) checks the locked flake, builds the
app and repeats the build with Nix's reproducibility check. The launcher test
compares every file served by the packaged launcher on an ephemeral loopback
port with a fresh development build. The x86-64 Linux job also runs the
browser checks with the Chrome installed on the runner before artifact upload.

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

## Haskell library

The [functorium Cabal package](functorium.cabal) includes a library, a JSON
exporter and a test suite. The library and exporter work independently of the
web frontend. In `nix develop`, try

```sh
cabal build all
cabal test
cabal run -v0 exe:functorium-catalogue
cabal run -v0 exe:functorium-catalogue -- --operations
cabal run -v0 exe:functorium-catalogue -- --guide
cabal run -v0 exe:functorium-catalogue -- --comparisons
cabal repl lib:functorium
```

In GHCi, use the public module to query the catalogue.

```haskell
import Functorium
superclasses catalogue Monad            -- [Applicative]
superclasses catalogue Traversable      -- [Functor,Foldable]
equivalentForms catalogue Applicative   -- [Monoidal]
conceptName (Form UnitAndJoin)           -- "Unit & join"
```

To build the library and exporter with Nix alone, use
`nix build .#functorium --out-link result-library`. The executable is
`result-library/bin/functorium-catalogue`. The default `nix build` still
produces the web application.

## Architecture

- [Functorium.Model](src/Functorium/Model.hs) defines the domain and Aeson
  codecs. `ClassId` and `PresentationId` are separate enumerations.
  `Superclass` connects two classes and carries the declared constraint,
  including quantified constraints such as `forall a. Functor (p a)`.
  `Equivalence` connects a class and a presentation under stated assumptions.
  `Conceptual` records an extension, compatibility condition or analogy.
- [Functorium.Catalogue](src/Functorium/Catalogue.hs) is the single source
  of package versions, concepts, links, comparisons, examples and laws.
  [Functorium](src/Functorium.hs) re-exports the types and provides queries.
  Definitions and equations are display text. Tests cover catalogue
  structure and serialization. They do not compile the example snippets
  or prove the laws.
- [Functorium.Operations](src/Functorium/Operations.hs) generates the
  binary operations and their derived fields. The exporter writes these to
  [operations.json](https://bumbleblym.github.io/functorium/operations.json)
  when invoked with `--operations`. The graph keeps its version 1 contract.
- [The exporter](app/Main.hs) writes JSON to stdout. [build.mjs](build.mjs)
  saves the JSON files in `dist/` and copies the frontend and
  license notices. Nix invokes the packaged exporter. Development builds
  use Cabal. Neither the compiler nor the Haskell runtime ships to browsers.
- [The browser architecture](ARCHITECTURE.md) separates page membership,
  shared links, prerequisite traversal, responsive geometry and rendering.
  It documents how to extend these layers without duplicating the catalogue.

### Catalogue compatibility

The [published JSON](https://bumbleblym.github.io/functorium/catalogue.json)
retains the five version 1 fields `schemaVersion`, `packages`, `concepts`,
`relationships` and `comparisons`. Concept keys also appear in shared URLs.
Preserve them across edits. Bump the version for breaking schema changes.

[The tests](check.mjs) compare the export with a
[semantic digest](test/catalogue.sha256) captured from the
[last TypeScript build](https://github.com/bumbleblym/functorium/tree/69c9e96fd241a275e4faf392e40b71115b2234ca).
The digest ignores whitespace and object key order while preserving array
order, types and values. The repository stores no second copy of the data.

For an intentional content change, review the exported JSON, update the
expected counts or examples in the tests as appropriate, then refresh the
digest and run the checks.

```sh
npm run build
node test/semantic-hash.mjs dist/catalogue.json > test/catalogue.sha256
npm test
```

## License and sources

[MIT](LICENSE). The browser uses native APIs, inline SVG and system fonts.
There are no npm dependencies. Cabal builds the library and exporter. Node.js
assembles and checks the site. Python's standard library serves the static files locally. Nix supplies
these tools separately from the web assets.

[Third-party notices](THIRD_PARTY_NOTICES.txt) cover the Haskell mark,
precautionary icon credits and the referenced Haskell packages. The build
includes both license files. The in-app guide links to the versioned Haddock
documentation and McBride and Paterson's *Applicative Programming with Effects*.
