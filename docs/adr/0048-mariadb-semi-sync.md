---
status: accepted
date: 2026-09-28
decision-makers: [D3strukt0r]
---

# High availability for the shared MariaDB: primary and replica, semi-synchronous, through mariadb-operator

## Context and Problem Statement

The shared MariaDB ([0016](0016-central-shared-databases.md)) holds the WordPress sites, Matomo
and other apps. It needs to survive the loss of a node without losing acknowledged writes, on
the fewest volumes possible ([0017](0017-hetzner-volumes-retain.md)), and run without an admin
watching ([0008](0008-as-little-manual-care-as-possible.md)).

How is the shared MariaDB made highly available, and how durable is a commit?

The topology was decided on 2026-09-28 (two instances on two volumes); the durability was
confirmed on 2026-11-24, when a faster commit setting was offered and declined.

## Decision Drivers

- A failover must not lose a commit the client was told succeeded - "I need to ensure that one
  other instance has the same data" (2026-11-24).
- As few volumes as possible: each costs money and counts against the node's limit.
- Failover without the admin.

## Considered Options

- Primary and one replica, semi-synchronous (`AfterSync`), run by the community mariadb-operator
- Galera (MariaDB Galera or Percona XtraDB Cluster)
- Asynchronous replication
- Semi-sync with `innodb_flush_log_at_trx_commit=2` for faster commits
- Percona Operator for MySQL or Oracle's MySQL Operator (researched 2026-11-30 for this record)

## Decision Outcome

Chosen option: "primary and one replica, semi-synchronous, run by mariadb-operator", because two
instances on two volumes give a failover that loses nothing while the replica is up, which
Galera cannot do with two members.

- A commit returns only once the replica has it (`semiSyncWaitPoint: AfterSync`), and every
  commit's binary log event is on disk before it returns (`syncBinlog: 1`).
- The operator picks the new primary through the Kubernetes API; apps connect to a Service that
  follows the primary.
- The commit durability stays as it is (2026-11-24): measured, a semi-sync wait costs about
  1.5 ms; the slow writes seen in WordPress were many autocommitted statements, not slow
  commits.

### Consequences

- Good, because a failover loses no acknowledged transaction while the replica is up.
- Good, because two volumes, not three.
- Bad, because the operator's failover can hang on a hard node loss until the node returns
  (mariadb-operator#1628); the instance's settings, an alert and a runbook mitigate it.
- Bad, because semi-sync exposes a MariaDB bug: a replica returning under a new IP hangs the
  primary for up to a minute (MDEV-41349, accepted; turning semi-sync off would avoid it at the
  price of losing commits).
- Bad, because a planned reboot must never evict the primary - a returning old primary is
  rebuilt from a backup (mariadb-operator#1948) - so the primary is switched off a node before
  its reboot ([0059](0059-night-maintenance-order.md)).
- Bad, because while the replica is down, the primary goes on alone and a crash then can lose
  the newest commits.

### Confirmation

`MariaDBNoReadyPrimary` (critical) fires when the primary Service stays without a ready endpoint
([`kubernetes/components/mariadb/rules.yaml`](../../kubernetes/components/mariadb/rules.yaml)). Failover tests with a hard power-off (2026-09-28) are written up in the README.

## Pros and Cons of the Options

### Galera

- Good, because every member accepts writes and none is a replica.
- Bad, because Galera decides by majority: with two members, the survivor of a crash stops
  accepting writes. It needs three volumes, or the data-less arbitrator `garbd`, which no
  maintained operator supports.

### Asynchronous replication

- Good, because the primary never waits for the replica, and the MDEV-41349 hang does not occur.
- Bad, because a failover can lose the last transactions - the replica must always hold every
  acknowledged commit.

### `innodb_flush_log_at_trx_commit=2`

Proposed on 2026-11-24, declined.

- Good, because commits get faster.
- Bad, because a crash can lose up to about a second of commits on the server that crashed.

### Percona Operator for MySQL, MySQL Operator (researched 2026-11-30 for this record)

- Good, because both offer group replication with automatic failover.
- Bad, because group replication, like Galera, needs three members for a majority, and both run
  MySQL rather than MariaDB, which the admin prefers ([0016](0016-central-shared-databases.md)).

## More Information

- [`kubernetes/components/mariadb-operator/README.md`](../../kubernetes/components/mariadb-operator/README.md) -
  why not Galera, the operator's weak spot, the operator running twice
  ([0053](0053-operators-run-twice.md)).
- [`kubernetes/components/mariadb/README.md`](../../kubernetes/components/mariadb/README.md) -
  failover settings, the semi-sync hang, backups and point-in-time recovery, runbooks.
- Related: [0018](0018-backups-versioned-crosswise.md) (with the nightly dumps), [0050](0050-database-tls-trust-manager.md),
  [0041](0041-priority-class-stateful-core.md).
- [mariadb-operator](https://github.com/mariadb-operator/mariadb-operator),
  [#1628](https://github.com/mariadb-operator/mariadb-operator/issues/1628),
  [#1948](https://github.com/mariadb-operator/mariadb-operator/issues/1948),
  [MDEV-41349](https://jira.mariadb.org/browse/MDEV-41349)
- [MariaDB semisynchronous replication](https://mariadb.com/docs/server/ha-and-performance/standard-replication/semisynchronous-replication)
- [Galera quorum](https://mariadb.com/docs/galera-cluster/high-availability/understanding-quorum-monitoring-and-recovery),
  [Galera Arbitrator](https://mariadb.com/docs/galera-cluster/galera-management/configuration/galera-arbitrator-daemon-garbd)
- [Percona Operator for MySQL](https://docs.percona.com/percona-operator-for-mysql/ps/),
  [MySQL Operator for Kubernetes](https://dev.mysql.com/doc/mysql-operator/en/)
