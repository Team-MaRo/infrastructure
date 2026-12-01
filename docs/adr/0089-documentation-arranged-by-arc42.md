---
status: accepted
date: 2026-11-30
decision-makers: [D3strukt0r]
---

# Finding the same content in the same place: documentation arranged by arc42

## Context and Problem Statement

The repository documents itself in its READMEs, one per directory, each written in its own
order: some start with the design, some with a runbook, and where a component's decisions,
risks or schedules are has to be searched for. Nothing described the system as a whole - the
external services it depends on, the flows that cross components (a visitor's request, a change
reaching the cluster), the quality goals that decide trade-offs, the risks accepted on purpose -
or the project's own terms.

How should the documentation be arranged so that a person or an agent finds the same kind of
content in the same place, and the system as a whole has an entry point?

## Decision Drivers

- Every fact keeps one home ([0001](0001-one-fact-one-home.md)): the arrangement must not move
  content out of the READMEs that sit next to what they describe, nor copy it.
- Agents read the documentation before every change; a fixed outline tells them where to look.
- A known, documented template over one of our own.

## Considered Options

- arc42: a system-wide overview in its twelve chapters, and a shortened set of its headings in
  every README
- Free-form READMEs as before
- The C4 model (researched 2026-11-30 for this record)
- Diátaxis (researched 2026-11-30 for this record)

## Decision Outcome

Chosen option: "arc42", recommended by Claude in the conversation of 2026-11-30 and accepted by
the admin, because its chapters name exactly the gaps the repository had (context,
runtime, quality goals, risks, glossary), its decisions chapter is where the records in this
directory already fit, and it is meant to be tailored rather than filled in completely.

- **One overview**, [`docs/architecture.md`](../architecture.md), in arc42's twelve chapters. A
  chapter whose content lives elsewhere is a link (chapter 9 to this directory, chapter 5 to the
  component table); only what spans components and has no other home is written there.
- **Every README** of a component, role or module uses the same headings, taken from arc42:
  Purpose, Context, Design, Runtime, Decisions (links to its records), Risks - plus Runbooks,
  which arc42 has no chapter for. A heading without content is left out.

### Consequences

- Good, because the system as a whole has one entry point, and the cross-component flows, quality
  goals, accepted risks and terms finally have a home.
- Good, because every README reads the same way; "Decisions" is where a README links its records
  instead of re-explaining them.
- Bad, because every README has to be reordered once - done together with removing the copies
  ([0001](0001-one-fact-one-home.md)), which touches every README anyway.
- Bad, because the overview's links must follow when a README or record is renamed - which the
  link check in [0001](0001-one-fact-one-home.md)'s "Confirmation" catches (the hook before a
  commit, the workflow on every push).

## Pros and Cons of the Options

### Free-form READMEs

- Good, because nothing to change.
- Bad, because the same content sits under different headings in every README, and nothing
  describes the whole.

### The C4 model (researched 2026-11-30 for this record)

- Good, because its four diagram levels (system context, containers, components, code) show the
  structure at a glance.
- Bad, because it covers diagrams of the structure only - not decisions, quality goals, risks or
  runbooks; it can complement arc42's chapters 3 and 5 rather than replace them.

### Diátaxis (researched 2026-11-30 for this record)

- Good, because it separates tutorials, how-to guides, reference and explanation, which suits
  documentation read by users of a product.
- Bad, because it is about the reader's task, not the architecture: it has no place for the
  context, the decisions or the accepted risks.

## More Information

- Applied on 2026-12-01 in the same pass as the clean-up of copies
  ([0001](0001-one-fact-one-home.md)): a376a52, 45ea894 and 2129e93 (link check, anchors, one
  home per fact), then 2fe4b19 to b829339 (every README arranged by arc42 and trimmed).
- arc42: https://arc42.org/overview, its documentation: https://docs.arc42.org/
- C4 model: https://c4model.com/
- Diátaxis: https://diataxis.fr/
