---
status: accepted
date: 2026-09-24
decision-makers: [D3strukt0r]
---

# Where persistent data lives: retained Hetzner Volumes instead of node disks or replicated storage

## Context and Problem Statement

Databases, OpenBao, Prometheus and a few other services keep data on disk. Kubernetes can give
them a node's own disk (k3s ships local-path for that), a replicated storage layer over the
nodes' disks, or the cloud's network volumes. Argo CD prunes whatever leaves git, so a deleted or
mistyped manifest can delete a claim.

Where does persistent data live, and what happens to it when its claim is deleted?

## Decision Drivers

- A node that is gone must not make data unusable while it is gone.
- As few volumes as possible: a Hetzner Volume costs at least Hetzner's minimum size, even for
  10 MB, and the costs creep up
  ([`kubernetes/components/hcloud-csi/README.md`](../../kubernetes/components/hcloud-csi/README.md)).
- Accidentally deleting YAML must never lose data, databases included.

## Considered Options

- Hetzner Volumes through Hetzner's CSI driver, `reclaimPolicy: Retain`
- The nodes' own disks (k3s's local-path)
- A replicated storage layer over the nodes' disks: Longhorn, OpenEBS, Rook-Ceph

## Decision Outcome

Chosen option: "Hetzner Volumes, `Retain`", because a volume is not bound to a node - when a pod
moves, the volume is moved with it - and a deleted claim leaves the volume and its data behind.

- k3s's local-path is disabled, so nothing can put persistent data on a node's disk.
- **Consolidate at the service, not the disk**: a volume is `ReadWriteOnce` and namespaced, so
  apps share services with a volume ([0016](0016-central-shared-databases.md)) and keep files in
  S3, rather than each bringing its own volume.

### Consequences

- Good, because losing a node loses no data, and the volume comes back on another node.
- Good, because a pruned claim leaves a `Released` volume to recover from.
- Bad, because Hetzner keeps no backups of volumes: backups are the services' own
  ([0018](0018-backups-versioned-crosswise.md)).
- Bad, because a released volume stays, and is billed, until removed by hand.
- Bad, because a volume is attached over the network to one server at a time, in one location,
  with a per-server limit.

## Pros and Cons of the Options

### Hetzner Volumes, `Retain`

- Good, because Hetzner keeps every block on three physical servers.
- Good, because the CSI driver needs no cloud controller manager and little care.
- Bad, because network-attached: slower than a local disk, and `ReadWriteOnce` only.

### The nodes' own disks

Not evaluated by the admin.

- Researched 2026-11-30 for this record: fastest and free, but data is bound to its node - a pod
  cannot move, and the node's loss is the data's loss.

### A replicated storage layer (Longhorn, OpenEBS, Rook-Ceph)

Not evaluated by the admin.

- Researched 2026-11-30 for this record: replicas on several nodes survive a node's loss, and
  Longhorn brings snapshots and backups to S3. But it is a storage system to run and upgrade on
  small nodes, it takes memory and CPU on each, and the nodes' small disks would hold every
  replica (their sizes: [`tofu/hcloud/README.md`](../../tofu/hcloud/README.md)).

## More Information

- [`kubernetes/components/hcloud-csi/README.md`](../../kubernetes/components/hcloud-csi/README.md) -
  the driver, its limits, removing a released volume.
- [Hetzner Volumes](https://docs.hetzner.com/cloud/volumes/overview),
  [Hetzner CSI driver](https://github.com/hetznercloud/csi-driver)
- [Longhorn](https://longhorn.io/), [OpenEBS](https://docs.openebs.io/), [Rook](https://rook.io/)
- [Kubernetes reclaim policy](https://kubernetes.io/docs/concepts/storage/persistent-volumes/#reclaiming)
