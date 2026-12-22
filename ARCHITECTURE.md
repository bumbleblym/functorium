# Functorium architecture

## Data boundary

The [Cabal library](src/Functorium.hs) owns concept IDs, source packages,
operations, documentation, comparisons and mathematical relationships.
The exporter writes the version 1 catalogue. The frontend consumes it
statically. No layout coordinates or browser state enter that contract.

`npm run dev` serves the local build on loopback. A development-only
event stream reloads open pages on edits. [The exporter](catalogue.mjs)
checks the source and output digests before rebuilding the four JSON files.
Nix caches the same exports separately from the frontend and filters the
Cabal source to its package inputs.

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

The navbar book and `?` invoke the same contextual help function in
[app.js](web/app.js). Operations supplies its glossary directly.
The graph and comparison views use the graph guide.

### Coordinates and motion

[space.js](web/space.js) gives each vertex four signed coordinates.
The default Operational chart uses variance for Y and direction for Z.
The four coordinate switches and projection picker share
[a track with fixed icons](web/toggles.js). An interruptible, critically damped
spring moves the highlight. One cut across the track reveals the incoming
caption as it conceals the outgoing one. The selected button owns the
highlight, including the whole caption. The press
previews a small displacement. Only release inside the original option
commits a click. Reduced motion snaps to the selected end. Compact fields
use Co and Contra. In narrow grids the inactive end includes
the padding and border for a minimum hit area of 24 × 38 CSS pixels.
The first column of the sliding row selects the chart.
Operational shows variance and direction. Categorical shows domain and
codomain orientation. Tensor stays in the second row. The categorical
headings apply to both rows. Derived values remain in the inspector.
The four active groups retain their full accessible names and coordinate
indices regardless of display order. The table below describes Categorical. In Haskell, `toOperational` computes
Y by exclusive-or of the two Dual flags and takes Z from the codomain.
`toCategorical` recovers the domain flag as Y exclusive-or Z. Both round
trips are checked exhaustively. The charts share 24 of their 32 edges.
Append `&system=categorical` to an operation URL to use that chart.

Two vertices share an undirected edge exactly when one coordinate differs.
These 32 edges encode changes in the controls. They belong only to Operations.

| Chart index | Categorical setting | World direction of the second choice |
| --- | --- | --- |
| 0 | Domain tensor | Up |
| 1 | Domain orientation | Right |
| 2 | Codomain orientation | Back |
| 3 | Codomain tensor | Product or Sum layer |

[camera.js](web/camera.js) maps the first three signed coordinates to
(mapping, tensor, −direction). The world frame is right-handed, with Y
up and Z towards the viewer. Screen Y is negated at projection. The
quaternion and zoom are local to the view. The compass uses the same
basis and the derivative of the projection at the origin.

At home a level lens keeps the denominator constant along world verticals.
Write a = cos(yaw) + sin(yaw), b = cos(yaw) − sin(yaw), q = 0.12/2.12.
The nearest and furthest edge heights scale with 1/(1 ∓ q). At home the
four projected horizontal positions, in order, are −a/(1+qb/a),
−b/(1−q), b/(1+q), a/(1−qb/a). Bisect yaw until the first interval
is half the width of the last two combined. Solving for top-face height
gives tan(elevation) = ((1+q)/3 + q)/a.

Let s be the sine of elevation, s₀ its value at home, d the physical
camera depth and Y the world height. With t = clamp((|s| − s₀)/(1 − s₀), 0, 1)
and w = 10t³ − 15t⁴ + 6t⁵, the perspective divisor is
1 − k(d − (1 − w)sY). The level lens holds through the home elevation.
The blend has zero slope and curvature at both ends and recovers full
perspective at either pole. Vertical lock constrains orbit only. At k = 0
the projection stays orthographic. Projected winding determines visible
faces. Edge splitting and picking use the same endpoint divisors while
ordering and fading retain physical depth.

The bounding sphere covers the entire 4D turn. On each of 32 intervals
of |sin θ|, a secant bounds the convex squared transverse radius. Taking
the smallest axial denominator on that interval gives a quadratic upper
bound. The largest maximum covers every turn, including a camera change.

For radius R, camera depth d and lens coefficient k, horizontal depth
is at most (R + d)/2. Reflecting the point across the horizontal plane
gives depth at most R, and averaging the two depths removes the vertical
component. Full depth d obeys the same bound, hence so does every blend.
Maximizing √(R² − d²)/(1 − k(R + d)/2) gives R/√(1 − kR).
The sidebar fit reserves 53% of the longest text width and half the line
height, plus the gap and halo. On narrow stacked layouts, more of the
name may sit inside the projected sphere. The horizontal allowance
depends on how many measured names fit across the stage. The drawing
already excludes a toolbar strip at each end, so its vertical allowance
can shrink to the marker clearance. A quadratic shoulder smoothly
shifts individual anchors inward near the boundary. Nested mode reclaims
less space because its outer cube needs no eversion allowance.
Each layer uses its own longest measured name and sphere radius.
The tighter limit determines one scale. Selection, rotation and sheet
state are absent from the fit cache key.

The drawing and the orientation indicator share one set of pointer,
wheel and keyboard handlers. Pointer samples update one pose and
render both views together on the next frame. A drag starting on a name or tip
captures the pointer and suppresses the click that would align the camera.

For a stage of width W and height H, set s = min(44 px, W/20, H/20).
Sum/Product has length 1.25s. Both orientation arms have length s.
The size setting scales all three together before camera rotation.
Relative depth and projected length govern the fade.

The shared hub reserves the complete measured extent of each legend,
including the two-line names. A smooth function of the shorter side
increases boundary clearance from 6 to 16 px. On compact stages the
outward gap may tighten to 2 px at the boundary. The fit reserves space
gradually before switching spellings and is recomputed on resize,
font changes or a change of compass size.
Rotation, chart, tensor and projection changes all reuse it.

Overlapping names suppress the more distant one continuously according
to covered area, projected depth and foreground visibility. Names stay
attached to their axes. Text paints above all 24 px tip targets. Presses
in overlapping targets resolve to the closest tip in screen space.
Looking straight down an axis leaves a small central target for the
near end and a ring for the far end. All six remain keyboard accessible.

For a single-cube eversion, [space.js](web/space.js) chooses the local
axis whose outward normal has the greatest dot product with the view
direction. Within 0.02 of the maximum, it retains the previous axis.
It recomputes the sign toward the viewer, then locks both for one
half-turn. A forward clock counts pending toggles separately from the
selected operation. Bursts accelerate up to fourfold without dropping
crossings. Each new half-turn samples the current camera.

The displayed cube starts centred at w = 0. Product to Sum advances
from 0 to π and Sum to Product from π to 2π. Rotating the signed face
coordinate s = ±1 through θ
in the s,w plane produces (s cos θ, −s sin θ). Perspective from w = 4
onto w = 0 scales all spatial coordinates by 1/(1 + s sin θ/4).

Let k = 1/4. Subtract the midpoint of the projected face centres,
−k sin θ cos θ/(1 − k² sin² θ), along the signed axis. The resulting
half-separation is h = cos θ/(1 − k² sin² θ). Its derivative is
−sin θ (1 − k²(1 + cos² θ))/(1 − k² sin² θ)², strictly negative
on (0, π). The faces cross exactly once at π/2 with scales 4/5 and
4/3. At π the cube occupies the initial footprint with the axial
coordinate reflected. At π the camera-facing face therefore starts at
s = −1. Together with the negative sine on (π, 2π), this gives the
same shrinking near face and expanding far face on both toggles.

Each physical corner follows this rotation continuously. At the crossing
the renderer flips the axial bit and the codomain tensor bit of each
corner's identity. It applies the same permutation to both ends of
every comparison. The identity reflection cancels the geometric
reflection at π, so Apply and SumApply occupy exactly the same canonical
corner. This exchange does not rotate the camera or the compass.

Ordinary label visibility, including focus and hover, is multiplied by
cos² θ. The renderer samples the invisible crossing even when it falls
between animation frames. Selection, inspector and URL retain the requested
operation. The tint follows the displayed phase continuously, even
when the selected tensor is several toggles ahead. In nested mode each layer keeps its own corners and only the emphasis changes.

[surfaces.js](web/surfaces.js) enumerates six quadrilaterals per layer.
In view space the plane normal dotted with a face vertex gives the
outward sign relative to the enclosed origin. Applying this sign to
projected winding accounts for the shifted lens and for orientation
reversal during eversion. At a flat crossing use the positive-volume
limit. An edge is hidden exactly when neither incident face faces the
viewer. Nested cubes are classified separately. Translucent surfaces
use a common camera-relative light and paint behind the wires.
The nested overview retains
two independently selectable sets of corners. The Product cube keeps
its own fitted radius throughout a layer transfer. The Sum cube defaults
to 46% of that radius. Only the layer emphasis changes. Inactive names
fade to zero, while faces, wires and dots retain 14% of their usual
opacity. Connecting edges default to 20% opacity. Tapping a codomain tensor follows the
corresponding bridge, retaining all three spatial coordinates. A
450 ms hold temporarily reveals both layers and the paired corner.
Release, cancellation or more than 8 px of travel ends the preview
without changing the route. Bridge comparisons remain persistent. A hidden name leaves no gap in a wire and cannot intercept
pointer input. Hovering a dot, focusing a name or inspecting
an edge restores the corresponding names in place.

An SVG dot with a wide
transparent stroke and a plain HTML button share one operation, one hover
state and one keyboard stop. When hit areas overlap, pointer input picks
the closest visible centre. Tab reaches each operation even when two
names or dots coincide.

Divide camera depth by the layer's sphere radius and clamp to [−1, 1].
For this depth z, the ordinary dot radius is r(1 + z/6). With t = (z+1)/2,
label ink interpolates from the configured rear opacity to full contrast
by t(2−t). This gives 32%, 83% and 100% across the default depth range.
Layer, end-on and overlap attenuation still apply. Overlapping compass
text fades in proportion to the overlap, with a smoothstep from 5% to
40% of the cube label's remaining opacity.

The dot, label and corresponding selector share a reversible 120 ms
preview on the frame clock. Hover and keyboard focus approach 1.25r.
Selection uses the full accent and 19r/12. Adjusting the transparent
stroke keeps the original pick discs fixed across rotation and preview.

[labels.js](web/labels.js) samples 24 directions around each cube corner.
Each of the three projected incident rays downweights directions near it.
The clearance term projects the measured text rectangle onto the normal
of each ray. Foreshortened rays gradually lose influence. A regularized
weighted mean blends competing gaps continuously, including ties. Slanted
edges allow extra vertical clearance for wide names. There is no sorting,
iteration or previous-frame state. During a chart slide, the marker follows
its arc and its offset blends the placements at the two physical corners.

Compass anchors remain radial. For projected tip P, centre C and distance
r, use u = (P − C) / r. The label centre is P + (uₓ (gap + width/2),
uᵧ (gap + height/2)). Below six pixels the denominator is 3 + r²/12.
All dimensions are measured outside the animation loop.

End-on fading compares the projected length of each spatial edge to
its unforeshortened length at the same scale. A smoothstep between
8% and 34% dims the rear name. A second smoothstep accounts for
foreshortened edges shorter than 1.85 lines of text on small cubes.
The transverse component in camera space also bounds visibility so
perspective cannot expose an aligned rear name. On a small inner cube,
the farther endpoint also loses contrast on steep edges. A smooth falloff
uses the depth difference and the edge's horizontal and vertical spans
in units of text width and line height. This leaves the foreground name
in place. Depth decides which end fades, including when the rear
operation is selected or focused.

A single front-to-back pass over the measured boxes handles residual
overlaps, including nonadjacent corners. Each nearer name contributes
only its remaining opacity after layer, depth and eversion fades.
Smooth falloffs in both screen axes and in depth prevent a jump at a
tie. The compass uses the same screen centre and yields to visible cube
text. No overlap calculation moves a label or reads layout in a frame.
A temporary focus readout identifies a concealed keyboard target.
Selection stays in the inspector. Fading never moves a name. Compass names fade near their centre.
The 1.75 px halo replays the stage colour and translucent face fills
behind each glyph in paint order. Four half-plane tests per face reject
unrelated surfaces. Only a crossing face needs a local polygon clip.
Reusable, non-interactive strokes share the native label's opacity and
depth plane, including on the compass. This uses projected geometry
and cached text metrics without reading pixels or layout.
The original wire hit paths remain continuous.

[Depth bands](web/surfaces.js) interleave SVG strokes, dots and HTML
buttons in one stacking context without changing their tab order. Each
name sits at the camera depth of its moving marker, including the inner
cube scale. At equal depths, wires paint first, then dots, then names.
Hover, comparison and selection never raise a marker or its name.

A wire can pass through multiple marker planes. For each crossing at
spatial fraction t, the screen fraction is t d₁ / ((1 − t) d₀ + t d₁),
where d₀ and d₁ are the camera projection divisors. Each occupied (wire, depth band)
slot reuses a single SVG path with the original stroke width and dash
phase. In nested mode, a depth plane can be skipped if the projected wire
misses conservative discs around every dot and caption on that plane.
This includes hidden names that can reappear on hover. All potential
overlaps retain the exact perspective split. No ink is clipped.
At overlapping hits, invert the same fraction to recover camera depth
at the pointer. A fully transparent dot also leaves the nearest-centre search.
Zero-opacity and omitted strokes have no pointer target
but retain their keyboard comparison. Direct path styling avoids SVG
instance shadow trees in Firefox.

One animation frame callback advances the camera, projection, turn and
wave clocks before drawing. Pointer samples accumulate into one pose.
Viewport and font measurements happen on resize, font or preference
changes. The projected frame, face classification and depth bands are
cached across selections. Nested transfers update contrast and pulses
without rebuilding geometry. Light-only frames reuse the projection
and only write pulse and arrival styles. After building, run
`python -B test/pacing.py` to sample frame intervals, script time,
style recalculations and layouts in Chromium at desktop size and at
390 × 844 with fourfold CPU throttling. Compare identical timelines
on the same host. These are diagnostics, not CI time thresholds.

Linux x64 uploads one Pages archive. Chrome and three parallel Playwright
jobs extract that archive into a clean `dist/`. Pages waits for Linux x64
and all four browsers. ARM Linux and both macOS checks run independently.
Checks supersede older runs per ref and runner or browser. Deployments
queue separately and check the tip of main just before publishing.

Run `python -B test/render.py` for all engines or append one engine
name, e.g. `webkit`. Install the test-only
packages with `python -m pip install -r test/requirements.txt` in a virtual
environment and run `python -m playwright install chromium firefox webkit`.
The test hides each wire individually and compares actual pixels in
Firefox, Chromium and WebKit for all 12 single and 32 nested edges.
The same suite exercises the chart slide, sheet and nested hold gestures, then
visits all sixteen operations in both charts, projections and themes at
five sizes from 320 × 568 to 1440 × 900. It compares the visible control
values with each stable categorical identifier
and checks the selected caption, field positions and collapsed sheet.
These packages are only needed for the cross-browser suite.

Each chart maps operation IDs to the 16 signed corners. Edges are ordered
by axis and corner so every SVG segment keeps the same position in either
chart. Changing charts exchanges the two Y positions on each Oplax face.
Each exchanging pair follows opposite quadratic arcs, keeping its
midpoint fixed. Each dot travels at most a quarter of the projected edge
or 24 CSS pixels off the segment, whichever is smaller. Its name uses the
interpolated corner offsets throughout. Reversing the switch retraces these arcs.
[The flat chart picker](web/coordinates.js) keeps two chart rows on
stationary tracks. A signed displacement u counts steps of 56 pointer pixels.
The nearest integer selects the chart, and (1 − cos πu)/2 drives the
marker exchange. The icons and values translate by 22 times the
signed distance to the chart. The two neutral names trace opposite
phases of an ellipse in the vertical and depth plane. Its projection
keeps the text upright, dims the rear name at the crossing and leaves
the preview at 90% scale and 65% opacity. Heading text shifts and
shrinks as it fades. One Domain/Codomain pair changes rows only while
invisible. The switch outlines and tensor row stay fixed. Neutral thumbs keep the
accent on the chosen icons. The first three signed coordinates link
each choice to one compass tip for pointer and keyboard previews. A
coordinate change briefly reinforces its destination on the frame clock.
The fourth coordinate has no spatial tip. During direct manipulation
the same clock raises compass contrast and softens the toolbar.

A 28 px drag reaches the next selection in either direction. A full
cycle takes 112 px. A discrete step settles in about 250 ms, while
ordinary binary switches retain their 195 ms response. Pointer position
and velocity use the same conversion. Samples coalesce on the shared
frame clock. Release, cancellation and lost capture settle at the nearest
integer. Release velocity sets only the initial tangent of the same critically
damped spring used for binary switches. A bounded excursion prevents a fast
release from crossing into the next chart. The highlight interpolates between
the two switch positions. Accent strength follows the heading fade through
neutral at the midpoint. A drag suppresses its compatibility click and contributes at most one history entry. Wheel input,
the preview, current name and arrow keys advance the same unwrapped position.
The wheel handler groups a burst and its decaying tail. A pause, reversal,
distinct repeated notch or fresh acceleration after decay starts another slide.
Reduced motion keeps direct manipulation and snaps without coasting.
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

### Operations layout

The viewport grid uses the dynamic viewport height inside safe-area
insets. Equal clearance above and below the drawing keeps the camera
origin at the midpoint of the full stage. The entire stage accepts orbit
gestures, including its margins and the gap between toolbar controls.
The controls and settings panel keep their native input. Compact navigation
depends on viewport width so browser chrome can change the height without
rearranging the header. The compass floats over the stage.
Its hub, tips and labels accept input without reserving a layout row.
The top-left projection switch and the chart picker in the first
coordinate row retain their full accessible names. Both coordinate rows
stay outside the scrollable inspector. A resize observer chooses the grid
from actual space below the navbar and inside the safe areas. A 480 px
stage and a 340 px inspector fit side by side when at least 500 px tall.
Smaller layouts use a sheet. Short windows with at least 512 px of width
keep the controls alongside the stage. Other compact layouts stack them.
CSS consumes the same two layout classes. A fixed handle row means
opening the inspector does not
change the camera, fit or drawing bounds. Comparisons keep the same
coordinate controls and never scroll the document.

[The compact sheet](web/sheet.js) hosts operation details, comparisons
and the same preferences panel used on desktop. The handle supports
taps, captured pointer drags and the arrow keys. A downward swipe
at the top of the content steps down one level. Escape and the close
button return focus to the originating control. The sheet is non-modal
so that the camera remains available above it.

Only a direct activation of a dot, label or wire requests automatic
opening. The animation clock waits for the latest wave and any queued turns.
An operation opens a summary in the selector and handle tracks. In two columns
it stays in the right column. Selecting a second vertex updates this preview
in place. Expanding reveals the scrollable study. Comparisons and settings
retain their half-height stop. Selector, camera, chart and projection
changes cancel pending requests. The collapsed handle retains its accessible name. One visible native
heading moves from the handle centre to the inspector, interpolating
font size and spacing without scaling a text bitmap. A registered CSS
number tracks pixels of sheet travel. Both the translation and heading
use it during drags and interrupted snaps. The heading stops changing
at the preview position, leaving the summary and formula slots fixed.
A fixed-height sheet translates with the finger. Release position and
recent velocity choose a snap point. Only downward drags starting at
the top of the content take over from native scrolling. Controls retain
their own gestures. The compact timings at 1× are 185 ms per wave,
420 ms per half-turn and 150 ms per sheet snap. Reduced motion skips
the transitions.

### Operation formulas

[The formula](web/formula.js) keeps one selectable Unicode destination
in logical order. The copy button uses that same string. A decorative
layer aligns the two expressions with the text's monospace cells. The
right arrow stays in the text layer. The two tensor signs turn by 45°
independently. Direction advances the expressions halfway around a
perspective ellipse with a 1.25 em vertical radius. The rear expression
fades before passing the arrow. The fixed row reserves the larger arc
below the baseline and keeps the copy control outside the orbit.
Descriptions share a centred two-line slot where wrapping is possible.
Changes of chart or variance alone leave the formula at rest.

The shared frame scheduler uses the diagram duration. Each input adds
a smooth step with zero endpoint velocity to the current phase. Completed
steps wrap at eight tensor turns or two direction changes. Hidden and
reduced-motion updates resolve immediately, so opening details never
replays a selection.

### View preferences

[preferences.js](web/preferences.js) defines the controls, defaults and
constraints together. Browser storage uses `functorium.view.v1`. A copy
is a JSON object with version 1 and a settings object. Imports require at
least one recognized field. Missing fields take their defaults so earlier
exports still work. Invalid types, extra keys, unsupported versions,
out-of-range or off-step numbers and malformed colours fail before any
changes are applied. Storage failure leaves the controls usable in memory.

The camera and the route are outside this record. In upright mode only
yaw and elevation change on drag. At a pole the camera's horizontal
basis supplies the heading. With the lock off, compose rotations about
the screen axes. Optional inertia integrates an exponential decay over
elapsed frame time and stops on new input. The animation clock accumulates
elapsed time times the selected speed. System follows reduced motion.
An explicit Off finishes a pending transition immediately.

The 12% perspective default describes near-to-far height growth at home.
Eversion perspective is a separate inverse eye distance k, default 25%.
The interval 0 to 50% keeps 1 − k²(1 + cos² θ) positive and the projection
finite. At zero, the two faces coincide at the flat crossing. With
perspective the world origin remains fixed even when the projected
silhouette is asymmetric.

In single mode the Sum fraction follows turn progress. In nested mode
the outer material always uses Product and the inner material always
uses Sum, with independent layer emphasis. Material inversion negates
the base tone's offset from middle grey. Lighting inversion negates
the signed directional contribution. Ambient has no directional term.
The viewport background follows the same continuous Sum fraction.
The inline bootstrap resolves system appearance before the stylesheets load.
Only explicit light or dark choices are stored under `functorium.theme`.
Selecting the current system colour clears that choice. The old `light` key
migrates true to light and false to automatic. With storage blocked, the same
rules apply in memory. The diagram observes the resolved root class.

Operation names and compass text use cached DOM metrics in the same type
as their visible labels. The native formula reserves a fixed cell for its
arrow. The Apple Silicon check runs `test/render.py chromium --typography`
with installed Chrome and reports the platform fonts that painted each run.

Product starts in the application theme. At Sum, Tint (the default)
mixes in 5% of the opposite viewport colour in sRGB, Unchanged keeps
the theme, and Invert blends to the opposite colour. Only the diagram
changes. Version 1 preferences migrate explicit `invertBackground`
booleans to Invert or Unchanged and retain saved opacity values.
Foreground and selection colours adapt to the canvas luminance.
Face opacity defaults to 12% in light mode and 18% in dark mode.
An omitted v1 faceOpacity follows the theme. A saved or imported value
overrides both defaults until Restore defaults. The slider reads the
actual opacity, with the full 0–100% range in both themes. Zero shading
gives every visible face in one layer the same fill. Raising shading enables
directional lighting and its inversion. Rear label opacity starts at 32%.
Above 18% opacity, a narrower range
of material greys and stronger wire contrast keep the drawing legible.
The opacity control still determines how much of the surface behind a
face is visible. The chosen accent remains stored verbatim.

Auto keeps six labels at every size. Categorical orientation names
always centre Id or Dual on a second line below Domain or Codomain.
Compact labels use Dom. and Cod. or Co and Contra. Accessible names
and tooltips stay complete. Lines only hides the text. Hidden removes
the compass without changing the fit. Disabled controls keep
their saved values. Nested fitting uses the ordinary bounding sphere
without reserving any room for eversion. Visible faces retains the v1
JSON value `Front` and means membership of at least one visible face. By codomain draws
filled Product and hollow Sum vertices. Omitted comparison strokes lose
pointer targeting and reappear on keyboard focus.

## Mathematical documentation

`Structure` and `Signature` in [Operations](src/Functorium/Operations.hs)
construct the two arrows before rendering. Product and Sum carry their
own units. [Guide](src/Functorium/Guide.hs) assigns each operation a study
with examples, limits, unital extensions and correspondences. Conditions
encode two routes through each commutative diagram. They are obligations,
not automatically established theorems. The reference index links to
existing typed class IDs and to the catalogue paper, alongside nLab articles.
The Haskell catalogue supplies exact package versions, modules and instances.

[study.js](web/study.js) renders each signature once, in the summary
of its native disclosure. The adjacent copy button uses the same source
string and stays independent of the disclosure. Operation contains
naturality and associativity. Unit (lax) or Counit (oplax) contains
the corresponding coherence diagrams. The header links to the related
class when one exists and otherwise uses the glossary term Proposed.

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
over projected wires. Hover and click share a nearest-segment calculation
with an interpolated depth tie-break. Each visible wire has an independent
keyboard target, including coincident wires. The nested view exposes all
32 comparisons. An inspected pair owns the highlighted wire, endpoints
and coordinate until the user chooses another pair or closes the inspector.
Camera movement clears transient previews. Only a new pointer movement
or focus can preview a wire after the camera settles.
The inspector highlights changes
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
