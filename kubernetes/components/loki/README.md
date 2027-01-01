# Loki

## Purpose

Log storage (`kubernetes/clusters/prod/loki.yaml`, chart `grafana-community/loki` on a patch
range - the chart moved out of `grafana/helm-charts` - values and extra manifests in this
directory). How the cluster's manifests fit together is in
[`kubernetes/README.md`](../../README.md).

## Context

Logs arrive from Alloy (what it sends: [`../alloy/README.md`](../alloy/README.md)) and are kept
in `d3strukt0r-prod-loki`. Grafana has Loki as a datasource (`additionalDataSources` in the
kube-prometheus-stack values).

## Design

- **Loki is one monolithic instance** in namespace `loki`, an ordinary namespace like
  `monitoring`. The chart defaults `write`/`read`/`backend` to 3 replicas each and refuses them
  next to `singleBinary.replicas: 1`, so they are set to 0. Gateway, canary, Helm test and the
  memcached caches are off - `chunksCache` alone would reserve several GB. Single tenant
  (`auth_enabled: false`).
- **The Thanos object-store client** (`use_thanos_objstore: true`), built on minio-go - the
  client k3s's etcd snapshots already upload to Hetzner with. Loki's default aws-sdk-go-v2
  client sends checksum headers that S3-compatible stores have rejected. If Hetzner ever
  refuses it, the fallback is the default client with `AWS_REQUEST_CHECKSUM_CALCULATION` and
  `AWS_RESPONSE_CHECKSUM_VALIDATION` set to `when_required`.
- **Its key** is its own (console label `prod loki`, OpenBao `secret/loki-s3`), delivered by
  the ExternalSecret `loki-s3` as environment variables that `-config.expand-env` fills into
  the config. The bucket policy admits only it and the admin key.
- **Retention is the compactor's** (`retention_period` and `delete_request_store: s3` in
  [`values.yaml`](values.yaml)). The Kubernetes API's audit log has its own, longer one
  (`retention_stream`), because a break-in is often noticed late
  ([ADR 0095](../../../docs/adr/0095-kubernetes-api-audit-log.md));
  the bucket's lifecycle rule clears uploads that never completed and what the compactor deleted.
- **Nobody can delete a log early**: the bucket locks every upload for everyone, so whoever takes
  over the cluster cannot remove their traces ([ADR 0095](../../../docs/adr/0095-kubernetes-api-audit-log.md);
  the times are in [`tofu/objectstorage/loki.tf`](../../../tofu/objectstorage/loki.tf)). A deletion
  only hides the file ("If logs were deleted" below). Loki does not notice; tried 2027-01-01 with
  this version against a locked bucket, at Hetzner too. What Loki has not uploaded yet, up to two
  hours, is only on its volume. **A secret that got into a log stays there** until the lock ends:
  change the secret.
- **Its chart's RBAC is not used.** Loki's rules sidecar would bring a ClusterRole reading every
  Secret; with the ruler and sidecar off and `rbac.namespaced`, no RBAC is rendered. Alerts on
  log lines go through Alloy's metrics and Prometheus instead
  ([`../alloy/README.md`](../alloy/README.md)).
- **Labels** are set by Alloy ("Labels" under "Design" in
  [`../alloy/README.md`](../alloy/README.md)); anything else is searched in the line.
- **Restarted by Reloader** when Secret `loki-s3` changes in OpenBao (environment variables read at
  start; `singleBinary.annotations`, [`../reloader/README.md`](../reloader/README.md)).
- **Memory** (`singleBinary.resources` in [`values.yaml`](values.yaml), the derivation beside it;
  [sizing rule](../kyverno/README.md#default-resources)). A broad query - 30 days of LogQL, or
  thousands of split range queries - grows Loki's heap by ~250 MiB: the in-process chunk cache
  (100 MB, kept for 1 h) and the garbage collector's headroom on top (reproduced locally on
  2026-12-28). In production it stayed for days (2026-12-03 and 12-08), longer than the cache
  explains; why is still open. Keep ad-hoc queries to short ranges. **Its own metrics** are scraped
  (`monitoring.serviceMonitor`, 30 s), only the Go runtime, process, ingester memory, embedded
  cache and request-duration series, to follow that heap; `/debug/pprof/heap` on the pod's port
  3100 names the holder after such a scan.

## Decisions

- [0054](../../../docs/adr/0054-monitoring-stack.md) Metrics, logs and traces on a small cluster:
  the Prometheus and Grafana stack, single binaries on Object Storage
- [0057](../../../docs/adr/0057-no-personal-data-in-telemetry.md) Personal data in logs and
  traces: redacted before storage

## Runbooks

### Searching logs

Every container's log, every node's journal, the API's audit log and the cluster's events end up in Loki for its
retention, searchable in Grafana → Explore → datasource **Loki**. A few queries to start from:

```
{namespace="gatus"}                                        # one namespace's containers
{namespace="monitoring", container="prometheus"} |= "error"  # lines containing "error"
{job="node-journal", unit="k3s.service", node="prod-01"}   # k3s's own log on one node
{job="node-journal", unit="ssh.service"}                   # SSH logins
{job="kubernetes-audit"}                                   # who did what through the API
{job="loki.source.kubernetes_events"}                      # events: scheduling, OOM kills, pulls
```

Logs of pods that no longer exist stay searchable - `kubectl logs` only reaches running ones.

### If Loki cannot write to Object Storage

New logs still arrive but pile up on its volume, and its log says so:

```shell
kubectl --context d3strukt0r-prod -n loki logs loki-0 | grep -i -E 'error|denied|failed to flush'
```

A `403` right after the key was created is Hetzner's propagation delay; anything persistent
is the key in OpenBao `secret/loki-s3` or the bucket policy in `tofu/objectstorage/loki.tf`.

### If logs were deleted

A deletion only hides a file behind a delete marker, for as long as the bucket's rules say
([`tofu/objectstorage/loki.tf`](../../../tofu/objectstorage/loki.tf)). Removing the markers brings the
files back; only the admin key may. Take a time just before the deletion, in UTC:

```sh
s3() { aws --no-cli-pager --profile d3strukt0r-hetzner --endpoint-url https://nbg1.your-objectstorage.com s3api "$@"; }
since=2027-01-31T12:00
s3 list-object-versions --bucket d3strukt0r-prod-loki --output json \
  | jq -c --arg t "$since" '[.DeleteMarkers[]? | select(.IsLatest and .LastModified >= $t) | {Key, VersionId}]
      | range(0; length; 500) as $i | {Objects: .[$i:$i+500], Quiet: true}' \
  | while read -r markers; do s3 delete-objects --bucket d3strukt0r-prod-loki --delete "$markers"; done
```

What Loki itself deleted since then comes back too, and its compactor deletes it again. Lost the
volume as well? A new, empty one is enough: everything Loki needs is in the bucket (tried
2027-01-01).
