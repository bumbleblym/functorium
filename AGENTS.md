# Working on Functorium

[Plan the work](#plan-the-work) around a single candidate.
[Check the change](#check-the-change) during development.
[Deliver the release](#deliver-the-release) only when authorised.

## Plan the work

[Working on Functorium](#working-on-functorium) › Plan the work

Inspect remote main and read [Structure](PHILOSOPHY.md#structure) first.
Preserve existing decisions unless the user changes them. Find the
contract in [Project documents](README.md#project-documents). State it
in the document that owns it and link to it elsewhere.

Work directly by default. Use parallel agents only for substantial,
independent work. Give each a separate worktree from the same main
and assign one owner per shared file or generated output. Keep unrelated
changes separate, commits buildable and history linear. Review the
integrated diff. Aim for a 20–30 minute iteration while keeping every gate.

Profile, optimise performance or report performance gains and regressions
only on explicit request. This applies to the application, development
workflow and CI. Required performance checks still run.

## Check the change

[Working on Functorium](#working-on-functorium) › Check the change

Use the pinned tools in [Commands](README.md#commands). Give each change
an [independent regression control](TESTING.md#independent-checks).
Demonstrate the intended failure and check the fix. In each commit body, describe what exposed the
problem and why the change was needed. For a test removal, explain what
it missed, duplicated or needlessly constrained, or where its checks moved.

Run [focused local checks](TESTING.md#focused-checks) for affected
behaviour. Repeat a check only when its inputs change or it provides
distinct evidence. Leave the full Linux and browser schedules to CI.
Treat timing diagnostics as informational unless investigating a
specific regression.

Skip the [local catalogue comparison](TESTING.md#laws-and-observations) when
its inputs are unchanged. Otherwise review one integrated diff and
[publish once](README.md#catalogue-publication) if the catalogue changes.
[Recheck contributed proof checksums](README.md#law-review) before
trusting them.
Run [live source monitoring](LAW.md#verify-a-source) only on explicit
request for a source review.

Preserve all planet and module reservations, including retired ones.
Allocate a planet for each new milestone and a module for each new
finding or change of kind or status. Review the resulting
[journey changes](README.md#journeys) together.

## Deliver the release

[Working on Functorium](#working-on-functorium) › Deliver the release

Submit the clean, reviewed revision using
[Pages publication](README.md#pages-publication). Wait for the
[hosted release gates](TESTING.md#release-gates) to finish. Avoid
repeated status polls. Use the completed result without rechecking
facts it establishes. Inspect relevant logs to diagnose failures or
missing evidence. Never rerun just to get a faster runner.

[Promote](TESTING.md#promotion) only the verified commit by fast-forward.
Confirm Pages deployed it and serves its revision, then clean up
temporary branches.
