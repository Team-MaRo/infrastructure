---
status: accepted
date: 2026-11-19
decision-makers: [D3strukt0r]
---

# Server types when the wanted one is not orderable: Hetzner's CX only, never CPX

## Context and Problem Statement

Hetzner sells shared-vCPU servers in two lines: the cost-optimized CX (and the Arm CAX) on older
hardware generations, in limited supply, and the regular-performance CPX at a higher price. The
cluster runs on CX; each node's type is in
[`tofu/hcloud/locals.tf`](../../tofu/hcloud/locals.tf)
([`tofu/hcloud/README.md`](../../tofu/hcloud/README.md)). cx43 is often not orderable in nbg1, and
the resize of `prod-02` to cx43 has failed since 2026-11-05 ([`tofu/hcloud/README.md`, "Resizing
inside the placement group"](../../tofu/hcloud/README.md#resizing-inside-the-placement-group)).
Hetzner's assistant suggested another location or CPX instead.

Which server types may the cluster's nodes use when the wanted CX type is not available?

## Decision Drivers

- Cost: a hobby budget ([0002](0002-k3s-on-hetzner-cloud.md)).

## Considered Options

- CX only; wait and retry when a type is not available
- CPX
- CAX, Hetzner's Arm servers (researched 2026-11-30 for this record)
- CX in another location (researched 2026-11-30 for this record)

## Decision Outcome

Chosen option: "CX only; wait and retry", because CPX is too expensive (the admin, 2026-11-19).
A resize to an unavailable type is retried now and then through the `resize-server` skill, in the
daytime; `prod-04` stays until `prod-02` is a cx43.

### Consequences

- Good, because the cheapest servers Hetzner sells for the memory the cluster needs.
- Bad, because the bigger types are often not orderable; hetzner-watch reports when one becomes
  orderable again ([`kubernetes/components/hetzner-watch/README.md`](../../kubernetes/components/hetzner-watch/README.md)),
  but even then a resize can fail.
- Bad, because a released server may not be creatable again - one reason for `prevent_destroy` on
  the servers ([`tofu/hcloud/README.md`, "Destroy protection is
  two-layered"](../../tofu/hcloud/README.md#destroy-protection-is-two-layered)).

## Pros and Cons of the Options

### CPX

- Good, because newer AMD hardware with stronger single cores, usually orderable.
- Bad, because too expensive. Researched 2026-11-30 for this record: on Hetzner's pages read that
  day, CPX32 (4 vCPU, 8 GB) costs from EUR 30.49 a month against EUR 8.99 for a CX33, and CPX42
  (8 vCPU, 16 GB) from EUR 59.49 against EUR 16.49 for a CX43 (excluding VAT); every CPX and CX
  type was marked "currently unavailable" in the online order pages.

### CAX, Arm (researched 2026-11-30 for this record)

- Good, because cost-optimized too, slightly above CX (CAX21, 4 vCPU, 8 GB: EUR 10.99).
- Bad, because every image would have to exist for arm64, and mixing architectures in one cluster
  needs node selectors for amd64-only images.

### CX in another location (researched 2026-11-30 for this record)

- Good, because supply differs per location.
- Bad, because Hetzner Volumes are bound to one location: a node elsewhere could not mount the
  volumes in nbg1 ([0017](0017-hetzner-volumes-retain.md)).

## More Information

- Hetzner cost-optimized servers: https://www.hetzner.com/cloud/cost-optimized
- Hetzner regular-performance servers: https://www.hetzner.com/cloud/regular-performance
- [`tofu/hcloud/README.md`, "Resizing inside the placement
  group"](../../tofu/hcloud/README.md#resizing-inside-the-placement-group)
  - why a resize needs a free host of its own
