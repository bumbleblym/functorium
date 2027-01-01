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

[Verify the changes](LAW.md#verify-the-changes) covers the source review.
The [record history check](test/record_history.py) migrates the original
reading from Git, reverses the migration and checks both layers for
edits. Controls change a quote, delete a statement and fork a revision.
The separate [source check](test/sources.py) can identify a moved passage
at a new package version even when the library builds. A control
changes a single character on the preceding line while keeping the
quotation in place. The affected address alone needs review. The
source check still succeeds and verifies the other window. The [external check](nix/external.py) also changes a
comment target and substitutes a paper. These reports run with the
independent Linux checks. Vary the passage,
its quoted span, the rendering and the printed law independently. Check
that disagreements require an explanation. The reviewer's explanation
itself remains a human judgement.

Review the candidate against the branch point with main. The default
command requires a settled release. During [catalogue development](README.md#catalogue-publication)
append `--draft` to preview a committed draft. For historical comparisons
supply a first-parent ancestor as the second argument. Historical ranges
can span releases and cannot stand in for the candidate check.

```sh
nix develop .#web -c node review/compare.mjs result-review
cat result-review/review.md
cat result-review/catalogue.diff
```

CI publishes **catalogue-review**. In `review.md` each commit’s declaration
and verdict appear above its unified diff against its parent. Empty
diffs are marked explicitly. The artifact also contains the base
and candidate texts and their range diff in `catalogue.diff`. A
[control](review/commit-controls.mjs) checks that both sides of a
reverted change remain visible beside an empty range diff. If the
review exceeds the Actions summary limit, read it in the artifact.

The [candidate printer](review/compare.mjs) verifies the downloaded release
and starts from the published base. For every commit it asks Nix for
`#publication` at the exact Git revision with lock updates forbidden.
A [draft](README.md#catalogue-publication) supplies the expected hashes while
the web uses the existing published pin. Verify the decompressed payload
and semantic digest against the generated and committed pins. Only Nix
decides whether a build can be reused. A matching pin alone cannot skip
a revision. Identical store outputs share decoding. Identical verified
bytes share projections. The stored record and judgements still depend
on their own Git blobs.

The [build controls](review/build-controls.mjs) exercise changed, stale,
swapped and reverted editions through a small Git repository and real Nix
outputs. The [component check](test/components.py) changes the expected
draft and checks that only verification depends on it. The [release checks](test/release_range.py)
reject a second publication, a changing predecessor and a draft submitted
for release. Native x64 produces the review in the same Nix store as
the compiled catalogue. The site job stays independent of GHC.

[Migrate](review/migrate.mjs) earlier formats before comparing their facts.
Run the same migration for a stored format change and check it against
the old reading. The [controls](review/controls.mjs) omit a field,
renumber symbols, edit history, skip a revision and change a verdict.

Review each commit against its parent using its own Git trailers, stored
files and verified edition. The summary reports unnecessary declarations
and the endpoint diff stays readable even when intermediate changes cancel.
The default is a content change. Record and judgement lines can only
be added. Review which passages and decisions were added and follow
each changed interpretation line back to its grounds. For a change to
the computation itself, explain it in the commit and include the Git
trailer `Catalogue-Change: interpretation`. A commit declaring
`Catalogue-Change: refactor` must preserve the record, judgements, interpretation and editorial
content. Review finding titles, arguments and each journey field as
content. A change there cannot explain a change in interpretation.
The materialised fields diff shows which stored addresses, line numbers
and batch references were removed. The record and judgement comparisons
still require the same facts after reconstructing them. No declaration permits a rewrite of the stored history.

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
own visibility rules. For a wheel preview, observe the pending selection
and committed destination separately through confirmation, cancellation
and focus restoration. Include keyboard, touch and reduced motion.

### Browser performance budgets

[Testing](#testing) › [Browser checks](#browser-checks) › Browser performance budgets

The [timing policy](test/timing.py) distinguishes a missed deadline
from a cadence warning. [Release gates](#release-gates) determine which
measurements decide a release. The detectors own their limits. Injected
delays must trigger the intended detector even on a diagnostic run.

**Loading.** The [load probe](test/load.py) measures cold navigations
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
diagnostic. The [Chromium](test/performance.py), [Firefox](test/firefox.py)
and [WebKit](test/mobile.py) probes use different rendering events.
Require an ordered trace for the intended surface. Unexplained missing
samples invalidate the measurement. On a controlled timeline, account
for every refresh and check the pixels as well as the work per frame.
Live samples still matter because the controlled clock cannot expose
all real delays.

### Completion

[Testing](#testing) › [Browser checks](#browser-checks) › Completion

The [supervisor](test/browsers.py) checks timing probes separately from
the functional worker pool. Timing gets an isolated start. A budget
failure remains visible alongside worker failures. Account for each
scheduled case and match each worker's start and finish by identity.
Require harness completion and a successful exit at every enclosing
layer. A green last case cannot account for a later teardown failure.

[Worker controls](test/workers.py) exercise missing work, interruptions
and failing exits. Keep the engine log, the supervisor's result and
the outer launcher's status together. A missing result points to an
interruption. A successful result followed by an unsuccessful outer exit
points to a failure outside the completed work.

## Release workflow

[Testing](#testing) › Release workflow

[Focused checks](#focused-checks) and the [Hosted probe](#hosted-probe)
inform development.
For a settled candidate, the [Local Linux workflow](#local-linux-workflow)
and hosted CI run concurrently. [Release gates](#release-gates) determine
eligibility for [Promotion](#promotion). [Interpreting timings](#interpreting-timings)
keeps the cost of verification distinct from the work of the page.

### Focused checks

[Testing](#testing) › [Release workflow](#release-workflow) › Focused checks

Select by what could break across views. A copy edit can move a control,
and a bandwidth fix can change when a page becomes usable. Combine the
applicable rows in the [browser command](README.md#browser-checks). It
runs the count walk once and keeps all matching viewport and interaction
cases within each selected group.

| Behaviour at risk | Selection | What to inspect |
|---|---|---|
| Text length, labels or font metrics | `text` | Coordinates at every size, folded and expanded sheets, typography and responsive layout |
| Initial route, module loading or navigation | `startup` | Content at window load, interrupted navigation, inspectors, native Chrome at all sizes and the asset checks |
| Shared scripts, styles or catalogue payload | `assets` | Requests on first use, appearance, cold loads in WebKit, Chrome and the selected engine |
| Animation or gesture timing | `motion` | The selected engine's motion probe first, then selectors and feedback |
| Journeys, filters and findings | `frontier` | Controls, phone and desktop reading |
| Class relationships and overrides | `hierarchy` | Branches, settings and camera |
| Cube manipulation | `cube` | Camera, wires and nested projections |
| Operations and providers | `operations` | Formulae, disclosures and catalogue interactions |
| A particular control or view | `--group` | Add its interaction groups, including both ends of a navigation change |

For instance, a longer label in the shared catalogue needs both `text`
and `assets`. An import change to fix that load adds `startup`. Choose
the affected engine and add groups for any other affected behaviour.
For a producer change also select the relevant [component checks](#component-checks).
These selections only shorten feedback during development. Every hosted
browser job must establish full coverage under the [release gates](#release-gates).

The [focused runner](test/focus.py) repeats local diagnostics at the end,
even when another check fails. Inspect the original samples before pushing.
For load, compare transferred bytes, request timing and time to visible
content. For motion, compare page work with scheduling and delivery using
[Interpreting timings](#interpreting-timings). Fix identifiable regressions
and check the changed inputs. Record the affected view, measurement,
likely cause and any unresolved risk. Keep unexplained variation visible
and let the [release gates](#release-gates) decide eligibility.

### Hosted probe

[Testing](#testing) › [Release workflow](#release-workflow) › Hosted probe

The [WebKit probe](.github/workflows/probe.yml) checks a clean development
revision with the locked web build and release browser. It checks cold
motion before load and reports both outcomes. It exercises neither the
functional matrix nor deployment and produces no promotable archive.

### Local Linux workflow

[Testing](#testing) › [Release workflow](#release-workflow) › Local Linux workflow

For a release, capture the reviewed commit once. Run the
[Linux supervisor](test/linux.py) in a clean, detached Git worktree
at that exact revision, with logs outside it. The `--candidate` option
requires the complete local schedule and checks the checkout before any
build and after both branches finish. It identifies the candidate in the result. Keep the existing
revision, lock and clean-tree checks after each branch. A later edit
in the development checkout cannot change the candidate's inputs.

Use the same commit ID for the hosted candidate, promotion and live
comparison. If a fix is needed, leave running checks undisturbed and
verify the next candidate in its own worktree. Keep generated files
local to each worktree. Locally both schedules use the host toolchain.
Hosted jobs provide the independent architecture results.
The flake defines the check inventory. The
[dependency check](test/components.py) detects when a shared component
would build under a different derivation.

A cached result is reusable only for identical inputs. A change
invalidates its dependants. Deliberate rebuilds always run, including
byte comparisons of libraries and documentation. The Haskell, web and
combined shells each exercise their own environment. Their outputs
must agree with the packaged results. Writers to a shared output take
turns. Development reload must also work from the web shell.

[Supervisor controls](test/linux_test.py) compare the combined workload
with the independent schedules, preserving the multiplicity of deliberate
rebuilds. Simultaneous failures must survive in the branch results and
the aggregate. [Phase controls](test/haddock.py) check that either
documentation or tests can prevent installation when they overlap.

### Release gates

[Testing](#testing) › [Release workflow](#release-workflow) › Release gates

**Everywhere**, require functional correctness, complete coverage and
traces, cold isolation, visible motion, pixel checks, every controlled
compositor refresh, asset integrity and byte limits. A failed control,
timeout or process failure blocks a release. Real-time cadence, frame
counts, means, percentiles and shorter delivery gaps are diagnostic.
Report recurring misses. A warning alone cannot block release. Keep
every sample. Neither a retry nor a comparison with another build can
clear a failure.

**On GitHub Actions**, also enforce load and action deadlines, page CPU
limits and the severe stall limit on every live sample, including press
feedback. These measurements are diagnostic locally. The full browser
suite on Actions, or a verified reuse of one, is authoritative through
promotion. Reuse carries the original run’s timing samples and verdict.
It takes no new live sample. Each browser job fetches the new
Pages archive and checks the exact bytes of `revision.txt` against the
candidate commit. A wrong stamp fails the job.

A first-attempt candidate push can [reuse a hosted result](test/browser_reuse.py)
independently for each engine. Compare the [site and harness](test/browser_inputs.py)
and the [installed runtime](test/browser_runtime.py) after setup. The key covers

- every site path and file except the root revision marker
- the workflows and browser inputs, including fixtures, dependency locks,
  harnesses and controls under `.github/` and `test/` apart from Haskell tests
- the engine, hosted image, architecture, kernel, installed package versions,
  browser payloads, Python, isolated wheels and rendering settings.

Keep browser inputs within these boundaries. Extend the key before adding
a dependency elsewhere. The result identifies a software environment.
Processor model and scheduling can still vary between hosted machines.

Only a fresh full pass can supply a reusable result. Check its immutable
artifact against the Actions digest and the exact expected contents.
Verify the original checkout's test inputs, successful first-attempt
candidate and deployment from main at that ancestor. A hit links directly
to the original run and cannot extend its 30-day retention. Any changed
input, missing evidence or inconclusive lookup runs the full suite.
Pull requests, manual runs and main's fallback also run it in full.
[Controls](test/browser_reuse_test.py) exercise both paths, including
failed harnesses, skipped publication and a validly hashed second-hand
result.

Promotion requires successful full local Linux verification and the
complete hosted gate on the same revision. Match the candidate ID in
the local result to the hosted commit and the packaged revision.
Actions can attest only to the hosted half. Both Linux architectures
and every scheduled browser must pass. macOS runs independently of Pages.

### Promotion

[Testing](#testing) › [Release workflow](#release-workflow) › Promotion

The [CI workflow](.github/workflows/ci.yml) and
[promotion checks](test/promote.py) inspect the actual jobs and steps.
A successful matrix summary can hide a missing browser. Require exactly
one complete successful job per engine on the first attempt, with
checkout, archive preparation, verification and result recording in order. The
[controls](test/promote_test.py) remove work, permit failures or
substitute incomplete harnesses while retaining an apparent success.

A qualifying run must identify the expected repository, event, workflow,
branch, revision and predecessor. A changed base or candidate requires
fresh verification of the integrated revision. Only the verified commit
can fast-forward main. The main workflow verifies the unique archive,
digest and embedded revision before reuse, or runs the full gate itself.
The live check compares the served files, including `revision.txt`, with
the tested site. See [Publication](README.md#publication).

### Interpreting timings

[Testing](#testing) › [Release workflow](#release-workflow) › Interpreting timings

Use required runs. Measure elapsed time through deployment on the
critical path and total runner time by summing whole job durations.
Nested check times overlap. A concurrent rebuild adds runner time even
when it finishes before the work holding up deployment.

Compare like stages with the same inputs and architecture. Count
ordinary builds separately from deliberate comparisons. Distinguish a
new Nix build from compilation inside Cabal and from a splice rerun
under Haddock. A compile-time sample printed by a test executable
describes its build. Unchanged stages help estimate runner variation.

For a slow frame compare elapsed time, page thread CPU and time runnable
but waiting to be scheduled over the same interval. Count overlapping
task spans once. A long gap with little foreground CPU can include
compositing or display waits. Machine-wide counters alone cannot assign
that delay to the page. Check for recurrence at the same point in the
interaction. A lower-density comparison can aid diagnosis while the
original sample stands. Linux browser traces cannot establish delivery
on a physical phone.
