# mariadb-operator

## Purpose

The community mariadb-operator, which runs the apps' database
(`kubernetes/clusters/prod/mariadb-operator*.yaml`, charts on a patch range, values in this
directory): a primary and one replica with automatic failover, on 2 volumes (user decision,
2026-09-28). The instance itself, its backups and runbooks are in
[`../mariadb/README.md`](../mariadb/README.md).
How the cluster's manifests fit together is in [`kubernetes/README.md`](../../README.md).

## Design

- **The CRDs are their own Application, which never prunes.** Deleting a CRD deletes every
  resource of its kind, so a MariaDB and its pods would go with it. The chart is 800 KB
  (`ServerSideApply=true` required). Bump both Applications together.
- **The webhook's certificate comes from cert-manager** (a self-signed Issuer of the chart's
  own; an ACME issuer cannot certify `.svc` names), so the chart's cert-controller Deployment
  is not rendered. The chart has no Helm hook Jobs.
- **The operator and its webhook each run twice, on different nodes** (`ha`, `webhook.ha`,
  required anti-affinity, PDBs; [0053](../../../docs/adr/0053-operators-run-twice.md)), only on
  servers (node affinity), whose placement group keeps the two on different hosts
  ([0094](../../../docs/adr/0094-redundant-pairs-on-servers.md)). Every
  change to a MariaDB passes the webhook with `failurePolicy: Fail`, the failover's own included
  (what that did in the first failover test is in the record).
- **Restricted Pod Security needs explicit securityContexts** - the chart sets none. The
  images the operator deploys are written fully qualified in `config.*` (docker.io, quay.io),
  so the registry check does not depend on short-name resolution.
- **26.10.2 since 2026-11-03**, for #1935: a restarted backup container compressed the backup a
  second time, and the replica recovery in that night failed on it
  ([`../mariadb/README.md`](../mariadb/README.md#a-replica-recovery-hangs)). The MariaDB's
  agent and init container use the operator's image, pinned in
  [`../mariadb/mariadb.yaml`](../mariadb/mariadb.yaml) (the operator never updates a default it
  once wrote into the MariaDB): bump both with the operator, which rolls the MariaDB pods.
- **Memory** by the cluster's rule
  ([`../kyverno/README.md`](../kyverno/README.md#default-resources)), each value and its
  measurement in [`values.yaml`](values.yaml): the operator watches every namespace, so its
  memory grows with the cluster; the webhook needs more than the LimitRange's default request.

## Decisions

- [0048](../../../docs/adr/0048-mariadb-semi-sync.md) High availability for the shared MariaDB:
  primary and replica, semi-synchronous, through mariadb-operator
- [0053](../../../docs/adr/0053-operators-run-twice.md) Failover blocked by a dead operator pod:
  two replicas of failover operators and webhooks

## Risks

- **The known weak spot, accepted:** on a hard node loss the failover can hang until the node
  returns (17 minutes seen on k3s), and a node that stays dead needs manual steps
  ([mariadb-operator#1628](https://github.com/mariadb-operator/mariadb-operator/issues/1628)).
  The MariaDB instance's settings, alert and runbook mitigate it (see
  [`../mariadb/README.md`](../mariadb/README.md)).
- Kubernetes 1.37 was not in the operator's CI when it was adopted (1.36 was).
- The rejoin of a former primary after a failover (error 1236, mariadb-operator#1948) - its state
  and our fix are under "Failover" in [`../mariadb/README.md`](../mariadb/README.md#failover).

## Runbooks

### The operator is stuck

The alert `ControllerReconcileStuck` with `namespace: mariadb-operator` means the leader has been
working on one item for too long (the threshold in
[`kube-prometheus-stack/rules.yaml`](../kube-prometheus-stack/rules.yaml)). Until it finishes,
nothing changed in a MariaDB reaches its pods and the operator performs no failover. `kubectl get
mariadb` still shows `Running`; the sign is a change from git that stays in the MariaDB object but
never reaches the StatefulSet. The log stays empty at `INFO`, and a pass that hangs reports no
error.

Restart the operator - its two pods only; the MariaDB pods keep running, and the new leader
runs a fresh pass that applies whatever was waiting:

```shell
kubectl --context d3strukt0r-prod-admin rollout restart deployment/mariadb-operator -n mariadb-operator
```

Seen with 26.10.1: from 2026-10-29 10:15 every pass of the `mariadb` queue hung for about
3.3 hours, finished, and the next one hung again within about 10 minutes; before that twice in
the night of 2026-10-27 (up to 2.4 hours). Noticed on 2026-11-02, when the agent's new memory
values did not arrive; the restart cleared it. The cause is unknown - if it returns, take the
leader's log at `--log-level=DEBUG` during the hang before restarting, for an upstream issue.
