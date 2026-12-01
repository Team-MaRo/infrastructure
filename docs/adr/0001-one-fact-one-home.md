---
status: accepted
date: 2026-11-30
decision-makers: [D3strukt0r]
---

# Facts duplicated across the docs: one home per fact, links everywhere else

## Context and Problem Statement

The same fact was written in several places: the memory sizing rule in six full copies and about
25 short ones, a container's memory figures both in the YAML comment beside the value and in its
component's README (35 components), the allowed image registries in seven prose copies, the
Argo CD finalizer policy in four files and the list of apps that carry it in three, the night's
maintenance times in a table plus four to eight restatements each, chart versions in eleven
READMEs. A change had to be made in up to five places, and copies were forgotten: a survey on
2026-11-30 found seven that already disagreed with each other or with the YAML (an app missing
from both finalizer lists, a registry missing from a rule file, a chart version a minor behind).
Nothing generated or checked any of it.

How should the repository's documentation be organised so that a change is made once and
nothing goes stale?

## Decision Drivers

- A change to a value or a rule must not need a hunt for its copies.
- Agents read the documentation before every change; stale text misleads them as much as people.
- As little manual care as necessary ([0008](0008-as-little-manual-care-as-possible.md)).

## Considered Options

- One home per fact, links everywhere else, and a check for broken links
- Generate the copies from the source (scripts that write lists into the docs) and check them
  in a pre-commit hook
- Keep the copies and rely on "update it in the same change"

## Decision Outcome

Chosen option: "one home per fact, links everywhere else", because it removes the copies
instead of maintaining them, and needs no tooling beyond a link check.

- A **value** (memory, a schedule, a version range, a registry list) lives only in the YAML that
  applies it, its derivation in the comment beside it. Prose says what the setting is for and
  links the file, never the number.
- A **rule** lives in the README of the directory that owns it; AGENTS.md keeps one line and the
  link.
- A **list whose truth is in YAML** is not written by hand: the documentation gives the command
  that prints it.
- A **decision** with its alternatives lives in a record in this directory; READMEs link it.
- Links point at files and headings, never at line numbers.

**One deliberate exception**: the table in ["The night's maintenance
order"](../../AGENTS.md#the-nights-maintenance-order) keeps its times (decided 2026-12-01). It is
the coordination view where a new night job is fitted in, which a list of links cannot show. Its
times are copies of the schedules in the owners' files, which stay the source; whoever changes a
schedule updates its row.

### Consequences

- Good, because a changed value touches only its YAML; a README changes only when design, a
  non-numeric reason or a runbook changes.
- Good, because copies can no longer disagree.
- Bad, because a document read on its own says less: the details are a link away.
- Bad, because a renamed file or heading breaks links - which the link check under
  "Confirmation" catches: a renamed file always, a renamed heading only when a file linking it is
  checked too, which `--all` and the GitHub Actions workflow do.

### Confirmation

The pre-commit hook runs [`check-markdown-links`](../../.githooks/check-markdown-links), which
refuses a commit when a relative link in a staged `.md` file points at a file, or a heading
anchor, that the commit will not have. It reads everything from the index, so a staged rename is
judged as it will be committed; a commit that deletes or renames a file checks every `.md` file,
and `--all` does so by hand. A heading renamed in one file is caught only when a file linking it
is checked too. Links inside code are skipped, and so are placeholders (a target with `<`/`>`,
or the bare word `link`). The workflow
[`markdown-links.yml`](../../.github/workflows/markdown-links.yml) runs `--all` on every push and
pull request that touches Markdown, so a clone without the hook is checked too.

## Pros and Cons of the Options

### Generate the copies and check them

- Good, because overviews (an index, the night's table) stay visible in one place.
- Bad, because every generated list is a script to maintain, and the copies still exist.

### Keep the copies

- Good, because nothing changes.
- Bad, because it is what produced seven disagreeing copies in ten weeks.

## More Information

Applied on 2026-12-01 together with [0089](0089-documentation-arranged-by-arc42.md): the link
check (a376a52), anchors in README links (45ea894), the clean-up of copies (2129e93) and the
READMEs rearranged and trimmed (2fe4b19 to b829339). How the documentation is arranged - one
overview and the same headings in every README - is a decision of its own:
[0089](0089-documentation-arranged-by-arc42.md).
