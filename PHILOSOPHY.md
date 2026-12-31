# Structure

To change one thing, how little of Functorium do you need to understand?

We know a part only through what we observe. A **component** is a part
with a **contract**, a promise about what we can observe from outside.
All of Functorium’s components compose into one component, Functorium itself.
At any scale, we can stop looking inside as soon as the contract answers
our question.

[Understanding](#understanding) · [The procedure](#the-procedure) ·
[Components](#components) · [What keeps the fold sound](#what-keeps-the-fold-sound)

## Understanding

`observe (a ∘ b) = observe a ⊗ observe b` means we can predict what we’ll see in the whole from what we see in its parts.

In [Structure](#structure) · Next [The procedure](#the-procedure)

Here `a` and `b` are parts, `∘` joins them, `observe` asks a question
and `⊗` combines answers. The two sides agree (`=`) for length. Counting
the words in two joined lists gives the sum of their lengths. Those
lengths tell us nothing about which words occur.

`observe (a ∘ b) ≠ observe a ⊗ observe b` means the answers differ.
Two paths, each free of cycles, can form a loop together. This is a
[generative effect](REFERENCES.md#generative-effects) in Fong and
Spivak’s sense. To understand the loop we also need to see where the
paths meet.

The [precedents](REFERENCES.md#observation-and-composition) include
Hertz’s images, Rosen’s modelling relation, Montague’s meaning as a
homomorphism (a map preserving composition) and Bradley, Terilla and
Vlassopoulos’s account of a word through its contexts.

## The procedure

`understand = fold . map understand . unfold` means we split a question into smaller ones and combine their answers.

In [Structure](#structure) · Previous [Understanding](#understanding) · Next [Components](#components)

The dot joins steps from right to left. `unfold` exposes a part’s
children, `map understand` asks the same question of each and `fold`
combines their contracts. Where we can observe the whole, we can
check the result against it.

An unfold followed by a fold is a [hylomorphism](REFERENCES.md#recursion-and-navigation).
This reading of it is Functorium’s own. The procedure is lazy, opening
only branches needed for the answer. A **zipper** keeps the current part
and its surroundings so we can retrace our steps.

A reader tracing a law, the program building its link and an agent
correcting its citation can all follow the same branch to one source
and back, skipping every other law.

## Components

`implementation → contract → intent` takes us from how a component works to why it exists.

In [Structure](#structure) · Previous [The procedure](#the-procedure) · Next [What keeps the fold sound](#what-keeps-the-fold-sound)

The implementation is everything inside, the component’s volume. It
**satisfies** the contract, the surface we can check. The contract
**serves** the intent, a map of what many components are for. Each
arrow answers why. Reading backwards answers how.

These are three kinds of statement. A document can explain an intent
or state a contract. A type states a contract within an implementation.
A test expresses one by making a promised observation.

`contract (a ∘ b) = contract a ⊗ contract b` says the parts’ promises
combine to give the whole’s contract. Implementations and intents
compose too. In the [pipeline](ARCHITECTURE.md#pipeline), one part
records a citation and another builds a link. Together they let a
reader trace a claim.

What if the two parts interpret the address differently? Following
the link checks the handoff. This [integration test](TESTING.md#integration-tests)
earns its place because a generative effect is possible. Shared state,
scarce resources, order and timing can also make the whole worth observing.

## What keeps the fold sound

A change can stay local when the rest of the answer depends only on the part’s contract.

In [Structure](#structure) · Previous [Components](#components)

**Index.** Containment forms a tree. Each part has a stable address.
A section name survives an insertion that would send a reader looking
for “the third section” elsewhere.

**Dependency.** Parts depend only on one another’s contracts. A cycle
is a generative effect. Two chains of dependencies can leave a printer
and a checker each waiting for the other. The cycle breaks when
both depend on one shared unit, an **atom** such as the law term.

**Sealing.** A parent combines its children’s contracts without opening
them. A checker that recovers the law from the printer’s layout can
break when a line wraps.

**Factoring.** For types `a` and `b`, the atom `These a b` offers a value
of type `a`, one of type `b` or both. Expanding it into three alternatives
repeats each type twice. Deriving the cases from one definition keeps
separate lists from drifting apart.

**Roles.** When an address format changes, a reader converts new input
to old. This is contravariance, as in `Reader`’s environment. A writer
converts old output to new. This is covariance, as in `Writer`’s output.
An editor needs both directions. This is invariance, as in the state
threaded through `State`. Missing one direction can leave an address
readable but impossible to save.
