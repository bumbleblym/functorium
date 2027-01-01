# Working on Functorium

[Plan the work](#plan-the-work) around a single candidate.
[Check the change](#check-the-change) as soon as its inputs are ready.
[Deliver the release](#deliver-the-release) only when authorised.

## Plan the work

[Working on Functorium](#working-on-functorium) › Plan the work

Inspect remote main and read [Structure](PHILOSOPHY.md#structure) first.
Identify the contract each change affects. Preserve existing decisions
unless the user changes them. Locate the document that owns the contract
in [Project documents](README.md#project-documents). State it there and
link to it elsewhere.

Work in parallel by default. Give independent parts to parallel agents
when available, in separate Git worktrees from the same inspected main.
Assign one owner per shared file or generated output. Keep unrelated
changes separate and each commit buildable. Integrate in dependency order
on a linear history. Resolve overlaps and review the integrated diff.

We value a short feedback loop. A 20–30 minute iteration from inspection
to the live check is a useful benchmark. Keep every gate and explain
where the time went when a release takes longer.

## Check the change

[Working on Functorium](#working-on-functorium) › Check the change

Use the pinned tools in [Commands](README.md#commands). Include a regression
control with each change. Demonstrate the intended failure, then check the
fix using [Independent checks](TESTING.md#independent-checks). When removing
a test, explain in the commit body what it missed, duplicated or needlessly
constrained.

Preserve existing planet and module reservations, including retired
ones. Allocate a planet for each new milestone and a module for each
new finding or change of kind or status. Review the resulting
[Journey changes](README.md#journeys) together.

Review each commit against its parent, including changes later reverted.
For catalogue changes keep one predecessor for the iteration. Commit the
draft hashes with each change and run the [per-commit review](TESTING.md#laws-and-observations).
Let each locked Nix derivation decide reuse. Keep deliberate rebuilds.

Follow [Catalogue publication](README.md#catalogue-publication) once for
the settled catalogue. Only its final pin gets a tag and download. Verify
the download against the local payload before submitting a candidate.
If the catalogue is unchanged, retain the published pins and skip publication.

Choose [Focused checks](TESTING.md#focused-checks) by the behaviour readers
can observe. Identify these when planning and revise the selection after
each fix. Run them as their inputs settle, overlapping independent work.
Reuse a result only for identical inputs. Check the integrated site,
including the count walk for every UI change. Repeat the affected checks
after late changes.

Isolate timing probes from CPU-heavy work. Investigate every local timing
warning before submission and record the evidence and any uncertainty.
Use the [Hosted probe](TESTING.md#hosted-probe) during WebKit timing work.
Keep local timing diagnostic and every other local check mandatory.
Reserve a full local browser matrix for problems that require it.

## Deliver the release

[Working on Functorium](#working-on-functorium) › Deliver the release

Freeze one clean integrated commit after focused checks and review.
Follow the [Release workflow](TESTING.md#release-workflow). Start full
[Linux checks](README.md#linux-checks) in a separate detached worktree
with `--candidate` and push that same commit for hosted verification
in parallel. Keep the worktree untouched through the live comparison.
Use another worktree for fixes, even after a candidate has failed.
Keep the logs and check the candidate ID, both branches and their
exit statuses in the final `result.json` before promotion.

Apply the [Release gates](TESTING.md#release-gates) before fast-forwarding
main. Diagnose failures from the logs before trying a fix. Never rerun
for a faster runner. Verify the deployment against the tested site and
clean up the temporary branches. Report timings from required runs only,
including local diagnostics. Distinguish elapsed time, rendering work and
scheduler delay as in [Interpreting timings](TESTING.md#interpreting-timings).
