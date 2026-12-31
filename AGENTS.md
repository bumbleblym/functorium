# Working on Functorium

[Plan the work](#plan-the-work) around a single candidate.
[Check the change](#check-the-change) as soon as its inputs are ready.
[Deliver the release](#deliver-the-release) only when authorised.

## Plan the work

In [Working on Functorium](#working-on-functorium) · Next [Check the change](#check-the-change)

Inspect remote main and read [Structure](PHILOSOPHY.md#structure) first.
Identify the contract each change affects. Preserve existing decisions
unless the user changes them. Follow [Documents](PHILOSOPHY.md#documents)
when updating that contract.

Work in parallel by default. Give independent parts to parallel agents
when available, in separate Git worktrees from the same inspected main.
Assign one owner per shared file or generated output. Keep unrelated
changes separate and each commit buildable. Integrate in dependency order
on a linear history. Resolve overlaps and review the integrated diff.

Aim for 20–30 minutes from inspection through the live check. Reserve most
of that window for overlapping verification and promotion. Report overruns
and their causes. Keep every gate even when the work takes longer.

## Check the change

In [Working on Functorium](#working-on-functorium) · Previous [Plan the work](#plan-the-work) · Next [Deliver the release](#deliver-the-release)

Use the pinned tools in [Commands](README.md#commands). Include a regression
control with each change. Demonstrate the intended failure, then check the
fix using [Independent checks](TESTING.md#independent-checks). When removing
a test, explain in the commit body what it missed, duplicated or needlessly
constrained.

For a catalogue change verify the predecessor, then include the reviewed
output and matching pin as specified in [Publication](README.md#publication).
For a UI change run the affected [Browser checks](TESTING.md#browser-checks)
and the count walk on the integrated site. Repeat affected checks after
late changes. Run relevant load and motion probes away from CPU-heavy work.
Use the [Hosted probe](TESTING.md#hosted-probe) during WebKit timing work.
Reserve a full local browser matrix for problems that require it.

## Deliver the release

In [Working on Functorium](#working-on-functorium) · Previous [Check the change](#check-the-change)

Freeze the clean integrated commit after focused checks and review.
Follow the [Release workflow](TESTING.md#release-workflow). Start the full
[Local Linux workflow](TESTING.md#local-linux-workflow) and hosted candidate
verification together for that commit. Use a disposable shell with `exec`
for local verification. Keep the logs and inspect the final `result.json`.

Apply the [Release gates](TESTING.md#release-gates) before fast-forwarding
main. Diagnose failures from the logs before trying a fix. Never rerun
for a faster runner. Verify the deployment against the tested site and
clean up the temporary branches. Report timings from required runs only,
including local diagnostics. Distinguish elapsed time, rendering work and
scheduler delay as in [Interpreting timings](TESTING.md#interpreting-timings).
