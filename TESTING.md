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

The [source checks](src/laws/Functorium/Law/Locate.hs) flag a change
beside a quotation even when the words remain on the same line. A
control changes a single character on the preceding line. The affected
address alone needs review. The other window must still match. Other
controls move a quotation, change a comment target and substitute a
paper. The [edition installer](nix/sources.nix) must reject changed
bytes even when the store accepts the file.

Vary the passage, its quoted span, the rendering and the printed law
independently. Check that disagreements require an explanation. The
reviewer's explanation itself remains a human judgement.

Review the integrated candidate against the published edition at the
branch point with main. Use the original pinned publication bytes and
the candidate's locked build. Require its content and semantic digests
to match the release pin. [Catalogue publication](README.md#catalogue-publication)
includes an optional preview for work before the pin advances.

```sh
nix develop .#review -c node review/compare.mjs result-review
cat result-review/review.md
cat result-review/catalogue.diff
```

CI publishes **catalogue-review**. Read the report and the final diff
together. Trace changed interpretations to new passages and judgements.
When the computation changes, explain it in the commit. Review finding
titles, arguments and journey fields as editorial content. A change
there cannot explain a change in interpretation.

The [candidate printer](review/Review/Print.hs) must preserve every
fact, its identity and the order of its arguments. Reading the text
back must recover the same facts exactly once. The export layer also
preserves empty containers, array order and display data outside the
semantic comparison. The [projection controls](review/Review/Controls.hs)
exercise the printer and the append-only rules independently.

The [release checks](test/release_range.py) protect the publication
boundary. A changed predecessor requires a new publication. A matching
pin alone cannot establish that the candidate built successfully or
reproduced the pinned output. Native x64 produces the review in the
same Nix store as the compiled catalogue. The site job stays independent
of GHC.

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
and hosted CI run concurrently. [Native Nix outputs](#native-nix-outputs)
can carry over between releases. [Release gates](#release-gates)
determine eligibility for [Promotion](#promotion).
[Interpreting timings](#interpreting-timings) separates the cost of
verification from the work of the page.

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
For a producer change select the relevant
[component checks](#component-checks) too.
These selections only shorten feedback during development. Every hosted
browser job must establish full coverage under the [release gates](#release-gates).

The [focused runner](test/focus.py) repeats local diagnostics at the end,
even when another check fails. Inspect the original samples before pushing
and apply the [release gates](#release-gates). Follow the
[project instructions](AGENTS.md#plan-the-work) for performance work.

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
build and after both branches finish. The result identifies the candidate.
Check the revision, lock and clean tree after each branch. A later edit
in the development checkout cannot change the candidate's inputs.

Use the same commit ID for the hosted candidate, promotion and live
comparison. If a fix is needed, leave running checks undisturbed and
verify the next candidate in its own worktree. Keep generated files
local to each worktree. Locally both schedules use the host toolchain.
Hosted jobs provide the independent architecture results.
The flake defines the check inventory. The
[dependency check](test/components.py) detects when a shared component
would build under a different derivation. It also tests which inputs
can invalidate each build. The exporter and its library build together
in `.#functorium`. The catalogue and evidence suites build against the
installed libraries in `.#tests`. The `.#testedCatalogue` check runs
those binaries on current data independently of the expected publication
hash. The release gate also checks that hash and the pinned site.
Prepare pinned sources alongside independent builds. Start each
component's reproducibility check as its inputs settle.
After the catalogue comparison, rebuild the review executable with
one core and compare its bytes. Parallel GHC can link local objects in
completion order even with a stable package database.

A cached result is reusable only for identical inputs. A change
invalidates its dependants. Deliberate rebuilds always run, including
byte comparisons of libraries and documentation. The Haskell, web and
combined shells each exercise their own environment. Their outputs
must agree with the packaged results. Writers to a shared output take
turns. Development reload must also work from the web shell.

[Supervisor controls](test/linux_test.py) compare the combined workload
with the independent schedules, preserving the multiplicity of deliberate
rebuilds. Simultaneous failures must survive in the branch results and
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
main and the archive digest. An absent, expired or uncertain result leaves
the ordinary checks to build what they need.

Evaluate the candidate’s locked flake. Match each derivation path and
all its output paths together, including documentation. A component
that changes can still share unchanged dependencies. Check each selected
Nix archive’s size and hash. Nix verifies signatures with the public
key in the authenticated artifact. The signing key is disposable and
stays out of the upload. Only the restore command sees the temporary
substituter and public key. Recheck the fixed-output editions against
the current source pin before adding them to the store.

Always run the [Linux workflow](#local-linux-workflow), including every
deliberate rebuild, independent shell check and release comparison.
Build and verify the revision-stamped site separately. The
[origin controls](test/nix_origin_test.py) reject untrusted runs and
the [store controls](test/nix_outputs_test.py) exercise signed outputs
and damaged archives in disposable Nix stores.

Two runners can enumerate the same package files in different orders.
The pinned GHC lacks the upstream fixes that sort
[units before linking](https://gitlab.haskell.org/ghc/ghc/-/issues/26838)
and [usages in interface files](https://gitlab.haskell.org/ghc/ghc/-/issues/26877).
The [workaround](nix/PackageDb.hs) sorts registrations by full unit ID in
both private databases, one for Cabal’s Setup and one for the target.
It keeps the compiler and package manager views in the same order.

The [registration check](test/package-order.sh) runs two clean builds
with the same registrations in opposite orders (`nix build .#registration`).
Verify that the orders differ before sorting. Require byte-identical
interfaces and linked binaries. Once the pinned GHC includes both fixes,
remove the workaround only if this comparison passes without it on
both Linux architectures. Keep the reversed-registration check.

### Release gates

[Testing](#testing) › [Release workflow](#release-workflow) › Release gates

**Everywhere**, require functional correctness, complete coverage and
traces, cold isolation, visible motion, pixel checks, every controlled
compositor refresh, asset integrity and byte limits. A failed control,
timeout or process failure blocks a release. Real-time cadence, frame
counts, means, percentiles and shorter delivery gaps are diagnostic.
Keep every sample and flag recurring misses in the logs. A warning alone
cannot block release. Neither a retry nor a comparison with another build
can clear a failure.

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
and the [installed runtime](test/browser_runtime.py) after setup.
The key covers

- every site path and file except the root revision marker
- the workflow settings and browser job, plus the files used by that
  engine’s setup, verification, harness and probes
- the engine, hosted image, architecture, kernel, installed package versions,
  browser payloads, Python, isolated wheels and rendering settings.

The [launch plan](test/browser_plan.py) supplies the commands and fixtures
to both the runners and the fingerprint. Follow local Python imports,
including imports inside functions, and nested requirements files.
Compare paths, modes and contents against the checkout and independently
read the original Git tree without executing historical code. Unrelated
jobs and tests can change without invalidating a result.

Run a fresh suite eligible for reuse with just those files and the
verified site. Declare new fixtures in the plan. If a dependency or
workflow structure is ambiguous, run the full suite from the checkout
without issuing a reusable receipt. The [input controls](test/browser_inputs_test.py)
exercise these boundaries across commits. The runtime identifies a
software environment. Processor model and scheduling can still vary
between hosted machines.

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
