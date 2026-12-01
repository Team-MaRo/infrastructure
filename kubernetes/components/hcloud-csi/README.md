# Hetzner CSI driver

## Purpose

Persistent storage is Hetzner Volumes, never the node disk. `kubernetes/clusters/prod/hcloud-csi.yaml`
deploys `hetznercloud/csi-driver` from its Helm chart (`https://charts.hetzner.cloud`, a patch
range in `targetRevision` of [`hcloud-csi.yaml`](../../clusters/prod/hcloud-csi.yaml), so its
patch releases arrive by themselves; until 2026-11-17 the pinned raw manifest) and its default
StorageClass `hcloud-volumes`; [`values.yaml`](values.yaml) sets `reclaimPolicy: Retain` and the
memory per container, the derivation beside each: the chart sets none, and kube-system has no
LimitRange ([sizing rule](../kyverno/README.md#default-resources)). k3s's local-path is disabled
(`k3s_config`), so nothing can put
persistent data on a node's 40 GB disk.

## Design

### A volume is not node storage

A PersistentVolumeClaim becomes a Hetzner Cloud Volume through this driver. Hetzner keeps every
block on three physical servers and attaches the volume over the network to one server at a
time; when a pod moves, the driver moves the volume with it, and deleting a server detaches,
never deletes. The driver finds its server through the metadata service, so no cloud
controller manager is needed.

- **Limits:** `ReadWriteOnce` only - it cannot be shared by pods on different nodes - 16
  volumes per server (the driver reports it to the scheduler), 10 GB minimum, nbg1 only, price
  linear per GB. A node that vanished without being deleted keeps its volumes until tainted
  `node.kubernetes.io/out-of-service`.
- **`reclaimPolicy: Retain`** (`storageClasses` in `values.yaml`): Hetzner has **no backups of
  volumes** and Argo CD prunes, so a deleted PVC leaves a `Released` PV and the volume, to be
  removed by hand (see below). reclaimPolicy is immutable on a StorageClass.
- **Consolidate at the service, not the disk.** PVCs are namespaced and RWO, so sharing one
  between apps does not work. One Postgres cluster (CloudNativePG, a database per app,
  backups to S3), files in S3, Redis without a volume. Databases want the volume mounted
  directly - never NFS, SMB or S3 as primary storage. A shared POSIX folder, if ever needed,
  is an NFS server on one volume.
- **The token** (`kube-system/hcloud`, from `ansible/secrets.yml`) is project-wide
  read+write - Hetzner cannot scope tokens, and volumes must live in the servers' project.
  The driver's code calls only volume endpoints plus a read of servers; server
  `delete_protection` and tofu drift detection are the backstop. It is a dedicated token,
  revocable without touching OpenTofu's. It is not in git: `ansible/secrets.yml` writes it
  from 1Password (see [`ansible/roles/cluster_secrets/README.md`](../../../ansible/roles/cluster_secrets/README.md)).

## Decisions

- [0016](../../../docs/adr/0016-central-shared-databases.md) Backing services on a small cluster:
  shared, tenant-capable instances instead of one per app
- [0017](../../../docs/adr/0017-hetzner-volumes-retain.md) Where persistent data lives: retained
  Hetzner Volumes instead of node disks or replicated storage

## Risks

- **The driver's CI lagged the cluster's Kubernetes minor**: when adopted it tested k3s
  1.33-1.36, not 1.37. Its support is checked before each minor
  ([`../system-upgrade-controller/README.md`](../system-upgrade-controller/README.md#moving-to-the-next-minor)).

## Runbooks

### Removing a released volume

**Deleting a PVC does not delete the volume.** The class uses `reclaimPolicy: Retain`,
because Hetzner keeps no backups of volumes and Argo CD prunes whatever leaves git. The PV
turns `Released`, and the volume stays - and is billed - until removed by hand:

```shell
kubectl --context d3strukt0r-prod-admin get pv                     # STATUS Released
kubectl --context d3strukt0r-prod-admin get pv <pv> -o jsonpath='{.spec.csi.volumeHandle}'; echo
kubectl --context d3strukt0r-prod-admin delete pv <pv>
hcloud volume delete <volume id>
```

### Upgrading

Patch releases arrive by themselves through the chart range; a minor is raising the range in
`kubernetes/clusters/prod/hcloud-csi.yaml` after reading its release notes and rendering it
(`helm template hcloud-csi hcloud-csi --repo https://charts.hetzner.cloud --version <new> -n
kube-system -f kubernetes/components/hcloud-csi/values.yaml`). The StorageClass and the CSIDriver
must render unchanged: their fields are immutable.
