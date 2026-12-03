# goldilocks

## Purpose

Goldilocks shows the VPA recommender's view of each container's requests and limits at
`https://goldilocks.d3strukt0r.dev`, behind the Zitadel gate
(`kubernetes/clusters/prod/goldilocks.yaml`, the chart's patch range there, values and manifests
in this directory, namespace `goldilocks`). From Fairwinds. It is one of three views on memory
sizing: our own rule in Grafana's dashboard "Memory sizing"
([`../kube-prometheus-stack/README.md`](../kube-prometheus-stack/README.md)), and VPA's
numbers, which Goldilocks displays and the recommender computes
([`../vertical-pod-autoscaler/README.md`](../vertical-pod-autoscaler/README.md)). How the cluster's
manifests fit together is in [`kubernetes/README.md`](../../README.md).

## Design

- **Two parts from one image**: the controller creates a VPA object with `updateMode: Off` for
  every Deployment, StatefulSet and DaemonSet in every namespace (`on-by-default`, no namespace
  label needed); the dashboard reads them, and needs `on-by-default` too, or its namespace list
  stays empty.
- **It reads CloudNativePG's `Cluster`** (`rbac.extraRules` of both parts in
  [`values.yaml`](values.yaml)): the PostgreSQL pods belong to it directly, so without it they
  get no VPA. The controller's VPA `goldilocks-postgres` targets the `Cluster`, whose `/scale`
  names the selector `cnpg.io/cluster=postgres,cnpg.io/podRole=instance`, so one recommendation
  covers primary and replica; the dashboard needs the same right to match that VPA to its
  workload (FairwindsOps/goldilocks#857). The other operator objects stay unread ("Known bugs").
- **The controller logs at `-v0`**: at `2` it reports every namespace's VPA count and every pod
  added or deleted, ~23,000 lines a day. Errors stay, among them bug #893 below. Jobs and CronJobs get none
  (`ignore-controller-kind`): the recommender loses short-lived pods' history (why: "Open bugs"
  in [`../vertical-pod-autoscaler/README.md`](../vertical-pod-autoscaler/README.md#open-bugs-that-bear-on-the-numbers)),
  and the Grafana dashboard covers them.
- **Nothing changes a pod**: `Off` makes VPA only recommend, and the VPA updater and admission
  controller are not installed.
- **The VPA objects are not in git.** The controller owns them; Argo CD does not track them, and
  they hold no settings of ours.
- **No login of its own**, so the Ingress (from the chart) puts `cloudflare-only` and the
  oauth2-proxy gate in front, like phpMyAdmin; the role `infra-admin` passes.
- **Cost estimates off** (`enable-cost: false`): otherwise the page's JavaScript calls
  `insights.fairwinds.com`.
- **The image is only on `us-docker.pkg.dev`** (Google's Artifact Registry), allowed for it in
  Kyverno and pulled through zot ([`../kyverno/README.md`](../kyverno/README.md)); pinned by the
  chart, so `IfNotPresent` instead of the chart's `Always`.
- **No Argo Rollouts rights** (`enableArgoproj: false`): Rollouts is not installed.
- **Memory by the rule** ([`../kyverno/README.md`](../kyverno/README.md#default-resources))
  instead of the chart's larger request, each value and its measurement in
  [`values.yaml`](values.yaml). The chart's CPU request is dropped, so the LimitRange's applies.
- **No Gatus check**: behind the gate the page answers with a redirect; pods not running already
  alert through the chart's default rules.

## Decisions

- [0011](../../../docs/adr/0011-memory-sizing.md) Sizing container memory: request from measured
  use, limit from the expected peak

## Risks

### Known bugs

- FairwindsOps/goldilocks#897: every pod event makes the controller write every VPA in that
  namespace again, even unchanged - watch the API server's load if it ever matters.
- FairwindsOps/goldilocks#893: for pods owned by a custom resource it may not read (MariaDB's,
  RabbitMQ's and Prometheus' operators) it logs "Error retrieving parent object" and falls back
  to the StatefulSet - log noise only. Our
  fix is in FairwindsOps/controller-utils#124; Goldilocks needs a release with it.
- The VPAs of the five operator-owned workloads (the MariaDB StatefulSet, `mariadb-metrics`,
  `rabbitmq-server`, Alertmanager, Prometheus) never get a recommendation (condition
  `ConfigUnsupported`): Goldilocks may not read the operator objects above them, so it targets
  the StatefulSet or Deployment, and VPA accepts only the topmost owner with a `/scale` - the
  operator object (intended upstream: kubernetes/autoscaler#6789, #9069). An operator object
  can be a target only if its `/scale` names a label selector: `Prometheus` and `Alertmanager`
  do, so the same rule as for CloudNativePG's `Cluster` (Design) would move their VPAs there
  (not done: decided 2026-12-03 for PostgreSQL only, the one database it helps); `MariaDB` and
  `RabbitmqCluster` do not (mariadb-operator#1076; left out on purpose by RabbitMQ's cluster
  operator), and `mariadb-metrics` belongs to the `MariaDB` object too. Only the Grafana
  dashboard covers them.
- PostgreSQL's sidecar `plugin-barman-cloud` gets no recommendation: VPA drops the samples of
  every init container, native sidecars included ("Open bugs" in
  [`../vertical-pod-autoscaler/README.md`](../vertical-pod-autoscaler/README.md#open-bugs-that-bear-on-the-numbers)).

## Runbooks

### Reading it

Per namespace and workload, two suggestions for each container, both from VPA's formula (p90 of
daily peaks + 15 %), not from our rule:

| Goldilocks | Request | Limit |
|---|---|---|
| Guaranteed | VPA's target | VPA's target |
| Burstable | VPA's lower bound | VPA's upper bound |

Next to them it shows what is set now - **as written in the workload**, so a container that lives
on the namespace's defaults (Kyverno's LimitRange,
[`default-resources.yaml`](../kyverno/default-resources.yaml), adds them when the pod is created)
shows "Not Set" here; the Grafana dashboard reads the running pods and shows the real values. The
bounds are wide while the recommender's history is short ("History in checkpoints" in
[`../vertical-pod-autoscaler/README.md`](../vertical-pod-autoscaler/README.md#design)), and it
reads the working set, file cache included, so cache-heavy containers come out higher than our
rule. Our values still come from the rule; Goldilocks is the
second opinion.

### Removing it

The finalizer removes everything the Application deployed, but not the VPA objects the controller
created. Afterwards:

```sh
kubectl --context d3strukt0r-prod-admin get vpa -A -l source=goldilocks
kubectl --context d3strukt0r-prod-admin delete vpa -A -l source=goldilocks
```
