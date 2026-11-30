---
status: proposed
date: 2026-11-20
decision-makers: [D3strukt0r]
---

# Volumes and buckets for the home cluster: from TrueNAS through its own CSI driver

## Context and Problem Statement

The home cluster ([0082](0082-home-lab-cluster.md)) needs persistent volumes and object storage,
as `prod` has Hetzner Volumes ([0017](0017-hetzner-volumes-retain.md)) and Object Storage
([0047](0047-object-storage-buckets.md)). The storage server runs TrueNAS on ZFS, and is also
where the off-site copy of `prod`'s backups is to land
([0018](0018-backups-versioned-crosswise.md)).

Where do the home cluster's volumes and buckets live, and how do they get there?

The plan of 2026-11-20 had democratic-csi as the CSI driver, replaced by TrueNAS's own driver on
2026-11-30.

## Decision Drivers

- TrueNAS stays pure storage: no apps on its host, one small k3s VM only
  ([0006](0006-home-lab-on-proxmox.md)).
- ZFS's snapshots and redundancy should cover the cluster's data too.
- Self-hostable software, open source preferred, source access the minimum
  ([0007](0007-self-sufficient-open-source.md)).
- A driver on an API TrueNAS keeps supporting (the admin, 2026-11-30).

## Considered Options

Volumes:

- TrueNAS's own CSI driver, `truenas-csi`
- democratic-csi: volumes as ZFS datasets or zvols on TrueNAS, over NFS or iSCSI
- Storage inside the cluster: Longhorn, or node-local disks (researched 2026-11-30 for this
  record)

Object storage:

- Garage
- SeaweedFS
- MinIO's community edition

## Decision Outcome

Chosen option: "truenas-csi on TrueNAS, object storage from Garage or SeaweedFS", decided
2026-11-20 with democratic-csi and changed to truenas-csi on 2026-11-30, because democratic-csi
relies on TrueNAS's REST API, deprecated since TrueNAS 25.04, and its move to the WebSocket API
was open on 2026-11-30 (issue #509) (the admin). Between Garage and SeaweedFS nothing is
decided. MinIO was dropped because its open-source edition no longer publishes images (2025).

- Volumes are ZFS datasets (NFS) or zvols (iSCSI) on TrueNAS, created by the CSI driver per
  PersistentVolumeClaim, with CSI snapshots on ZFS.
- truenas-csi requires TrueNAS 25.10 or later on the storage server.
- Where the object store runs (in the cluster, on the storage server's VM) is not recorded.
- The off-site copy of `prod`'s backups does not need the object store: TrueNAS pulls the
  buckets itself (Cloud Sync) into ZFS snapshots that stay deletable
  ([0018](0018-backups-versioned-crosswise.md)).

### Consequences

- Good, because every volume sits on ZFS, with its snapshots, checksums and redundancy, and the
  cluster's nodes hold no data.
- Good, because the k3s VMs stay disposable.
- Good, because the driver comes from TrueNAS itself and uses only its WebSocket API, no SSH.
- Bad, because every volume depends on the storage server and the network to it: when TrueNAS is
  down or rebooting, every pod with a volume stops.
- Bad, because truenas-csi is young (researched 2026-11-30 for this record), and TrueNAS
  upgrades must not fall below the version it requires.
- Bad, because the object store was not chosen on 2026-11-30.

## Pros and Cons of the Options

### truenas-csi

- Good, because first-party from TrueNAS and on its WebSocket API only (the admin, 2026-11-30).
- Good, because GPL-3.0, with NFS, iSCSI, NVMe-oF, snapshots, clones, expansion and metrics;
  TrueNAS describes it as replacing the democratic-csi approach (researched 2026-11-30 for this
  record).
- Bad, because it needs TrueNAS 25.10 or later, and is young (repository created 2025-12,
  researched 2026-11-30).

### democratic-csi

- Good, because the long-standing community driver for TrueNAS and ZFS (NFS, iSCSI, NVMe-oF,
  SMB), MIT-licensed.
- Bad, because it talks to TrueNAS's REST API (or over SSH), deprecated since TrueNAS 25.04, and
  its move to the WebSocket API is open (issue #509) (the admin, 2026-11-30).
- Bad, because essentially one maintainer, and the `freenas-api-*` drivers (no SSH) are marked
  experimental (researched 2026-11-30).

### Longhorn or node-local disks (researched 2026-11-30 for this record)

- Good, because no dependency on the storage server; Longhorn replicates volumes across nodes.
- Bad, because the data then lives on the Proxmox machines' disks, outside ZFS on the storage
  server - against TrueNAS as the one place for data.

### Garage

- Good, because built for self-hosting on small, unreliable hardware; AGPL-3.0, actively
  released (2.x line in 2026).
- Bad, because no bucket versioning and no object lock (its S3 compatibility page, read
  2026-11-30) - protection against deletion has to come from ZFS snapshots underneath.

### SeaweedFS

- Good, because Apache-2.0, very active (4.56 on 2026-11-30), with S3 bucket versioning and
  object lock.
- Bad, because more moving parts (master, volume, filer, S3 gateway) than Garage.

### MinIO's community edition

- Good, because the most widely used S3 server.
- Bad, because the community edition stopped publishing images and binaries in 2025, went into
  maintenance mode on 2025-12-03 and its repository is archived since 2026 (researched
  2026-11-30): no further fixes.

## More Information

- truenas-csi: https://github.com/truenas/truenas-csi,
  https://www.truenas.com/docs/solutions/integrations/csidriver/
- democratic-csi: https://github.com/democratic-csi/democratic-csi - REST API deprecation:
  https://github.com/democratic-csi/democratic-csi/issues/509
- Longhorn: https://longhorn.io/
- Garage: https://garagehq.deuxfleurs.fr/ - S3 compatibility:
  https://garagehq.deuxfleurs.fr/documentation/reference-manual/s3-compatibility/
- SeaweedFS: https://github.com/seaweedfs/seaweedfs
- MinIO's repository (archived): https://github.com/minio/minio
- TrueNAS Cloud Sync: https://www.truenas.com/docs/
