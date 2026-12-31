# Working on Functorium

Work in parallel by default. Start independent changes in separate Git
worktrees from the same inspected main, with one owner for each shared
file or generated output. Use parallel agents for independent parts when
available. Include a regression control in each change. Keep unrelated
work separate. Integrate the commits in dependency order on a linear
history. Resolve overlaps and review the integrated diff before release.

Plan for a 20–30 minute iteration from inspection through deployment.
Start independent work and focused controls immediately. Leave most of
the window for one overlapping local and hosted verification of the
settled candidate, then promotion and a live check. If a gate fails,
diagnose from its logs before doing more work. Never spin the matrix
for a faster runner. Report any overrun and its cause. The time target
does not override a check.

During development, run targeted checks as soon as their inputs are
ready. Demonstrate the failure with a control, then check the fix.
For UI changes include the affected browser groups and count walk.
For WebKit timing changes use the [hosted probe](TESTING.md#release-workflow)
during development. A probe never qualifies a release.
Isolate timing probes from CPU-heavy work. Separate wall intervals,
measured rendering work and scheduler delay in the report.

Keep tests that catch a broken claim or a visible regression. Exercise a
fault in the producer, the running page or a real failure boundary. A
damaged copy of a test result proves little. When removing a test, explain
in the commit body what it missed, duplicated or unnecessarily constrained.

### Release gates

- **Everywhere** require functional correctness, complete traces and
  coverage, visible movement, pixel checks, cold isolation, every
  controlled compositor refresh, asset integrity and byte limits.
  A failed control, timeout, worker, harness or launcher blocks release.
- **On GitHub Actions** also enforce load and action deadlines, page CPU
  budgets and every freeze of 120 ms or more on the clock delivering
  motion. Measure native motion by delivered frames and scripted motion
  by its driving callbacks. These timing limits are diagnostic locally.
- **Diagnostics on all hosts** include real-time cadence, frame counts,
  percentiles, means, sub-120 ms cadence misses and observer callbacks for
  native animations. Record recurring misses. A cadence warning alone
  never blocks release. Never retry a job to clear a warning or compare
  against another build for a pass.

GitHub Actions is authoritative for the full browser suite. Run targeted
local checks during development, including relevant motion or loading
probes. Report local timing diagnostics. Use the full local browser
matrix only to investigate a problem that requires it. Keep all hosted
engines and require every scheduled case to complete.

Reserve full verification for a settled candidate. Use the pinned
Nix environment and reuse its store for identical derivations. Run every
deliberate rebuild comparison. A changed input invalidates its dependants.
Keep every commit independently buildable. Include the matching publication
pin and reviewed output in each catalogue change. Verify the predecessor
before publishing its successor.

For an authorised release follow [the release workflow](TESTING.md#release-workflow).
Freeze the clean integrated commit after the focused checks and review.
Start the full [local Linux workflow](TESTING.md#local-linux-workflow)
and hosted candidate verification together for that commit. Require
successful local Linux checks and the complete hosted gate for the same
revision. Fast-forward main only to that commit. Verify Pages against
the tested build. Launch local verification with `exec` in a disposable
shell. Preserve the logs and check the final status in `result.json`.
Report timings from required runs only.
