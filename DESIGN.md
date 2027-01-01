# Design

Make a relationship easy to discover, inspect and compare on first use.
[Reading](#reading) makes the subject legible. [Interaction](#interaction)
keeps readers oriented while they explore. [View rules](#view-rules)
give each view a purpose. [Evidence in context](#evidence-in-context)
keeps every conclusion within the limits of its support.

## Reading

In [Design](#design) · Next [Interaction](#interaction)

Lead with the mathematical subject. Give it one name and one visual
identity across views. Keep navigation quieter than the subject. A
reader should be able to follow a connection and explain what it means
without guessing from its appearance.

- Use alignment, space and contrast to establish hierarchy. Keep
  identifiers and formulae distinct from prose. Make mathematical text
  selectable and expose each expression once, in reading order.
- Reserve the accent for selection, active paths and feedback. Pair
  colour with an independent cue. Use the same mark for the same
  meaning throughout.
- Group a label with its subject. Preserve legibility by disclosing
  secondary detail on demand. Keep the subject and its sources
  identifiable while reading long explanations.
- Let the subject and the usable space determine the layout. Retain
  names, meaning and reading order on a phone. Keep controls reachable
  without obscuring the material they affect.
- Keep copied source faithful to the example. Identify any imports it
  needs. Distinguish local links from visits to external sources.

## Interaction

In [Design](#design) · Previous [Reading](#reading) · Next [View rules](#view-rules)

Give readers control over [Selection](#selection) and predictable
[Feedback](#feedback). Let [Preferences](#preferences) change how
someone explores a view while preserving what they are studying.

### Selection

In [Interaction](#interaction) · Next [Feedback](#feedback)

A reader can follow a class across views and change cells without
losing its highlights. Mark the current cell independently. Explicitly
selecting an operation turns the question around and reveals its
providers.

Inspection takes precedence over preview. Previewing a choice must
leave the committed selection and history intact. Preserve the reader's
framing during filtering and disclosure. Give them a way back to the
subject and to the control that opened a detail.

### Feedback

In [Interaction](#interaction) · Previous [Selection](#selection) · Next [Preferences](#preferences)

A control should say what it does and reveal what it affects. Make
small marks easy to hit. Keep choices stable when their captions change.
Explain any visible but unavailable action.

Acknowledge a press immediately. Allow cancellation before committing
the action. Follow direct manipulation and let it interrupt motion.
Use motion to preserve the identity of the subject and continuity of
the reader's place.

Make the same outcomes available by touch, pointer and keyboard. Give
controls accessible names and visible focus. Keep reduced motion a
complete way to explore.

### Preferences

In [Interaction](#interaction) · Previous [Feedback](#feedback)

Offer choices for distinct ways of reading or operating a view. Group
them by their effect. Distinguish visibility from emphasis and name a
change for what drives it. An increase in a setting should have a
predictable effect.

Follow system and layout defaults until overridden. Show the effective
choice, preview its effect and allow each default to be restored
independently. A dependent control can disappear when inapplicable
without losing its setting.

## View rules

In [Design](#design) · Previous [Interaction](#interaction) · Next [Evidence in context](#evidence-in-context)

[Atlas](#atlas) starts from operations, [Orion](#orion) from classes,
[Gemini](#gemini) from a pair and [Frontier](#frontier) from a finding.
[Articles](#articles) let a reader follow a sustained explanation.
Keep the subject recognisable as the reader changes perspective.

Lead with a claim or a question, preserving its scope and standard
terminology. Define a local term when introducing it. Write quantities
as numerals. Keep names, quotations and program text faithful to their
sources. The first sentence should tell a
reader what changes in a concrete case. Put comparisons in tables,
define their terms with examples, and keep equations and examples in
code blocks. Distinguish class names, methods and laws. Give the result
of a check in a sentence and let the reader open the proof or inspect
the inputs. Share these conventions wherever the same subject appears.

### Atlas

In [View rules](#view-rules) · Next [Orion](#orion)

Give each chart an explicit identity. Offer projection choices only
where they apply. Keep the coordinate system consistent between a
diagram and its controls. A selection must respect the same depth
relationships as its neighbours.

Keep one operation recognisable at every occurrence. Distinguish
provision of a binary operation from provision of its unit alone.
Call an empty cell an open question. Show each neighbour once with all
the relations that lead to it. Keep a row's directions together when
space is limited.

### Orion

In [View rules](#view-rules) · Previous [Atlas](#atlas) · Next [Gemini](#gemini)

Start with the hierarchy unless the reader asks for a subject. Offer
a readable neighbourhood and a route to the whole. Keep connections
traceable where the frame cuts a path. A partially visible class
remains available for inspection.

Distinguish a prerequisite from a conceptual connection and a family
member from a prerequisite shown for context. Keep the declaring
package and methods discoverable. Separate filters for different
questions so that viewing a branch preserves the reader's other choices.

Keep the declared and proposed hierarchies comparable in one frame.
Draw covers and let readers follow inherited paths. Keep the current
declarations authoritative elsewhere. Use capability names for
proposed classes. Group zip refinements by a common `Zip` prefix and
position bounds by the `Shape` suffix. Reserve a distinct name for
each distinct promise.

### Gemini

In [View rules](#view-rules) · Previous [Orion](#orion) · Next [Frontier](#frontier)

Make the direction of each comparison explicit. Show what changes and
keep the common ground available. Follow an interaction to the very
same equation and observations available from its owner. Keep each
direction of a round trip inspectable in its own right.

### Frontier

In [View rules](#view-rules) · Previous [Gemini](#gemini) · Next [Articles](#articles)

Lead with a finding. Group consequences and separating cases under it.
Give each finding a short account of both the contribution and what
was already known. Label the contribution **New** and put the source
links on the **Known** line, with the edition in the link. Distinguish earlier results
from related work. Make a finding shareable and give it a path to the relevant
class or operation.

Mondrian groups by kind. Keep a correction with the kind of claim it
corrects. Distinguish kind, strength of support and prior discovery
independently.

Bifrost follows what the catalogue gained. A milestone marks a discovery,
a new capability or a structure readers can see for the first time.
Keep later refinements with that milestone. For example, Tesseract
includes the cube’s projections and controls. Work on tests and build
times alone earns no stop. A day can have several milestones or none.

Date each gain and its later work in UTC+8, the project’s calendar,
wherever the reader lives. Keep the first appearance visible and link
each later change to its own [revision](README.md#journeys). Distinguish
reached destinations from plans and let readers reach the open questions.

Keep the reading and the journey in agreement. Search, preview and
cancellation must preserve the reader's place. A direct link takes
them to the subject without requiring a second choice.

### Articles

In [View rules](#view-rules) · Previous [Frontier](#frontier)

Give sustained reading its own place apart from switching views.
A heading should let readers locate the present argument, see its
parts and follow the next step. Let them follow a reference directly
to its subject.

## Evidence in context

In [Design](#design) · Previous [View rules](#view-rules)

[Claims](#claims) need an attributable source, [Cases](#cases) need a
scope and [Changes](#changes) need a comparison point.

### Claims

In [Evidence in context](#evidence-in-context) · Next [Cases](#cases)

Keep the author's words distinct from the book's equation. Put the
reason for a difference beside the claim. Link to the passage at its
edition. Distinguish a reported result from an independent reproduction.

Give an operation its own heading and show who provides it. Group
restatements by class and let readers expand them. Keep disagreements
visible. Distinguish a shared type from shared behaviour. Show which
operation a law uses and let readers compare different fillings of the
same slot. Separate measured effects on position counts from the laws
of the operations.

### Cases

In [Evidence in context](#evidence-in-context) · Previous [Claims](#claims) · Next [Changes](#changes)

Show where a law holds and where it fails, carrier by carrier. For a
counterexample show the inputs and conflicting outputs. Label a passing
sample as an example, name the domain of a finite check and reserve
proof language for proofs. Describe each test domain in a complete
sentence. Keep literal inputs separate as code. Leave untested
substitutions open.

State what a proposal's model was expected to demonstrate and whether
it did. A contrast succeeds by separating. Keep a violation by a
declared instance with the law it breaks. A possible implementation
alone establishes no obligation.

Let readers compare instance contexts in both directions. Label a
candidate separator as tentative. For a confirmed separator, identify
the operation and the obstruction beside the declarations.

### Changes

In [Evidence in context](#evidence-in-context) · Previous [Cases](#cases)

Show additions and losses of direct arrows. Distinguish a prerequisite
now inherited by another path from a withdrawn requirement.

Show each claim's previous and current support. Distinguish changes
of evidence from changes of rule. Keep continuity through renames.
Show the basis of an introduction date and distinguish an upper bound
from a first record. Make it clear when a proposal has disappeared
while the library class remains.
