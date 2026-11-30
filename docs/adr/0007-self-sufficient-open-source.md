---
status: accepted
date: 2026-10-01
decision-makers: [D3strukt0r]
---

# Which software and services the cluster may depend on: self-hosted, source available, open source preferred

## Context and Problem Statement

Every tool the cluster runs, and every service it depends on, is a choice between running
something ourselves and using a company's service, and between open-source, source-available and
closed software. The choice decides whether the setup keeps working when a vendor changes its
licence, its prices or its product.

Which software and which external services may the cluster depend on?

The principle was written into [AGENTS.md](../../AGENTS.md#design-principles) on 2026-10-01 ("Only
open-source, self-hostable services"); it was refined on 2026-11-30.

## Decision Drivers

- Independence from providers is a goal in itself, not a cost trade-off.
- A restrictive or commercial licence means checking its terms, and they may make an app
  unusable even when self-hosted.
- Contributing missing features upstream.

## Considered Options

- Self-hosted, with source access as the minimum, open source preferred
- Open source only (the 2026-10-01 wording)
- Hosted services where convenient

## Decision Outcome

Chosen option: "self-hosted, with source access as the minimum, open source preferred",
because:

- (Free) open source comes first. A restrictive or commercial licence has to be checked before
  use, and its terms may make the app unusable even self-hosted.
- **Source access is the minimum**, so source-available software is acceptable.
- Truly open source is preferred, so the admin can contribute missing features.
- Copyleft licences, AGPL included, are fine.
- Temporary dependence on a service is fine and sometimes necessary - but only as a **bridge
  with a named replacement**: a hosted instance of a self-hostable tool or a provider's service
  runs until the self-hosted replacement does, and the blocker that keeps it is written down.
- A closed exception only after researching the alternatives.

Applied to notifications: alerts and messages go through self-hostable services (ntfy, email,
Matrix), never Telegram, Discord or Slack. Hosted ntfy.sh is the exception because alerts must
not depend on the cluster they report on; it moves to the home lab.

No deeper coupling to Cloudflare than DNS and its proxy, since DNS may move in-house one day
([0033](0033-own-dns-eventually.md)).

### Consequences

- Good, because a licence change upstream cannot lock the cluster out: the source stays. For
  open-source picks, a fork can take over; source-available ones keep only the source.
- Good, because fixes and features can be contributed upstream
  ([AGENTS.md, "Conventions"](../../AGENTS.md#conventions)).
- Bad, because self-hosting means running and upgrading the service ourselves - weighed against
  [0008](0008-as-little-manual-care-as-possible.md).
- Bad, because some services keep a bridge for a long time where a blocker is outside our
  control.

## Pros and Cons of the Options

### Open source only

- Good, because the strongest guarantee: anyone may fork and run it.
- Bad, because it excludes useful source-available tools where source access is all that is
  needed.

### Hosted services where convenient

- Good, because nothing to run.
- Bad, because the provider decides prices, terms and the service's existence; visitor and user
  data leave our control.

## More Information

Researched 2026-11-30 for this record, as examples of what the principle protects against:

- Redis moved from BSD to the source-available RSALv2/SSPLv1 in March 2024; Valkey forked under
  the Linux Foundation within days; Redis 8 added AGPLv3 as an option in 2025
  (https://redis.io/blog/agplv3/) - see [0020](0020-valkey-cache-and-state.md).
- HashiCorp moved Terraform, Vault and Nomad to the Business Source License in 2023
  (https://www.hashicorp.com/blog/hashicorp-adopts-business-source-license); OpenTofu and OpenBao
  are the open-source forks used here ([0005](0005-layers-tofu-cloud-init-ansible-argo-cd.md),
  [0013](0013-secrets-in-openbao.md)).
- The Open Source Definition: https://opensource.org/osd
