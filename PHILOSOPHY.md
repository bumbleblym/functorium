# Structure

To change a single thing, how little of Functorium do you need to understand?

A **component** has a **contract**, a promise about what we can observe
from outside. Functorium’s components together form a single component,
Functorium itself. At any scale we can stop at a contract that answers
our question.

[Understanding](#understanding) · [The procedure](#the-procedure) ·
[Components](#components) · [What keeps the fold sound](#what-keeps-the-fold-sound)

## Understanding

The parts’ combined answers match what we observe in the whole.

In [Structure](#structure) · Next [The procedure](#the-procedure)

`observe (a ∘ b) = observe a ⊗ observe b`

Here `∘` joins parts `a` and `b`, `observe` asks a question and `⊗` combines
answers. Counting the words in 2 joined lists gives the same result
as adding their word counts.

`observe (a ∘ b) ≠ observe a ⊗ observe b` means the answers differ.
Does a graph contain a cycle? One graph has a single arrow from A to B,
the other a single arrow back. Each answers no. Combining the answers
with “or” gives no. The joined graph answers yes. This is a
[generative effect](REFERENCES.md#generative-effects) in Fong and Spivak’s
sense. The separate answers miss how the arrows meet.

We know a part only through its relations to what we observe. Bradley,
Terilla and Vlassopoulos describe a word through its contexts.
[Hertz, Rosen and Montague](REFERENCES.md#observation-and-composition)
ask what a representation preserves. For Montague, meaning is a
homomorphism, a map that preserves composition.

## The procedure

We open only the branches we need and combine their answers.

In [Structure](#structure) · Previous [Understanding](#understanding) · Next [Components](#components)

`understand = fold . map understand . unfold`

The dot joins steps from right to left. `unfold` reveals a part’s children,
`map understand` repeats the procedure for each and `fold` combines their
contracts. Where possible we check the result by observing the whole.

This is Functorium’s reading of a [hylomorphism](REFERENCES.md#recursion-and-navigation),
an unfold followed by a fold. The search is lazy, opening branches on
demand. A **zipper** keeps our place and the way back.

One path from law to source and back serves a reader checking a quote,
the program linking it and an agent correcting the link.

## Components

A component’s contract connects how it works to why it exists.

In [Structure](#structure) · Previous [The procedure](#the-procedure) · Next [What keeps the fold sound](#what-keeps-the-fold-sound)

`implementation → contract → intent`

The implementation is everything inside, the component’s volume. It
**satisfies** the contract, the surface we can check. The contract
**serves** the intent, a map of what the parts are for. Each arrow
answers why. Reading backwards answers how.

The contract is the specification in this triad. A single document
can state both intent and contract. In code, a type states a contract
and a test makes a promised observation.

The promises combine as the implementations do.

`contract (a ∘ b) = contract a ⊗ contract b`

Consider a [pipeline](ARCHITECTURE.md#pipeline)
where a citation numbers lines from 0. It records the tenth line as 9.
If the link counts from 1, it lands on line 9.

Checking that the link reaches the quote is an [integration test](TESTING.md#integration-tests).
It earns its place only where separate contracts leave the outcome open.

The parts together serve the whole’s purpose.

`intent (a ∘ b) = intent a ⊗ intent b`

Suppose we want 1 definition per term. 2
chapters can each meet that aim and leave the book with 2 definitions
of the same term.

## What keeps the fold sound

A change can stay local if it preserves the contract others rely on.

In [Structure](#structure) · Previous [Components](#components)

**Index.** Containment forms a tree. Each part has a stable address.
Inserting a new first section changes which section is third. A link
by name still works.

**Dependency.** Parts rely only on one another’s contracts. If a printer
and a checker each ask the other for a law, they form a cycle, a
generative effect. Sharing a single definition of the law, an **atom**,
breaks the cycle.

**Sealing.** A parent combines its children’s contracts without opening
them. A view can ask a collection how many laws it holds. Counting
storage slots could include empty ones.

**Factoring.** The atom `These a b` names `a` and `b` once each. Expanding
it into 3 alternatives repeats each type twice. The alternatives
are `a` alone, `b` alone and both together.
A hand-written contents list likewise repeats the headings. Deriving
the list from the headings leaves a single place to edit.

**Roles.** A new address format calls for opposite conversions. A reader
takes new input back to old (contravariance in `Reader`’s environment).
A writer converts old output to new (covariance in `Writer`’s output).
An editor needs both directions (invariance in the state passed through
`State`). Omitting either conversion can leave an address readable but impossible to save.
