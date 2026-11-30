---
status: accepted
date: 2026-10-01
decision-makers: [D3strukt0r]
---

# One part-time admin: self-healing by design over manual runbooks

## Context and Problem Statement

The cluster is run by one admin, in spare time, with limited operations experience. Managing a
cluster is not the admin's strength, and no laptop runs around the clock to watch or fix it.
Every task that needs a person - an upgrade, a reboot, a failover, a cleanup - either waits for
that person or does not happen.

How much of the cluster's operation may depend on someone doing something by hand?

The principle was written into [AGENTS.md](../../AGENTS.md#design-principles) on 2026-10-01 ("As
little manual intervention as possible").

## Decision Drivers

- One admin, no laptop 24/7.
- Operating a cluster is not the admin's strength.
- What fails silently is found too late.

## Considered Options

- Self-healing by design, even at the cost of an extra component
- Fewer components, more manual runbooks

## Decision Outcome

Chosen option: "self-healing by design", because the admin cannot be at a laptop around the
clock and managing a cluster is not their strength.

- Prefer a self-healing design, even at the cost of an extra component, as long as that
  component needs no care itself.
- Before trusting a tool with a failure path, look for open bugs in that path
  ([0064](0064-adopting-a-tool.md)).
- Every manual step that remains gets a written runbook in the README of its directory.
- Anything that can fail silently gets an alert ([0055](0055-alerts-from-exact-numbers.md),
  [0056](0056-alert-delivery-ntfy.md)).
- Maintenance that restarts or changes nodes runs by itself at night, in windows that never
  overlap ([0059](0059-night-maintenance-order.md)).

### Consequences

- Good, because upgrades, reboots, certificate renewals, failovers and drift correction happen
  without the admin (k3s upgrades, kured, cert-manager, the database operators, Argo CD's
  self-heal).
- Good, because what still needs a person is written down where it applies.
- Bad, because more components - each with memory, upgrades and failure modes of its own.
- Bad, because automation that is trusted and wrong acts without anyone watching; hence the
  bug search before adoption and the alerts.

## Pros and Cons of the Options

The admin weighed no concrete alternative; the option below is the opposite of the principle,
listed for this record (2026-11-30), and no reasons for it were recorded.

### Fewer components, more manual runbooks

- Good, because a smaller system with fewer moving parts to understand.
- Bad, because every runbook needs the admin at the right moment, which is exactly what is not
  available.

## More Information

- [AGENTS.md, "Design principles"](../../AGENTS.md#design-principles)
- Examples of the automation this principle led to:
  [`kubernetes/components/system-upgrade-controller/README.md`](../../kubernetes/components/system-upgrade-controller/README.md),
  [`kubernetes/components/kured/README.md`](../../kubernetes/components/kured/README.md),
  [`kubernetes/components/descheduler/README.md`](../../kubernetes/components/descheduler/README.md),
  [`kubernetes/components/reloader/README.md`](../../kubernetes/components/reloader/README.md),
  [`kubernetes/components/keel/README.md`](../../kubernetes/components/keel/README.md)
- Versions that update themselves are this principle applied to upgrades
  ([0009](0009-versions-update-themselves.md)).
- Upstream projects behind that automation: k3s automated upgrades
  (https://docs.k3s.io/upgrades/automated), kured (https://kured.dev/), descheduler
  (https://github.com/kubernetes-sigs/descheduler).
