---
status: accepted
date: 2026-09-21
decision-makers: [D3strukt0r]
---

# Keeping OpenTofu from destroying adopted resources: import blocks, no destroy, apply only the change made

## Context and Problem Statement

The Hetzner resources predate the repository: they were clicked together in the console and
adopted into OpenTofu afterwards ([`tofu/hcloud/README.md`,
"Everything was created by hand and adopted
afterwards"](../../tofu/hcloud/README.md#everything-was-created-by-hand-and-adopted-afterwards)).
Adopted resources are where a config most easily differs from reality, and a plan that replaces a
server replaces an etcd member. The server types are cost-optimised with limited availability: a
released server may not be creatable again (a resize of `prod-02` has failed for lack of capacity
since 2026-11-05).

What rules keep OpenTofu from destroying what it manages?

The rules came with the first OpenTofu commit on 2026-09-21; the apply rule was later widened from
"only a clean plan" to "only the change you made".

## Decision Drivers

- A server lost to a wrong plan may not come back.
- Adoption must be reviewable like any other change.
- Agents run plans too; the rules must be simple enough to follow without judgement.

## Considered Options

- Import blocks, never `tofu destroy`, apply only a plan that does exactly the change made, and
  protection both in the API and in OpenTofu
- `tofu import` on the command line and judgement at apply time
- Automated policy checks on the plan - not weighed by the admin; researched 2026-11-30 for this
  record

## Decision Outcome

Chosen option: "import blocks, never destroy, apply only the change made, two layers of
protection".

- **Adoption goes through `import` blocks** in the module's `imports.tf`, not `tofu import` CLI
  calls, so it stays reviewable in git.
- **Never `tofu destroy`.**
- **Never apply a plan that does more than the change made**: without a change it is
  `0 to add, 0 to change, 0 to destroy`; with one, exactly the resources and attributes edited.
  Anything else - another resource, `forces replacement`, `will be destroyed` - is a bug in the
  config: fix it and plan again.
- **Destroy protection is two-layered** on the servers: `delete_protection` and
  `rebuild_protection` in the Hetzner API (the provider defaults both to `false`, so they are set
  explicitly), and `prevent_destroy` in OpenTofu on servers, network and subnet, so a plan that
  would destroy or replace one fails instead. Retiring a node means removing that line first,
  deliberately. `prevent_destroy` does not block in-place updates, so a resize still works.
- Applies are the admin's to run, not an agent's (AGENTS.md).

### Consequences

- Good, because a replacement can only happen after two deliberate edits, and the API refuses a
  delete even from the console or the `hcloud` CLI.
- Good, because "the plan does only what I changed" is a check anyone can make.
- Bad, because adopting a resource takes config work until its plan is empty (attributes the API
  does not return go under `ignore_changes`).
- Bad, because removing a node is a multi-step change on purpose.

## Pros and Cons of the Options

### `tofu import` and judgement at apply time

- Good, because quicker.
- Bad, because the import is not in git, and judgement at the moment of applying is exactly what
  misses a `forces replacement` among many lines.

### Policy checks on the plan (researched 2026-11-30 for this record)

- Good, because a tool such as Conftest (Open Policy Agent) can fail a pipeline on any destroy or
  replace in `tofu show -json`, without relying on reading.
- Bad, because there is no pipeline: plans run on the admin's machine. `prevent_destroy` already
  makes OpenTofu itself refuse.

## More Information

- [`tofu/README.md`, "Rules"](../../tofu/README.md#rules)
- [`tofu/hcloud/README.md`, "Destroy protection is
  two-layered"](../../tofu/hcloud/README.md#destroy-protection-is-two-layered)
- Import blocks: https://opentofu.org/docs/language/import/
- `prevent_destroy`: https://opentofu.org/docs/language/meta-arguments/lifecycle/
- hcloud provider, `hcloud_server` (`delete_protection`, `rebuild_protection`):
  https://registry.terraform.io/providers/hetznercloud/hcloud/latest/docs/resources/server
- Conftest: https://www.conftest.dev/
