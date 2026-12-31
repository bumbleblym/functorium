# Structure

How much of Functorium do you need to understand to change one thing?
Start at the root. Read what each part promises, then open only the part
whose promise you need to examine. The same structure should let you
understand the system, run it and change it.

[Code](#code) ·
[Documents](#documents) ·
[Pipeline](#pipeline)

**Roles.** A reader takes an input, a writer supplies an output, and a
participant that does both carries state. In the environment of Reader
the role is contravariant. In the output of Writer it is covariant. In the
state threaded through State it is invariant. Each node serves all three
roles. A reader folds it to a contract, a writer unfolds it into parts,
and an editor can do both.

**Containment and dependency.** Containment gives us a tree and an index.
Each part has one home and a stable address. Dependency gives us a graph,
a tree with sharing. Two paths can reach the same part. Each depends only
on the contract at that address.

**Generative effects.** An observation of a composite can differ from
the composite of the observations of its parts. Two paths can each be
acyclic and together form a cycle. Fong and Spivak call these
[generative effects](REFERENCES.md#generative-effects). Choose a
decomposition that makes the observation compose. When two parts depend
on each other for a common fact, factor that fact into an atom both can
read.

**Factoring.** An atom seals the duplication it cannot avoid. The inclusive
choice `These a b` offers the left, the right or both. Expanding it as a
sum repeats each component in two alternatives. Keep that expansion inside
the atom. A list kept by hand when its members already have a source is
another expansion. Derive it.

**Sealing.** Every subtree has the shape of the whole. Its parent folds
the contracts of its children and can leave their insides closed. The
same recursion works at every scale.

## Code

In [Structure](#structure) · Next [Documents](#documents)

A good boundary lets a caller learn less as a component grows.

[Roles in code](#roles-in-code) ·
[Containment and dependency in code](#containment-and-dependency-in-code) ·
[Generative effects in code](#generative-effects-in-code) ·
[Factoring in code](#factoring-in-code) ·
[Sealing in code](#sealing-in-code)

### Roles in code

In [Code](#code) · Next [Containment and dependency in code](#containment-and-dependency-in-code)

Read a type in both directions. To change what a function consumes,
supply a conversion into its input. To change what it produces, convert
its output. A state transition needs both conversions. Give the caller
the contract and the implementer the smaller problems that fulfil it.

### Containment and dependency in code

In [Code](#code) · Previous [Roles in code](#roles-in-code) · Next [Generative effects in code](#generative-effects-in-code)

Give a definition one owner. A signature, a law and a view may all need
the same class. They can share its identity without any of them taking
ownership of another's representation.

### Generative effects in code

In [Code](#code) · Previous [Containment and dependency in code](#containment-and-dependency-in-code) · Next [Factoring in code](#factoring-in-code)

A checker that calls a printer to recover a term makes the meaning of a
law depend on its layout. Give both the term. A new spelling can then
change the display without changing what was checked.

### Factoring in code

In [Code](#code) · Previous [Generative effects in code](#generative-effects-in-code) · Next [Sealing in code](#sealing-in-code)

Keep the cases of an inclusive choice together. A consumer that asks
whether the left component is present should be able to ask once, even
when the answer includes the case where both are present.

### Sealing in code

In [Code](#code) · Previous [Factoring in code](#factoring-in-code)

Test a component at its boundary. A caller can use that promise as a
premise in a larger check. Replacing the implementation should leave the
caller's argument intact.

## Documents

In [Structure](#structure) · Previous [Code](#code) · Next [Pipeline](#pipeline)

A section should make sense to someone who arrived there by a link.

[Roles in documents](#roles-in-documents) ·
[Containment and dependency in documents](#containment-and-dependency-in-documents) ·
[Generative effects in documents](#generative-effects-in-documents) ·
[Factoring in documents](#factoring-in-documents) ·
[Sealing in documents](#sealing-in-documents)

### Roles in documents

In [Documents](#documents) · Next [Containment and dependency in documents](#containment-and-dependency-in-documents)

Give a reader a summary at the root and a writer a place for each detail.
An editor can follow the tree down to the affected section, then read
back up to see whether any wider promise has changed.

### Containment and dependency in documents

In [Documents](#documents) · Previous [Roles in documents](#roles-in-documents) · Next [Generative effects in documents](#generative-effects-in-documents)

Give each section a stable anchor. Open with its parent and neighbours.
Index its children. When another document owns an idea, link to its
section by name. A reader can follow the dependency and find the way back.

### Generative effects in documents

In [Documents](#documents) · Previous [Containment and dependency in documents](#containment-and-dependency-in-documents) · Next [Factoring in documents](#factoring-in-documents)

Two locally accurate explanations can give incompatible accounts after
one changes. Ask which section owns the claim. Move the shared statement
there so a correction reaches every reader.

### Factoring in documents

In [Documents](#documents) · Previous [Generative effects in documents](#generative-effects-in-documents) · Next [Sealing in documents](#sealing-in-documents)

State what a part guarantees. Keep the mechanism and the values already
held by code and checks at their source. If a reader needs an inventory,
show how to obtain it from that source.

### Sealing in documents

In [Documents](#documents) · Previous [Factoring in documents](#factoring-in-documents)

A summary should remain true through an internal rework. Open a child
for the next level of detail. Stop at any level and the contract so far
should still be usable.

## Pipeline

In [Structure](#structure) · Previous [Documents](#documents)

Start with a passage and end with a view. A reader should be able to
follow a claim back to the words that prompted it.

[Roles in the pipeline](#roles-in-the-pipeline) ·
[Containment and dependency in the pipeline](#containment-and-dependency-in-the-pipeline) ·
[Generative effects in the pipeline](#generative-effects-in-the-pipeline) ·
[Factoring in the pipeline](#factoring-in-the-pipeline) ·
[Sealing in the pipeline](#sealing-in-the-pipeline)

### Roles in the pipeline

In [Pipeline](#pipeline) · Next [Containment and dependency in the pipeline](#containment-and-dependency-in-the-pipeline)

Reading writes the record. Judgement reads the record and writes
judgements with reasons. Interpretation takes both as inputs and returns
views. Following a view back to the record never writes into it.

### Containment and dependency in the pipeline

In [Pipeline](#pipeline) · Previous [Roles in the pipeline](#roles-in-the-pipeline) · Next [Generative effects in the pipeline](#generative-effects-in-the-pipeline)

A passage belongs to its source. Several judgements can point to that
passage, and several views can use one judgement. Keep each step
addressable so a reader can inspect exactly what a conclusion rests on.

### Generative effects in the pipeline

In [Pipeline](#pipeline) · Previous [Containment and dependency in the pipeline](#containment-and-dependency-in-the-pipeline) · Next [Factoring in the pipeline](#factoring-in-the-pipeline)

A report and an experiment may disagree. Folding each to a single tick
before bringing them together can hide that fact. Keep what was reported
and what was observed distinct, with their subjects intact, so the
comparison can expose the disagreement.

### Factoring in the pipeline

In [Pipeline](#pipeline) · Previous [Generative effects in the pipeline](#generative-effects-in-the-pipeline) · Next [Sealing in the pipeline](#sealing-in-the-pipeline)

Verbatim passages and reasoned judgements are the expensive atoms. Keep
each once, losslessly. A different grouping of the same claims costs
another interpretation, without another reading or experiment.

### Sealing in the pipeline

In [Pipeline](#pipeline) · Previous [Factoring in the pipeline](#factoring-in-the-pipeline)

Interpretation is a pure function of the record and judgements. A view
can be discarded and rebuilt. A correction adds an addressable statement
so the reader can still reconstruct the earlier conclusion.
