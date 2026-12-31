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

Gate native journeys on delivered frames and page CPU. Keep callback
timing diagnostic for native motion and mandatory for script-driven
scrolling. Check the visible result independently.

GitHub Actions is authoritative for the full browser suite. Run targeted
local checks during development, including the relevant probes for motion
or loading changes. Report local timing diagnostics. Resolve any
other failure, including worker and process exits, before promotion.
Use the full local browser matrix only to investigate a problem that
requires it. Keep every hosted engine, case, control and timing limit.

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
