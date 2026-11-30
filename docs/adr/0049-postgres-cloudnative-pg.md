---
status: accepted
date: 2026-09-29
decision-makers: [D3strukt0r]
---

# Running the shared PostgreSQL: CloudNativePG with the Barman Cloud plugin

## Context and Problem Statement

Some apps support only PostgreSQL - Zitadel was the first. The cluster needs a shared PostgreSQL
next to the shared MariaDB ([0016](0016-central-shared-databases.md)), with failover, backups
and point-in-time recovery, on as few volumes as possible.

Which operator runs it, how is it backed up, and how durable is a commit?

## Decision Drivers

- The same guarantees as MariaDB: a failover loses no acknowledged commit while the replica is
  up ([0048](0048-mariadb-semi-sync.md)).
- Two volumes, like MariaDB ([0017](0017-hetzner-volumes-retain.md)).
- Backups and WAL in Object Storage ([0047](0047-object-storage-buckets.md)), restorable to any
  moment within the retention
  ([`postgres/backups.yaml`](../../kubernetes/components/postgres/backups.yaml)).
- Failover without the admin ([0008](0008-as-little-manual-care-as-possible.md)).

## Considered Options

- CloudNativePG with the Barman Cloud plugin
- CloudNativePG with its in-tree Barman support (`barmanObjectStore`)
- Zalando's postgres-operator, Crunchy PGO
- StackGres (researched 2026-11-30 for this record)

## Decision Outcome

Chosen option: "CloudNativePG with the Barman Cloud plugin". CloudNativePG over other
operators, because it is the most active, a CNCF project and has no external dependencies, while
Zalando's and Crunchy's operators need more parts (the admin, 2026-11-30). The plugin rather than
the in-tree support, because the in-tree support is deprecated and being removed.

- A primary and one replica on two volumes, one per node.
- Synchronous replication with `dataDurability: preferred`: a commit waits for the replica while
  it is up, and the primary goes on alone while it is not - the counterpart of MariaDB's
  semi-sync.
- Base backups nightly and WAL continuously to `d3strukt0r-prod-postgres-backups`, kept as
  [`postgres/backups.yaml`](../../kubernetes/components/postgres/backups.yaml) sets.
- App roles and databases are declarative objects in the app's own component
  ([0052](0052-app-objects-in-app-component.md)).

### Consequences

- Good, because PostgreSQL needs none of MariaDB's workarounds: WAL is archived on a timer
  without a flush job, and timelines chain the old and new primary across a
  failover, so no backup after a switch. The failover tests (2026-09-29) restored through five
  timelines without a lost row.
- Good, because CloudNativePG handles failover, switchover for updates, certificates and
  backups from one `Cluster` object.
- Bad, because the operator keeps depending on its default `app` database and role, which stay
  although no app uses them.
- Bad, because a `DatabaseRole` is applied only when its spec or Secret changes; the Secret
  needs a reload label, or a first attempt that lost a race is never retried.
- Bad, because while the replica is gone a crash of the primary can lose the newest commits, as
  with MariaDB.

### Confirmation

Alerts in the component's `rules.yaml`: no ready primary, replica missing or lagging, WAL
archiving failing, backup failed or missing
([`kubernetes/components/postgres/README.md`](../../kubernetes/components/postgres/README.md)).

## Pros and Cons of the Options

### CloudNativePG with the Barman Cloud plugin

- Good, because Apache-2.0, a CNCF project, actively released, and it needs no external
  failover manager (no Patroni, no etcd of its own).
- Good, because the plugin is the supported way forward for object-store backups.
- Bad, because the plugin is one more Deployment with its own certificate. It runs as one
  replica: until plugin 0.16 a second could not become ready; from 0.16 on more are possible, not
  used.

### In-tree Barman support

- Good, because no plugin to run.
- Bad, because deprecated since CloudNativePG 1.26 and removed in 1.32.0 (the plugin's official
  migration guide).

### Zalando postgres-operator, Crunchy PGO

- Good, because mature operators, both built on Patroni.
- Bad, because they need more parts (the admin, 2026-11-30): per research for this record
  (2026-11-30), a distributed configuration store (Kubernetes objects or etcd) and a sidecar per
  pod.

### StackGres (researched 2026-11-30 for this record)

- Good, because it bundles pooling and monitoring.
- Bad, because it brings more components than a small cluster needs.

## More Information

- [`kubernetes/components/cloudnative-pg/README.md`](../../kubernetes/components/cloudnative-pg/README.md) -
  the operator, the plugin, why no MariaDB workarounds, the operator running twice
  ([0053](0053-operators-run-twice.md)).
- [`kubernetes/components/postgres/README.md`](../../kubernetes/components/postgres/README.md) -
  settings, backups, failover tests, upgrades, adding an app.
- Related: [0018](0018-backups-versioned-crosswise.md) (with the nightly dumps), [0050](0050-database-tls-trust-manager.md).
- [CloudNativePG](https://cloudnative-pg.io/documentation/current/),
  [replication](https://cloudnative-pg.io/documentation/current/replication/)
- [Barman Cloud plugin](https://cloudnative-pg.io/plugin-barman-cloud/),
  [migration from in-tree support](https://cloudnative-pg.io/plugin-barman-cloud/docs/migration/)
- [Zalando postgres-operator](https://github.com/zalando/postgres-operator),
  [Crunchy PGO](https://github.com/CrunchyData/postgres-operator),
  [StackGres](https://stackgres.io/)
