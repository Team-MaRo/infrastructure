---
status: proposed
date: 2026-11-20
decision-makers: [D3strukt0r]
---

# Volumes and buckets for the home cluster: from TrueNAS through its own CSI driver, objects through versitygw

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

Object storage (the first three in the plan of 2026-11-20, the others researched 2026-12-09 for
this record, after MinIO's repository was archived):

- Garage
- SeaweedFS
- MinIO's community edition
- versitygw: an S3 gateway over a file system
- Silo: the community fork of MinIO (`pgsty/minio`)
- RustFS

## Decision Outcome

Chosen option: "truenas-csi on TrueNAS, object storage from versitygw, Silo as the fallback",
decided 2026-11-20 with democratic-csi and changed to truenas-csi on 2026-11-30, because
democratic-csi relies on TrueNAS's REST API, deprecated since TrueNAS 25.04, and its move to the
WebSocket API was open on 2026-11-30 (issue #509) (the admin). The object store, left open
between Garage and SeaweedFS until then, was decided on 2026-12-09 (the admin): versitygw, because
it keeps every object as a plain file on a ZFS dataset, so ZFS's checksums, redundancy and
snapshots cover the objects and they stay readable without the server; it works over NFS, needs
about 20 MiB of memory and has nothing to repair or rebalance. Garage and SeaweedFS have open
data-loss reports in exactly our single-node case, and MinIO's open-source edition is archived.

- Volumes are ZFS datasets (NFS) or zvols (iSCSI) on TrueNAS, created by the CSI driver per
  PersistentVolumeClaim, with CSI snapshots on ZFS.
- truenas-csi requires TrueNAS 25.10 or later on the storage server.
- versitygw runs in the home cluster, its data a TrueNAS dataset over NFS (TrueNAS stays free of
  apps), with `--fsync`, so an acknowledged upload survives a power cut, and with its metadata
  in sidecar files where the NFS export has no extended attributes.
- Bucket versioning stays off (open bug #2200 loses versions under concurrent writes). Restores
  come from ZFS snapshots of the dataset instead, on a schedule of hourly for 2 days, daily for
  30 days and weekly for 3 months: a single object from the dataset's `.zfs/snapshot/` folder, a
  whole bucket from a clone served by a second, read-only versitygw, or everything by a rollback.
  A snapshot cannot be deleted with S3 credentials.
- versitygw has no lifecycle rules; every tool that writes to it deletes its own old data
  (Barman, mariadb-operator, Loki, Tempo, Velero, zot's garbage collection).
- Its metrics come as statsd and need a `statsd_exporter` for Prometheus.
- **Fallback: Silo on a local zvol** (iSCSI, as Silo does not support NFS), if server-side
  lifecycle rules, bucket notifications or native Prometheus metrics become necessary.
- The off-site copy of `prod`'s backups does not need the object store
  ([0018](0018-backups-versioned-crosswise.md), "More Information").

### Consequences

- Good, because every volume sits on ZFS, with its snapshots, checksums and redundancy, and the
  cluster's nodes hold no data.
- Good, because the k3s VMs stay disposable.
- Good, because the driver comes from TrueNAS itself and uses only its WebSocket API, no SSH.
- Bad, because every volume depends on the storage server and the network to it: when TrueNAS is
  down or rebooting, every pod with a volume stops.
- Bad, because truenas-csi is young (researched 2026-11-30 for this record), and TrueNAS
  upgrades must not fall below the version it requires.
- Bad, because versitygw lacks lifecycle rules and bucket notifications, and an open bug loses a
  multipart upload when the server crashes while completing it (#2542, fixes proposed).
- Bad, because restores between two snapshots are not possible: something written and deleted
  within the hour is lost.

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
- Bad, because on a single node only one copy is possible, and three open bugs lose data in
  exactly that case: silent loss (#1224), acknowledged uploads lost after a power cut (#1571),
  `repair blocks` deleting every block (#1638) (researched 2026-12-09).

### SeaweedFS

- Good, because Apache-2.0, very active (4.57 on 2026-12-07), with S3 bucket versioning and
  object lock.
- Bad, because more moving parts (master, volume, filer, S3 gateway) than Garage.
- Bad, because the most open corruption reports, among them a lifecycle rule with a prefix that
  deleted a whole bucket (#6619) (researched 2026-12-09).

### MinIO's community edition

- Good, because the most widely used S3 server.
- Bad, because the community edition stopped publishing images and binaries in 2025, went into
  maintenance mode on 2025-12-03 and its repository is archived since 2026 (researched
  2026-11-30): no further fixes.

### versitygw (researched 2026-12-09)

- Good, because objects are plain files: ZFS's checksums, redundancy and snapshots cover them,
  and they are readable without the server; writes go to a temporary file and are renamed, so a
  crash mid-upload keeps the old object.
- Good, because it supports NFS (lock files, sidecar metadata), is one stateless binary of about
  20 MiB, Apache-2.0 without a CLA, from Versity Software with a team behind it, released about
  monthly, with security advisories published together with their fix.
- Good, because IAM, bucket policies, versioning, object lock, current checksums (CRC64NVME) and a
  web UI with OpenID Connect.
- Bad, because no lifecycle rules, no S3 bucket notifications and no Prometheus endpoint (statsd
  only); fsync is off unless switched on.
- Bad, because open bugs in failure paths: a crash while completing a multipart upload loses the
  object (#2542), concurrent PUT and DELETE lose versions (#2200).

### Silo (researched 2026-12-09)

- Good, because MinIO's full feature set and console on its unchanged code and disk format,
  AGPL-3.0, releases several times a month; every MinIO advisory since 2025-10 is patched.
- Bad, because effectively one maintainer (93 % of the commits of the last six months).
- Bad, because MinIO's own disk format, unreadable without the server, and no NFS: it needs a
  local disk or zvol.
- Bad, because open bugs: after a full restart a new bucket can be created without its object
  lock and versioning settings (#355); no rolling upgrade between some releases (#389).

### RustFS (researched 2026-12-09)

- Good, because Apache-2.0, MinIO-compatible, very active.
- Bad, because 1.0 only since 2026-09, about 40 security advisories in twelve months, and a CLA
  that lets the company relicense contributions as proprietary.
- Bad, because open bugs: silent corruption (#9820), memory never released on a single drive
  (#9145).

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
- versitygw: https://github.com/versity/versitygw - issues #2542, #2200
- Silo: https://github.com/pgsty/minio - issues #355, #389
- RustFS: https://github.com/rustfs/rustfs
- TrueNAS Cloud Sync: https://www.truenas.com/docs/
