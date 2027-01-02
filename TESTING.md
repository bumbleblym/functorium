# Testing

[Independent checks](#independent-checks) show that a change can fail for
the intended reason. [Integration tests](#integration-tests) observe
parts working together. [Component checks](#component-checks) test contracts
along the [Pipeline](ARCHITECTURE.md#pipeline). [Browser checks](#browser-checks)
test what reaches a reader. The [Release workflow](#release-workflow)
ties those results to the bytes served by Pages. See
[Verification](README.md#verification) for commands.

## Independent checks

[Testing](#testing) › Independent checks

A useful check names the decision, its basis and the assumptions it
cannot test. Specify an admitted input and its exact result independently
of the implementation. For each checked premise, change just that premise
and require the intended rejection. An unrelated error has to fail the
test. Where several independent defects can coexist, exercise them together
as well.

Test at the first boundary that can distinguish the defect. Change a
declaration, hide a real target on the page or interrupt a worker.
Changing a saved verdict leaves the decision that produced it untested.

Derive the cases from the domain. For a closed set of rules, exhaustive
matching exposes a new rule without examples. For an unbounded domain,
state what a sample can distinguish. A successful sample leaves the
general claim open.

## Integration tests

[Testing](#testing) › Integration tests

An integration test observes a combination whose behaviour the separate
contracts leave open. Shared state or resources, timing, order and the
handoff of one component's output to another can all introduce such a gap.

For example, a route can decode to the right selection and a chart can
draw that selection in isolation. Follow the route while the chart is
loading. A late response from the previous chart could still hide the
selection. An assertion on the address alone would miss that failure.

## Component checks

[Testing](#testing) › Component checks

Each boundary has an independent source of expectations. Compare
[Types and reductions](#types-and-reductions) with the theory,
[Declarations and provisions](#declarations-and-provisions) with GHC,
[Laws and observations](#laws-and-observations) with the reading and
trials, and [Published views](#published-views) with their inputs.

### Types and reductions

[Testing](#testing) › [Component checks](#component-checks) › Types and reductions

Check the inferred kind in the scope of the occurrence. Vary a binder,
variance or constraint independently. A fresh name must preserve meaning
and a captured variable must be detectable. Follow a successful
substitution into the result to expose a variable that escaped its scope.

[Single step theory](REDUCTION.md#single-step-theory) gives the basis for
each labelled step. Check the rule, location and resulting type directly.
Another path to the same result can conceal a missing step. For dual
rules, dualise both the admission and the rejection. For example, reverse
the arrow in a Yoneda example and vary the functor's declared direction
on each side. Each side has its own expected result.

[Search and matching](REDUCTION.md#search-and-matching) concerns the
whole graph. A fork distinguishes shared ancestry from reachability in
one direction. Permuting and duplicating roots must preserve components
and their projections. Exercise the boundaries in
[Coverage gaps](REDUCTION.md#coverage-gaps) separately from rejections
inside the supported language.

For an isomorphism, check both composites over independently supplied
domains. Check an involution's actual pairs and fixed points too. The
identity passes a double application check on any domain. A cube flip
must change the intended coordinate and agree after transport between
charts. The [law helpers](test/Laws.hs) separate these questions.

### Declarations and provisions

[Testing](#testing) › [Component checks](#component-checks) › Declarations and provisions

Compare the reading with GHC in both source orders. Check the same
export after an ordinary build, a clean build and a rebuild in which
[only the reading recompiles](test/reading.sh). The last comparison
requires evidence that the splice ran. A cache hit cannot expose a
dependency on interfaces loaded by an earlier compilation.

Check public identities against exports and account for excluded heads
with their reasons. Compare the complete instance population before
filtering. Preserve binders, applied arguments and constraints when
projecting a signature. For context gaps, use independent entailment
examples where equal heads hide different requirements. Distinguish
uncompared instances from comparisons that found no gap.

The [atlas check](test/evidence/Atlas.hs) starts with declared parents
and methods. Locate each method in the reduction graph and follow its
component to the exported operation. Check inferred rows by their
shapes, including equivalent forms and nearby exclusions. Vary the
binder order and the owner of a constraint. Keep unsliced methods in
scope. A missing provider must be detectable even if the index and
export agree, using [independent lower bounds](test/evidence/Check.hs).

For a derived provision, resolve a well-typed witness before checking
its owner and the exact grounds for rejection. A method can use an
allowed class at the wrong parameter. A valid construction can also be
redundant in the presence of an inherited provision. Hold one condition
fixed while testing the other.

### Laws and observations

[Testing](#testing) › [Component checks](#component-checks) › Laws and observations

[Verify the changes](LAW.md#verify-the-changes) covers source review.
The [history check](review/Review/History.hs) compares the candidate
with the published record. An edited passage, deleted judgement or
forked revision must fail. Every new judgement needs a named reviewer
and timestamp.

The [local proof](nix/prove.py) requires exactly one occurrence in
its reviewed context. Exercise a neighbouring edit, duplicate matches,
a wrong comment target and substituted PDF bytes. Release comparison
requires [source proof checksums](nix/source-proofs.json) covering every
quotation and window. The [controls](test/nix_source_proofs_test.py) alter
the quotation, context, pin, edition digest, line and prover separately.
Changing an imported module, the lexer or a platform’s compiler flags
must invalidate every proof. Editing the flake description must leave
them valid. All supported platforms must agree on the prover hash.
Adding a passage to one source must change only its checksum and proof
derivation. The hosted command plan and its derivation closures exclude
edition downloads. CI cannot establish that a proof ran. A maintainer
checks the result against the pinned source during [law review](README.md#law-review).

Vary the passage, its quoted span, the rendering and the printed law
independently. Check that disagreements require an explanation. The
reviewer's explanation itself remains a human judgement.

Skip the local comparison and editorial review when the catalogue inputs
are unchanged. These include the locked producer and its dependencies,
readings, judgements, journey data, publication pins and the projections
used for review. An unchanged pin alone says nothing about the producer.

For changed inputs, review one diff from the published edition at the
branch point with main to the integrated candidate. Use the report from
[Catalogue publication](README.md#catalogue-publication) or CI’s
**catalogue-review** artifact. Read `review.md` and `catalogue.diff`
together. The guard checks the whole range against one `Catalogue-Change`
trailer value. It reads the first-parent commits entering main, even
when the last catalogue publication predates them. Repetitions agree.
Unknown or conflicting declarations fail. No intermediate builds enter
the comparison.

* `Catalogue-Change: refactor` requires identical catalogue facts and
  exported fields, including ordering, display data and empty containers.
* `Catalogue-Change: content` identifies readings, judgements or editorial
  changes. Finding titles, arguments and journey fields are editorial.
* A change in interpretation requires a new reading or judgement, or
  `Catalogue-Change: interpretation` with the computation explained in
  the commit. Editorial changes alone cannot explain it.

The guard applies the interpretation rule even without a declaration.
The report flags an unused declaration. No declaration permits deleting
a published fact from the reading or rewriting a judgement.

The [policy controls](review/Review/Controls.hs) exercise each branch
of `assess` with independent changes.

| Rule | Control |
|---|---|
| One declaration | Accept a repeated value. Reject blank, unknown and conflicting values. |
| Preserve the record and ledger | Delete a layer or rewrite a decision, even under a declaration. |
| Require a revision chain | Truncate a row, misnumber the successor or omit its predecessor. Accept the next revision. |
| Keep refactors exact | Change just one of the five layers at a time, including an export-only change. |
| Explain an interpretation change | Reject it alone, with editorial changes or with only a content declaration. Accept a new reading, a new judgement or an explicit interpretation declaration. |
| Report intent | Check the verdict for no change, used and unused declarations, including an interpretation already explained by a judgement. |

[Catalogue history](test/history.mjs) checks every public quotation key
and line against the locator's full addresses. Substituting an unrelated
key must fail even if the line is unchanged. The typed review also rejects
a swap of two valid keys between quotations.

The [candidate printer](review/Review/Print.hs) must preserve every
fact, its identity and the order of its arguments. Reading the text
back must recover the same facts exactly once. The export layer also
preserves empty containers, array order and display data outside the
semantic comparison. The [projection controls](review/Review/Controls.hs)
exercise the printer and the append-only rules independently.

The guard reads both revisions through the exporter’s decoders. The
[edition hash](review/Review/Hash.hs) uses the catalogue encoder and
includes every superclass pair. It sorts operations by identity, keeps
derived provisions and takes table rows from slices with authored seeds.
The atlas checks cover inferred rows independently. The guard derives
[findings](review/Review/Findings.hs) from typed propositions, observations
and selectors independently of the web reader. A report confined to one
head cannot supply the source for another head’s verdict.

The controls rename a field in a valid publication, judgement, law owner,
shape report, cube cell, axis comparison, interaction and parallel method.
Each original must decode and each altered record must fail. The revision
check also rejects a renamed receipt on an otherwise valid successor.

Hosted x64 always compares the locked build with the pinned publication,
checks the content and semantic hashes and produces the review. The
[release checks](test/release_range.py) require a new publication for a
changed predecessor. The site job stays independent of GHC.

[Check the term](LAW.md#check-the-term) specifies what the types establish.
Isolate a type error from a stale rendering. Exercise an ill-typed
application even when both sides share the same mistake. Swap a method
for a builtin with the same spelling. The [printer checks](test/Printer.hs)
distinguish binding and fixity, and reassembling the references from the
display spans exposes lost identities.

Trace a claim from a concrete input through evaluation to its verdict
on that carrier. Change the domain, remove a counterexample together
with its observations or reverse a model's expectation. A successful
trial elsewhere cannot repair any of these defects. Check proof
certificates where they are produced. Distinguish a vacuous success
from positive evidence, and a contrast failing as expected from a
declared instance breaking its law.

### Published views

[Testing](#testing) › [Component checks](#component-checks) › Published views

The producer checks that its output decodes. A round trip alone misses
a fact omitted in both directions. Compare the projection with its
source and inspect the reviewed semantic change. In the web checks,
reassemble split downloads and compare every field with the pinned
publication. The reader needs the shape it renders. The evidence audit
belongs to the producer.

Check the [View rules](DESIGN.md#view-rules) against independent
examples. A different count function can separate methods of the same
shape. A second law block can expose an owner index that overwrites the
first. For a release comparison, removing a rename should expose the
old and new identities separately. For a hierarchy, an extra path
through a diamond tests whether a direct edge is redundant.

Derive the document tree from heading depths. Check each parent’s index
of children. Each section’s breadcrumb links every ancestor from the
document root in order and ends with the section’s title. Resolve
destinations in the actual files. Compare the built Polaris tree with
[Philosophy](PHILOSOPHY.md) so that a lost section, a changed quotation
or a stale link can be found before a browser visit.

## Browser checks

[Testing](#testing) › Browser checks

[Interaction and paint](#interaction-and-paint) checks what readers can
see and operate. [Browser performance budgets](#browser-performance-budgets)
check how the page gets there. [Completion](#completion) accounts for
the whole run, including failures after the last case.

### Interaction and paint

[Testing](#testing) › [Browser checks](#browser-checks) › Interaction and paint

Each [Node group](test/groups/coordinates.mjs) uses the
[shared harness](test/playwright.mjs) and imports reader modules for
vocabulary and data. Check observable layout, hit targets and states
independently. Audit counts and uncaught errors on each visit. The
[native Chrome group](test/native.mjs) drives isolated windows through
a private debugging pipe. The [locked runtime](nix/browsers.nix)
supplies Chrome on Linux and macOS. On Ubuntu the two scoped AppArmor
profiles allow user namespaces for the exact Chrome and Chromium
executables. Keep sandboxing enabled for every launch, including probes.

Give each deterministic group a [Nix derivation](nix/browser-check.nix)
per engine. The [input scanner](test/inputs.mjs) follows module imports
and page assets from [observed roots](test/requests.json). To update a
group after changing its requests, save the output of a complete direct
run against the whole site, then run
`node --experimental-vm-modules test/inputs.mjs record GROUP LOG`.
Review the roots. The [server](test/server.mjs) rejects undeclared
requests and requires every selected asset to be requested. The derivation
also includes dependencies used only by Node. [Input controls](test/browser_groups_test.py)
change imports, content and unrelated files independently. Keep elapsed
time and CPU measurements in the live [budget probes](#browser-performance-budgets).

Use a fresh context for independent groups and keep dependent gestures
together. A route should survive selection, navigation and reload.
Check the rendered result and the address. Open Polaris from Frontier and
from its Bifrost milestone, and check that the reader can return to the view.
For [Bifrost history](README.md#journeys), check that each milestone and
later gain links to its actual revision. Derive reached status from that
revision. Compare each milestone date with its committer’s UTC date,
including both sides of midnight. Render it in a different time zone
and corrupt the final link to check that an earlier gain cannot mask it.
The [count walk](test/count-pages.mjs) checks number agreement across
rendered prose and accessible labels. It distinguishes literal quantities
in the published copy from inflected counts issued by the renderer.
The [Playwright suite](test/playwright.mjs) calls
[`quantities('dist')`](test/authored.mjs) once per group and embeds the
literals in the [observer](test/counts.mjs) before the page modules run.
Inspect each view for spelled quantities, internal shorthand, separator
chains and inline equations. Check a finding’s title and linked attribution
before comparing it with the [reviewed readings](test/reviewed.mjs).

Exercise both sides of layout changes, on phone and desktop and in both
themes. Check painted bounds, accessible names, focus and pointer
targets separately. A visible label can belong to a clipped control.
The [accessibility audit](test/accessibility.mjs) checks targets inside
the scrollport and contrast after compositing. Controls include clipping
a real target, blocking pointer events and reducing text contrast.

Split independent dimensions before combining them. For Orion, compare
the result of each package mask on the live filter with the expected
members. Check each distinct layout and wire separately, then exercise
filtering with navigation and selection. A correct path can still have
a reversed arrowhead. Compare the painted marker with the last segment.

For journeys, compare positions relative to other moving objects and to
the viewport. Inspect the painted transition in both directions, including
the first reading and the return to the surface. Check each journey's
own visibility rules. On the [paused departure](test/groups/expedition.mjs),
hold the first reading’s style reveal at zero at the first visible sample.
The text must stay transparent. A [direct opacity animation](test/journey.mjs)
at the same alpha must fail this check because it can advance before the
text tiles arrive. Check actual frame delivery separately in the
[browser performance budgets](#browser-performance-budgets).

For a wheel preview, observe the pending selection
and committed destination separately through confirmation, cancellation
and focus restoration. Include keyboard, touch and reduced motion.

**WebKit finding.** The 56% increase was in the count walk and branch
check. Frontier timed out before it reported a duration. The samples
cannot separate processor speed from contention. Comparing the
[Xeon 8573C](https://github.com/bumbleblym/functorium/actions/runs/53146041437/job/164574686420)
and [EPYC 7763](https://github.com/bumbleblym/functorium/actions/runs/53152974634/job/164596496939)
jobs, Frontier took 79.8 s on the first and hit the 120 s group limit
on the second. All 11 completed checks took longer on identical site
bytes with four workers. Shaped transfers differed by at most 1 ms,
while cold WebKit process CPU per submitted launch frame rose from 38
to 54 ms on Mondrian and 47 to 70 ms on Bifrost.

**Frontier hang limits.** Measure each case separately within an engine.
We used all fresh candidate runs with per-case timings on site digest
`0132248b…`, through [7f6ad77](https://github.com/bumbleblym/functorium/actions/runs/53181480089).
The [worker controls](test/browser-controls.mjs) record 19 four-worker samples by
Actions run ID, excluding reused results. WebKit corners alone ranged
from [39.3 s](https://github.com/bumbleblym/functorium/actions/runs/53168992373/job/164646899993)
to [63.4 s](https://github.com/bumbleblym/functorium/actions/runs/53154397905/job/164600928019),
a 61% swing across six-viewport checks.

Allow the same proportional slowdown again from the slowest run.
For each observed range `fast–slow`, widen both ends by 0.05 s for
log rounding, then round `slow × (slow / fast)` up to the next multiple
of five seconds. Each cell shows the range and watchdog in seconds.

| Engine | Jobs | Corners | Mobile globe | Flight search | Wheel header |
|---|---:|---:|---:|---:|---:|
| Chromium | 6 | 22.4–33.6 → 55 | 5.0–7.3 → 15 | 4.2–7.5 → 15 | 5.1–7.9 → 15 |
| Firefox | 7 | 39.4–55.2 → 80 | 7.9–11.5 → 20 | 8.6–12.7 → 20 | 10.0–16.0 → 30 |
| WebKit | 6 | 39.3–63.4 → 105 | 11.9–19.9 → 35 | 8.8–17.2 → 35 | 8.8–13.8 → 25 |

Check that the harness arms the smallest qualifying five-second limit
for every case. No case can borrow another’s time. The separate
[performance budgets](#browser-performance-budgets) still apply.

### Browser performance budgets

[Testing](#testing) › [Browser checks](#browser-checks) › Browser performance budgets

The [timing policy](test/timing.mjs) distinguishes a missed deadline
from a cadence warning. [Release gates](#release-gates) determine which
measurements decide a release. The detectors own their limits. Injected
delays must trigger the intended detector even on a diagnostic run.

**Loading.** The [load probe](test/load.mjs) measures cold navigations
on the packaged site. Each simulated phone has its own origin and link.
Concurrent requests on that phone share the available bandwidth. Check
that every driver is ready before starting and keep expected paints
apart. Delaying one driver tests that barrier. Account for compressed
bytes and verify that the expected data transferred.

Measure the first byte, the trip from navigation to visible content and
the part after the data arrives. Both paint measurements end at the same
confirmed refresh with populated content. Inject a delay at each boundary.
Overlapping transfers can otherwise hide a late start or an expensive
render.

**Motion.** Check a whole interaction from the input through the final
handoff. Keep first use cold, including shader work. Keep warmed visits
separate. Check visible feedback and completed movement alongside the
clocks. A fast handler can leave a screen unchanged.

Measure native animation by delivered frames and scripted animation by
its driving callbacks. A callback observing a native animation is
diagnostic. The [Chromium](test/performance.mjs), [Firefox](test/firefox.mjs)
and [WebKit](test/mobile.mjs) probes use different rendering events.
In Chromium, `checkBudget` runs Mondrian and Bifrost from fresh pages.
The `journey` function drives departure and the longest jump using the
[journey probe](test/journey.mjs). The `compositor` check matches poses
to phases, checks draws across each handoff and measures both wheel
directions separately from the scripted preview.
The Linux jobs use Skia's CPU tile painter on headless WPE. Mesa still
composites the tiles through EGL with a fresh shader cache per cold visit.
The [display observer](nix/display.c) records native
`buffer-rendered` signals with their view identity and wall clock. WPE
no longer sends these buffers through a Wayland surface. A completed
buffer measures headless delivery, without claiming physical scanout.
Require an ordered trace for the intended surface. Unexplained missing
samples invalidate the measurement. On a controlled timeline, account
for every refresh and check the pixels as well as the work per frame.
Live samples still matter because the controlled clock cannot expose
all real delays. The [controlled Chromium check](test/smoothness.mjs)
waits for activation before starting another main frame. Check presentation
receipts and captured images independently so a missing draw cannot hide a
repeated image. The live probe uses ordinary scheduling.

### Completion

[Testing](#testing) › [Browser checks](#browser-checks) › Completion

The [supervisor](test/browsers.mjs) checks timing probes separately from
the functional worker pool. Timing gets an isolated start. A budget
failure remains visible alongside worker failures. Account for each
scheduled case and match each worker's start and finish by identity.
Require harness completion and a successful exit at every enclosing
layer. A green last case cannot account for a later teardown failure.

[Worker controls](test/worker-controls.mjs) exercise missing work, interruptions
and failing exits. Keep the engine log, the supervisor's result and
the outer launcher's status together. A missing result points to an
interruption. A successful result followed by an unsuccessful outer exit
points to a failure outside the completed work.

## Release workflow

[Testing](#testing) › Release workflow

Use [Focused checks](#focused-checks) during development. The
[Hosted probe](#hosted-probe) and [Local Linux workflow](#local-linux-workflow)
help isolate specific problems. Hosted CI runs the full release checks
and can reuse [Native Nix outputs](#native-nix-outputs) on identical inputs.
[Release gates](#release-gates) determine eligibility for [Promotion](#promotion).
See [Interpreting timings](#interpreting-timings) for performance investigations.

### Focused checks

[Testing](#testing) › [Release workflow](#release-workflow) › Focused checks

Choose the smallest check that can expose the defect, including an
[integration test](#integration-tests) where the risk crosses a boundary.
For a producer change, select the relevant [component checks](#component-checks).
Keep a passing result while its inputs and the behaviour it covers stay
the same. Rerun affected checks after a fix.

Use [browser checks](README.md#browser-checks) when a change can affect
readers. Select the relevant engines and groups. Follow shared changes
into affected views and exercise both ends of a navigation change.

| Behaviour at risk | Examples of local checks |
|---|---|
| Quantities, inflection or accessible counts | `counts` walks the rendered views and labels |
| Text fit, font metrics or layout | `coordinates`, `sheets`, `typography`, `layout` |
| Initial route, navigation or asset loading | `appearance`, `catalogue`, native Chrome or a load probe |
| Motion and gestures | `selectors`, `feedback`, the affected engine’s motion probe |
| Journeys, filters and findings | `frontier_controls`, `frontier_phone`, `frontier_desktop` |
| Hierarchy, cube or operations | `branches`, `settings`, `camera`, `nested`, `formula`, `catalogue` |

A changed plural can need both the count walk and a layout check.
For wheel motion alone, check the journey controls and motion in the
affected engine. Local selection never narrows hosted coverage.

### Hosted probe

[Testing](#testing) › [Release workflow](#release-workflow) › Hosted probe

The [WebKit probe](.github/workflows/probe.yml) checks a clean development
revision with the locked web build and release browser. It checks cold
motion before load and reports both outcomes. It exercises neither the
functional matrix nor deployment and produces no promotable archive.

### Local Linux workflow

[Testing](#testing) › [Release workflow](#release-workflow) › Local Linux workflow

The [Linux supervisor](test/linux.mjs) passes the selected
[checks](nix/checks.nix) to one `nix build --keep-going` per native job.
Nix schedules dependencies and skips installed outputs. In parallel,
the ARM64 comparison stream asks Nix for batches of installed packages
with fewer direct dependencies first. Each batch can run `--rebuild`
without waiting for unrelated checks or runtime tests. Suite comparisons
use one core. A failed command leaves later comparisons enabled.

The catalogue review and reviewer rebuild run in order alongside the
forward build. History, integration controls and workspace commands
can proceed independently. The site has its own build for its result
link. Finish comparing the web shell’s site and running the Haskell
shell before the combined shell writes to the same directories. Wait
for all commands before checking the lock and clean tree.

Both local schedules use the host toolchain. Only hosted CI tests both
architectures. Choose a local
[component check](README.md#linux-checks) for distinct evidence, such as
reproducing a registration-order failure. If a change could affect how
the combined shell builds the site, compare its output with the package.
CI checks the web shell’s output separately. Skip local repeats of
rebuilds and shell checks on unchanged inputs.

For a full local reproduction, `--candidate` binds the combined schedule
to a clean detached worktree and records its revision in `result.json`.
Use a separate worktree for concurrent edits. The supervisor checks the
lock, revision and clean tree and serialises writers to shared outputs.

[Supervisor controls](test/linux-controls.mjs) compare the combined workload
with the independent schedules, preserving the multiplicity of deliberate
rebuilds. Hold the forward build open and require independent work to
start, including comparisons of installed outputs. Simultaneous failures
must survive in the branch results and
the aggregate. [Phase controls](test/haddock.py) exercise
documentation links and inputs, and check that a failing installed
suite survives a later success.

### Native Nix outputs

[Testing](#testing) › [Release workflow](#release-workflow) › Native Nix outputs

Each hosted Linux architecture can reuse [native outputs](test/nix_outputs.py)
from the deployed revision at `origin/main`. A successful native job on
a first-attempt candidate push saves an Actions artifact for seven days.
Before using it, [verify its origin](test/nix_origin.py), including ancestry,
repository, architecture, workflow, candidate checks, publication from
main and the archive digest. A verified empty listing or no response
allows a local build with a notice. An HTTP error, interrupted response,
invalid metadata, digest mismatch or invalid signature fails the job.
Local Git and Nix errors also fail the job. Skip archives from the earlier
uploader before downloading them. When the [promotion verifier](test/promote.py)
or any of its inputs change, build locally. The previous workflow may
lack newly required steps. Load repository policy at import time. A
[fresh interpreter](test/verifier_inputs.py) observes the modules and data
opened then, before the archive lookup.

Evaluate the candidate’s locked flake. Match each derivation path and
all its output paths together, including documentation. A component
that changes can still share unchanged dependencies. Check each selected
Nix archive’s size and hash. Nix verifies signatures with the public
key in the authenticated artifact. The signing key is disposable and
stays out of the upload. Only the restore command sees the temporary
substituter and public key. The upload contains only the manifest and
native build outputs. Publishers’ editions stay outside the cache.

A matching check derivation is substituted like any other output.
Its build and the tests in that build do not run again. Changes to its
inputs invalidate it. Commands outside those derivations still run.

Hosted CI runs both Linux architectures. Restoring outputs leaves all
deliberate rebuilds in place, including byte comparisons of libraries,
documentation, executables and the packaged site. The x64 job compares
the reviewer with a single-core rebuild and the ARM64 job does the same
for the test executables to expose link-order changes.
The Haskell, web and combined shells each exercise their own environment.
The web checks cover development reload and compare the built site with
the package. The revision stamp is checked separately.

The flake defines the checks. The [dependency controls](test/components.py)
test which inputs invalidate each build and whether shared components
use the same derivation. The exporter and its library build together in
`.#functorium`. The catalogue and evidence suites in `.#tests` use the
installed libraries. `.#testedCatalogue` runs them independently of the
publication hash. CI verifies the proof checksums and the publication.
The [origin controls](test/nix_origin_test.py) reject untrusted runs and
the [store controls](test/nix_outputs_test.py) exercise signed outputs
and damaged archives in disposable Nix stores.

Two runners can enumerate the same package files in different orders.
The pinned GHC lacks the upstream fixes that sort
[units before linking](https://gitlab.haskell.org/ghc/ghc/-/issues/26838)
and [usages in interface files](https://gitlab.haskell.org/ghc/ghc/-/issues/26877).
The [workaround](nix/PackageDb.hs) sorts registrations by full unit ID in
both private databases, one for Cabal’s Setup and one for the target.
It keeps the compiler and package manager views in the same order.

GHC 9.12 shares imported interfaces between modules. An `-O0` module
loading one first can discard unfoldings needed by an optimised neighbour.
This changed generated code even before linking, including in Shapes.
Keep `-fno-ignore-interface-pragmas` on those modules so either order
retains the same information.

The laws library still uses one worker. With the same flag on every
`-O0` module, only `Facts.o` differed. The empty-map case in two address
checks sometimes shared the general comparison and sometimes tested
for zero directly. Building its dependency chain separately stabilised
that object but changed the generated code in `Law.o`. The isolated
map expression did not reproduce the difference. No matching upstream
report was identified.

To reproduce in a disposable checkout, remove the laws exception in
[the compiler wrapper](flake.nix), add `-fno-ignore-interface-pragmas`
after each `-O0` in `src/laws` and run `nix build --cores 4 .#laws`, then
`nix build --rebuild --keep-failed --cores 1 .#laws`. Compare the members
of the installed static archives with `ar` and `objdump -dr`. Require
identical installed outputs before lifting the restriction.

Cabal compiles executables with `-no-link` in parallel.
Only its final link uses one worker until GHC sorts
[home modules](https://gitlab.haskell.org/ghc/ghc/-/issues/27612).
Compare installed binaries with `--rebuild --cores 1` after a parallel build.

Haddock 2.32 still needs one worker. Its interface link map and the HTML
index for identically named exports traverse names in unstable unique
order. For example, the two links for `axis` in evidence can swap places.
Remove this restriction when both outputs agree across worker counts.
No matching upstream report was identified for the mixed optimisation
or Haddock cases. Run the [standalone reductions](test/build-order.mjs)
with `nix develop .#linux -c nix develop .#core -c node test/build-order.mjs`.
They compare object bytes, interface bytes and index links. Scheduling can
hide a difference on any given run.

The [registration check](test/package-order.sh) runs two clean builds
with the same registrations in opposite orders (`nix build .#registration`).
Verify that the orders differ before sorting. Require byte-identical
interfaces and linked binaries. Once the pinned GHC includes both fixes,
remove the workaround only if this comparison passes without it on
both Linux architectures. Keep the reversed-registration check.

### Release gates

[Testing](#testing) › [Release workflow](#release-workflow) › Release gates

**Local checks** must pass for the selected behaviour. Functional
failures, failed controls, incomplete traces, timeouts and process
failures block release. Local timing diagnostics and hosted cadence
warnings are informational. Investigate them only when pursuing a
specific regression. A retry or a comparison with another build cannot
clear a failure.

**Hosted CI** establishes full coverage on both Linux architectures
and for every browser in the matrix. Require correctness, cold isolation,
visible motion, pixel checks, every controlled compositor refresh, asset
integrity and byte limits. Enforce load and action deadlines, page CPU
limits and the severe stall limit on every live sample, including press
feedback. Run every applicable motion and load probe live on its hosted
runner through the [live supervisor](test/live.mjs), even when every
deterministic group is reused. Never reuse a timing verdict. Check the
new Pages archive’s `revision.txt` separately against the candidate commit.
macOS runs independently of Pages.

A first-attempt candidate push can [reuse a hosted result](test/browser_groups.py)
per engine and group only for the identical Nix derivation. Its inputs
include the locked runtime, group command, harness and selected site
bytes. The previous release's receipt identifies the revision that ran
each group. Verify that original receipt too, including ancestry,
artifact identity, digest, retention, candidate gates and successful
Pages publication. A later release cannot prolong an expired result.
Build fresh on uncertainty. Require every live probe and every missing
group to succeed before recording the new receipt.
[Receipt controls](test/browser_receipts_test.py) exercise partial hits,
stale revisions, altered or incomplete results and failed probes.

### Promotion

[Testing](#testing) › [Release workflow](#release-workflow) › Promotion

The candidate run for the reviewed revision must pass on its first
attempt, including **Require complete verification**.

The [CI workflow](.github/workflows/ci.yml) and
[promotion checks](test/promote.py) inspect the actual jobs and steps.
A successful matrix summary can hide a missing browser. The gate requires
one successful job per engine with checkout, archive preparation,
verification and result recording in order. The
[controls](test/promote_test.py) remove work, permit failures or
substitute incomplete harnesses while retaining an apparent success.

A qualifying run must identify the expected repository, event, workflow,
branch, revision and predecessor. A changed base or candidate requires
fresh verification of the integrated revision. Only the verified commit
can fast-forward main. The main workflow verifies the unique archive,
digest and embedded revision before reuse, or runs the full gate itself.
Confirm that Pages deployed the promoted commit and that the
[served revision](README.md#pages-publication) matches it. Reserve
individual file comparisons or live browser checks for investigating
a deployment problem.

### Interpreting timings

[Testing](#testing) › [Release workflow](#release-workflow) › Interpreting timings

For an explicitly requested performance analysis, use required runs,
including local diagnostics. Measure elapsed time through deployment on the
critical path and total runner time by summing whole job durations.
Nested check times overlap. A concurrent rebuild adds runner time even
when it finishes before the work holding up deployment.

Compare like stages with the same inputs and architecture. Count
ordinary builds separately from deliberate comparisons. Distinguish a
new Nix build from compilation inside Cabal and from a splice rerun
under Haddock. A compile-time sample printed by a test executable
describes its build. Unchanged stages help estimate runner variation.

For load, compare transferred bytes, request timing and time to visible
content. For a slow frame compare elapsed time, page thread CPU and time runnable
but waiting to be scheduled over the same interval. Count overlapping
task spans once. A long gap with little foreground CPU can include
compositing or display waits. Machine-wide counters alone cannot assign
that delay to the page. Check for recurrence at the same point in the
interaction. A lower-density comparison can aid diagnosis while the
original sample stands. Linux browser traces cannot establish delivery
on a physical phone.
