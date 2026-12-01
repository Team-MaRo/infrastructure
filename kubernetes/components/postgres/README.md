# PostgreSQL

## Purpose

The shared PostgreSQL for every app that only supports it (`kubernetes/clusters/prod/postgres.yaml`,
manifests in this directory, namespace `postgres`): `Cluster` `postgres`, a primary and a replica
on a volume each, one per node (`instances` and `storage` in [`cluster.yaml`](cluster.yaml)), run
by CloudNativePG ([`../cloudnative-pg/README.md`](../cloudnative-pg/README.md)). Apps connect to
the Service **`postgres-rw`** (`postgres-rw.postgres.svc:5432`), which follows the primary
(`postgres-ro` reads from the replica). It is backed up every night and its WAL is archived
continuously (a new file at least every 5 minutes, CloudNativePG's default), so it can be restored
to any moment the backups still cover ([`backups.yaml`](backups.yaml)). How the cluster's
manifests fit together is in [`kubernetes/README.md`](../../README.md).

## Design

- **Settings that differ from the operator's defaults:**
  - the image pinned to one dated build (`18.7-<build>-minimal-trixie`), since the plain tag moves
    with every rebuild and the two instances could end up on different images;
  - `podAntiAffinityType: required` (the default only prefers separate nodes);
  - `primaryUpdateMethod: switchover` (the default restarts the primary in place);
  - `priorityClassName: stateful-core`, so its pods are evicted last when a node runs short of
    memory ([`../priority-classes/README.md`](../priority-classes/README.md)). CloudNativePG
    rolls its pods only for some changes (the image, PostgreSQL parameters that need a restart,
    resources, volume size); others, such as this one, reach the pods only through a rolling
    restart - replica first, then a switchover:
    `kubectl cnpg restart postgres -n postgres --context d3strukt0r-prod-admin`;
  - synchronous replication with `dataDurability: preferred` - a commit waits for the replica
    while it is up, and the primary goes on alone while it is not, like MariaDB's semi-sync;
  - memory by the cluster's rule
    ([`../kyverno/README.md`](../kyverno/README.md#default-resources)), the measurement next to
    it in [`cluster.yaml`](cluster.yaml) - the limit kept at its former value until Prometheus
    holds its full history, since a kill means a failover - and a small `shared_buffers`, raised
    with real data.
  - `log_min_duration_statement` 2 s and `log_lock_waits` on: slow statements and lock waits
    over 1 s land in Loki (`{namespace="postgres"} |~ "duration:|still waiting for"`).
  WAL stays on the data volume - a WAL volume per instance would make four.
- **The `app` database and its owner `app` stay, although no app uses them.** The initdb
  bootstrap creates them as CloudNativePG's default, and the operator keeps depending on them:
  the metrics exporter runs its monitoring queries in that database (it falls back to
  `postgres` only when no application database is configured), and on every reconciliation the
  primary sets the role's password from the Secret `postgres-app`, which the operator recreates
  when it is deleted. Without the role that `ALTER ROLE` fails and aborts the instance's whole
  reconciliation; without the database the PostgreSQL metrics go missing. Checked in
  CloudNativePG's `instance_controller.go` and `cluster_create.go` (2026-10-04); the database is
  empty (7.6 MB, no tables).
- **Apps get their users and databases declaratively**, as `DatabaseRole` (the docs' recommended
  way, over the Cluster's inline `managed.roles`) and `Database` objects in `postgres`. The role's
  password comes from a `kubernetes.io/basic-auth` Secret there, built by an ExternalSecret from
  OpenBao `secret/postgres-apps/<app>`; the app's own namespace gets the same value by a second
  ExternalSecret. No app reads CloudNativePG's generated Secrets. These objects sit in the app's own
  component (`components/<app>/database.yaml`, with `namespace: postgres`)
  ([0052](../../../docs/adr/0052-app-objects-in-app-component.md)). Steps in "Adding an app" under
  "Runbooks".
- **Backups** (`backups.yaml`), to `d3strukt0r-prod-postgres-backups`:
  - `ObjectStore` `postgres-backups`: WAL and base backups gzipped, kept for its `retentionPolicy`.
    Its `instanceSidecarConfiguration` sets `AWS_REQUEST_CHECKSUM_CALCULATION` and
    `AWS_RESPONSE_CHECKSUM_VALIDATION` to `when_required` (boto3's checksum headers, which
    S3-compatible stores reject - the plugin docs' workaround) and memory for the sidecar, whose
    uploads need more than the LimitRange's default limit. No region is set: Hetzner accepts
    requests signed for boto3's default (tested 2026-09-29).
  - `ScheduledBackup` `postgres-daily` every night (`schedule` in `backups.yaml`), from the
    replica (the cluster's default target), and once right away when created.
  - **A `.sql.gz` of every database every night** (since 2026-11-18, `database-dumps.yaml`): the
    CronJob `database-dumps` dumps each database (but `postgres`, the templates and the unused
    `app`) with `pg_dump` from a replica (`postgres-ro`), verified TLS, and uploads
    `logical/<database>.<UTC time>.sql.gz` with its SHA-1 next to it (`.sql.gz.sha1`, `sha1sum`
    format, of the compressed file); old files are deleted there (the age in `database-dumps.yaml`;
    the bucket has no expiry of its own). Plain SQL, content only - no `CREATE DATABASE` or
    `\connect`, `--no-owner --no-privileges` -, so a dump imports into whatever database it is
    pointed at ("Dumping and importing one database";
    [0018](../../../docs/adr/0018-backups-versioned-crosswise.md)). Its role `dumps` only reads
    (`pg_read_all_data`) and logs in by a client certificate CloudNativePG issues and renews
    (`clientCertificate`, Secret `dumps-client-cert`): no password anywhere; `pg_hba` in
    `cluster.yaml` admits it by certificate only. `DatabaseDumpsMissing` fires when no run has
    succeeded lately.
- **Alerts** (`rules.yaml`, with their durations and thresholds, from the instances' metrics
  through `pod-monitor.yaml` - the Cluster's `enablePodMonitor` is deprecated):
  `PostgresNoReadyPrimary` (critical),
  `PostgresReplicaMissing`, `PostgresReplicaLagging`, `PostgresWALArchivingFailing` (a failure
  newer than the last success - a quiet database archives nothing for hours without that being a
  problem), `PostgresBackupFailed` (last backup failed, or none for too long),
  `PostgresQueriesWaiting` (connections waiting on locks) and `PostgresLongTransaction` (a
  transaction open too long).
- **`ServerSideDiff=true` on the Application** from the start, the MariaDB lesson.
- **A `DatabaseRole`'s password Secret must carry `cnpg.io/reload: "true"`.** CloudNativePG
  applies a role only when its spec or its Secret changes; the first attempt raced the operator
  adding the Secret to the instances' Role and was refused, and nothing retried it until the
  Secret changed. The label also makes password changes apply at once. The per-app
  ExternalSecret sets it through its template ("Adding an app" under "Runbooks").

### The role `admin`

A superuser for people, to work in pgAdmin or `psql` - the counterpart of MariaDB's `root`
(`admin-role.yaml`). CloudNativePG's own superuser `postgres` keeps superuser access off (the
operator's default): it has no password from outside, and the operator's own connections stay
apart from a person's in `pg_stat_activity` and in error messages. The password is in 1Password
[`PostgreSQL | Prod | admin`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=4apn53q53ypoi2ruryq6voicz4&h=my.1password.com) (a Login with pgAdmin's URL) and OpenBao
`secret/postgres-admin`; how it was created is "Before the first sync" in
[`../pgadmin/README.md`](../pgadmin/README.md#before-the-first-sync). To take it away, set
`login: false` on the `DatabaseRole`, or `ensure: absent` to drop the role - deleting the object
alone keeps the role, since CloudNativePG retains it. Nothing else uses it.

## Runtime

### Failover tests (2026-09-29)

With a pod writing a row every second through `postgres-rw`:

| Test | Writes paused | Result |
|---|---|---|
| Planned switchover (`kubectl cnpg promote`) | ~10 s | no row lost |
| Primary pod deleted | ~8 s | no row lost, pod rejoined as replica |
| Primary's node powered off, with the active operator on it | ~96 s | no acknowledged row lost; 65 s until the node was NotReady, then 29 s for the failover |

Deleting the primary pod does not fail over at once: CloudNativePG first shuts it down "smart",
waiting up to `smartShutdownTimeout` (180 s, the default) for clients to disconnect, and clients
with a connection pool never do - on 2026-11-16 the failover came about 3.5 minutes after the
`kubectl delete`, while the primary kept serving. The table's pause is the one at the end.

The identity column jumps by up to 32 after each switch: PostgreSQL logs sequence values in batches
of 32, and a new primary continues after the logged batch - not lost rows. While the replica is
gone, `synchronous_standby_names` is empty (`dataDurability: preferred`). The restore drill
("Restore to a point in time" under "Runbooks") matched row count, highest id and checksum exactly
and took 90 seconds.

## Decisions

- [0016](../../../docs/adr/0016-central-shared-databases.md) Backing services on a small cluster:
  shared, tenant-capable instances instead of one per app
- [0017](../../../docs/adr/0017-hetzner-volumes-retain.md) Where persistent data lives: retained
  Hetzner Volumes instead of node disks or replicated storage
- [0018](../../../docs/adr/0018-backups-versioned-crosswise.md) Backups against losing the provider:
  versioned, always deletable, crosswise between Hetzner and home
- [0041](../../../docs/adr/0041-priority-class-stateful-core.md) Protecting shared data services
  under memory pressure: a priority class without preemption
- [0049](../../../docs/adr/0049-postgres-cloudnative-pg.md) Running the shared PostgreSQL:
  CloudNativePG with the Barman Cloud plugin
- [0050](../../../docs/adr/0050-database-tls-trust-manager.md) Verifying shared services'
  certificates: full verification, CAs distributed by trust-manager
- [0052](../../../docs/adr/0052-app-objects-in-app-component.md) Where an app's objects in shared
  services live: in the app's own component

## Runbooks

### Before the first sync

The S3 key goes into OpenBao (`secret/postgres-backups-s3`) - see
[`tofu/objectstorage/README.md`](../../../tofu/objectstorage/README.md).

```shell
kubectl --context d3strukt0r-prod-admin -n postgres get cluster,pods,backups,scheduledbackups
```

The `cnpg` kubectl plugin (`brew install kubectl-cnpg`) adds `kubectl cnpg status postgres -n
postgres`, which shows the primary, replication and the archiving state in one view.

### Adding an app

1. A generated password in 1Password (`PostgreSQL | Prod | <app>`), then into OpenBao as
   `secret/postgres-apps/<app>` with a `password` field (JSON on stdin, as for MariaDB).
2. In the app's own component, `components/<app>/database.yaml` (`zitadel/` is the model),
   every object with `namespace: postgres` - CloudNativePG wants a role, its password Secret
   and a database in the Cluster's namespace:
   - an ExternalSecret building Secret `<app>-db` of type `kubernetes.io/basic-auth`
     (`username: <app>` as a literal, `password` from OpenBao) **with the label
     `cnpg.io/reload: "true"`** (through `target.template.metadata.labels`) - without it the
     role may never be created, see "Design" above;
   - a `DatabaseRole` (`cluster: postgres`, `name: <app>`, `login: true`,
     `passwordSecret: <app>-db`) and a `Database` (`cluster: postgres`, `name: <app>`,
     `owner: <app>`).

   Check both with
   `kubectl -n postgres get databaseroles.postgresql.cnpg.io,databases.postgresql.cnpg.io`
   (`APPLIED` true; `status.message` says why not).
3. In the app's own component: an ExternalSecret reading the same `secret/postgres-apps/<app>`,
   host `postgres-rw.postgres.svc`, and `sslmode=verify-full` against CloudNativePG's CA. The CA
   comes from trust-manager: the label `trust.d3strukt0r.dev/postgres-ca: "true"` on the app's
   `namespace.yaml` puts it there as ConfigMap `postgres-ca` (key `ca.crt`), which the app mounts
   as a directory ([`../trust-manager/README.md`](../trust-manager/README.md)).

### Upgrading PostgreSQL

A minor release is the next dated build of the same line in `imageName` (`cluster.yaml`); the
newest is the one whose digest matches the plain `18.X-minimal-trixie` tag. The push rolls the
replica, switches over and rolls the old primary - a write pause of about 10 seconds.

**Read the release's "Migration to Version 18.X" section first**: some releases ask for a REINDEX
of index types they fixed. Which of them exist here, per database (on the primary):

```sql
SELECT a.amname, i.indexrelid::regclass
FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid JOIN pg_am a ON a.oid = c.relam
WHERE a.amname IN ('gin', 'gist', 'brin', 'hash');
```

Rebuild the named ones with `REINDEX INDEX CONCURRENTLY <index>` (no write lock, one statement at a
time). 18.7 (2026-11-16) needed it for the GIN indexes - the three in `zitadel`
(`eventstore.unique_constraints_owners_gin`, `queue.river_job_args_index`,
`queue.river_job_metadata_index`), whose job queue deletes rows constantly, the pattern of its
GIN VACUUM bug. Its advice about incremental backups does not apply: the Barman Cloud plugin
takes full base backups and WAL.

### Dumping and importing one database

**The nightly dump** of a database, from the bucket (read-only with the admin profile):

```sh
aws --profile d3strukt0r-hetzner --endpoint-url https://nbg1.your-objectstorage.com s3 ls s3://d3strukt0r-prod-postgres-backups/logical/ | grep <database>
aws --profile d3strukt0r-hetzner --endpoint-url https://nbg1.your-objectstorage.com s3 cp s3://d3strukt0r-prod-postgres-backups/logical/<database>.<UTC time>.sql.gz .
aws --profile d3strukt0r-hetzner --endpoint-url https://nbg1.your-objectstorage.com s3 cp s3://d3strukt0r-prod-postgres-backups/logical/<database>.<UTC time>.sql.gz.sha1 .
shasum -a 1 -c <database>.<UTC time>.sql.gz.sha1   # "OK", or the file is damaged - take another night's
```

Dumps from before 2026-11-23 have no `.sha1`.

A dump holds only the database's content, without owners or grants, so it goes into whichever
database the import names: the original or a copy.

**Importing a `.sql.gz`** - into the primary, as the role `admin` (password in 1Password
[`PostgreSQL | Prod | admin`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=4apn53q53ypoi2ruryq6voicz4&h=my.1password.com)),
through a port-forward. The database must exist (its app's `Database` object) and should be
empty - a dump creates its tables, it does not drop existing ones -, so for a restore over a
live database drop and recreate its schema first, after a fresh dump:

```sh
kubectl --context d3strukt0r-prod-admin -n postgres port-forward svc/postgres-rw 15432:5432
gunzip -c <file>.sql.gz | psql "host=localhost port=15432 user=admin dbname=<database> sslmode=require" --set ON_ERROR_STOP=1
```

Afterwards the objects belong to `admin`; give them to the app's role:
`psql ... --command 'REASSIGN OWNED BY admin TO <role>'` in that database. pgAdmin imports a dump
too (Query Tool, or Restore).

**A dump run by hand**, e.g. before a risky change (it uploads like the nightly one):

```sh
kubectl --context d3strukt0r-prod-admin -n postgres create job --from=cronjob/database-dumps database-dumps-manual
```

Delete the Job once it is done (`kubectl --context d3strukt0r-prod-admin -n postgres delete job
database-dumps-manual`); a dump that fails shows why in its containers' logs (`dump`, `upload`).

### Failover hangs

`PostgresNoReadyPrimary` means apps cannot write. A failover normally finishes on its own: 8-11
seconds for a pod, about a minute and a half for a dead node (tested 2026-09-29).

1. Look: `kubectl cnpg status postgres -n postgres` and the operator's log
   (`kubectl -n cnpg-system logs deploy/cloudnative-pg`) - which instance was primary, on which
   node, is that node `NotReady`?
2. If the old primary's node stays gone, its pod stays `Terminating` and its volume attached, so
   that instance cannot be recreated elsewhere. The failover itself does not need it; to get
   the second instance back, declare the node gone
   (`kubectl taint nodes <node> node.kubernetes.io/out-of-service=nodeshutdown:NoExecute`, as for
   MariaDB) and remove the taint once the node is back or replaced.
3. A primary can be chosen by hand: `kubectl cnpg promote postgres <instance> -n postgres`.

### Restore to a point in time

A restore creates a **new** cluster from the backups; the running one is not touched.

1. Apply a second `Cluster` in `postgres` with its own name, the same image and storage, one
   instance, and no `plugins` (so it never archives into the production path):
   ```yaml
   bootstrap:
     recovery:
       source: origin
       recoveryTarget:
         targetTime: "2026-10-01 16:00:00+00"   # UTC; omitted = as late as the archive goes
   externalClusters:
     - name: origin
       plugin:
         name: barman-cloud.cloudnative-pg.io
         parameters:
           barmanObjectName: postgres-backups
           serverName: postgres
   ```
2. Wait for `kubectl -n postgres get cluster <name>` to report "Cluster in healthy state", then
   check the data (`kubectl -n postgres exec <name>-1 -c postgres -- psql -d <db> ...`).
3. Copy what is needed back (`pg_dump` from the restored instance), or point the app at it.
   Then delete the Cluster, its PVC, the PV and the Hetzner volume by hand (Retain).

### Disaster - restore as production

**Untested** (it would mean deleting the production database). Only when the running cluster
is beyond repair - both volumes lost or corrupt; for anything less, restore next to it as above.
Apps cannot write until it is done.

The restored cluster must be called `postgres` again, so `postgres-rw` and the Application
still fit, and it must archive into a new path: a cluster that finds WAL of its own name in the
archive refuses to archive ("Expected empty archive"), which is the check protecting the old
history. Argo CD recreates whatever git describes the moment the Cluster is deleted, so the
restore goes through git:

1. In `components/postgres/cluster.yaml`, in one commit: `bootstrap.recovery` and
   `externalClusters` as in the section above (`serverName: postgres` - the old path, read
   only), and the archiving plugin's parameters get `serverName: postgres-<date>` - the new
   path. Push. Argo CD may fail to apply the change to the broken cluster; that is expected.
2. Delete the Cluster `postgres` and its PVCs (`postgres-1`, `postgres-2`) plus their PVs and
   Hetzner volumes. Argo CD recreates it from git, and it recovers from the backups.
3. Check the data, then take a base backup at once:
   `kubectl cnpg backup postgres -n postgres --method plugin --plugin-name barman-cloud.cloudnative-pg.io`.
4. The old path (`postgres/` in the bucket) is no longer pruned by anyone - it has no cluster
   archiving to it. Keep it as long as its restore points may matter, then delete it by hand.
   The `bootstrap` and `externalClusters` are only read at creation; leave them or remove them
   in a later commit.
