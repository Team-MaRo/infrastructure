---
status: accepted
date: 2026-11-20
decision-makers: [D3strukt0r]
---

# Trying untested procedures with only one cluster: a throwaway kind cluster, never prod

## Context and Problem Statement

Some procedures are written down but have never run: rebuilding OpenBao's configuration on a
cluster rebuilt from scratch ([`tofu/openbao/README.md`,
"Running it"](../../tofu/openbao/README.md#running-it)) is the example that prompted this. Others
are tested before they go live: a new operator's objects, how a sidecar's reload affects open
connections, a new UI's uploads. There is one cluster, `prod`, and nothing else to try things on.

Where are untested procedures rehearsed and risky behaviour tried out?

Decided on 2026-11-20 for the OpenBao rebuild; kind had already been used that way since
2026-11-16.

## Decision Drivers

- The production cluster holds real data and real sites; a rehearsal must not risk them.
- A runbook that was never run is likely wrong somewhere; the rehearsal is there to fix it.
- No second cluster that costs money or needs care
  ([0008](0008-as-little-manual-care-as-possible.md)).

## Considered Options

- A throwaway kind cluster on the admin's machine
- Rehearsing on prod
- A second, permanent test cluster - not weighed by the admin; researched 2026-11-30 for this
  record
- k3d or minikube instead of kind - not weighed by the admin; researched 2026-11-30 for this
  record

## Decision Outcome

Chosen option: "a throwaway kind cluster on the admin's machine, never prod".

- The rehearsal follows the README step by step and fixes every wrong or missing step in it.
- It uses dummy values instead of real secrets, and its own local state where OpenTofu is
  involved (a backend override, never the real state bucket).
- The admin deletes the cluster afterwards and switches the kubeconfig context back.

Used up to 2026-11-30 for phpMyAdmin's uploads and limits (2026-11-16), the Valkey ACL sidecars'
reload behaviour (2026-11-16) and RabbitMQ's operators, TLS and memory (2026-11-19), each result written
into the component's README. A single feature of a live tool is proven on prod with a throwaway
app instead, then removed ([0064](0064-adopting-a-tool.md)).

### Consequences

- Good, because a failed rehearsal costs nothing but time.
- Good, because the runbook is corrected before it is needed.
- Bad, because kind is not the production cluster: no Hetzner volumes, no Cloudflare in front, no
  k3s - what depends on those is still first tested for real on prod.
- Bad, because a rehearsal is a planned task; untested paths stay untested until someone runs
  one (the OpenBao rebuild was not rehearsed on 2026-11-30).

## Pros and Cons of the Options

### Rehearsing on prod

- Good, because the real environment.
- Bad, because a rebuild rehearsal there means emptying a running OpenBao.

### A second, permanent test cluster (researched 2026-11-30 for this record)

- Good, because closer to production (same distribution, same cloud).
- Bad, because servers that cost money all month and need the same care as prod.

### k3d or minikube (researched 2026-11-30 for this record)

- Good, because k3d runs k3s itself (MIT, v5.9.0), closer to prod's distribution; minikube
  (Apache-2.0, v1.39.0) has the most add-ons.
- Bad - kind is the tool Kubernetes itself tests with and supports several nodes; no rehearsal up
  to 2026-11-30 required k3s's specifics.

## More Information

- kind (Apache-2.0, v0.33.0 released 2026-08-26): https://kind.sigs.k8s.io/
- k3d: https://k3d.io/, minikube: https://minikube.sigs.k8s.io/
- OpenTofu backend override files: https://opentofu.org/docs/language/files/override/
