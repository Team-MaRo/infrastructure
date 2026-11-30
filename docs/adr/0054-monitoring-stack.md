---
status: accepted
date: 2026-09-28
decision-makers: [D3strukt0r]
---

# Metrics, logs and traces on a small cluster: the Prometheus and Grafana stack, single binaries on Object Storage

## Context and Problem Statement

A cluster run by one admin needs to tell that admin when something is wrong, and keep enough
history to find out why ([0008](0008-as-little-manual-care-as-possible.md)). That means metrics
and alerts, the logs of every container and node, and - since 2026-10-18 - traces of requests.
The cluster is small, so the stack must fit beside the apps; and it must be self-hosted
([0007](0007-self-sufficient-open-source.md)).

Which tools collect, store and alert on metrics, logs and traces, and in what shape?

Metrics, alerts and logs went live on 2026-09-28, traces on 2026-10-18.

## Decision Drivers

- Alerts that reach the admin, and a watch on the alerting itself.
- Logs of pods that no longer exist, and the nodes' journals, searchable for weeks.
- Small: few pods, little memory, as few volumes as possible
  ([0017](0017-hetzner-volumes-retain.md)).
- No component with broader rights than it needs.

## Considered Options

- kube-prometheus-stack; Loki and Tempo as single binaries on Object Storage; Alloy collecting
  logs and receiving traces
- Loki's or Tempo's scalable (microservice) modes
- Alerts on log lines through Loki's ruler
- VictoriaMetrics and VictoriaLogs (researched 2026-11-30 for this record)
- OpenSearch or Elasticsearch for logs (researched 2026-11-30 for this record)

## Decision Outcome

Chosen option: "kube-prometheus-stack, Loki and Tempo single binaries on Object Storage, Alloy".
This family of tools over the alternatives, because it is the standard, one UI shows all of it,
all of it stores on Object Storage, and it is open source (the admin, 2026-11-30); the shape of
each part has its reasons below.

- **kube-prometheus-stack**: Prometheus, Alertmanager, Grafana, node-exporter and
  kube-state-metrics with the chart's alerts and dashboards, plus our own rules. Prometheus keeps
  what fits its volume
  ([`kubernetes/components/kube-prometheus-stack/README.md`,
  "Storage and
  retention"](../../kubernetes/components/kube-prometheus-stack/README.md#storage-and-retention)) -
  enough for memory sizing ([0011](0011-memory-sizing.md)).
- **Loki as one monolithic instance**: the chart's scalable mode wants three replicas of each
  part, and its caches alone would reserve several GB. Logs go to its own bucket
  ([0047](0047-object-storage-buckets.md)), kept as long as `retention_period` in
  [`kubernetes/components/loki/values.yaml`](../../kubernetes/components/loki/values.yaml) says.
- **Tempo as one single binary**: Tempo 3's distributed mode needs Kafka, the single binary does
  not. Traces go to its own bucket and are kept as long as the logs
  ([`kubernetes/components/tempo/README.md`,
  "Design"](../../kubernetes/components/tempo/README.md#design)), so a trace link in a log line
  stays valid as long as the line. No volume: a lost pod loses at most the last seconds of spans.
- **Alloy on every node**: it ships container logs, the journal and the cluster's events to
  Loki, and receives traces over OTLP, removes personal data
  ([0057](0057-no-personal-data-in-telemetry.md)) and forwards them to Tempo.
- **No Loki ruler**: its rules sidecar would bring a ClusterRole that reads every Secret. Alerts
  on log lines go through Alloy, which turns the lines into counters that Prometheus alerts on.
- **The charts' RBAC is not used** where it reads more than needed (Loki's, Alloy's).
- Alerts reach the admin through ntfy ([0056](0056-alert-delivery-ntfy.md)); the heartbeat and
  the status page are Gatus
  ([`kubernetes/components/gatus/README.md`](../../kubernetes/components/gatus/README.md)).

### Consequences

- Good, because one Grafana shows metrics, logs and traces, linked both ways.
- Good, because logs and traces need no volume of their own for their history; Object Storage
  holds it.
- Bad, because a single Loki or Tempo is down while it restarts; Alloy queues and retries, but a
  long outage loses lines and spans (alerted as dropped).
- Bad, because Alertmanager and Grafana have no volume: silences and changes made in Grafana's UI
  are lost on restart - dashboards come from git.
- Bad, because an alert on a log line needs an Alloy stage and a Prometheus rule, not one query.

### Confirmation

Alertmanager's always-firing `Watchdog` is a heartbeat to Gatus, which alerts when it stops.
Alloy's own alerts fire on dropped logs and spans.

## Pros and Cons of the Options

### Scalable modes of Loki and Tempo

- Good, because each part scales on its own and survives a pod's loss.
- Bad, because many more pods and caches than one cluster's logs need; Tempo's would need Kafka.

### Loki's ruler

- Good, because an alert on a log line is a single LogQL rule.
- Bad, because the chart's rules sidecar needs to read every Secret in the cluster.

### VictoriaMetrics and VictoriaLogs (researched 2026-11-30 for this record)

- Good, because known for lower memory and disk use than Prometheus and Loki; rules for both
  through vmalert.
- Bad, because the kube-prometheus-stack chart's alerts and dashboards would have to be carried
  over (VictoriaMetrics has its own k8s-stack chart for that), and some features, such as
  downsampling, are enterprise-only.

### OpenSearch or Elasticsearch (researched 2026-11-30 for this record)

- Good, because full-text indexes make any search fast.
- Bad, because a JVM cluster with volumes, far heavier than Loki, which indexes only labels.

## More Information

- [`kubernetes/components/kube-prometheus-stack/README.md`](../../kubernetes/components/kube-prometheus-stack/README.md),
  [`kubernetes/components/loki/README.md`](../../kubernetes/components/loki/README.md),
  [`kubernetes/components/tempo/README.md`](../../kubernetes/components/tempo/README.md),
  [`kubernetes/components/alloy/README.md`](../../kubernetes/components/alloy/README.md).
- Related: [0055](0055-alerts-from-exact-numbers.md).
- [kube-prometheus-stack](https://github.com/prometheus-community/helm-charts/tree/main/charts/kube-prometheus-stack)
- [Loki deployment modes](https://grafana.com/docs/loki/latest/get-started/deployment-modes/),
  [Loki alerting and the ruler](https://grafana.com/docs/loki/latest/alert/)
- [Tempo](https://grafana.com/docs/tempo/latest/),
  [Alloy `loki.process` `stage.metrics`](https://grafana.com/docs/alloy/latest/reference/components/loki/loki.process/)
- [VictoriaMetrics](https://docs.victoriametrics.com/),
  [VictoriaLogs](https://docs.victoriametrics.com/victorialogs/),
  [OpenSearch](https://opensearch.org/docs/latest/)
