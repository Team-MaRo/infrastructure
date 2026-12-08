# Kyverno

## Purpose

[`kubernetes/clusters/prod/kyverno.yaml`](../../clusters/prod/kyverno.yaml) deploys the
`kyverno` Helm chart (its range in the Application's `targetRevision`) with
`kubernetes/components/kyverno/` as values and extra resources - the same two-source pattern as OpenBao, plus a third source for the directory's manifests. It holds
three policies: `default-resources` (`default-resources.yaml`) gives every namespace but a few
system ones a LimitRange, so a container without `resources` of its own still has requests and
limits; `allowed-registries` (`allowed-registries.yaml`) refuses images from unknown
registries; `cloudflare-only-routes` (`cloudflare-only-routes.yaml`) refuses a proxied route
without the `cloudflare-only` middleware. `rbac-limitranges.yaml` lets Kyverno create
LimitRanges.

## Design

### Running Kyverno under Argo CD

- **Argo CD settings Kyverno needs**, from Kyverno's own notes: `ServerSideApply=true`
  (huge CRDs), `ServerSideDiff=true,IncludeMutationWebhook=true` on the Application,
  `config.preserve: false` (the default marks Kyverno's ConfigMap `helm.sh/resource-policy:
  keep`, which would orphan it when the Application is removed; Kyverno's notes still
  describe an older post-delete hook, which the 3.9 charts no longer render),
  and `ignoreAggregatedRoles: true` in `argocd-cm`, since aggregated ClusterRoles never
  match git. Argo CD's own defaults already exclude Kyverno's report kinds.
- Kyverno is scraped through its chart's `serviceMonitor.enabled` per controller.
- **Memory per controller** is set in [`values.yaml`](values.yaml), each value's measurement in
  the comment beside it; the chart's own did not fit. The admission controller's is under
  `admissionController.container`, the others' directly under the controller.
- **Nodes are not filtered out** (`config.resourceFiltersExclude: ["[Node,*,*]"]`, 2026-10-18):
  Kyverno's default list ignores Nodes, but kube-prometheus-stack's `network-policy.yaml`
  generates a NetworkPolicy per node from them (Traefik's access to Prometheus). Only the Node
  itself was taken off the list; its subresources, above all the status every node reports
  every few seconds, stay ignored, so Kyverno only sees a node being added, changed or removed.
- **Other components' GeneratingPolicies** bring their own aggregated ClusterRole for what they
  generate (as `rbac-limitranges.yaml` does here): kube-prometheus-stack's for NetworkPolicies.

### Default resources

- **Defaults, never a max.** Requests for CPU, memory and ephemeral storage, limits for memory
  and ephemeral storage - the values are in [`default-resources.yaml`](default-resources.yaml).
  An app that needs more sets `resources` on its containers, which always wins. The
  ephemeral-storage limit keeps a container from filling a node's disk, which holds etcd too.
- **No CPU limit, on purpose.** A CPU limit throttles a container even while the node is
  idle; requests already share CPU fairly under contention.
- **The default memory request is small** (halved on 2026-11-02): most containers use less, and
  a request no one uses still holds back a node's memory from the scheduler.
- **A container sets its memory itself where the defaults do not fit** - a real-memory p95 above
  the default request or a limit above the default limit, the latter with the default request
  written out - and
  everywhere in `kube-system` and `system-upgrade`, which have no LimitRange; through a patch or
  Helm value in its component. Where the defaults fit, nothing is set, so there is nothing to keep
  in step. Without a request the scheduler reserves nothing for it (Argo CD's application controller
  uses 1.2-1.6 GB), and without a limit a leak can take the node's memory. Only what k3s itself
  deploys (CoreDNS, metrics-server, its Helm install Jobs) is left as k3s sets it.
- **How the values are sized** (user decision, 2026-11-02), from Prometheus over a window of
  days, not hours (2026-10-23..11-02 for the first ones). The request is the p95 of real memory,
  `container_memory_working_set_bytes - container_memory_total_active_file_bytes` - anonymous,
  shared and kernel memory, what the kernel cannot reclaim without swap (PHP's OPcache,
  Postgres' `shared_buffers` included) - rounded up to 16 MiB. The limit is the highest
  **expected** working set ÷ 0.8 (x 1.25), rounded up to 32 MiB, so the expected peak sits at 80 % of the limit, where `ContainerMemoryNearLimit` starts warning (user decision, 2026-11-18; the rule before is
  in [0011](../../../docs/adr/0011-memory-sizing.md)).
  Expected means a peak the software genuinely has - a backup, a heavy query or trace lookup,
  wp-cli at a start - never a memory leak or a bug: those are what a limit is there to reveal
  (an OOM kill, `ContainerMemoryNearLimit`), so a peak like that is investigated, not sized
  for. The peak is the kernel's own (`container_memory_max_usage_bytes`, cgroup memory.peak),
  which no 30 s scrape misses - short spikes between two samples were 10-30 % above the sampled
  working set (Argo CD's repo-server 777 against 569 MiB, OpenBao 238 against 195) - except
  where that peak sits at the limit: there the need is unknown, at least that limit. It may be
  file cache filling the container (Prometheus, Loki, Tempo, Postgres), or memory the kernel
  cannot free in time - Matomo's archive `prepare`, which copies and unpacks files, peaked at
  its 256Mi limit, was lowered to 64Mi from a sampled 47 MiB and was OOM-killed every hour
  (2026-11-30). So a limit the peak reaches is never lowered; raising it is a judgement of its
  own. A container caught by only one or two scrapes per run (a Job, an init step, a dump) is not
  sized from samples at all: its kernel counter is read only while it runs, never at its end -
  its limit is the last one that ran without a kill. The
  file cache gets less room under the limit: at the limit the kernel drops cache
  instead of killing the container (more disk reads), and only memory the program holds can end
  in an OOM kill. Grafana's dashboard "Memory sizing" and the skill `resources`
  (`.claude/skills/resources/`) compute both for every container
  ([`../kube-prometheus-stack/README.md`](../kube-prometheus-stack/README.md)). A comment next to
  the value gives the real-memory p95, the working set's p95 and peak, and the window they come
  from. A
  container that holds data by design sizes its limit from that design instead, the derivation
  in the comment (Traefik: its upload bodies for the upload scan, see
  [its README](../traefik/README.md#upload-scan)). An OOM kill means raising that limit - `kubectl --context d3strukt0r-prod-admin get pod`
  shows the restarts, `kubectl --context d3strukt0r-prod-admin describe pod` the `OOMKilled`
  reason.
- **Requests from real memory, not the working set** (user decision, 2026-11-02): file cache
  only fills memory that is free, and the kernel hands it back when a process needs it, so
  nothing has to be reserved for it. The real-memory p95s sum to 10.1 GiB, the working set's to
  12.6 GiB; MariaDB alone went from 935 to 604 MiB. The caveat: the kubelet ranks pods for
  eviction by the working set, cache included, against their request, so a cache-heavy pod
  counts as above its request first - but only when a node really runs out of memory.
- **p95, not p99** (user decision, 2026-11-02;
  [0011](../../../docs/adr/0011-memory-sizing.md), with what it costs).
- **A few namespaces are left out** (the policy's `matchConditions` in
  [`default-resources.yaml`](default-resources.yaml), the reason for each beside it). Infrastructure
  is covered like any app - a component that needs more than the defaults sets its own values,
  which always win. `kyverno` gets none regardless: Kyverno's own resource filter
  (`[*/*,kyverno,*]` in its ConfigMap) ignores its namespace, and its chart sets every container's
  resources itself. The Pod Security exemptions are a separate list - "Pod Security admission" in
  [`ansible/roles/k3s/README.md`](../../../ansible/roles/k3s/README.md#pod-security-admission).

  ```shell
  yq 'select(.kind == "GeneratingPolicy") | .spec.matchConditions' kubernetes/components/kyverno/default-resources.yaml
  ```

- **`GeneratingPolicy`, not `ClusterPolicy`**, which is deprecated since Kyverno's CEL-based
  policy types. `generateExisting` covers namespaces created before the policy;
  `synchronize` keeps the LimitRange in step with the policy and removes it with its
  namespace - hand edits to it are reverted. **The policy matches `UPDATE` too, not only
  `CREATE`**: with `synchronize`, Kyverno re-checks it on every change to a namespace (an Argo CD
  sync of its `namespace.yaml`, a label) and deletes the LimitRange when the change no longer
  matches. With `CREATE` alone that happened on every such change; the hourly `generateExisting`
  scan brought it back, but pods started in between ran without any requests or limits.
- **Kyverno needs RBAC for what it generates.** Its background controller's own ClusterRole
  covers only a few kinds; `rbac-limitranges.yaml` adds LimitRanges through the aggregation
  label `rbac.kyverno.io/aggregate-to-background-controller`. Generating another kind means
  another such role.
- The policy was tested offline with the Kyverno CLI (`kyverno apply <policy> --resource
  <namespaces>`), which is the quickest way to try a change before pushing.
- **Compare requests with the pods' memory, not the node's.** Freelens' node tooltip shows
  both: "Memory" is the pods' own use (its percentage is of the allocatable memory), "Usage" -
  and the bar in the node list - is the whole node, including k3s, etcd and containerd outside
  the pods: several GiB on each server, about one on a worker without etcd (2026-11-30). The goal
  is "Requests" slightly over "Memory"; "Usage" over "Requests" is expected. The memory outside
  the pods is covered by the kubelet's `kubeReserved`, never by pod requests
  ([`ansible/roles/k3s/README.md`, "Memory: eviction and reservation for
  k3s"](../../../ansible/roles/k3s/README.md#memory-eviction-and-reservation-for-k3s)).

### Allowed registries

Pod Security cannot say where an image comes from, so that is Kyverno's:
`kubernetes/components/kyverno/allowed-registries.yaml`, a `ValidatingPolicy` in `Deny`
mode. In every namespace, infrastructure included, every container, init
container and ephemeral container must come from one of the registries in its `allowed`
variable (each with its reason in the comment there; our own is zot,
[`../zot/README.md`](../zot/README.md)) - whole hosts, not single organisations (user decision);
anything else is refused when the Deployment - or whichever controller - is applied. Kyverno itself is set to pull from `ghcr.io` (`global.image.registry` in its
values) instead of its default `reg.kyverno.io`.

- **`kube-system` and `kyverno` are never checked**: Kyverno's own webhook configuration
  (its `config.webhooks` default) keeps them out, so a broken Kyverno cannot block CoreDNS,
  the CSI driver or its own restart. Their images happen to comply anyway.
- **`failurePolicy: Ignore`**: with Kyverno down, pods start unchecked instead of not at all.
  `Fail` would also stop Argo CD from restarting - the tool that repairs Kyverno - and need
  Kyverno's webhook configuration deleted by hand. Images only come from git, so the check
  guards against mistakes, not against someone timing a Kyverno outage.
- **A chart update that moves its images to another registry is refused** at sync, and Argo
  CD shows the error: either the chart gets a registry override, as Kyverno did, or the
  registry is added to the list.
- **Docker Hub is `index.docker.io` in the list**, not `docker.io`: Kyverno's CEL image
  library reports that registry for `nginx`, `rancher/x` and `docker.io/x` alike.
- **An image an operator deploys is written fully qualified** (with its registry host) in the
  operator's settings, so the check does not depend on short-name resolution
  ([`../mariadb-operator/README.md`](../mariadb-operator/README.md)).
- **Hosts match exactly** (`docker.io.evil.com` is refused), and a reference the library
  cannot parse is refused too - `evil.example.com/x`, with a host but a single path
  segment, is one.
- **autogen** covers Deployments, StatefulSets, DaemonSets, Jobs and CronJobs, so a bad
  image is refused when the controller is applied, not later as a pod that never appears.
- **Adding a registry** is three entries: one in the `allowed` variable in
  `components/kyverno/allowed-registries.yaml`, one in zot's mirror
  ([`../zot/README.md`](../zot/README.md)) and one in the nodes' `k3s_registries` ("Pulling
  through zot" in
  [`ansible/roles/k3s/README.md`](../../../ansible/roles/k3s/README.md#pulling-through-zot)).
  Test a policy change offline first: `kyverno apply <policy> --resource <pods and deployments>`.

### Routes only through Cloudflare

Every proxied route puts the Middleware `cloudflare-only` first, so only Cloudflare reaches it
([`../../charts/cloudflare-only/README.md`](../../charts/cloudflare-only/README.md)). A new route
that forgets it would be reachable around Cloudflare by anyone who knows a node's address, which
the DNS-only names publish. `components/kyverno/cloudflare-only-routes.yaml`, a
`ValidatingPolicy` in `Deny` mode, refuses it when it is applied:

- **An Ingress** must name `<namespace>_cloudflare-only@kubernetescrd` first in
  `traefik.ingress.kubernetes.io/router.middlewares`; **an IngressRoute** must name
  `cloudflare-only` first in every route's `middlewares`. First, so nothing else (a login gate, a
  rate limit) runs for a request from outside Cloudflare.
- **A route for a DNS-only name** (the registry, later Forgejo) carries the label
  `d3strukt0r.dev/dns-only: "true"` and is not checked. The label is the visible decision that
  this route is meant to be reachable directly. Such a route deletes `CF-Connecting-IP` itself,
  as the registry's does: without Cloudflare in front a client could set it, and the apps' nginx
  trust it from the pod network ([`../traefik/README.md`, "Client address and forwarded
  headers"](../traefik/README.md#client-address-and-forwarded-headers)).
- **`kube-system` and `kyverno` are not checked**, as for the registries - the Traefik
  dashboard's IngressRoute in `kube-system` carries the middleware all the same. TCP routes
  (`IngressRouteTCP`) are not checked either: they carry no HTTP middlewares.
- **`failurePolicy: Ignore`**, for the same reason as the registries: routes only come from git.
- **The reports controller may read IngressRoutes** (`reportsController.rbac.clusterRole.extraResources`
  in `values.yaml`): Kyverno cannot grant itself access to a CRD, and without it the policy stays
  not Ready "for reporting" - which Argo CD counts as Degraded since 3.6 (2026-11-17).
- Tested offline with the CLI of the running version (2026-10-28: the middleware second, missing
  or from another namespace refused; labelled skipped; all 23 live routes passed):
  `docker run --rm -v "$PWD:/w" -w /w ghcr.io/kyverno/kyverno-cli:<running version> apply <policy> --resource <routes>`.

## Decisions

- [0011](../../../docs/adr/0011-memory-sizing.md) Sizing container memory: request from measured
  use, limit from the expected peak
- [0012](../../../docs/adr/0012-pod-security-restricted.md) What a pod may do: the restricted Pod
  Security Standard, enforced by the API server
- [0015](../../../docs/adr/0015-cloudflare-only-and-upload-scan.md) Protecting proxied sites that
  are not all ours: one fail-closed Traefik chain (Cloudflare only, rate limit, upload scan)

## Risks

### When Kyverno is down

With Kyverno down, the checks on workloads and routes fail open, but not everything does: what a
generating policy would have created is missing until the first background scan after Kyverno is
back, and Kyverno's own webhooks refuse changes to policies and to what they generated - which
blocks every sync of the apps that bring a policy. Pod Security is enforced by the API server's
own admission for that reason, not by Kyverno (see "Pod Security admission" in
[`ansible/roles/k3s/README.md`](../../../ansible/roles/k3s/README.md#pod-security-admission)).

- **Pods and routes are admitted unchecked.** The validating policies `allowed-registries` and
  `cloudflare-only-routes` set `failurePolicy: Ignore` themselves.
- **What a generating policy creates is missing until the first background scan after Kyverno is
  back.** The generating policies, `default-resources` here and `clamav-from-nodes`,
  `prometheus-from-nodes` and `rabbitmq-from-nodes` in the components that bring them, always
  register their webhooks as `Ignore`: this Kyverno version hard-codes it for a
  `GeneratingPolicy`, with no field to change it. The object is created only by the background
  scan (`generateExisting`, its interval in [`default-resources.yaml`](default-resources.yaml)):
  - A namespace created while Kyverno is down gets no LimitRange, and pods started there in
    between run without default requests or limits - this one fails open.
  - An ingress node that joins, or gets its ingress label, while Kyverno is down gets no
    `clamav-from-<node>`, `prometheus-from-<node>` or `rabbitmq-from-<node>` NetworkPolicy.
    Traefik on that node cannot reach clamd, so every upload through it is refused, unless clamd
    runs on that node (kube-router admits a node's own traffic,
    [`../clamav/network-policy.yaml`](../clamav/network-policy.yaml)); the same holds for
    Prometheus' and RabbitMQ's UIs - in effect these fail closed.
- **Kyverno's own webhooks fail closed** (`Fail`): `validate-policy` checks every create or update
  of a Kyverno policy, and `protect-generation-labels` every create or update of an object
  labelled `generate.kyverno.io/policy-name` (what the generating policies created). Any edit of a
  generated LimitRange or NetworkPolicy is refused while Kyverno is down.
- **Every sync of `kyverno`, `clamav`, `kube-prometheus-stack` and `rabbitmq` is refused** while
  Kyverno is down, not only one that changes a policy: none of their Applications sets
  `ApplyOutOfSyncOnly=true`, so Argo CD dry-runs and applies every object on each sync, the
  unchanged policies included, and `validate-policy` refuses them. That includes a sync that
  would deploy a fix to Kyverno itself. `ApplyOutOfSyncOnly=true` on these Applications would let
  a sync that leaves the policies unchanged pass; it is not set (2026-12-01).
- The live failure policies, per webhook configuration:
  `kubectl --context d3strukt0r-prod-admin get validatingwebhookconfigurations,mutatingwebhookconfigurations -o json | jq -r '.items[] | select(.metadata.name | startswith("kyverno")) | .metadata.name as $c | .webhooks[]? | "\($c) \(.name) \(.failurePolicy)"'`.
  A configuration without webhooks (`kyverno-resource-mutating-webhook-cfg` while no policy
  mutates) prints no line.

## Runbooks

### Kyverno down and its sync refused

1. **Sync only Kyverno's Deployments**, which none of Kyverno's `Fail` webhooks covers - a
   selective sync applies only the resources named, not the policies:

   ```shell
   argocd app sync kyverno \
     --resource apps:Deployment:kyverno/kyverno-admission-controller \
     --resource apps:Deployment:kyverno/kyverno-background-controller \
     --resource apps:Deployment:kyverno/kyverno-cleanup-controller \
     --resource apps:Deployment:kyverno/kyverno-reports-controller
   ```

   Name only the controller that needs the fix if it is one; once the admission controller runs
   again, a normal sync of all four apps goes through.
2. **If that is not enough** (the fix is in another object, or the admission controller cannot
   start), delete the policy webhook configuration. This is destructive and the admin runs it:
   until Kyverno is back, policy changes are no longer checked at all. Kyverno's admission
   controller recreates it when it starts.

   ```shell
   kubectl --context d3strukt0r-prod-admin delete validatingwebhookconfiguration kyverno-policy-validating-webhook-cfg
   ```

### Checking the defaults

Kyverno gives every namespace a LimitRange `default-resources` with the values in
[`default-resources.yaml`](default-resources.yaml) - no CPU limit. Setting `resources` on a
container overrides any of them; there is no maximum.

```shell
kubectl --context d3strukt0r-prod-admin get limitrange -A
kubectl --context d3strukt0r-prod-admin get generatingpolicy default-resources
```

Only `kube-system`, `system-upgrade`, `kube-public` and `kube-node-lease` are left out
(`components/kyverno/default-resources.yaml`); there, every container sets its memory
itself. `kyverno` gets none either - Kyverno ignores its own namespace - but its chart sets
all resources. A new infrastructure component needs no entry here - only its own
`resources` where the defaults do not fit, and a place in `k3s_psa_exempt_namespaces` in
Ansible if it needs more than the restricted standard allows.
