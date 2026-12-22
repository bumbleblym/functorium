# Functorium design rules

Use these rules when changing a view. [Architecture](ARCHITECTURE.md)
explains how the application implements them.

## Across the application

### Hierarchy, colour and type

- Make the mathematical subject the first thing to read. Keep navigation and controls quieter than the subject.
- Use colour to signal selection and emphasis. Reinforce meaning with position, shape or text so it survives without colour.
- Set identifiers, signatures and formulas in monospace. Use system sans serif for prose and controls. Establish hierarchy through alignment, space and contrast before adding weight.

### Space and legibility

- Keep landmarks in place when attention changes. Preserve the user's framing when opening details or filtering a view.
- Use spatial relationships to communicate structure. Make the meaning of a connection explicit wherever it could be mistaken for a mathematical claim.
- Keep labels attached to their subjects. Reduce competing detail before moving a label or shrinking its type.

### Selection and feedback

- Give explicit inspection priority over a passing preview. A preview must be reversible without changing selection or navigation history.
- Show the link between a control and its subject in both directions. Clear transient feedback when the gesture ends or changes purpose.

### Controls and motion

- Make the visible choice and its hit area agree. Keep controls stable as captions change.
- Acknowledge a press immediately, commit on release and allow cancellation by dragging away. See [Studio Nine’s switch study](https://studionine.agency/insights/the-switch).
- Use motion to preserve object identity. Move only what changes and keep common reference points still.
- Direct manipulation takes precedence over animation. Follow the gesture, allow interruption and reverse from the current position.

### Responsive layout and accessibility

- Choose layouts by the space the subject and its controls need. Scroll long details independently of the diagram.
- Keep targets generous even when marks are small. Provide keyboard equivalents, visible focus, complete accessible names and a way back to the triggering control.
- Preserve selectable mathematical text and its reading order. Expose each expression once to assistive technology.
- Follow system appearance and motion preferences unless overridden. Preserve every outcome with motion reduced.

### View preferences

- Keep the subject visible while adjusting its appearance. Preview changes immediately.
- Show the effective value of an automatic choice. Make each override reversible without disturbing other choices.
- Separate personal presentation choices from mathematical state and camera position. Preserve inactive preferences when a control becomes irrelevant.

## View-specific rules

**Operations** — Let position convey dimensions. Depth determines occlusion, even for a selected operation. Keep the compass and diagram in the same frame of reference and let axis endpoints align the view, as in [Blender’s navigation gizmo](https://docs.blender.org/manual/en/latest/editors/3dview/navigate/introduction.html).

**Hierarchy** — Keep each concept in its place across filters and presentations. Show every prerequisite path. Distinguish declared constraints from conceptual relationships.
