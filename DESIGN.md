# Functorium design rules

Make a relationship easy to discover, inspect and compare on first use.
People should be able to start exploring with the defaults.

Use these rules when changing a view. [Architecture](ARCHITECTURE.md)
explains how the application implements them. [Testing](TESTING.md) covers verification.

For each change, identify the principle that should guide the next similar
decision. Refine the relevant rule here when that principle changes.
Record changes to responsibilities and invariants in Architecture.

## Across the application

### Hierarchy, colour and type

- Make the mathematical subject the first thing to read. Keep navigation and controls quieter than the subject.
- Keep the canvas, controls, source code and prose neutral. Reserve one accent for selection, active paths and direct feedback. Pair it with a marker, line weight or explicit state.
- Give one subject one visual identity across views. Use shared type sizes for annotations, labels, prose and prominent controls. Reserve larger type for the subject and its mathematics.
- Give the same action the same marker and keyboard behaviour across views. Distinguish links within the explorer from links to external sources.
- Set identifiers, signatures and formulas in monospace. Use system sans serif for prose and controls. Establish hierarchy through alignment, space and contrast before adding weight.

### Space and legibility

- Cite sources beside the claims they support. Keep reading lists specific to the subject in view.
- Use the same name for the same concept across views. Keep evidence with the exact operation, unit or counit it supports. Distinguish a shared type from a shared law.
- Keep navigation, appearance and keyboard focus predictable when changing subjects. Reuse the same inspector rhythm for a name, a short interpretation and progressively disclosed detail.
- Align related elements to shared reference points. Centre an icon and its caption as one unit.
- Preserve visual centres through changes in size, state or depth. Keep the user's framing when opening details or filtering a view.
- Use spatial relationships to communicate structure. Make the meaning of a connection explicit wherever it could be mistaken for a mathematical claim.
- Group related material with whitespace and alignment. Use fine rules between sections. Give a surface a visible boundary when it signals an interaction or protects text from overlap.
- Give a small mark a generous target without enlarging the mark. Check both the painted area and the usable space around it.
- Keep labels attached to their subjects. Fade secondary detail progressively before moving a label or shrinking its type. Let a moving boundary hide a whole label before it clips the text.

### Selection and feedback

- Keep a selected class visible as the reader moves between cells. The current cell has its own marker. Choosing an operation in a table or search switches the highlights to its providers.
- Give explicit inspection priority over a passing preview. A preview must be reversible without changing selection or navigation history.
- Show the link between a control and its subject in both directions. Clear transient feedback when the gesture ends or changes purpose.

### Controls and motion

- Make the visible choice and its hit area agree. Keep controls stable as captions change.
- Explain prerequisites for actions that must remain visible while unavailable. Make the explanation available with touch, pointer and keyboard.
- Acknowledge a press immediately, commit on release and allow cancellation by dragging away. See [Studio Nine’s switch study](https://studionine.agency/insights/the-switch).
- Use motion to preserve object identity. Move only what changes and keep common reference points still.
- Direct manipulation takes precedence over animation. Follow the gesture, allow interruption and reverse from the current position.

### Responsive layout and accessibility

- Choose layouts by the space the subject and its controls need. Fit transient surfaces to their contents and keep them stable during interaction.
- Keep adjacent surfaces level with a subtle separator. Increase elevation progressively with actual overlap.
- Keep the subject and its source visible while long details scroll independently of the diagram. Show where content continues and how much remains.
- Provide keyboard equivalents, visible focus, complete accessible names and a way back to the triggering control.
- Preserve selectable mathematical text and its reading order. Expose each expression once to assistive technology. Copy the displayed source verbatim and identify any included imports.
- Follow system appearance and motion preferences unless overridden. Preserve every outcome with motion reduced.

### View preferences

- Offer a preference when people need different ways to read or operate a view. Resolve purely decorative choices in the design.
- Group controls by what they affect. Put shared feedback with the interaction that triggers it. Let the group supply context for short labels. Keep names, order and meaning consistent across screen sizes.
- Distinguish visibility from emphasis. Name a fade for what drives it, such as depth or inactivity. Keep the direction predictable. Increasing fade makes a mark fainter.
- Show a dependent control only while it can have an effect. Preserve its value when hidden and keep the controlling choice reachable.
- Keep the subject visible while adjusting it. Preview changes immediately and let people replay motion.
- Follow system and layout defaults until overridden. Show the effective value and let people restore one default without disturbing other choices, camera position or mathematical state.

## View-specific rules

**Atlas** — Name each view in the navigation bar, including on phones.
Keep the native chart picker at the top left of its diagram or table.
Use icons with accessible names. Extend the pill for projection choices
only on charts that have them. Keep the picker focused when it moves.
Show the chart name beside the picker on tables and let long names wrap. The foreground
name on the coordinate wheel follows the drag. Let position convey dimensions. Depth determines occlusion, even for a selected operation. Keep the compass and diagram in the same frame of reference and let axis endpoints align the view, as in [Blender’s navigation gizmo](https://docs.blender.org/manual/en/latest/editors/3dview/navigate/introduction.html).

Keep a shared operation recognisable at every coordinate. Use a solid
underline for binary provision and a dotted one for a unit alone. Label
an empty cell “open question”. Give each neighbouring cell one link and
group the names of all relations that lead to it. Keep signature restatements beside the
implementation evidence, including disagreements. A table row keeps its
operation and three directions together on narrow displays.

**Hierarchy**

- Follow [Figure 1 of the Typeclassopedia](https://caiorss.github.io/Functional-Programming/papers/Typeclassopedia.pdf#page=3). Fit a fine outline to one class name. Keep simple diamonds straight. Spread crowded arrows apart and curve longer routes around intervening labels.
- Keep positions stable across filters and presentations. Trace all declared prerequisite paths. Distinguish conceptual links by line pattern.
- Share label positions, arrow paths and the camera across Current and Proposed. Draw covering arrows. Keep inherited claims in the inspector with their source, comparison release and evidence. Fade proposed classes in and dim proposed removals in place. Use the current hierarchy throughout the atlas.
- Open Orion, named for the constellation on the star atlas, with the sheet collapsed unless the reader requested a selection. Keep connections visible up to the edge of the viewport.
- Let Inspect reopen the last operation. Give an operation its own heading and list its providers. Show one restatement per class and let the reader expand the rest.
- Open dense graphs on a readable branch and keep the overview one action away. Keep methods and package provenance available in details and search.
- Pages choose the kind of parameter, Libraries the declaring package and Branches the operations. Keep signature bags inside the family menu. In Composition, distinguish an inheritor of `join` from a prerequisite brought along for context.
- Pair Product with One and Sum with Zero. Each is an operation slot. A list admits both cartesian and pointwise pairing, and both singleton and repeated units. Leave all the fillers visible. Give a refinement a class when it adds a law, such as ZipPair’s diagonal or UnitalSum’s two identities.

**Frontier**

- Keep the reader in flight when the keyboard opens or closes. Search takes the reader to a match. On a miss, keep the landing in view with a way to clear the search. Clearing returns to the stop where the search began.
- Lead with findings. Group consequences and separating carriers under one headline. Credit earlier results by name, with direct links. A partial precedent stays visible as related work. Show a documented law when it fails and name the affected instances. Keep declarations, tables and passing tests available from Atlas and Orion.
- Diagnose a broken agreement one carrier at a time. A coherent repair preserving the carrier’s meaning and its other instances points to an instance bug. If none exists, even one natural carrier marks a boundary.
- Start both journeys at the bottom with the vehicle centred. Let the planet reach both sides of the screen and continue under the lower controls to the bottom edge. Zoom the planet and vehicle together. Keep the elevator on its gantry and the ship on its pad until the zoom finishes. Give their docked hulls the same height. In Mondrian, **Start the ascent** keeps the gantry planted on the surface as the cab moves left beside Carriers. Align each level name with the centre of its station on the shaft and put its description directly below the name. Keep the planet visible beneath the first reading. Scrolling farther lifts the cab away as the gantry and planet recede together. Track each vehicle through the zoom with one continuous pan, reversible at every point. In Bifrost, **Chart a course** flies to the first milestone. Let both journeys accelerate and settle as the horizon recedes and the first reading comes into view. Leave the launch pad clear. As the vehicle reaches the rail, float the selector in the bottom left and search in the bottom right. Keep the selector and Key within the width of the shaft or planet column. Let readings scroll to the bottom edge and keep links between the controls tappable. Tap the magnifier to unroll search to the left. Keep the right edge fixed and roll back when an empty search loses focus. Press / to focus search, going straight to the first stop when launching. Bifrost shows status on the cards and follows chronology without a status filter.
- Show just the current level or milestone name in the button. Tap it to zoom in on the vehicle. Bring the current name out of the button and unfold a wheel above and below it, with The stars first. Scroll, tap or use the arrow keys to bring a destination to the pointer. The reading stays put until Confirm or Enter. Pull back at the chosen stop, returning the name to its button. Cancel or Escape restores the original view. Respect reduced motion. Let links in the reading travel directly without opening the wheel.
- In Mondrian, each level begins at a large station with a distinct silhouette. Its findings dock in smaller monochrome modules on the same shaft. The hull identifies the kind, the attachments show the status and a star marks a rediscovery. Key slides up as the level selector appears beneath it. Group the hulls on the left by level in ascent order. Use the same winged station to identify each level in the key and on the shaft. Keep law and class corrections with their families. Show fittings in decreasing order of support above the rediscovery mark on the right. The cab passes birds, clouds, aircraft and satellites on its way up. Anchor each stretch of sky to its level. Nearby birds slip past faster than distant satellites. Reversing the climb brings the same scenery back. Send flights across the shaft in opposite directions, one in front of the cab and one behind. Keep both moving while the reader rests. Keep the figures and stars in the left rail during flight, clear of the readings. The climb ends among shooting stars, their streaks pointing back along the curve.
- In Bifrost, find each milestone by its name and its own planet. Keep each planet with its milestone through insertions and reordering. Any two monochrome planets differ in at least two features among silhouette, rings, moons and surface markings. Keep the shorter axis of every planet at least four fifths of the longer one, excluding rings and moons. Launch the ship from a pad at the first planet’s horizon. Space the planets across the rail. Leave a clear margin between the outermost bend of the road and the whole reading column, including the findings between milestones. Fade the map at the top and bottom of the rail. Bow each hop out by a quarter of its chord length, alternating sides. Bank the ship along the curve, tracing only the part already flown. Keep altitude proportional to the distance scrolled between milestones. Use class and law names to explain what changed and link to the historical revision.
- After the final reading, reach the stars, a destination in both menus. In Mondrian the elevator stays docked at the last module. The shaft above it fades and the stars spell open questions from the catalogue. Shuffle all notes marked Question on entry, including topic headings without a question mark. A small constellation marks the current question with a four-point star. A light moves from star to star along the connecting line while the question is visible. Tap anywhere in the inscription to scatter and reform the stars, cycling through every question before repeating. In Bifrost the camera pulls back and the planets spread across the sky into a fresh constellation on each visit. Keep the pattern steady through resizing and partial reversals. Straighten each leg of the flown path to join its stars in milestone order. Scrolling back restores the original curves. Extend the last leg with dots to the one star beyond the known course.
- Errata puts the reading beside its correction at the level of the affected law or class. Every finding has a shareable route and a path into Orion or Atlas.

**Claims and witnesses**

- Show one equation wherever a claim appears. A comparison opens the same law and the same observations as its owner. Keep the two directions of a round trip separate at each arity.
- Show where the equation passes and where it fails beside the law. Label the carrier and the domain of a finite check. Never give the law as a whole its best instance’s result.
- Show the operation a class uses and print its shared laws at that operation. Let readers follow another choice of slot and see how the same law behaves. Show dual structures on both pages.
- Give every proposal model an expectation. Witnesses should agree and contrasts should separate. Show whether the outcome supports or refutes that expectation. Keep violations of declared instances on the law. Distinguish a change in the rule for support from a change in evidence and show the previous level.
- Show the methods behind each cell. Compare parallel methods by type and expose the list position counts separately from laws. Arithmetic combines counts by sum or product. Logical takes their minimum or maximum. Label untested substitutions as questions.
- Compare shared instance heads in both directions on adjacent classes. Keep candidates folded and label them as possible separators. Put a confirmed example beside the two declarations, including the operation and the obstruction it exhibits.
- Say what was tried. Show the instance, inputs and conflicting outputs for a counterexample. A passing sample is an example. A finite check names the entire domain it covers. Reserve “Proved” for a proof. Agreement on an empty or singleton carrier gives no support.
- Keep the author's words distinct from the book's equation. Link the passage to the release that supplied it. Show the reason for any difference beside the claim.

**Derived edge deltas**

- Compare the covering arrows on the same diagram. Show which appear and which disappear. If a direct prerequisite now follows through another class, let the reader trace that path. Distinguish a lost prerequisite from an inherited one.
- Date a proposal from its first introduction, including an earlier name. Identify the release’s locked package set once for all its observations.
- Compare each claim with its pinned predecessor. Show the old and current levels, preserve identity across a rename and identify new and dropped claims. A dropped proposal makes no claim about removing a library class.
- Distinguish a possible implementation from an obligation. Left projection alone cannot justify a prerequisite. Put the capability and its operation together in the inspector.

## Proposal chronology

“Proposed by” dates are upper bounds supplied by the designer in the
project’s retrospective design notes. They date ideas through later
changes of name. These notes do not establish the exact first day.

| By | Design discussed |
| --- | --- |
| 2026-12-14 | Phantom, AffineShape (at most one position) and SingletonShape (exactly one) |
| 2026-12-18 | Branch, Fallback, Union and total lookup |
| 2026-12-23 | Bands on Alt, regularity and left absorption |
| 2026-12-25 | Retraction, associativity and isomorphism refinements of zip |
| 2026-12-27 | ComonadZip, Pointed, Crosswalk1, Bind × Apply and Bind × Zip |
| 2026-12-28 | Product as the pairing slot, BindPair and ComonadPair as its compatible joins |
| 2026-12-28T09:01:00Z | Separate One (product unit) from Zero (choice unit) |

The December 14 bound for AffineShape comes from that chronology.
There is no contemporaneous commit. The repository began December 19.
The [AffineFunctor proposal](https://github.com/bumbleblym/functorium/commit/e41329803a72f6911b702f48d57e00ebf7027600)
and the [AffineShape spelling](https://github.com/bumbleblym/functorium/commit/db8451ff918a50aaa227a339465e9f1159f226fe)
both first appear on December 26.

“First recorded” links directly to the first commit stating a proposal.
