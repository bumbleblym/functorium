# Working on Functorium

[Plan the work](#plan-the-work) around a single candidate.
[Check the change](#check-the-change) during development.
[Deliver the release](#deliver-the-release) only when authorised.

## Plan the work

[Working on Functorium](#working-on-functorium) › Plan the work

Inspect remote main. Preserve decisions unless the user changes them.
Document each contract once in its [owning document](README.md#project-documents).

Use parallel agents only for substantial independent work, in separate
worktrees from the same main. Assign one owner per shared file or output.
Keep unrelated changes separate, commits buildable and history linear.
Review the integrated diff. Aim for 20–30 minutes with every gate intact.

Choose the language for each new capability by the work it does.

- Use Haskell for work on the record or catalogue to share their types.
- Use Node for driving processes, CI or the browser.
- Use Python only when the standard tools for the work are Python tools
  and neither Haskell nor Node has a comparable option. In the commit body,
  name those tools and explain why the alternatives fall short.

Existing Python may still be fixed, moved or removed.

Profile, optimise performance or report gains and regressions only on
explicit request. Keep required performance checks.

## Check the change

[Working on Functorium](#working-on-functorium) › Check the change

Use [pinned tools](README.md#commands). For each change, demonstrate
the failure and fix with an [independent control](TESTING.md#independent-checks).
Explain in each commit body what exposed the problem, why the change
was needed and why any tests were removed or where they moved.

Run [focused local checks](TESTING.md#focused-checks) for affected behaviour.
Repeat only for changed inputs or distinct evidence. Leave full Linux
and browser schedules to CI. Timing diagnostics are informational
unless investigating a specific regression.

When catalogue inputs change, review one
[integrated comparison](TESTING.md#laws-and-observations) and
[publish once](README.md#catalogue-publication) if the catalogue changes.
[Recheck contributed proof checksums](README.md#law-review) before
trusting them.
Run [live source monitoring](LAW.md#verify-a-source) only for an explicitly
requested source review.

Preserve all planet and module reservations, including retired ones.
Allocate a planet for each new milestone and a module for each new
finding or change of kind or status. Review the resulting
[journey changes](README.md#journeys) together.

## Deliver the release

[Working on Functorium](#working-on-functorium) › Deliver the release

Submit the clean, reviewed revision for [Pages publication](README.md#pages-publication).
Wait for [hosted release gates](TESTING.md#release-gates) without repeated
polls. Trust completed checks. Inspect relevant logs for failures or
missing evidence. Never rerun for a faster runner.

[Promote](TESTING.md#promotion) only the verified commit by fast-forward.
Confirm Pages deployed it and serves its revision, then clean up
temporary branches.
