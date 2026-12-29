# Working on Functorium

Work in parallel by default. Start independent changes in separate Git
worktrees from the same inspected main, with one owner for each shared
file or generated output. Use parallel agents for independent parts when
available. Include a regression control in each change. Keep unrelated
work separate. Integrate the commits in dependency order on a linear
history. Resolve overlaps and review the integrated diff before release.

Start relevant checks as soon as their inputs are ready. Use the pinned
Nix environment and reuse its store for identical derivations. Run every
deliberate rebuild comparison. A changed input invalidates its dependants.
Keep every commit independently buildable. Include the matching publication
pin and reviewed output in each catalogue change. Verify the predecessor
before publishing its successor.

For an authorised release follow [the release workflow](TESTING.md#release-workflow).
Overlap the local Linux checks with hosted verification. Start local
browser checks on the matching packaged site as soon as it is available.
Keep the frame budget isolated. Follow the [local Linux workflow](TESTING.md#local-linux-workflow)
and [browser matrix](TESTING.md#iterate-locally) from the checkout.
Fast-forward main only to the exact verified commit. Verify Pages against that build.
Launch local verification with `exec` from a disposable shell. In a wait
loop replace the shell on success, as shown for [the browser matrix](TESTING.md#iterate-locally).
Preserve the logs and check the final status in `result.json`.
Report timings from required runs only.
