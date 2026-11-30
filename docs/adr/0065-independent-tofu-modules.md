---
status: accepted
date: 2026-09-21
decision-makers: [D3strukt0r]
---

# One failing provider blocking every plan: one OpenTofu root module and state key per provider

## Context and Problem Statement

OpenTofu manages the cloud resources ([0005](0005-layers-tofu-cloud-init-ansible-argo-cd.md)):
Hetzner's servers and network, the Object Storage buckets, OpenBao's and Zitadel's
configuration, the registrar's delegation checks, two Cloudflare accounts. The first version on
2026-09-21 was one root module. Its registrar checks read live DNS through data sources, which
fail rather than warn: a lapsed domain, a typo or a DNS outage made the whole plan fail, cluster
included.

How is the OpenTofu configuration split?

## Decision Drivers

- A problem in one provider must not block work on another.
- Each module should need only its own credentials.
- Plain OpenTofu, no extra tool.

## Considered Options

- Separate root modules, one state key each, in one bucket
- One root module with one state
- Workspaces - not weighed by the admin; researched 2026-11-30 for this record
- Terragrunt - not weighed by the admin; researched 2026-11-30 for this record

## Decision Outcome

Chosen option: "separate root modules, one state key each", because none can break another's
plan, and each needs only its own credentials. Split on 2026-09-21 (cluster, registrar,
Cloudflare: "DNS and the cluster should not be able to block each other"); the modules are
listed in [`tofu/README.md`](../../tofu/README.md). They share one state bucket, with the key
`<module>/terraform.tfstate`.

### Consequences

- Good, because a failing data source, an unreachable API or a broken provider affects only its
  own module's plan.
- Good, because each module's token sits in its own `terraform.tfvars`
  ([`tofu/README.md`, "Credentials"](../../tofu/README.md#credentials)); a module is planned without
  the others' credentials.
- Good, because each state is small and locked separately.
- Bad, because nothing orders the modules: when one needs another's result (a server's IP in a
  DNS record, a Zitadel client ID in OpenBao), the value is written in both or looked up, not
  referenced.
- Bad, because one `init`/`plan` run per module instead of one for a change that spans them.

## Pros and Cons of the Options

### One root module

- Good, because one plan shows everything, and resources can reference each other.
- Bad, because any failing data source or provider blocks every change - what happened with the
  registrar checks.

### Workspaces (researched 2026-11-30 for this record)

- Good, because built in.
- Bad, because they give one configuration several states (for environments); they do not split
  one configuration into independent parts, and every workspace shares the backend.

### Terragrunt (researched 2026-11-30 for this record)

- Good, because MIT, actively maintained (v1.2.3, 2026-11-25): it derives each unit's state key
  from its path and orders units by declared dependencies, passing outputs between them.
- Bad, because another tool and configuration language on top of OpenTofu, for modules that
  rarely need each other's outputs.

## More Information

- [`tofu/README.md`](../../tofu/README.md) - the modules, credentials and the state backend
- OpenTofu (MPL-2.0): https://opentofu.org/docs/
- S3 backend: https://opentofu.org/docs/language/settings/backends/s3/
- Workspaces: https://opentofu.org/docs/language/state/workspaces/
- Terragrunt: https://docs.terragrunt.com/
