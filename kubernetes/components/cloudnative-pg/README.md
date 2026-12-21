# CloudNativePG

## Purpose

The operator running the shared PostgreSQL for every app that only supports it - Zitadel
first - the counterpart of the shared MariaDB (user decision, 2026-09-29)
(`kubernetes/clusters/prod/cloudnative-pg.yaml`, both charts on a patch range, values in this
directory): a primary and a replica on two volumes, like MariaDB, built small while prod-02
waits for its resize ([`tofu/hcloud/README.md`](../../../tofu/hcloud/README.md)). The operator
runs in `cnpg-system` (two replicas, one active), next to the Barman Cloud plugin, which ships
backups and WAL to `d3strukt0r-prod-postgres-backups`. The instance itself, its backups and
runbooks are in [`../postgres/README.md`](../postgres/README.md). How the cluster's manifests
fit together is in [`kubernetes/README.md`](../../README.md).

## Design

- **Why it needs none of MariaDB's workarounds:** PostgreSQL archives its WAL continuously and
  starts a new file at least every 5 minutes (`archive_timeout`), so no flush job; and its
  timelines chain the WAL of the old and the new primary across a failover, so no backup after
  a switch. Confirmed by the failover tests (see [`../postgres/README.md`](../postgres/README.md)):
  a restore reached through five timelines, including the
  last minutes before a hard power-off that the dead primary never archived - the synchronous
  replica had them, and PostgreSQL carries them into the new timeline's first WAL file.
- **The operator runs twice, on different nodes** (`replicaCount`, required anti-affinity,
  leader election built into the chart;
  [0053](../../../docs/adr/0053-operators-run-twice.md)), **only on servers** (node affinity),
  whose placement group keeps the two on different hosts
  ([0094](../../../docs/adr/0094-redundant-pairs-on-servers.md)).
- **The Barman Cloud plugin** ([0049](../../../docs/adr/0049-postgres-cloudnative-pg.md)) ships base
  backups and WAL to `d3strukt0r-prod-postgres-backups`. The plugin must run in the operator's
  namespace, where the operator finds it by the label on its Service; its TLS comes from its own
  cert-manager Issuer. **It runs as one replica.** Until plugin 0.16 a second never became ready,
  since the plugin served only on its leader (plugin-barman-cloud#1105); 0.16 (2026-11-17) supports
  several - more replicas are an option, unused on 2026-11-30 (an upgrade restarts it, `Recreate`).
  The plugin's chart range is the second `targetRevision` in
  [`cloudnative-pg.yaml`](../../clusters/prod/cloudnative-pg.yaml). The archiving itself runs in a
  sidecar inside each PostgreSQL pod; the Deployment is needed to start new PostgreSQL pods and
  backups, so it tolerates an unreachable or not-ready node far shorter than the default five
  minutes (`tolerations` in [`plugin-values.yaml`](plugin-values.yaml)).
- **The CRDs come with the operator chart**, marked `helm.sh/resource-policy: keep`, which Argo CD
  honours as `Delete=false` - so, unlike mariadb-operator's, they need no Application of their
  own. The chart renders 1.3 MB (`ServerSideApply=true` required). Bump both charts together.
- Both charts meet the restricted Pod Security Standard as they are; images are on `ghcr.io`.
  The operator's metrics are scraped through the chart's PodMonitor, and its Grafana dashboard
  comes as a ConfigMap. Which Kubernetes versions the running release supports is in
  CloudNativePG's supported releases table; its chart range is the first `targetRevision` in
  [`cloudnative-pg.yaml`](../../clusters/prod/cloudnative-pg.yaml).
- **Memory** by the cluster's rule
  ([`../kyverno/README.md`](../kyverno/README.md#default-resources)): the operator's in
  [`values.yaml`](values.yaml) - it watches every namespace, so its memory grows with the
  cluster -, the Barman Cloud plugin on the LimitRange defaults
  ([`plugin-values.yaml`](plugin-values.yaml)); the measurements are next to them.

## Decisions

- [0016](../../../docs/adr/0016-central-shared-databases.md) Backing services on a small cluster:
  shared, tenant-capable instances instead of one per app
- [0049](../../../docs/adr/0049-postgres-cloudnative-pg.md) Running the shared PostgreSQL:
  CloudNativePG with the Barman Cloud plugin
- [0053](../../../docs/adr/0053-operators-run-twice.md) Failover blocked by a dead operator pod:
  two replicas of failover operators and webhooks

## Risks

- **Archiving after a switch** (plugin-barman-cloud#828, "Expected empty archive"): reported to
  stop archiving after a switchover or failover up to 1.30.0; the operator-side fix is in 1.30.1,
  and the plugin honours it since 0.14. Not reproduced in four switches (2026-09-29) - each
  timeline's WAL reached the bucket. The only "failed" archive attempts are CloudNativePG's own
  "switchover in progress, refusing archiving", retried a second later. Should it ever appear,
  the workaround is the annotation `cnpg.io/skipEmptyWalArchiveCheck`.

## Runbooks

### Looking at it

```shell
kubectl --context d3strukt0r-prod-admin -n cnpg-system get pods,lease,certificate
```

The instance's own status, with the `cnpg` kubectl plugin, is "Before the first sync" in
[`../postgres/README.md`](../postgres/README.md#before-the-first-sync).
