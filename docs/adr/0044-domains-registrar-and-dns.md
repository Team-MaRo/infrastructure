---
status: accepted
date: 2026-09-21
decision-makers: [D3strukt0r]
---

# Domains and DNS as code across a registrar without a readable API: registrar checked, zones in OpenTofu per account

## Context and Problem Statement

The admin's domains are registered at Infomaniak; their DNS is hosted at Cloudflare, whose proxy
fronts the sites ([0015](0015-cloudflare-only-and-upload-scan.md)). Four further zones belong to
their owners (since 2026-11-23) - three registered at GoDaddy and kept in the admin's personal
Cloudflare account, and `arepazo.ch` in a Cloudflare account of its own under a separate login
([`tofu/cloudflare/README.md`](../../tofu/cloudflare/README.md)). Before this repository the
records were edited in the dashboard.

How are registrations, delegations and records kept as code, across a registrar without a usable
API and two Cloudflare accounts?

Both modules adopted the live state on 2026-09-21.

## Decision Drivers

- Every record reviewable in git and visible as drift ([0004](0004-gitops-with-argo-cd.md)).
- A mistake must not write into the wrong Cloudflare account.
- A broken registrar check must not block unrelated work
  ([0065](0065-independent-tofu-modules.md)).

## Considered Options

- Registrar checked, not managed (`tofu/infomaniak`); every zone and record in `tofu/cloudflare`
  with one provider alias per account and no default provider
- A registrar resource managing the delegation
- Moving the registrations to Cloudflare Registrar (researched 2026-11-30 for this record)

## Decision Outcome

Chosen option: "registrar checked, not managed; DNS in OpenTofu per account".

- **Infomaniak is registrar only, and only checked**
  ([`tofu/infomaniak/README.md`](../../tofu/infomaniak/README.md)): its API can set nameservers
  but cannot read them back, so a resource could neither import nor detect drift and would claim
  success forever. Every plan reads the delegation and DNSSEC state from the TLD registry and warns
  on drift; a `PUT` is sent only for a domain that has drifted, its token write-only so it never
  enters the state. The owners' domains get no check: the admin has no access at their
  registrars, so a check could only warn.
- **Two Cloudflare accounts, no default provider**
  ([`tofu/cloudflare/README.md`, "Two accounts, no default
  provider"](../../tofu/cloudflare/README.md#two-accounts-no-default-provider)): every resource must
  name its account, so a mistake fails to resolve instead of writing to the wrong place. Each token
  is scoped to "All zones from an account"; with "All zones" either token would reach both accounts.
- **One record per service**: a service gets a CNAME to `prod.d3strukt0r.dev`, the cluster's
  name ([0042](0042-ingress-on-host-network.md)); `d3strukt0r.dev` has no wildcard, so a name
  without a record does not resolve. The arepazo account cannot CNAME across accounts (Cloudflare
  error 1014), so `arepazo.ch` gets A and AAAA records per node from the same node map.

### Consequences

- Good, because every record, and the delegation of every Infomaniak domain, is checked on every
  plan.
- Good, because each Cloudflare token reaches only its own account.
- Bad, because node addresses are written by hand in `tofu/cloudflare`, in one map
  (`local.prod_nodes`).
- Bad, because the Infomaniak correction uses a third-party provider (`terracurl`) whose first
  download was not signature-verified; its hash is pinned since.
- Bad, because most of Cloudflare's zone settings, page rules, WAF and Workers stay in the
  dashboard; only a few security and TLS settings are managed
  ([`settings.tf`](../../tofu/cloudflare/settings.tf)).

## Pros and Cons of the Options

### A registrar resource for the delegation

- Good, because the delegation would be "managed" like everything else.
- Bad, because without a read, no import and no drift detection - a resource would report success
  regardless; Infomaniak's own provider covers only zones hosted at Infomaniak.

### Cloudflare Registrar (researched 2026-11-30 for this record)

- Good, because at-cost prices and registrations next to the DNS, with Cloudflare's provider.
- Bad, because a domain registered there must use Cloudflare's nameservers - it would bind the
  registrations to Cloudflare, against moving DNS in-house one day
  ([0033](0033-own-dns-eventually.md), [0007](0007-self-sufficient-open-source.md)).

## More Information

- Cloudflare provider v5 (`cloudflare_dns_record`):
  https://registry.terraform.io/providers/cloudflare/cloudflare/latest/docs
- Cloudflare error 1014 (CNAME cross-user banned):
  https://developers.cloudflare.com/support/troubleshooting/http-status-codes/cloudflare-1xxx-errors/error-1014/
- Cloudflare Registrar: https://www.cloudflare.com/products/registrar/; its FAQ answers "Can I
  use my own (third-party) nameservers" with "No" (https://developers.cloudflare.com/registrar/faq/)
- Infomaniak API: https://developer.infomaniak.com/
- terracurl provider: https://registry.terraform.io/providers/devops-rob/terracurl/latest
