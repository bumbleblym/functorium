# Graph architecture

## Data boundary

The [Cabal library](src/Functorium.hs) owns concept IDs, source packages,
operations, documentation, comparisons and mathematical relationships.
The exporter writes the version 1 catalogue. The frontend consumes it
statically. No layout coordinates or browser state enter that contract.

[The adapter](web/data.js) indexes class declarations and equivalent forms,
preserves the basis and explanation of conceptual links and assigns display
colors. Search and comparison operate on that entire index. A page and a
package filter only affect the graph.

## Projection and rendering

| Concern | Owner | Invariant |
| --- | --- | --- |
| Identity | Haskell `ConceptId` | A presentation has its own stable ID even when it shares a position with a class. |
| Page membership | `pages` and `locate` in [model.js](web/model.js) | A page contains all declared prerequisites of its slots. Shared prerequisites can appear on several pages. |
| Selection | `readRoute`, `writeRoute` and `choose` | The selected ID drives details. A separate flag controls focus. |
| Presentation | `slotOf` and the presentation map passed to `project` | Equivalence records resolve a form to a class slot. Selecting a form changes its label and inspector. |
| Hierarchy | `ecosystem` | A directed edge records an explicit declaration and its original constraint, including quantified constraints. |
| Visibility | `project` | Package exclusions come from the class occupying the slot. A form retains its own bibliographic source. |
| Highlighting | `prerequisites` | Traverse all incoming hierarchy edges. Keep every edge even when two paths share a parent. |
| Coordinates | `layoutFor` in [graph.js](web/graph.js) | Only page and viewport class determine the coordinates. |
| Viewport | [app.js](web/app.js) | Fit on initial load, page change, resize or explicit reset. Selection and filter changes reuse the same plane. |

For example, `Monoidal` resolves to the `Applicative` slot. Its own details
explain the assumptions behind the equivalence. The card keeps the name
`Applicative` because the declared edge from `Functor` belongs to that class.
A form never participates in a GHC constraint.

The renderer draws dashed arrows only for explicit conceptual extensions
between classes on the page. The details panel distinguishes the direction
of an extension, compatibility, analogy and equivalence. Links between forms
remain attached to those forms. Geometry, colors and package membership
have no role in deciding whether a prerequisite exists.

### Layout and focus

Every page has a single grid specification. Relative positions within groups
use column and rank units. Narrow viewports wrap groups and apply sparse
position overrides to fit three columns. For a given viewport the grid stays
fixed across filters, presentations and focus. Wires use cubic segments with
dedicated lanes around intervening cards. Tests sample every segment and
check spacing, endpoints and arrowhead separation.

The graph retains all slots in the DOM. A filtered card becomes a disabled,
faint outline. A focused path keeps its members legible, with dashed borders
for excluded sources. Clearing focus restores the current filters. Search
and contextual links can select any entry, including a filtered one.
Keyboard traversal can pan to reveal an offscreen button. Changing the
selection itself leaves the camera alone. Compare suspends the graph and
restores the same camera when the viewport has not changed.

### Shared URLs

`#page=composition&selected=Unit+%26+join&hide=comonad` selects the
presentation `Unit & join`. Repeat `hide` for additional packages. A URL
with a selection focuses its path unless `focus=0`. Compare adds
`compare=1`, `a` and `b`. Pan, zoom and the theme are local.

The legacy `view` numbers 0 through 5 provide page and default selection
hints. An explicit valid concept wins over a stale hint. Old `mode=standard`
and `mode=fine` links use the unified ecosystem with all packages enabled.
A link to a former Monoidal forms entry opens its class slot directly.

## Extending the model

- **New package.** Add its provenance and declarations in Haskell. The
  filter list comes from the exported packages. Place any new classes in
  the appropriate pages and grids, checking prerequisite closure. A package
  needs no dedicated page or coordinate map.
- **Another hierarchy.** Pass a distinct set of validated prerequisite
  edges to `project`. A future Proposed interpretation needs its own
  specification IDs, evidence for implications, labels and legend. Keep
  declared GHC constraints intact. The current UI only offers the ecosystem.
- **Dimensions and laws.** Define valid specifications in the library first.
  Keep domain and codomain orientations (Id or Dual), tensors (sum or
  product), binary and nullary operations and composable law sets separate.
  Allow law-only refinements. Derive variance and lax or oplax direction
  from validated inputs. Never infer that a Cartesian product of choices
  describes valid nodes. A future variance diagram can reserve positions
  for Invariant, the opposing branches, Phantom and Proxy independently of
  the proof or declaration of any edge.
- **Selection and operations.** Resolve future selector changes and node
  clicks through the same validated specification ID. Define how ambiguous
  or unavailable combinations are handled before exposing selectors.
  Conventional and structural presentations, including `(,)` and `Either`,
  should project that identity independently of hierarchy choice. Executable
  conversions in both directions need explicit assumptions and tests.
  Examples in the current catalogue are display text.
- **References.** Extend the typed source model for multiple references
  including nLab alongside Haddock and papers. Review schema compatibility
  before changing the exporter.

The future dimensions, mathematical implications, conversions and higher-kinded
redesign are outside this milestone.
