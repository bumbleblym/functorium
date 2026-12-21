# Functorium architecture

## Data boundary

The [Cabal library](src/Functorium.hs) owns concept IDs, source packages,
operations, documentation, comparisons and mathematical relationships.
The exporter writes the version 1 catalogue. The frontend consumes it
statically. No layout coordinates or browser state enter that contract.

[The adapter](web/data.js) indexes class declarations and equivalent forms,
preserves the basis and explanation of conceptual links and assigns display
colors. Search and comparison operate on that entire index. A page and a
package filter only affect the graph.

## Operations

[Functorium.Operations](src/Functorium/Operations.hs) pairs a domain and
codomain. Each side has an orientation (`Id` or `Dual`) and a tensor
(`Product` or `Sum`). The exporter generates the 16 binary operation shapes
in a separate `operations.json`. The browser reads the derived fields from
that file. The existing catalogue and superclass traversal stay independent.

For domain tensor C and codomain tensor D the lax arrow in the underlying
Haskell category is `F a ⊗D F b → F (a ⊗C b)`. Product uses `(,)` and Sum
uses `Either`. Dual in the codomain reverses this arrow. Matching orientations
give covariant F⁺ and differing orientations give contravariant F⁻. The
inspector retains variance because two corners share each Haskell signature.
The four explicit class links identify related operations in the catalogue.
They carry no implication about units, laws or superclass constraints.

### Coordinates and motion

[space.js](web/space.js) gives each vertex four signed coordinates.
The default Operational chart uses variance for Y and direction for Z.
The inspector uses one table with Domain and Codomain columns and
Orientation and Tensor rows. Variance and direction belong to the mapping
as a whole and appear below the table. The switch beneath the fields
changes which pair of values is derived. All six positions stay fixed.
The four active groups retain their full accessible names and coordinate
indices regardless of display order. The table below describes Categorical. In Haskell, `toOperational` computes
Y by exclusive-or of the two Dual flags and takes Z from the codomain.
`toCategorical` recovers the domain flag as Y exclusive-or Z. Both round
trips are checked exhaustively. The charts share 24 of their 32 edges.
Append `&system=categorical` to an operation URL to use that chart.

Two vertices share an undirected edge exactly when one coordinate differs.
These 32 edges encode changes in the controls. They belong only to Operations.

| Axis | Setting | Unrotated projection |
| --- | --- | --- |
| x | Domain tensor | Horizontal |
| y | Domain orientation | Vertical |
| z | Codomain orientation | Depth |
| w | Codomain tensor | Product or Sum layer |

[camera.js](web/camera.js) owns the unit quaternion and zoom. Camera
pose and zoom are independent of application state and shared URLs.
Both screen axes use the same orthographic scale. A cube with half-edge
one has a circumsphere of radius √3. A resize reserves that radius around
the viewport centre, with room for labels. Orbiting never refits the
silhouette or changes the scale set by the user.

The drawing and the orientation indicator share one set of pointer,
wheel and keyboard handlers. Each input updates one camera pose and
renders both views in the same event. A drag starting on a name or tip
captures the pointer and suppresses the click that would align the camera.

The compass projects all six signed basis vectors with the cube's
quaternion. Each alignment control sits on the projected tip. Its text
is a separate hit target. Looking straight down an axis leaves a small
central target for the near end and a ring for the far end. All six
remain keyboard accessible. Changing charts remeasures the names while
keeping the tips and camera fixed.

For a single-cube eversion, [space.js](web/space.js) locks the pair of
faces most nearly perpendicular to the viewing direction. The signed
half-separation q runs from +1 to −1 for Product to Sum. Face tilt follows
q and the two half-edges become 1 − 0.54(1 − q²) and 1 + 0.18(1 − q²).
At q = 0 the squares are coplanar and concentric. A slight opposing twist
makes the passage visible even end-on. The larger face still fits inside
the original sphere because q² + 2(1 + 0.18(1 − q²))² ≤ 3. The endpoints
differ only by reflection in the screen plane. Going back retraces the
same curve. A new selection starts from the current parameter.

The renderer binds the selected layer's names and comparisons to the
same eight buttons and twelve wires at the start of the change. Edge
hit areas and pulses use those projected corner positions.
Stroke weight and contrast convey depth. The nested overview retains
two independently selectable sets of corners. The Product cube keeps
the single cube's radius. The Sum cube has 0.32 times that radius.
In the nested projection the eased turn parameter interpolates contrast
between the two layers. It leaves their positions and hit targets intact.
Dashed connectors stay faint. Hover, keyboard focus and comparisons can
reveal individual operations across layers.

An SVG dot with a wide
transparent stroke and a plain HTML button share one operation, one hover
state and one keyboard stop. When hit areas overlap, pointer input picks
the closest visible centre. Tab reaches each operation even when two
names or dots coincide.

[labels.js](web/labels.js) positions compass and cube text in the same
render pass. For a projected point P, centre C and distance r, take
u = (P − C) / r. The label centre is P + (uₓ (9 + width/2),
uᵧ (9 + height/2)) in CSS pixels. Below six pixels the denominator is
3 + r²/12. It matches r in value and slope at six and gives zero offset
at the centre. The renderer measures intrinsic text dimensions before
applying transforms. No prior frame, neighbour or depth ordering enters
the position calculation.

On the active layer, foreground names and the selected name are opaque.
Only the rear names fade with depth. Compass names also fade near the
centre. Hover and focus reveal individual names. An opaque SVG cutout
clears the full box of each visible name from wires and pulses, independent
of its contrast. The transparent edge hit paths remain intact.

Both charts use the same physical corner assignment from the Operational
coordinates. The camera rotates this embedding freely. Changing charts
changes adjacency and labels while preserving the pose and every corner.
The eight connections for direction or codomain orientation crossfade.
In Categorical, the codomain orientation edges cross the faces diagonally because changing
codomain orientation alone changes both direction and variance. The
domain orientation labels use the Codomain Id face as their reference. On the
Dual face the sign of domain orientation relative to variance reverses.
A wire crossing creates no new vertex. Picking, comparisons and pulses
use endpoint identities from the active chart.

[light.js](web/light.js) follows every shortest path.
A vertex participates when its two distances to the endpoints sum to their
Hamming distance. Each edge between successive levels carries a pulse.
The current projection drives the light positions on every frame. A new
selection cancels the old wave. Reduced motion skips all transitions.

An empty hash and `#operations` open the default single cube. The URL
`#operations=dual-sum.id-product&projection=cube` selects the single cube
at the shape related to `Decide`. Keys encode domain then codomain, with
orientation first. Each selector and vertex updates the same point. Layout,
animation and export order play no part in its identity.

## Mathematical documentation

`Structure` and `Signature` in [Operations](src/Functorium/Operations.hs)
construct the two arrows before rendering. Product and Sum carry their
own units. [Guide](src/Functorium/Guide.hs) assigns each operation a study
with examples, limits, unital extensions and correspondences. Conditions
encode two routes through each commutative diagram. They are obligations,
not automatically established theorems. The reference index links to
existing typed class IDs and to the catalogue paper, alongside nLab articles.
The Haskell catalogue supplies exact package versions, modules and instances.

[Constructions](src/Functorium/Constructions.hs) contains the executable
examples. The build copies marked definitions verbatim into `guide.json`
beside the exporter’s guide. The tests check each reference and code key.
The inspector uses the same functions that Cabal compiles. Round trips
are extensional under the stated naturality and totality assumptions.
Proof sketches and selected finite checks have different strengths.
Coherent choices for general functors in the proposed classes remain open.

## Operation pairs and evidence

[Edges](src/Functorium/Edges.hs) normalizes unordered pairs of different
categorical keys. A pair ID joins the sorted IDs with `~`. The hash field
`edge` is independent of the selected operation, projection and coordinate
system. The export records the changed axes in each chart for all 120 pairs.
A difference of one selects 32 edges per chart. Their union has 40 pairs.
The same inspected ID persists if the difference grows. Reversed arrow
types are a syntactic observation only.

[Interactions](src/Functorium/Interactions.hs) assigns evidence to a
nonempty group of operations without consulting either graph. Each record
can carry assumptions, typed relationships, laws, compiled examples,
counterexamples and references. Round trips have separate evidence for
the two equations at each arity. Adding a law without an implementation
requires no coordinates. A future implication order will need separate
evidence for entailment between specifications.

[The comparison view](web/edges.js) draws transparent 22-pixel hit paths
over projected wires and offers a list when several segments are close.
This also lets users reach hidden and end-on edges. It highlights changes
within each side of an arrow and joins evidence by endpoint membership.

## Graph projection and rendering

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
- **Dimensions and laws.** Keep the binary shapes separate from validated
  specifications. Add nullary operations and composable law sets in the
  library, allowing law-only refinements. Specify how an operation maps
  to zero, one or several classes before synchronizing graph nodes with
  the selectors. Reserve variance diagram positions independently of
  evidence for implications.
- **Presentations.** Project conventional and structural operations from
  the same specification independently of hierarchy choice. Executable
  conversions in both directions need explicit assumptions and tests.
  Examples in the current catalogue are display text.
- **References.** Extend the typed source model for multiple references
  including nLab alongside Haddock and papers. Review schema compatibility
  before changing the exporter.

Mathematical implications, executable conversions, law derivation and the
higher-kinded redesign remain open.
