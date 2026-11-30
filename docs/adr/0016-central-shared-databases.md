---
status: accepted
date: 2026-09-25
decision-makers: [D3strukt0r]
---

# Backing services on a small cluster: shared, tenant-capable instances instead of one per app

## Context and Problem Statement

Almost every app needs a database, and many need a cache, a broker or other backing services. The
cluster is small, and every persistent service needs a Hetzner Volume
([0017](0017-hetzner-volumes-retain.md)), its backups, its alerts and its upgrades.

Does each app bring its own database (and other backing services), or do apps share one?

## Decision Drivers

- A database - or anything - per tool needs more resources in the end.
- Volumes are limited: Hetzner documents a maximum per server and a minimum size
  ([Hetzner Volumes](https://docs.hetzner.com/cloud/volumes/overview),
  [`kubernetes/components/hcloud-csi/README.md`](../../kubernetes/components/hcloud-csi/README.md));
  their number creeps up.
- Tools demand, or are optimised for, different database engines.

## Considered Options

- Central services that are tenant-capable, with separate authentication and data per app
- A database (and backing service) per app
- One engine only

## Decision Outcome

Chosen option: "central, tenant-capable services", because a service per app costs more
resources and more volumes in the end. A central service is used only where it can separate its
tenants: each app gets its own database, its own user and its own credentials, and cannot reach
another app's data.

- **Both engines**, because tools demand or are optimised for different ones: one shared
  PostgreSQL (CloudNativePG, decided 2026-09-25) and one shared MariaDB (mariadb-operator,
  2026-09-28). MySQL may follow if a tool needs it.
- **MariaDB where the tool allows a choice**: the admin knows MySQL best, and MariaDB is its more
  open variant.
- **The principle reaches beyond databases**: the broker
  ([0019](0019-rabbitmq-shared-broker.md)) and Valkey ([0020](0020-valkey-cache-and-state.md))
  are shared the same way. A tool that cannot separate its tenants gets one instance per app
  instead - the reason real-time messaging runs per app ([0021](0021-centrifugo-per-app.md)).
- An app's database objects (database, user, grant) live in the app's own component
  ([0052](0052-app-objects-in-app-component.md)).

### Consequences

- Good, because two database clusters, two backup setups and two sets of alerts serve every app.
- Good, because the replica, failover and point-in-time recovery each engine has are there for
  every app, also the smallest.
- Bad, because one database's outage or upgrade touches every app on that engine.
- Bad, because one app's heavy queries can slow the others; resource limits apply per instance,
  not per database.
- Bad, because a restore to a point in time restores the whole cluster; restoring one app's
  database means restoring beside it and copying that database over.

## Pros and Cons of the Options

### Central services, a tenant per app

- Good, because fewer pods, volumes and operators to run.
- Bad, because it goes against CloudNativePG's own recommendation: its maintainers design for one
  database per cluster - resource limits and point-in-time recovery work per instance
  (researched 2026-11-30 for this record).

### A database per app

- Good, because full isolation: an outage, an upgrade or a restore touches one app.
- Bad, because more resources, a volume each, and another set of backups and alerts per app.

### One engine only

- Good, because one operator and one runbook.
- Bad, because tools demand or are optimised for a specific engine.

## More Information

- [`kubernetes/components/postgres/README.md`](../../kubernetes/components/postgres/README.md),
  [`kubernetes/components/mariadb/README.md`](../../kubernetes/components/mariadb/README.md) -
  adding an app, failover, restore.
- Engine-specific records: [0048](0048-mariadb-semi-sync.md), [0049](0049-postgres-cloudnative-pg.md),
  [0050](0050-database-tls-trust-manager.md).
- [CloudNativePG discussion #497](https://github.com/cloudnative-pg/cloudnative-pg/discussions/497) -
  why the operator favours one database per cluster.
- [CloudNativePG](https://cloudnative-pg.io/), [mariadb-operator](https://github.com/mariadb-operator/mariadb-operator)
