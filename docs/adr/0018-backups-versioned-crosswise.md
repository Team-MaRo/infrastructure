---
status: accepted
date: 2026-11-24
decision-makers: [D3strukt0r]
---

# Backups against losing the provider: versioned, always deletable, crosswise between Hetzner and home

## Context and Problem Statement

On 2026-11-30 every backup sits at Hetzner, in the same provider and region as the cluster: the
database backups and their point-in-time archives, OpenBao and etcd snapshots, the nightly SQL
dumps, and the apps' versioned buckets, all in Object Storage. That protects against deletion and
app bugs, not against losing the Hetzner account or the provider. A home lab is planned
([0006](0006-home-lab-on-proxmox.md)), which needs backups of its own.

The databases' physical backups restore only the whole server
([0016](0016-central-shared-databases.md)), and can only be read by the same engine and operator.

What do backups protect against, how far do they go, in what forms, and where does the off-site
copy live?

## Decision Drivers

- Roll back accidental deletions and app bugs, wherever that makes sense.
- No compliance requirements - "we are no bank".
- Someone must always be able to delete: nothing here needs compliance, and locked retention
  would let storage costs grow with no way back.
- An off-site copy, so no single provider holds everything.
- One app's database restorable on its own, from a file any client can read, with nothing to
  configure per app ([0008](0008-as-little-manual-care-as-possible.md)). The admin added dumps
  "so i can use it more easily" (the admin, 2026-11-30).

## Considered Options

- Versioning and backups at Hetzner, off-site copies crosswise: Hetzner's backups go home, the
  home lab's backups go to Hetzner; never locked against the admin; a nightly SQL dump of every
  database beside the physical backups
- An off-site copy at a second cloud provider (Backblaze B2, Scaleway), with object lock
- Object lock in compliance mode, retention nobody can shorten
- For the dumps: the operators' own logical backups, or physical backups only

## Decision Outcome

Chosen option: "versioned, always deletable, crosswise", decided 2026-11-24, with the nightly
dumps built on 2026-11-18.

- **Versioning wherever it makes sense**: app buckets are versioned, and only the admin key may
  purge their history ([0047](0047-object-storage-buckets.md)); the databases keep point-in-time recovery
  ([`postgres/backups.yaml`](../../kubernetes/components/postgres/backups.yaml),
  [`mariadb/backups.yaml`](../../kubernetes/components/mariadb/backups.yaml)); etcd and OpenBao
  snapshots are locked against their own writers in GOVERNANCE mode, which the admin key can
  bypass. No backup is in COMPLIANCE mode; the logs are, since 2027-01-01, as evidence after a
  break-in ([0095](0095-kubernetes-api-audit-log.md)).
- **A nightly SQL dump of every database**, content only, beside the physical backups, so one
  database imports anywhere; the physical backups stay the way back for the whole server. How the
  dumps are made is in the engines' READMEs
  ([`kubernetes/components/mariadb/README.md`](../../kubernetes/components/mariadb/README.md),
  [`kubernetes/components/postgres/README.md`,
  "Dumping and importing one
  database"](../../kubernetes/components/postgres/README.md#dumping-and-importing-one-database)).
- **No second provider**: the off-site copy is to be the home lab, crosswise with Hetzner - the
  next stage below, not built on 2026-11-30. Why the home lab rather than a second provider is not
  recorded beyond the crosswise idea; the research sweep of 2026-11-24 found that cost decides
  nothing (cents a month either way).

### Consequences

- Good, because an accidental deletion or a bad update rolls back from a version or a backup,
  without anyone being locked out of their own data.
- Good, because one database comes back with one import, also into another server or a local
  test, readable without the operator, its version or the engine's physical format.
- Good, because once the home lab runs, losing either site leaves a copy at the other.
- Bad, because until the home lab exists, every backup is at Hetzner.
- Bad, because an attacker holding the admin key could delete the backups too - the price of
  "always deletable".
- Bad, because a dump is a point in time once a night, and two jobs and a read-only user per
  engine have to keep working.

### Confirmation

`DatabaseDumpsMissing` fires when no dump run has succeeded for a day; a failed run raises
`CronJobNotSucceeding` earlier.

## Pros and Cons of the Options

### Versioned, always deletable, crosswise

- Good, because no extra provider or account.
- Bad, because the off-site half waits for the home lab.

### A second cloud provider with object lock

Proposed by a research sweep on 2026-11-24, declined the same day.

- Good, because available without waiting for the home lab, for cents a month.
- Bad, because another provider to depend on, and its object lock is what "always deletable"
  rules out.

### Compliance-mode object lock

- Good, because not even a stolen admin key can delete within the retention.
- Bad, because nobody can delete - "someone should always be able to delete" - and storage costs
  could grow with no way back.

### The operators' own logical backups

- Good, because no job of our own.
- Bad, because mariadb-operator's logical `Backup` always dumps with `--databases`, which writes
  `CREATE DATABASE` and `USE` into the file, so it imports only under the same name; CloudNativePG
  has no logical backup of its own.

### Physical backups only

- Good, because nothing more to run.
- Bad, because a single database is only reached through a full restore beside the live server.

## More Information

- Next stage (decided 2026-11-24, not built): the off-site copy, crosswise - the home lab pulls
  Hetzner's buckets (TrueNAS Cloud Sync) into ZFS snapshots that stay deletable, and sends its own
  backups to Hetzner ([0006](0006-home-lab-on-proxmox.md)). Open until then:
  encryption at home, the exact scope, the tool (rclone or kopia), the restore drill interval. Its
  storage: [0083](0083-home-lab-storage.md).
- Decided 2026-12-09 for that stage (admin):
  - **Scope: everything**, the buckets of Loki, Tempo, ClamAV and zot included, since the dev, QA
    and staging environments are to be publicly reachable too and need that data (about 26 GB of
    current objects in the sweep of 2026-11-24, growing).
  - **No encryption of our own**: the copy lands on our own hardware, in an encrypted ZFS dataset.
  - **`rclone copy`**, pulled from home into ZFS snapshots, not `sync`, so a deletion at Hetzner
    does not reach the copy; rather than kopia.
  - **Restore drill** by hand once a quarter, and an automatic `rclone check` every week.
- [`tofu/objectstorage/README.md`](../../tofu/objectstorage/README.md) - versioning, lifecycle
  rules, object lock, who may delete what.
- Related: [0047](0047-object-storage-buckets.md); etcd snapshots in
  [`kubernetes/clusters/prod/etcd-snapshots/README.md`,
  "Decisions"](../../kubernetes/clusters/prod/etcd-snapshots/README.md#decisions).
- [S3 Object Lock modes (GOVERNANCE, COMPLIANCE)](https://docs.aws.amazon.com/AmazonS3/latest/userguide/object-lock.html),
  [Hetzner Object Storage](https://docs.hetzner.com/storage/object-storage/overview),
  [rclone](https://rclone.org/), [TrueNAS documentation](https://www.truenas.com/docs/)
- [mariadb-dump](https://mariadb.com/docs/server/clients-and-utilities/backup-restore-and-import-clients/mariadb-dump),
  [pg_dump](https://www.postgresql.org/docs/current/app-pgdump.html),
  [mariadb-operator logical backups](https://github.com/mariadb-operator/mariadb-operator/blob/main/docs/logical_backup.md),
  [CloudNativePG backup](https://cloudnative-pg.io/documentation/current/backup/)
