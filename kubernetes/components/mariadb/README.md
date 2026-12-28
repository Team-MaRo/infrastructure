# MariaDB

## Purpose

The app database (`kubernetes/clusters/prod/mariadb.yaml`, manifests in this directory, namespace
`mariadb`): `MariaDB` `mariadb`, image pinned to the 12.3 long-term support line (supported until
2029-06; the 13.x rolling releases are skipped, the next long-term line is a deliberate upgrade),
a primary and a replica on a volume each, one per node and only on the servers, whose placement
group keeps them on separate hosts (`replicas`, `nodeSelector` and `storage` in
[`mariadb.yaml`](mariadb.yaml), [0094](../../../docs/adr/0094-redundant-pairs-on-servers.md)),
run by the
mariadb-operator ([`../mariadb-operator/README.md`](../mariadb-operator/README.md)). Apps connect to
the Service **`mariadb-primary`** (`mariadb-primary.mariadb.svc:3306`), which follows the primary
through a failover (`mariadb-secondary` reads from the replica). It is backed up every night and its
binary logs are archived every ten minutes ([`flush-binlogs.yaml`](flush-binlogs.yaml)), so it can
be restored to any moment the backups still cover ([`backups.yaml`](backups.yaml)).
Its pods carry the PriorityClass `stateful-core`, so they are evicted last when a node runs short of
memory ([`../priority-classes/README.md`](../priority-classes/README.md)). The server's and the
agent's memory follow the cluster's rule
([`../kyverno/README.md`](../kyverno/README.md#default-resources)), the measurement next to each
value in [`mariadb.yaml`](mariadb.yaml); the server's limit leaves room for the file cache of its
writes. The agent's memory follows the size of its binary log index, which a CronJob keeps short
("Backups and restore"). How the cluster's manifests fit together is in
[`kubernetes/README.md`](../../README.md).

## Design

### Failover

- **The mitigations for #1628** (the operator's known weak spot, see
  [`../mariadb-operator/README.md`](../mariadb-operator/README.md)):
  - `semiSyncWaitPoint: AfterSync` - a commit waits until the replica has it, so a failover
    loses nothing while the replica is up.
  - `semiSyncBootAsReplica` - a returning old primary boots read-only until configured.
  - `standaloneProbes` - the replication-aware liveness probe would restart exactly the
    replica a failover needs.
  - `readinessProbe.failureThreshold: 10` - with the default 3 the replica turns unready
    before the failover starts, leaving no candidate. The value comes from the issue thread;
    the failover tests measure what it needs here.
  - `MariaDBNoReadyPrimary` (critical) - no ready endpoint behind `mariadb-primary`,
    i.e. a failover that hangs; the runbook is "Failover hangs" below.
- **A planned reboot never evicts the primary.** An evicted primary fails over, but the operator
  cannot demote a primary that is not ready; when it returns it asks the new primary for its own
  last GTID, which the new primary's binary log does not hold (`log_slave_updates` is off in a
  single cluster) - error 1236, and the operator rebuilds it from a backup
  ([mariadb-operator#1948](https://github.com/mariadb-operator/mariadb-operator/issues/1948),
  open in 26.10.2, our fix in PR #2046). That happened twice in the night of 2026-11-03, when
  kured's reboot drain evicted the primary. A planned switchover is clean (the operator hands the
  old primary the new primary's position), so:
  - kured skips a node that runs the primary (`--blocking-pod-selector`, see
    [`../kured/README.md`](../kured/README.md)) and marks it as waiting for a reboot;
  - the CronJob `mariadb-primary-off-rebooting-node` (`primary-off-rebooting-node.yaml`, every
    5 minutes) sees the mark on the primary's node, checks kured's metric
    `kured_reboot_required` in Prometheus (a node rebooted outside kured keeps a stale mark, and
    the metric is 0 there) and switches the primary to the other pod
    (`spec.replication.primary.podIndex`); kured then reboots the node with only the replica on
    it. "Due for a reboot" is kured's metric; the primary's node also needs kured's mark (kured
    is in its window and blocked there). It switches only while the MariaDB and the other pod are
    Ready, no switch is under way and that pod is not terminating, on a node neither cordoned (kured cordons before it
    drains) nor due itself: when both are due, kured reboots the replica's node first (it is not
    blocked), the replica moves to another node, and the switch follows once it sits on one that
    is not due - so after a kernel update for every node, the primary's node usually reboots
    last, and on a tight night only the next one; until then kured waits (`NodeRebootPending`
    after a day). Its Role may only read the MariaDB and its two pods and patch
    the MariaDB; a ClusterRole lets it read nodes; Prometheus's NetworkPolicy admits its pods by
    label. Without an answer from Prometheus it goes by the mark alone and says so in its log: a
    needless switch is a clean one, a reboot blocked all night is not.
  - **A node drained by hand** gets the same treatment first: switch the primary away
    (`kubectl --context d3strukt0r-prod-admin -n mariadb patch mariadb mariadb --type=merge -p '{"spec":{"replication":{"primary":{"podIndex":<other>}}}}'`),
    wait until `kubectl get mariadb` shows the new primary, then drain.

### Pod Security

- **Restricted Pod Security** needs securityContexts on the pod (999, the image's mysql user -
  setting `podSecurityContext` replaces the operator's default, so it is repeated), the
  container, the agent, the init container and the exporter (UID 65534, the image only names
  its user). Once the init container's block is set at all, its `image` is required: the
  operator's own image, **bumped together with the operator**. The agent's `image` is set the
  same way: the operator writes its default only into an empty field, when the MariaDB is
  created, so an operator upgrade never reaches it (the agent ran 26.10.1 until 2026-12-02,
  under operator 26.10.2). Custom init or sidecar containers cannot pass restricted
  (mariadb-operator#1835) - none are used.

### Backups and restore

- **Backups** (`backups.yaml`), to `d3strukt0r-prod-mariadb-backups`:
  - `PhysicalBackup` `mariadb-daily` every night from the replica (schedule and retention in
    `backups.yaml`). Staged on
    the node's disk before the upload, so it sets an ephemeral-storage limit of its own.
  - **A `.sql.gz` of every database every night** (since 2026-11-18, `database-dumps.yaml`; the
    Postgres one works the same way, what differs is in
    [`../postgres/README.md`](../postgres/README.md#design)): the
    CronJob `database-dumps` dumps each database the server has (but its own) from
    the replica, verified TLS, as the read-only user `dumps`, and uploads
    `logical/<database>.<UTC time>.sql.gz` with its SHA-1 next to it (`.sql.gz.sha1`, `sha1sum`
    format, of the compressed file); old files are deleted there (the age in
    `database-dumps.yaml`). Content
    only - no `CREATE DATABASE` or `USE` -, so a dump imports into whatever database it is
    pointed at ("Dumping and importing one database"); the physical backups stay the way back for
    the whole server. Not the operator's logical `Backup`
    ([0018](../../../docs/adr/0018-backups-versioned-crosswise.md)). A new app's database is dumped
    from its first night on. `DatabaseDumpsMissing` fires when no run has succeeded lately (a
    failed one raises `CronJobNotSucceeding` earlier).
  - `PointInTimeRecovery` `pitr-2026-11-03` (the one `mariadb.yaml` names; a new dated one after
    every replica recovery, see below): the agent next to the primary archives **closed**
    binary logs every ten minutes (hardcoded, counted from the agent's start, not the clock). The operator
    rotates only by size, so at low traffic the active file would stay unarchived for weeks; the CronJob `mariadb-flush-binlogs` runs
    `FLUSH BINARY LOGS` on the primary every ten minutes, so a restore loses at most about
    twenty. A failed try is retried three times, after 10, 20 and 40 s (`backoffLimit: 3`),
    within three minutes (`activeDeadlineSeconds`, room for four tries of up to 10 s connecting
    each), for short DNS failures. On 2026-11-09, with one retry then, both tries of one run
    failed with "Unknown server host": the cluster's only CoreDNS pod was being moved and DNS
    was down for minutes - it runs twice since
    ([`coredns`](../coredns/README.md)). A single failed run is no alert, only a
    lasting failure (`CronJobNotSucceeding`). The bucket expires
    archived logs by its lifecycle rule
    ([`tofu/objectstorage/mariadb-backups.tf`](../../../tofu/objectstorage/mariadb-backups.tf));
    the server itself deletes its local copies by `binlog_expire_logs_seconds` in `mariadb.yaml`
    (default 0 = never, which would fill the volume).
  - The CronJob `prune-binlog-index` ([`prune-binlog-index.yaml`](prune-binlog-index.yaml), since
    2026-12-28) drops the entries of expired binary logs from the archive's `index.yaml` every
    night. The operator only ever adds to that file
    ([mariadb-operator#1689](https://github.com/mariadb-operator/mariadb-operator/issues/1689),
    closed unfixed), and the agent loads all of it every ten minutes, so its memory grew by about
    3 MiB a day across restarts
    ([#1710](https://github.com/mariadb-operator/mariadb-operator/issues/1710), closed unfixed) and
    would have reached any limit in the end; at the limit the kernel kills it before it has
    recorded what it archived. It compares the index with the files in the bucket and drops each
    server's entries up to the first log still there, so the bucket's lifecycle rule alone decides
    how far back the archive goes. A log missing after that stays listed: a restore then fails
    instead of skipping it. Tested with the operator's own code: the same restores before and
    after. It stops without writing when the file looks
    different than expected, and leaves the previous version in `binlog-index-before-prune/`
    (runbook "Undoing a prune of the binary log index" below). An entry the agent adds while the
    job writes is not lost: the agent adds every binary log the server still has. The job goes
    once the operator prunes the index itself.
  - `syncBinlog: 1`: every commit's binary log event goes to disk before the commit returns.
    With the server's default 0, the failover test's hard power-off (2026-09-28) lost the end of
    the binary log, and crash recovery rolled back a commit the client had already been told
    succeeded: the primary came back without that row while the replica kept it, so the two
    silently differed. The same power-off left the file with a zeroed tail; the archiver stops
    at such a file and every later one waits (runbook "Binary log archiving stuck" below).
  - `mariadb-replica-recovery`: a never-scheduled template the operator uses to rebuild a
    replica whose replication stays broken.
  - The CronJob `mariadb-backup-after-switchover` starts `mariadb-daily` on demand after every
    switch of the primary (see "Every switch of the primary" under "Risks"). Every 15 minutes it
    compares the `PrimarySwitched` condition's time with the backup's `lastScheduleTime`; its Role may only
    read that MariaDB and patch that PhysicalBackup. Image `docker.io/alpine/kubectl`, pinned
    like the others - kubectl alone has no shell for the comparison.
  - Alerts (the durations in `rules.yaml`): `MariaDBBinlogArchivingFailing` (`BinlogsArchived` not
    True, counted per MariaDB, so a kube-state-metrics rollout does not restart them),
    `MariaDBPointInTimeRecoveryBehind` (the archive the MariaDB names can only restore up to too
    long ago, or has no `LAST RECOVERABLE TIME` - also when the agent believes it archived; one
    series per object, so the overlapping pods of a kube-state-metrics rollout cannot stop it from
    evaluating), `MariaDBReplicaRecovered` (while a replica recovery runs and for a while after it,
    keyed on `ReplicaRecovered=False`, which only a recovery sets - the time of `True` also moves
    when the operator merely re-sets the condition; the cue for the runbooks "A replica recovery
    hangs" and "After a replica recovery") and `MariaDBBackupFailed` (`mariadb-daily`'s last run did
    not complete, or none has for too long - also a failed after-switchover backup, which the
    CronJob does not retry), from kube-state-metrics' custom resource metrics (see
    [`../kube-prometheus-stack/README.md`](../kube-prometheus-stack/README.md)). A failed Job's
    `Complete=False` makes the `status="True"` series vanish, so an age check alone would miss
    exactly a failure.
- **A restore always goes into a new MariaDB** (`bootstrapFrom.pointInTimeRecoveryRef` with a
  `targetRecoveryTime`), never in place. Its success condition is `BinlogsReplayed=True`.
  `targetRecoveryTime` cannot be changed afterwards: retrying with another time means deleting
  the restore MariaDB, its PVCs and PVs, and the Hetzner volumes they leave behind (`Retain`).
  `tls.caSecretKeyRef` must be set on every S3 reference - without it the restore panics in
  the operator yet reports Ready with only the base backup (mariadb-operator#1915). `s3-ca`
  holds the ISRG roots Hetzner's certificate chains to; they are public and live in git.
  Tested 2026-09-28: restored to the millisecond (runbook "Restore to a point in time" below).
- **`strictMode: true` stays**, although an operator bug makes it refuse a target inside the
  newest archived binary log: it fails loudly rather than restoring less than asked, and
  "as late as possible" still works by giving `LAST RECOVERABLE TIME` exactly (the end of
  the newest file is accepted). Without strict mode a restore that falls short reports
  success anyway.
- **PITR works only in this replication topology**, not with Galera or a standalone instance.

### Passwords and Argo CD

- **The root password is kept twice**: in Secret `mariadb` (from OpenBao) and in the
  operator's own `internal-mariadb`, which it compares against to rotate a changed password.
  An empty password synced first (a failed 1Password lookup, 2026-09-28) left
  `internal-mariadb` empty while MariaDB initialised with the real one, and the operator
  looped on "Access denied" until `internal-mariadb` was patched to match - the fix is under
  "Before the first sync" below. MariaDB itself refuses to initialise without a password, so no
  empty root was set.
- **`ServerSideDiff=true` on the Application**: the client-side diff kept the MariaDB
  OutOfSync after every successful sync, although a server-side apply changes nothing in it.

## Decisions

- [0016](../../../docs/adr/0016-central-shared-databases.md) Backing services on a small cluster:
  shared, tenant-capable instances instead of one per app
- [0018](../../../docs/adr/0018-backups-versioned-crosswise.md) Backups against losing the
  provider: versioned, always deletable, crosswise between Hetzner and home
- [0041](../../../docs/adr/0041-priority-class-stateful-core.md) Protecting shared data services
  under memory pressure: a priority class without preemption
- [0048](../../../docs/adr/0048-mariadb-semi-sync.md) High availability for the shared MariaDB:
  primary and replica, semi-synchronous, through mariadb-operator
- [0050](../../../docs/adr/0050-database-tls-trust-manager.md) Verifying shared services'
  certificates: full verification, CAs distributed by trust-manager
- [0052](../../../docs/adr/0052-app-objects-in-app-component.md) Where an app's objects in shared
  services live: in the app's own component

**The commit durability stays as it is** (user decision, 2026-11-24): no change to
`innodb_flush_log_at_trx_commit`, semi-sync stays, so another instance always holds the same
data; the measurement behind it is in [0048](../../../docs/adr/0048-mariadb-semi-sync.md).

## Risks

- **Known MariaDB bug, accepted: a replica returning under a new IP hangs the primary** (found
  and reproduced 2026-09-29). When the replica's node dies hard, its connection on the primary
  stays open - no FIN or RST ever arrives. When the replica comes back as a new pod (new IP), the
  primary ends that old connection, and `Ack_receiver::remove_slave()` waits for the semi-sync
  ack receiver thread to confirm - but that thread sits in `poll(..., -1)` on the replica
  sockets, and unlike `add_slave()`, `remove_slave()` does not wake it with `signal_listener()`
  (`sql/semisync_master_ack_receiver.cc`, unchanged on MariaDB's main branch). It wakes only when
  the kernel gives the dead connection up - with `tcp_retries2` 15, up to ~15 minutes.
  Meanwhile the new replica connection and every new login hang; the liveness probe restarts
  the primary after 30 s, sometimes followed by a failover and a replica rebuild. It heals
  itself within about a minute and loses nothing. A replica returning under its old IP does not
  hit it (its kernel resets the old connection).
  - Not fixed by `net_write_timeout` (tested at 15 s), and TCP keepalive does not apply (the
    primary's heartbeats keep the connection in retransmission, not idle).
  - `net.ipv4.tcp_retries2` would (a dead connection gone in ~12 s at 5), but it is not on
    Kubernetes' safe sysctl list: it needs `--allowed-unsafe-sysctls` on every kubelet and the
    `mariadb` namespace out of the restricted Pod Security Standard - too much for this.
  - Turning semi-sync off would avoid it; it stays
    ([0048](../../../docs/adr/0048-mariadb-semi-sync.md)).
  - Reproduction, for re-testing a MariaDB upgrade: on the replica's node,
    `iptables -t raw -I PREROUTING 1 -s <pod ip> -j DROP` and the same with `-d` (the `raw`
    table, since k3s's kube-router accepts established traffic before the filter chains), write
    once on the primary, wait a few minutes, force-delete the replica pod, and watch new logins
    on the primary; remove both rules afterwards. Reported upstream as
    [MDEV-41349](https://jira.mariadb.org/browse/MDEV-41349) (2026-09-29); once a fixed release
    is out, the bump is the fix - re-test with the reproduction.
- **Every switch of the primary leaves a hole in the archive that no later backup closes**: a
  failover, but also the planned switch of an update or a node drain. Reproduced 2026-11-19 in a
  local test cluster with prod's versions (mariadb-operator#2058, open):
  - **The old primary's binary logs since its last upload never reach the bucket** - only the
    primary archives, every ten minutes, never the active file, and nothing uploads the rest at
    the switch; the new primary does not log the transactions it replicated. Points in that
    window (up to about ten minutes before the switch, less with the flush CronJob) **cannot be
    restored at all** - the live database still has the data, only point-in-time recovery lacks
    it.
  - **Nothing after the switch restores from a backup taken before it**: the timeline follows
    the server the backup came from and stops at the hole. The after-switchover backup
    ("Backups and restore") makes points *after it* restorable, not the hole: a target in the hole still starts from
    the older backup. Worse, `LAST RECOVERABLE TIME` then moves past the hole, so it no longer
    shows it.
  - **After a switch back to the old primary, restores can be silently incomplete**: it uploads
    its missing files after all, but its file active at the first switch now jumps over every
    transaction the other server committed. A restore to a time between the two switches then
    reports success - `strictMode` included, `BinlogsReplayed=True` - with that server's
    transactions missing (in the test 632 rows instead of 859). So every target time gets
    checked against the switches and backups before the restore, and every restore against what
    it should contain afterwards (runbook "Restore to a point in time", steps 1 and 4).

  `LAST RECOVERABLE TIME` only moves once something writes after the after-switchover backup;
  the apps and the flush CronJob do every ten minutes, so `MariaDBPointInTimeRecoveryBehind`
  allows two hours.
- **A replica recovery restarts that server's binary log numbering** (its data directory is
  rebuilt from a backup), and the archive holds its old files under the same names in
  `server-<id>/`. Once that server is primary again, the agent finds each name already there,
  skips the upload and still logs "archived"; the index matches by name too, and
  `BinlogsArchived` stays True - nothing reaches the bucket, and `LAST RECOVERABLE TIME` stops at
  the switch (mariadb-operator#1815, open in 26.10.2, our fix in PR #2044). Happened 2026-10-18
  to 2026-10-22: recovery of `mariadb-1` on 2026-10-06, primary again after a reboot on
  2026-10-18. Again on 2026-11-02: `mariadb-1` rebuilt after a switchover during a resize, moved
  to `pitr-2026-11-02` while it was still the replica. And in the night of 2026-11-03 both
  servers, each rebuilt after kured's reboot drain had evicted it as primary; moved to
  `pitr-2026-11-03` once both were back. The way out is a fresh prefix after every replica
  recovery (runbook "After a replica recovery"); the old `PointInTimeRecovery` stays for restores
  up to the switch.

## Runbooks

### Before the first sync

Its passwords and S3 key go into OpenBao (port-forward and `BAO_TOKEN` as in
[OpenBao](../openbao/README.md)):

1. A 1Password item [`MariaDB | Prod | Root & replication`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=gsadufiuptw2el3nhww22ub22m&h=my.1password.com), a Login
   (username `root`, URL `https://phpmyadmin.d3strukt0r.dev/`) whose generated password is the
   root password, plus a second generated password field `repl-password`.
2. As JSON on stdin (generated passwords may start with `@`; an empty lookup must not be
   stored - see "Putting secret values in" in
   [`tofu/openbao/README.md`](../../../tofu/openbao/README.md#putting-secret-values-in)):

   ```shell
   jq -n --arg r "$(op item get 'MariaDB | Prod | Root & replication' --account my.1password.com --vault Private --fields password --reveal)" \
         --arg p "$(op item get 'MariaDB | Prod | Root & replication' --account my.1password.com --vault Private --fields repl-password --reveal)" \
     'if ($r|length)==0 or ($p|length)==0 then error("empty value - 1Password lookup failed") else {"root-password":$r,"repl-password":$p} end' \
   | BAO_ADDR=http://127.0.0.1:8200 BAO_TOKEN="$(op item get 'OpenBao | Prod | Recovery keys & root token' --account my.1password.com --vault Private --fields credential --reveal)" \
     bao kv put secret/mariadb -
   ```

   **If an empty or wrong root password reached the cluster first**, the operator keeps its
   own copy in Secret `internal-mariadb` and loops on "Access denied" trying to rotate it
   from there. Copy the real value over:
   `kubectl --context d3strukt0r-prod-admin -n mariadb patch secret internal-mariadb --type=json -p "[{\"op\":\"replace\",\"path\":\"/data/root-password\",\"value\":\"$(kubectl --context d3strukt0r-prod-admin -n mariadb get secret mariadb -o jsonpath='{.data.root-password}')\"}]"`
3. The S3 key (`secret/mariadb-backups-s3`) - see
   [`tofu/objectstorage/README.md`](../../../tofu/objectstorage/README.md).

Changing a password in OpenBao later does not change it in MariaDB.

```shell
kubectl --context d3strukt0r-prod-admin -n mariadb get mariadb,pods,physicalbackup,pitr
kubectl --context d3strukt0r-prod-admin -n mariadb get mariadb mariadb -o jsonpath='{.status.replication}' | jq
```

### Adding an app

1. A generated password in 1Password (`MariaDB | Prod | <app>`), then into OpenBao as
   `secret/mariadb-apps/<app>` with a `password` field (JSON on stdin, as for the root
   password).
2. In the app's own component, `components/<app>/database.yaml` (`phpmyadmin/` is the model),
   every object with `namespace: mariadb` and `mariaDbRef: {name: mariadb}` - mariadb-operator
   wants a user, its password Secret, a grant and a database in the MariaDB's namespace:
   - an ExternalSecret building Secret `<app>-db` with the `password` from OpenBao;
   - a `Database` `<app>` with `characterSet: utf8mb4` and `collate: utf8mb4_uca1400_ai_ci`
     (the server's default; the operator's own default is the old three-byte `utf8`), a `User`
     `<app>` (host `%`, `passwordSecretKeyRef` to `<app>-db`, `require.ssl: true`) and a
     `Grant` of what the app needs on `<app>.*`. The operator only creates a database, and its
     webhook refuses any change to `characterSet` or `collate` on an existing `Database` object
     (immutable) - Argo CD then fails the sync and, after five tries, stops retrying that commit.
     To change them later: `ALTER DATABASE` by hand (existing tables keep theirs), change the
     object in git, and delete the live object
     (`kubectl --context d3strukt0r-prod-admin -n mariadb delete database.k8s.mariadb.com <app>`)
     so Argo CD recreates it - with `cleanupPolicy: Skip` the database itself stays. If Argo CD
     has already given up on the commit, the recreation waits for the next push or a manual
     sync of the app.
   - **`cleanupPolicy: Skip` on all three.** The operator's default is `Delete`: removing the
     component would drop the database with it.

   Check them with
   `kubectl --context d3strukt0r-prod-admin -n mariadb get databases.k8s.mariadb.com,users.k8s.mariadb.com,grants.k8s.mariadb.com`
   (`READY` true; `status.conditions` says why not).
3. In the app's own component: an ExternalSecret reading the same `secret/mariadb-apps/<app>`,
   host `mariadb-primary.mariadb.svc` (it follows a failover), port 3306, and TLS verified
   against the operator's CA. The CA comes from trust-manager: the label
   `trust.d3strukt0r.dev/mariadb-ca: "true"` on the app's `namespace.yaml` puts it there as
   ConfigMap `mariadb-ca` (key `ca.crt`), which the app mounts as a directory
   ([`../trust-manager/README.md`](../trust-manager/README.md)).

To look into the databases by hand, phpMyAdmin is at `https://phpmyadmin.d3strukt0r.dev`
([`../phpmyadmin/README.md`](../phpmyadmin/README.md)).

### Dumping and importing one database

**The nightly dump** of a database, from the bucket (read-only with the admin profile); a
Postgres dump is fetched the same way, from its own bucket:

```sh
bucket=d3strukt0r-prod-mariadb-backups   # d3strukt0r-prod-postgres-backups for a Postgres database
aws --profile d3strukt0r-hetzner --endpoint-url https://nbg1.your-objectstorage.com s3 ls "s3://$bucket/logical/" | grep <database>
aws --profile d3strukt0r-hetzner --endpoint-url https://nbg1.your-objectstorage.com s3 cp "s3://$bucket/logical/<database>.<UTC time>.sql.gz" .
aws --profile d3strukt0r-hetzner --endpoint-url https://nbg1.your-objectstorage.com s3 cp "s3://$bucket/logical/<database>.<UTC time>.sql.gz.sha1" .
shasum -a 1 -c <database>.<UTC time>.sql.gz.sha1   # "OK", or the file is damaged - take another night's
```

Dumps from before 2026-11-23 have no `.sha1`.

A dump holds only the database's content - no `CREATE DATABASE`, no `USE` -, so it goes into
whichever database the import names: the original or a copy.

**A fresh dump by hand**, from the replica (the primary is named by `kubectl --context
d3strukt0r-prod-admin -n mariadb get mariadb mariadb -o jsonpath='{.status.currentPrimary}'`):

```sh
replica=$([ "$(kubectl --context d3strukt0r-prod-admin -n mariadb get mariadb mariadb -o jsonpath='{.status.currentPrimary}')" = mariadb-0 ] && echo mariadb-1 || echo mariadb-0)
kubectl --context d3strukt0r-prod-admin -n mariadb exec "$replica" -c mariadb -- sh -c 'mariadb-dump -uroot -p"$MARIADB_ROOT_PASSWORD" --single-transaction --routines --triggers --events --hex-blob <database>' | gzip > <database>.sql.gz
```

**Importing a `.sql.gz`** - always into the primary (the replica is read-only and gets it through
replication). The database must exist (its app's `Database` object); the import overwrites every
table the dump holds, so take a fresh dump first if the database has anything to keep:

```sh
primary=$(kubectl --context d3strukt0r-prod-admin -n mariadb get mariadb mariadb -o jsonpath='{.status.currentPrimary}')
gunzip -c <file>.sql.gz | kubectl --context d3strukt0r-prod-admin -n mariadb exec -i "$primary" -c mariadb -- sh -c 'mariadb -uroot -p"$MARIADB_ROOT_PASSWORD" <database>'
```

phpMyAdmin imports a `.sql.gz` too, up to its upload limit (`components/phpmyadmin`).

**A dump run by hand**, e.g. before a risky change (it uploads like the nightly one; for Postgres
the same in namespace `postgres`, its commands in its README):

```sh
kubectl --context d3strukt0r-prod-admin -n mariadb create job --from=cronjob/database-dumps database-dumps-manual
```

Delete the Job once it is done (`kubectl --context d3strukt0r-prod-admin -n mariadb delete job
database-dumps-manual`); a dump that fails shows why in its containers' logs (`dump`, `upload`).

### Queries pile up

`MariaDBQueriesPilingUp` fires when more queries than its threshold in `rules.yaml` run at once
(usually 2-5).
That is what happened on **2026-10-06 at 08:52**: the primary (`mariadb-1`) stopped answering,
running queries climbed to 47, the operator's readiness check timed out after 90 s and it
switched over to `mariadb-0` (read-locking the old primary for three minutes meanwhile - the
WordPress apps' probes and wp-cron runs failed), then rebuilt `mariadb-1` as a replica. Not the
semi-sync bug above (the replica had been up for days, no semi-sync waits). Which query or lock
jammed it was not recorded - since then the slow log is on (`myCnf`: over 2 s, to stderr).

1. While it lasts, see what runs and what waits on the primary:

   ```shell
   P=$(kubectl --context d3strukt0r-prod-admin -n mariadb get mariadb mariadb -o jsonpath='{.status.currentPrimary}')
   kubectl --context d3strukt0r-prod-admin -n mariadb exec "$P" -c mariadb -- sh -c 'mariadb -uroot -p"$MARIADB_ROOT_PASSWORD" -e "SHOW FULL PROCESSLIST"'
   ```

2. Afterwards, the slow queries in Grafana's Explore (Loki):
   `{namespace="mariadb", container="mariadb"} |= "Query_time"` - each entry is the
   `# Query_time` line, followed by the statement in the next lines of the same stream.
3. If a failover followed, check that the old primary rejoined as a replica (`kubectl get mariadb`
   shows both ready) and that the after-switchover backup ran.

### Failover hangs

`MariaDBNoReadyPrimary` means apps cannot write. Most failovers finish on their own within a
couple of minutes; the known case that does not is a primary whose node died hard
(mariadb-operator#1628) - the operator waits for the old primary until its node returns.

A primary that restarts once, about a minute, right after the **replica's** node came back from
a hard failure is a known MariaDB bug ("Known MariaDB bug" under "Risks" above); it heals
itself, nothing to do.

1. Look: `kubectl --context d3strukt0r-prod-admin -n mariadb get mariadb mariadb` (status
   column) and `get pods -o wide` - which pod was primary, on which node, is that node
   `NotReady`?
2. If the node comes back soon (a reboot), wait: the failover completes, or the old primary
   simply returns.
3. If the node is gone for good, tell Kubernetes so - its pods are then deleted and their
   volumes released:
   ```shell
   kubectl --context d3strukt0r-prod-admin taint nodes <node> node.kubernetes.io/out-of-service=nodeshutdown:NoExecute
   ```
4. If the operator still does not promote the replica, name it primary yourself (`0` or `1`,
   the replica's pod number):
   ```shell
   kubectl --context d3strukt0r-prod-admin -n mariadb patch mariadb mariadb --type=merge -p '{"spec":{"replication":{"primary":{"podIndex":1}}}}'
   ```
   Argo CD does not undo this - the MariaDB in git sets no `podIndex`.
5. Remove the taint once the node is back or replaced:
   `kubectl --context d3strukt0r-prod-admin taint nodes <node> node.kubernetes.io/out-of-service-`.

**After every switch of the primary** point-in-time recovery cannot go past the old primary's
last upload until a backup from the new primary exists, and the minutes just before the switch
stay unrestorable even then ("Every switch of the primary" under "Risks"). The CronJob
`mariadb-backup-after-switchover` starts one within 15 minutes; its log says what it decided
(`kubectl --context d3strukt0r-prod-admin -n mariadb logs job/<latest job>`). To start one by
hand - also when `MariaDBBackupFailed` fires:

```shell
kubectl --context d3strukt0r-prod-admin -n mariadb patch physicalbackup mariadb-daily --type=merge -p "{\"spec\":{\"schedule\":{\"onDemand\":\"$(date +%s)\"}}}"
```

### Binary log archiving stuck

`MariaDBBinlogArchivingFailing` fires, the MariaDB reports Ready=False with `Error archiving
binlogs: ... error getting binary log mariadb-bin.NNNNNN metadata`, and `kubectl get pitr`
shows no or an old `LAST RECOVERABLE TIME`. The archiver uploads the files in order and stops
at one it cannot read - after a hard crash of the primary, the file that was being written.
Writes are not affected, only point-in-time recovery.

1. Confirm which file, and that later ones exist:
   ```shell
   kubectl --context d3strukt0r-prod-admin -n mariadb logs <primary-pod> -c agent --tail=20
   kubectl --context d3strukt0r-prod-admin -n mariadb exec <primary-pod> -c mariadb -- bash -c 'mariadb -uroot -p"$MARIADB_ROOT_PASSWORD" -e "SHOW BINARY LOGS"'
   ```
2. Remove the unreadable file from the server's list - `PURGE ... TO` removes every file
   **before** the one named, so name the one after it:
   ```shell
   kubectl --context d3strukt0r-prod-admin -n mariadb exec <primary-pod> -c mariadb -- bash -c 'mariadb -uroot -p"$MARIADB_ROOT_PASSWORD" -e "PURGE BINARY LOGS TO '"'"'mariadb-bin.NNNNNN+1'"'"'"'
   ```
3. That leaves a gap no restore can cross, so take a fresh physical backup at once - it is
   the new starting point for everything after the gap:
   ```shell
   kubectl --context d3strukt0r-prod-admin -n mariadb patch physicalbackup mariadb-daily --type=merge -p "{\"spec\":{\"schedule\":{\"onDemand\":\"$(date +%s)\"}}}"
   ```
4. Within ten minutes the agent archives the remaining files; `kubectl get pitr` shows a
   `LAST RECOVERABLE TIME` again and the MariaDB turns Ready.

### Undoing a prune of the binary log index

The CronJob `prune-binlog-index` keeps the `index.yaml` from before its last change. To put it
back, stop the job in git (`suspend: true` in `prune-binlog-index.yaml`, push), then copy the file
with the admin key (the profile the OpenTofu state uses), here for the archive in use:

```sh
prefix=$(kubectl --context d3strukt0r-prod-admin -n mariadb get mariadb mariadb -o jsonpath='{.spec.pointInTimeRecoveryRef.name}')
bucket=s3://d3strukt0r-prod-mariadb-backups
aws s3 cp --profile d3strukt0r-hetzner --endpoint-url https://nbg1.your-objectstorage.com \
  "$bucket/binlog-index-before-prune/$prefix.yaml" "$bucket/$prefix/index.yaml"
```

The agent adds the binary logs archived since then at its next run, within ten minutes.

### A replica recovery hangs

`kubectl --context d3strukt0r-prod-admin -n mariadb get mariadb` stays at "Recovering replicas",
the rebuilt pod at `Init:0/1`, and the Job `mariadb-<n>-pb-init` is `Failed`. The operator
never starts a failed restore Job again, and archiving pauses until the recovery is done
("Replica recovery in progress, skipping binary log archival"). In the night of 2026-11-03 the
recovery backup was compressed twice (fixed in 26.10.2) and every attempt failed with `wrong
chunk magic at offset 0x0`. In this order:

1. Read why it failed. The Job's pods are gone after five attempts, but Loki has their log:
   `{namespace="mariadb", pod=~"mariadb-<n>-pb-init.*"}` in Grafana's Explore.
2. If kured is still draining a node (its log repeats "Cannot evict pod ... disruption budget"),
   stop it first - the recovery backup runs on the primary's node and stays `Pending` while that
   node is cordoned, and once the replica is back the drain would evict the primary. Deleting
   the kured pod on that node stops the drain; outside its window the new one does not start
   another. Then uncordon:
   ```shell
   kubectl --context d3strukt0r-prod-admin -n kube-system delete pod <kured pod on the node>
   kubectl --context d3strukt0r-prod-admin uncordon <node>
   ```
3. Have the operator take a fresh recovery backup; the files already in the bucket stay:
   ```shell
   kubectl --context d3strukt0r-prod-admin -n mariadb delete physicalbackup mariadb-pb-recovery
   ```
   Once `kubectl --context d3strukt0r-prod-admin -n mariadb get physicalbackup mariadb-pb-recovery`
   shows `Success`, check the newest file under `recovery/` in the bucket: after one `gunzip` it
   must start with `XBSTCK01` (`gunzip -c <file> | head -c 8`), not with gzip's `\037\213`.
4. Delete the failed restore Job; the operator starts it again with the fresh backup:
   ```shell
   kubectl --context d3strukt0r-prod-admin -n mariadb delete job mariadb-<n>-pb-init
   ```
   The MariaDB turns Ready within a few minutes, with both pods replicating.
5. Then the archive needs a fresh prefix ("After a replica recovery" below), and the primary
   should not stay on a node that is still due for a reboot - switch it away (see "A planned
   reboot never evicts the primary" under "Failover").

### After a replica recovery

The recovered server's binary logs start again at `mariadb-bin.000001`, under names its old
files already have in the archive; once it is primary again nothing would be archived (see
"A replica recovery restarts that server's binary log numbering" under "Risks"). So after every replica recovery (`kubectl --context d3strukt0r-prod-admin -n mariadb get mariadb mariadb -o jsonpath='{.status.conditions}' | jq`
shows `ReplicaRecovered` with a new time), move the archive to a fresh prefix - before that
server is primary again if possible, otherwise at once, and in any case within seven days of the
switch, while the server still has the unarchived files:

1. In `components/mariadb/`, one commit: in `backups.yaml` a copy of the current
   `PointInTimeRecovery` named `pitr-<date>` with prefix `pitr-<date>`; keep the old one (it
   restores up to its last upload) and say in its comment until when. In `mariadb.yaml` point
   `pointInTimeRecoveryRef` at the new one. The MariaDB pods do not restart for it. Push.
2. Once Argo CD has applied it, clear the agent's record of what it archived, so it starts over
   in the empty prefix with every binary log the primary still has - only ever on a new, empty
   prefix (on a used one archival stops with "must start from a clean state"):
   ```shell
   kubectl --context d3strukt0r-prod-admin -n mariadb patch mariadb mariadb --subresource=status --type=merge -p '{"status":{"pointInTimeRecovery":null}}'
   ```
3. Watch the uploads (`kubectl --context d3strukt0r-prod-admin -n mariadb logs <primary-pod> -c agent -f`).
   Many files can take longer than the hour one cycle may run; `BinlogsArchived` then turns False
   for a while and the next cycle carries on.
4. `kubectl --context d3strukt0r-prod-admin -n mariadb get pitr` shows the new object's
   `LAST RECOVERABLE TIME` minutes old once the uploads are through: the last backup's position
   is in the new archive. If it stays empty for two cycles, the backup is older than the oldest
   binary log the server still has - take one at once (command under "Failover hangs"); its
   position is then always in the archive. On 2026-10-22 the last backup's position was already
   in the new archive (`mariadb-bin.000630`); the backup taken afterwards was not needed.

### Restore to a point in time

A restore creates a **new** MariaDB from the backups; the running one is not touched.

1. Pick the target time (UTC). `strictMode` refuses any time the archive cannot reach, and
   an operator bug also refuses one that falls inside the newest archived binary log:
   - **As late as possible**: copy `LAST RECOVERABLE TIME` from `kubectl get pitr` (the one
     `mariadb.yaml` names) exactly - the end of the newest file is accepted. Leaving the time
     out means "now", which is always refused.
   - **A moment before an accident**: if it is refused as "timeline did not reach target
     time" although it lies before `LAST RECOVERABLE TIME`, it is inside the newest file;
     wait for the next upload (at most twenty minutes) and retry.
   - **Not across a switch of the primary**: a restore starts from the newest backup before the
     target and follows only the server that backup came from. If the primary switched between
     that backup and the target, the restore is refused - or, once the primary has switched
     back, it succeeds without the other server's transactions, and nothing warns; the ten
     minutes before a switch are not in the archive at all ("Every switch of the primary" under
     "Risks"). `LAST RECOVERABLE TIME` does not show this. Compare the target with the last switch
     (the `PrimarySwitched` command in step 4) and with the backups: nightly (schedule in
     `backups.yaml`), and after a switch the on-demand one, whose start is `lastScheduleOnDemand`
     and the latest run's end the `Complete` condition in
     `kubectl --context d3strukt0r-prod-admin -n mariadb get physicalbackup mariadb-daily -o jsonpath='{.status}' | jq`.
     Pick a time after the backup that followed the switch, or one before the switch's
     unarchived minutes; a time in between cannot be restored completely. This goes once a
     release fixes mariadb-operator#2058.
2. Apply a second MariaDB - a copy of `components/mariadb/mariadb.yaml` with another name
   (e.g. `mariadb-restore`), without `pointInTimeRecoveryRef` and without
   `replication.replica.recovery`/`bootstrapFrom` (both point at the original's backups),
   and with:
   ```yaml
   bootstrapFrom:
     pointInTimeRecoveryRef:
       name: pitr-2026-10-22
     targetRecoveryTime: 2026-10-01T18:00:00Z
   ```
   The `PointInTimeRecovery` whose history holds the target time: the current one, or an older
   one for a time before it took over (`pitr` up to 2026-10-18 02:30 UTC).
   Keep `replicas: 2` - the webhook refuses replication with one.
3. Wait for it to be ready, and **check the condition `BinlogsReplayed`**:
   `kubectl --context d3strukt0r-prod-admin -n mariadb get mariadb mariadb-restore -o jsonpath='{.status.conditions}' | jq`.
   Ready without it means only the nightly backup was restored.
4. **Check that it holds what it should** - `BinlogsReplayed=True` is not proof. Around a switch
   of the primary a restore can stop early or skip the other server's transactions and still
   report success ("Every switch of the primary" under "Risks"; mariadb-operator#2058). Compare
   the newest rows of a table that is written to often against the target time - e.g. the
   latest `created_at`/`ts` in the app's busiest table, which should lie just before
   `targetRecoveryTime` - and the time of the last switch of the primary (the `PrimarySwitched`
   condition; earlier switches only in the operator's log in Loki):
   `kubectl --context d3strukt0r-prod-admin -n mariadb get mariadb mariadb -o jsonpath='{.status.conditions[?(@.type=="PrimarySwitched")].lastTransitionTime}'`.
   A gap between those newest rows and the target, or a target within about ten minutes before
   a switch, means the data for that time is not in the archive.
5. Copy what is needed back (`mariadb-dump` from the restored instance), or switch the app to
   it. Then delete the restored MariaDB, and its PVCs and Hetzner volumes by hand (Retain).

**The target time cannot be changed** once applied. A failed restore is retried by deleting
the MariaDB, its PVCs (`storage-mariadb-restore-0`/`-1`), their PVs and the Hetzner volumes
(`hcloud volume delete`, once they show no server) - a new MariaDB on the old volumes finds
data there and skips the restore.

A drill on 2026-09-28 restored the nightly backup plus ten minutes of binary logs in under
two minutes, to the millisecond.

### Disaster - restore as production

**Untested** (it would mean deleting the production database). Only when the running MariaDB is
beyond repair - both volumes lost or corrupt; for anything less, restore next to it as above.
Apps cannot write until it is done.

The restored instance must be called `mariadb` again, so the apps' Service names and the
Application still fit. Argo CD recreates whatever git describes the moment the MariaDB is
deleted, so the restore goes through git:

1. Pick the target time as above.
2. In `components/mariadb/`, in one commit:
   - `mariadb.yaml`: add `bootstrapFrom` (`pointInTimeRecoveryRef` the current one,
     `targetRecoveryTime`) and point `pointInTimeRecoveryRef` at a new `PointInTimeRecovery`;
   - `backups.yaml`: that new object, a copy of the current one named `pitr-<date>` with prefix
     `pitr-<date>`. The restored servers get the same server ids as the old ones, and their
     binary logs must not mix with the old history, which stays readable (for older restore
     points) until the bucket's lifecycle rule expires it.

   Push. Argo CD may fail to apply `bootstrapFrom` to the broken instance; that is expected.
3. Delete the broken MariaDB and its PVCs (`storage-mariadb-0`/`-1`) plus their PVs and Hetzner
   volumes. Argo CD recreates it from git, and it bootstraps from the backups.
4. Check `BinlogsReplayed` as above, then take a physical backup at once (the command under
   "Failover hangs").
5. `bootstrapFrom` is only read at creation; leave it or remove it in a later commit.
