# kube-prometheus-stack

## Purpose

Metrics and alerts (`kubernetes/clusters/prod/kube-prometheus-stack.yaml`, chart on a patch range,
values and extra manifests in this directory): Prometheus, Alertmanager and Grafana in
`monitoring` - an ordinary namespace, not PSA-exempt. The LimitRange's defaults
([`kyverno/default-resources.yaml`](../kyverno/default-resources.yaml)) cover what the values
leave out; they set memory for the containers that need more - Prometheus, Grafana and its
sidecars, kube-state-metrics, the operator and the config reloaders - and for Alertmanager,
whose operator would otherwise set its own. node-exporter goes to
`kube-system` (`namespaceOverride`), since it needs the host's network, PIDs and files; there
is no LimitRange there, so it sets its own. Each value is sized by the cluster's rule
([`kyverno/README.md`](../kyverno/README.md#default-resources)), its measurement next to it in
[`values.yaml`](values.yaml). How the cluster's manifests fit together is in
[`kubernetes/README.md`](../../README.md).

## Context

Each monitoring component gets its own namespace, under the restricted Pod Security
Standard; components that need the host (node-exporter, the log collector) go to
`kube-system` instead. Their UIs are at their own addresses behind the Zitadel login;
port-forwards stay the break-glass way in. Their per-visitor rate limit is raised above the
default to 50 a second with bursts of 300 (`kustomization.yaml`): Grafana sends every panel's
query at once - a heavy session (2026-11-17) had up to 118 requests in a second, 102 of them
within 100 ms - and the default refused dashboards and Drilldown views
([`../../charts/cloudflare-only/README.md`, "Raising
the limit for one app"](../../charts/cloudflare-only/README.md#raising-the-limit-for-one-app)). The
status page and alerting heartbeat is [Gatus](../gatus/README.md), the logs are
[Loki](../loki/README.md) and [Alloy](../alloy/README.md), the traces [Tempo](../tempo/README.md).

## Design

### Remote write and who may reach Prometheus

- **Prometheus accepts remote write** (`prometheusSpec.enableRemoteWriteReceiver`): Tempo's
  metrics generator pushes the metrics it computes from traces - `traces_spanmetrics_*` (rate,
  errors, durations per service and operation) and `traces_service_graph_*` (who calls whom) -
  to `/api/v1/write` instead of being scraped. Remote write takes no login.
- **So `network-policy.yaml` limits port 9090** (user decision 2026-10-18 - everyone reading is
  less dangerous than everyone writing): anything in `monitoring` (Grafana, the operator,
  Prometheus itself), namespace `tempo`, namespace `kubeelasti` (reads for scale-to-zero), the
  pods of mariadb's CronJob `mariadb-primary-off-rebooting-node` (reads `kured_reboot_required`;
  only those, by label - not MariaDB) and Traefik for `prometheus.d3strukt0r.dev`. Traefik runs
  on the host network: towards a pod on another node it arrives from that node's WireGuard
  address, the `.0` of the node's pod range; on the same node kube-router admits the node's own
  traffic anyway (both measured with test pods, 2026-10-18). A pod never has a `.0` address, so
  an ipBlock for it admits only the host.
- **The node allowances maintain themselves**: the Kyverno GeneratingPolicy
  `prometheus-from-nodes` (same file) creates a NetworkPolicy `prometheus-from-<node>` for every
  **ingress node** (`node-role.kubernetes.io/ingress=true`, the label that places Traefik) from
  its `spec.podCIDR`, and deletes it when the node loses the label or goes - NetworkPolicies add
  up, so nothing has to be edited when nodes come, go or change roles. The worker prod-04 has no
  ingress label and gets none. Kyverno ignores Nodes by default; only the Node itself was
  taken off its filter list (`components/kyverno/values.yaml`), not its status updates. If
  Kyverno is down, the existing allowances stay; a node added meanwhile gets its own once
  Kyverno is back. `kubectl port-forward` is not affected by any of it. Anything else that
  should read Prometheus needs an entry in `network-policy.yaml`: its namespace, or - where that
  namespace holds anything else - its namespace and its pods' label together, as for mariadb's
  CronJob, so nothing else there can remote-write. A new pod is admitted only a few seconds after
  it starts (kube-router programs its IP then; "connection refused" until then, measured
  2026-11-05) - a short-lived job retries its first request.
- **Checking it**:
  `kubectl --context d3strukt0r-prod -n monitoring get networkpolicy` lists `prometheus`
  and one `prometheus-from-<node>` per ingress node.

### Storage and retention

- **Prometheus keeps what fits on its volume** (`retentionSize`, oldest first) and at most
  `retention`; memory sizing needs weeks of history to see rare peaks. The values and their
  derivation are the comment beside them in [`values.yaml`](values.yaml). The volume runs full on
  purpose (user decision): the two lower volume alerts leave it out, the highest still covers it and
  means its cleanup failed. A volume can grow but never shrink. Alertmanager and Grafana have no
  volume: silences and anything changed in Grafana's UI are lost on restart - dashboards and
  datasources come from the chart and from ConfigMaps (the sidecar reads every ConfigMap labelled
  `grafana_dashboard: "1"`).

### Scraping k3s

- **k3s is one process, so three scrapes are disabled** (controller manager, scheduler,
  proxy - there is nothing separate to reach), and with them their alerts and dashboards.
- **k3s serves one shared metrics registry on every port**: the API server's and each
  kubelet's `/metrics` return the same ~64,000 series per node (measured when adopted). The
  API server keeps them, minus histogram buckets that no rule or dashboard of the chart reads
  and minus the kubelet's own families; the kubelet keeps only its own (a keep list). Through
  the API server, the kubelet's volume metrics would also carry `namespace="default"` instead
  of the PVC's, and every volume alert would fire twice. Without that, Prometheus would hold
  roughly 380,000 series, half of them duplicates.
- **etcd is scraped by a `ScrapeConfig`** (`scrape-etcd.yaml`): every node with k3s's etcd
  role, found through the Kubernetes API, at its private address, port 2381, as opened by
  `etcd-expose-metrics` in `k3s_config`, which binds to the node's own address only. The chart's
  own way renders an Endpoints object, which Argo CD does not manage. `kubeEtcd` stays enabled
  with its Service and ServiceMonitor off, because disabling it would drop the etcd alerts and
  dashboard too; the job name `kube-etcd` matches them. Each target's `instance` is set to the
  node name rather than adding a `node` label: the chart's etcd alerts group `without (instance)`, and with a `node` label
  every member was a group of its own, so one member down fired `etcdInsufficientMembers`
  (failover test, 2026-09-28).
- **node-exporter listens on 9101**, not its default 9100: Traefik's metrics entrypoint holds
  9100 on the same host network. Both are closed by the Hetzner firewall.
- **node-exporter reads text files** from `/var/lib/prometheus/node-exporter` on each node
  (`--collector.textfile.directory`, through the host root the chart mounts at `/host/root`),
  where [`ansible/roles/node_metrics`](../../../ansible/roles/node_metrics/README.md) writes
  numbers it cannot read itself - on 2026-12-01 the inotify instances per user and their limit, and the
  pending apt updates per origin.
- **node-exporter reads systemd** (`--collector.systemd`, off by default): the state of every
  service and timer on the node, over the host's system bus at
  `/host/root/run/dbus/system_bus_socket` (`DBUS_SYSTEM_BUS_ADDRESS`; listing units needs no
  privilege), and each service's restart count. Without it the chart's
  `NodeSystemdServiceFailed` and `NodeSystemdServiceCrashlooping` could never fire, so a failed
  `unattended-upgrades`, timer or crash-looping `k3s` went unnoticed (switched on 2026-11-23).
  Only services and timers - sockets, targets and paths would add series without a failure
  worth a page; about 150 units a node, some 4,000 series. Our
  `extraArgs` come after the chart's own `defaultArgs` (its two filesystem excludes; split
  out in prometheus-node-exporter 6.0, kube-prometheus-stack 94, 2026-12-10), so a chart
  upgrade keeps them without a copy here.
- **node-exporter skips the pods' veth interfaces** (`--collector.netclass.ignored-devices`,
  `--collector.netdev.device-exclude` in [`values.yaml`](values.yaml)): every short-lived veth
  the netclass collector read left kernel cache charged to node-exporter, so its memory grew
  without its work growing (prod-01 from 24 to 73 MiB in four days, 2026-12-08), and each one
  added series that nothing reads. The nodes' own interfaces are still reported.
- **The admission webhook's certificate comes from cert-manager**
  (`admissionWebhooks.certManager`), which removes the chart's Helm hook Jobs. The chart
  renders the webhooks without a `caBundle` and cert-manager's cainjector fills it in; since
  git never sets the field, Argo CD sees no difference and needs no `ignoreDifferences` - as
  with cert-manager's own webhook.

### Alerts

- **Alerts go to ntfy.sh, one topic, two priorities.** Alertmanager's webhook cannot set
  ntfy's priority header, so the priority goes into the topic URL, and there is one receiver
  per severity: `critical` at priority 5, everything else at 3, `info` nowhere (it stays in
  Grafana). ntfy's built-in `alertmanager` template formats the message. The URLs and token
  are assembled by the ExternalSecret `alertmanager-ntfy` from OpenBao `secret/ntfy` and read
  through `url_file`/`credentials_file`, so the topic - the secret on the free plan - never
  enters git or the Alertmanager config. Gatus, hetzner-watch and Keel's update messages go to
  the same topic directly, each with its own priority in its own configuration (Gatus' sits
  between the two), so the phone sees more than two levels; moving or renaming the topic means
  changing all of them.
- **Inhibit rules** silence an alert another explains: a higher severity of the same alert the
  lower ones, a volume's higher usage level its lower ones, and `ClamavDown` the alerts it
  causes; each rule's reason is the comment beside it in [`values.yaml`](values.yaml)
  (`alertmanager.config.inhibit_rules`).
- **An app that is down is critical after 4 minutes** (`AppDown`, [`rules.yaml`](rules.yaml),
  2026-12-31): a Deployment or StatefulSet without a single ready pod, in any namespace, repeated
  every hour. Before, a site that could not start raised only warnings and became loud after 2 hours,
  then with 43 messages in one night. The alerts that only follow from it, listed
  by name in the inhibit rules, are muted until 10 minutes after it (`AppRecentlyDown`), except in
  the namespaces that hold several apps; every other alert arrives as before. Argo CD's two
  alerts carry the app's own namespace for that
  ([`../argocd-integrations/rules.yaml`](../argocd-integrations/rules.yaml)).
- **A warning that lasts escalates** ([0056](../../../docs/adr/0056-alert-delivery-ntfy.md)):
  warnings repeat only every 4 hours at the lower priority, so one still firing after 2 hours
  raises `WarningUnresolved` (critical, [`rules.yaml`](rules.yaml)), which its own route in
  [`values.yaml`](values.yaml) sends every hour. It carries the warning's labels and its name in
  `warning`; the warning itself keeps arriving beside it. Alertmanager cannot change an alert's
  severity over time, hence a second alert from Prometheus' `ALERTS` series.
- **The Watchdog heartbeat**: the chart's always-firing `Watchdog` alert is routed to Gatus
  (receiver `watchdog`, the token from OpenBao `secret/gatus` through the ExternalSecret
  `alertmanager-ntfy`). Gatus alerts when the heartbeat stops arriving - Alertmanager down,
  Prometheus down, or its rules not evaluating.
- **Own alerts** ([`rules.yaml`](rules.yaml), the thresholds there): a node cordoned too long (a
  failed upgrade Job or a drain that cannot finish), a node waiting too long for its reboot
  (kured blocked by the MariaDB primary that could not be moved away, `../kured/README.md`), a
  server without a recent successful etcd snapshot upload or with a failed one, a k3s
  certificate close to expiry (k3s renews at start well before, so this means renewal failed), a
  user holding most of a node's inotify instance limit (`NodeInotifyInstancesHigh`), updates
  unattended-upgrades should have installed still pending (`NodeUpdatesPending`) or package
  lists not fetched (`NodePackageListsStale`), node-exporter's text files
  going stale or unreadable (`NodeTextfileStale`, `NodeTextfileScrapeError`), and node-exporter
  unable to read systemd (`NodeSystemdCollectorFailed`, which would otherwise silence the chart's
  two systemd alerts). Their descriptions say what to do. The
  missing-upload alert reads the age of each node's newest S3 snapshot from k3s's
  `ETCDSnapshotFile` records, not from k3s's upload counter: after a k3s restart the counter
  reappears only with the next upload, already at 1, and `increase()` reads that as none - it
  fired falsely after the failover test.
- **The components' own metrics** are scraped too (2026-09-30): Traefik through a PodMonitor
  (`components/traefik/pod-monitor.yaml`, port `metrics` 9100 on the host network),
  cert-manager's controller through a ServiceMonitor (`http-metrics` 9402), Argo CD through one
  ServiceMonitor in `components/argocd-integrations/` (every Argo CD metrics Service has the
  `part-of: argocd` label and a `metrics` port), Kyverno through its chart's
  `serviceMonitor.enabled` per controller. Prometheus takes monitors from every namespace
  without a release label (`*SelectorNilUsesHelmValues: false`). Each monitor or rule gets
  `SkipDryRunOnMissingResource=true` from the shared Component `shared/monitoring-sync-options`,
  since the CRD belongs to another Application (or, here, arrives in the same sync). Their
  alerts are in each component's README ([`../cert-manager/README.md`](../cert-manager/README.md),
  [`../argocd-integrations/README.md`](../argocd-integrations/README.md)). Their dashboards come
  from grafana.com by revision (`grafana.dashboards` in the values, at the top level next to the
  chart's own), downloaded at every Grafana start with `defaultCurlOptions: -sLf` - the chart's
  default `-k` skips the TLS check.
- **A stuck operator** (`rules.yaml`, 2026-11-02): `ControllerReconcileStuck` when an
  operator's queue has worked on one item for too long (warning). A stuck
  operator applies no changes and repairs nothing - for mariadb-operator that includes the
  failover - while everything it runs still looks healthy, so nothing else tells. The metric is
  controller-runtime's `workqueue_longest_running_processor_seconds`, from every operator that
  exports it: mariadb-operator, CloudNativePG, External Secrets, trust-manager, Argo CD (and the
  API server). Normal passes take seconds, at most 17 s over 2026-10-23..11-02; mariadb-operator
  once hung for hours at a time ([`../mariadb-operator/README.md`, "The operator is
  stuck"](../mariadb-operator/README.md#the-operator-is-stuck)). Not covered, since they do not
  export it: Kyverno, cert-manager, the Prometheus operator, KubeElasti, Reloader and Keel.
- **CronJobs alert on their last success, not on a failed Job** (`rules.yaml`, 2026-12-16):
  `CronJobNotSucceeding` fires when the last scheduled run has not succeeded, or the next one is
  overdue, for 90 minutes. The chart's `KubeJobFailed` is switched off and replaced by a copy for
  Jobs that no CronJob owns. It asks whether a failed Job exists, which says little about a CronJob:
  one failed run alerted for up to a day, or until someone deleted the Job, although the next runs
  succeeded - and became critical after two hours. In a lasting outage, on the other hand, each
  failed Job is soon replaced by the next, so its alert ended before it could escalate. Measured
  over the 30 days before: four single failures or short outages (hetzner-watch, matomo's `archive`)
  alerted for 3.5 to 23.7 hours, while four hours without a successful `archive` (2026-11-30) gave
  three alerts of under an hour each. The new rule would have fired once, for those four hours. The
  price is that a failed nightly run is reported after 90 minutes instead of 15.
- **"Failed to send" leaves out the heartbeat** (`rules.yaml`, 2026-11-17): the chart's
  `AlertmanagerFailedToSendAlerts` and `AlertmanagerClusterFailedToSendAlerts` are switched off
  and replaced by copies with `receiver_name!="watchdog"` (the label comes from Alertmanager's
  feature flag `receiver-name-in-metrics`). The Watchdog's webhook goes to Gatus, which stores in
  PostgreSQL; a Postgres switchover fails one delivery, enough for the 1 % threshold, and paged as
  critical. A heartbeat that really stops is Gatus' own alert.
- **Volume alerts at three levels** (`rules.yaml`): warning, critical, and critical again
  near full, each a separate alert so every level notifies once; inhibit rules in the
  Alertmanager config let a higher level silence the lower ones for the same PVC. Prometheus'
  own volume has only the highest level: it runs nearly full by design ("Storage and
  retention"). They replace
  the chart's `KubePersistentVolumeFillingUp` (disabled), which only warned at 15 % free when
  a trend predicted it full within four days.
- **Container memory** (`rules.yaml`, 2026-10-18; the chart has none of these): three alerts for
  every container with a limit; the fix is in its component's README (a higher limit, fewer
  php-fpm workers, a lower `memory_limit`, a smaller cache).
  - `ContainerMemoryNearLimit`: the memory the kernel cannot reclaim stays close to the limit
    (warning: raise the limit soon) or closer still (critical: the kill is near; it silences the
    warning through the inhibit rule) - briefly, since it should come before the kill. The limit
    counts all of the container's memory; at the limit the kernel drops file cache first and kills
    only when that is not enough - and without swap it can free neither anonymous nor shared memory.
    So the alert measures the working set minus the active file cache, which leaves anonymous,
    shared and kernel memory. The working set alone (until 2026-10-25) counted file cache: mariadb's
    primary sat at 91 % from the cache of its writes, at the limit thousands of times without a
    kill. RSS (2026-10-25..11-02) missed shared memory - PHP's OPcache, Postgres' `shared_buffers` -
    on cgroup v2 it is anonymous memory only. Highest over 2026-10-23..11-02: 75 % (mariadb's
    agent).
  - `ContainerMemoryPressure`: the container keeps waiting for memory (PSI) - its limit slows
    it down before it kills it; a longer wait than the first, since brief bursts of reclaim (a
    backup, an import) are harmless. Highest over those days: 0.25 %.
    Hitting the limit as such is no alert: containers with much file cache do it constantly
    (Postgres 2.2 million times in 10 days, unharmed), since the kernel fills the cache up to it.
  - `ContainerOOMKilled` for a restart that an OOM kill caused. A single kill only restarts the
    container - no crash loop, so nothing else would tell - but every request it was serving
    fails with it (arepazo's php-fpm, twice on 2026-10-04, noticed only by chance). Init
    containers too (since 2026-11-18): wp-cli in a WordPress site's `plugins` killed at a start
    otherwise only leaves the pod in `Init:CrashLoopBackOff`.
- **php-fpm of the PHP apps** (`php-fpm.yaml`; the metrics come from each app's
  `pod-monitor.yaml`, job `<namespace>/php-fpm`): `PhpFpmRequestsQueued` (requests waiting for a
  worker), `PhpFpmNoIdleWorker` (all busy) and `PhpFpmStatusDown` (php-fpm's status pool,
  which answers even while every worker is busy, does not answer; only the endpoint `metrics`,
  since a WordPress site's vulnerability check is scraped under the same job as `wordpress`).
  A slow spell like arepazo's ([its README](../arepazo/README.md#what-is-particular-to-it)) shows
  up as the first two; what the workers wait on is in the app's slow log. php-fpm does not report its pool
  size (`pm.max_children`), so neither alerts nor dashboard assume one: "no idle worker" is
  "at the limit", whatever the limit. The dashboard "php-fpm" (below) shows both.
- **WordPress' vulnerability check** (`wordpress.yaml`; the metrics come from each site's daily
  check, `kubernetes/charts/wordpress/README.md` "Vulnerability check"): `WordPressVulnerability`
  (warning), `WordPressVulnerabilityCritical` (a CVSS score rated Critical, or exploited in the
  wild per CISA's KEV list; to the phone), `WordPressPluginClosed` and
  `WordPressVulnerabilityCheckStale` (no fresh result, or a source unreachable at several checks
  in a row). Grouped by the affected item,
  not the pod, so a restart opens no new alert; a warning and a critical one never fire for the
  same finding, and they have different names so a critical one does not silence the site's other
  warnings (the inhibit rule matches on alertname). The first three keep firing a while after
  their finding last showed (`keep_firing_for`): one failed scrape resolved an alert and fired it
  again with a new start (arepazo, 2026-11-28), while a fixed item still clears shortly after the
  check.
- **A WordPress site without its object cache** (`wordpress.yaml`, `WordPressWithoutObjectCache`,
  after 15 minutes): it works but is slower
  (`kubernetes/charts/wordpress/README.md` "When Valkey is down").

### Grafana

- **Datasources**: the chart's Prometheus and Alertmanager, plus Loki and Tempo
  (`additionalDataSources`), linked both ways. A log line's `TraceId` (Traefik's JSON access
  log) becomes a link to the trace (a derived field on Loki); a trace's spans link to the logs
  around them (±5 minutes, filtered by trace ID), to their service's metrics and to the service
  map drawn from `traces_service_graph_*`. In the values the link is written `$${__value.raw}`,
  since Grafana's provisioning would read `${...}` as an environment variable.
- **Dashboards of our own** are JSON files in `dashboards/`, turned into ConfigMaps labelled
  `grafana_dashboard: "1"` by the `configMapGenerator` in `kustomization.yaml`; Grafana's
  sidecar loads them from every namespace:
  - "php-fpm" - per app the workers, queued requests, requests per second, slow requests and
    php-fpm's own log with the slow-log backtraces.
  - "Memory sizing" - per workload and container the memory request and limit set now next to
    what the sizing rule gives over a chosen window (7, 14 or 21 days; the rule is written down
    in [`../kyverno/README.md`](../kyverno/README.md#default-resources)), the ratio of the two
    (red below 0.8, orange above 1.5), the VPA recommender's target and bounds as a second opinion
    ([`../vertical-pod-autoscaler/README.md`](../vertical-pod-autoscaler/README.md)), the real
    memory and working set behind them, and one workload over time.
    It reads the series of `memory-sizing.yaml`, recording rules that fold a workload's pods into
    one series and map pods to workloads with the chart's kubernetes-mixin rule
    `namespace_workload_pod:kube_pod_owner:relabel`; a p95 over two weeks of the raw join would
    load Prometheus. Recorded since 2026-11-13, so the 14-day window is full from 2026-11-27 on;
    the 21-day one from 2026-12-04.
  - "Kubernetes audit" - who did what through the Kubernetes API: requests per person and address,
    shells into pods, secrets read, refused requests, changes, and the break-glass login
    ([`ansible/roles/k3s/README.md`, "Audit log"](../../../ansible/roles/k3s/README.md#audit-log)).

  A dashboard changed in Grafana's UI is lost on restart: change the JSON instead (Grafana's
  "Export" gives it).
- **Grafana's admin** comes from OpenBao `secret/grafana` through the ExternalSecret
  `grafana-admin`; the chart would otherwise generate a new random password on every render.
  It is the break-glass login since Grafana moved to `https://grafana.d3strukt0r.dev`.
- **Grafana logs in through Zitadel** (`auth.generic_oauth` in the values, the app in
  `tofu/zitadel/apps_grafana.tf`): PKCE and a client secret, so a stolen code is useless and
  nobody else can pose as Grafana. The secret is in OpenBao `secret/grafana-oidc` (1Password
  [`Zitadel | Prod | Grafana`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=t6mfzm6knwuye5fndcppyh35xe&h=my.1password.com)) and reaches
  Grafana as an environment variable (`envValueFrom`), since its configuration is a ConfigMap.
  `role_attribute_path` makes `infra-admin` from the `groups` claim `GrafanaAdmin`
  (server admin, which includes Admin of its organisation; `allow_assign_grafana_admin`), and
  `role_attribute_strict` refuses everyone else. Sign-out ends the Zitadel session too
  (`signout_redirect_url`). Only settings that differ from Grafana's defaults are written;
  new users are created at their first login (`allow_sign_up`, a default). The local admin
  login is the break-glass way in; besides Grafana's default lockout per username, failed
  logins lock out the visitor's address too (`security.disable_ip_address_login_protection:
  false`, off by default). That works since 2026-12-08, when Grafana started seeing the visitor
  rather than Cloudflare's or Traefik's address
  ([`../traefik/README.md`, "Client address and forwarded
  headers"](../traefik/README.md#client-address-and-forwarded-headers)).
- **Grafana traces its requests** (`tracing.opentelemetry.otlp.address` in `grafana.ini`) to the
  Alloy on its node, which redacts and forwards them to Tempo
  ([`../alloy/README.md`](../alloy/README.md)); a request through Traefik is one trace with
  Traefik's. Only the address is set: Grafana 13's defaults already trace every request (the
  `const` sampler with 1), over plain gRPC (`insecure`), with W3C propagation - tested in Docker
  on 2026-11-12. Its spans hold no SQL text (template names such as `resource_list.sql`), API
  paths and the logged-in user or service account (`subject`). Its start runs the database
  migrations, about 800 spans once.
- **What Grafana sends out** ([0057](../../../docs/adr/0057-no-personal-data-in-telemetry.md);
  `analytics`, `news`, `snapshots` and `plugins` in `grafana.ini`): usage reporting, the news
  feed and publishing snapshots to `snapshots.raintank.io` are off; the checks for Grafana and
  plugin updates stay, so the UI shows what is available. Its preinstalled plugins are downloaded
  from grafana.com at every start (its storage is an `emptyDir`); the Pyroscope app is disabled
  (`disable_plugins`), since no profiling backend runs - not downloaded, loaded or listed. The
  Logs, Traces and Metrics Drilldown apps and the Advisor stay.

Grafana is restarted by Reloader when Secret `grafana-admin` changes in OpenBao (environment
variables read at start; `grafana.annotations`, which the chart puts on all its Grafana objects -
Reloader only acts on the Deployment; [`../reloader/README.md`](../reloader/README.md)).

### kube-state-metrics and operator objects

- **kube-state-metrics also reads operator objects** (`customResourceState` in the values): the
  status conditions of `MariaDB` and `PhysicalBackup` become
  `kube_customresource_condition{customresource_kind, name, type, status, reason}`, valued with
  the condition's `lastTransitionTime`, for the MariaDB alerts; a `PointInTimeRecovery`'s
  `lastRecoverableTime` becomes `kube_customresource_last_recoverable_time{name}` (unix seconds,
  kube-state-metrics parses the RFC 3339 string), and `kube_customresource_pitr_ref{pitr}` (an
  info metric, value 1) names the one the MariaDB archives into, so the alert can ignore older,
  frozen ones. The mariadb-operator reports archiving and backups nowhere else. k3s's
  `ETCDSnapshotFile` records become `kube_customresource_etcd_snapshot_created{node, name,
  bucket}` (creation time; `bucket` only on the S3 copies), for the snapshot alert. The VPA
  recommender's figures (VPA objects from Goldilocks) become
  `kube_customresource_vpa_memory_recommendation{namespace, target_kind, target_name, container,
  bound}` (bytes; `bound` target, lowerBound or upperBound), for the dashboard "Memory sizing" -
  kube-state-metrics dropped its own VPA metrics in 2.9. Another kind
  is one more entry there plus its `list`, `watch` in `rbac.extraRules`; the config can be tried
  locally by running the kube-state-metrics image with `--custom-resource-state-only` against the
  break-glass kubeconfig (the image has no kubelogin; [`ansible/README.md`](../../../ansible/README.md#using-the-break-glass-kubeconfig)).
- **Its series keep a fixed `instance`** (`kube-state-metrics`, a relabeling in the values), not
  the pod's address: otherwise every restart started a second series per object, and for the next
  hour every join on `kube_pod_info` failed as many-to-many - Freelens' node graphs and Disk column
  showed nothing, and rules that join it failed to evaluate (2026-11-02). It runs as one replica,
  so there is one source; during a rollout Prometheus drops the few duplicate samples.

## Decisions

- [0011](../../../docs/adr/0011-memory-sizing.md) Sizing container memory: request from measured
  use, limit from the expected peak
- [0054](../../../docs/adr/0054-monitoring-stack.md) Metrics, logs and traces on a small cluster:
  the Prometheus and Grafana stack, single binaries on Object Storage
- [0055](../../../docs/adr/0055-alerts-from-exact-numbers.md) Alerting where no metric exists:
  only the source's exact figure, otherwise no alert
- [0056](../../../docs/adr/0056-alert-delivery-ntfy.md) Alert delivery that works when the cluster
  does not: ntfy, priority by severity
- [0057](../../../docs/adr/0057-no-personal-data-in-telemetry.md) Personal data in logs and
  traces: redacted before storage

## Runbooks

### Accessing the UIs

**Grafana** is at `https://grafana.d3strukt0r.dev` - "Sign in with Single Sign-On"; its local `admin`
(password in 1Password [`Grafana | Prod | Admin`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=25tqaghtajnc3efoop2ve6jfze&h=my.1password.com)) and the port-forward below
stay as break-glass. **Prometheus** is at `https://prometheus.d3strukt0r.dev` and
**Alertmanager** at `https://alertmanager.d3strukt0r.dev`, both behind the Zitadel gate
(`middleware-oauth2-proxy.yaml`, [`../oauth2-proxy/README.md`](../oauth2-proxy/README.md)),
since neither has a login of its own. Prometheus' address is its `externalUrl`, so the
"Source" link in an alert message opens the alert's query there; Alertmanager's is set
explicitly, as the chart would derive `http://`. All three by port-forward:

```shell
kubectl --context d3strukt0r-prod -n monitoring port-forward svc/kube-prometheus-stack-grafana 3000:80
kubectl --context d3strukt0r-prod -n monitoring port-forward svc/kube-prometheus-stack-prometheus 9090:9090
kubectl --context d3strukt0r-prod -n monitoring port-forward svc/kube-prometheus-stack-alertmanager 9093:9093
```

then `http://localhost:3000` (break-glass: user `admin`, password in 1Password [`Grafana | Prod | Admin`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=25tqaghtajnc3efoop2ve6jfze&h=my.1password.com)),
`http://localhost:9090` (Status → Targets shows every scrape) and `http://localhost:9093`
(firing alerts, silences).

### Before the first sync

Prometheus collects metrics, Grafana shows them, and Alertmanager sends alerts to
the phone through the ntfy topic from [Gatus](../gatus/README.md) - `critical` at priority 5,
`warning` at 3, `info` only in Grafana. It needs, before its first sync, `secret/ntfy` and
`secret/gatus` (see "Before the first sync" in [Gatus](../gatus/README.md#before-the-first-sync))
and Grafana's admin password:

1. Create a password item [`Grafana | Prod | Admin`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=25tqaghtajnc3efoop2ve6jfze&h=my.1password.com) in 1Password (username `admin`).
2. With the port-forward to OpenBao open:

   ```shell
   jq -n --arg p "$(op item get 'Grafana | Prod | Admin' --account my.1password.com --vault Private --fields password --reveal)" \
     'if ($p|length)==0 then error("empty value - 1Password lookup failed") else {"admin-password":$p} end' \
   | BAO_ADDR=http://127.0.0.1:8200 BAO_TOKEN="$(op item get 'OpenBao | Prod | Recovery keys & root token' --account my.1password.com --vault Private --fields credential --reveal)" \
     bao kv put secret/grafana -
   ```

   JSON on stdin rather than `key=value`: a generated password may start with `@`, and a
   failed lookup would otherwise store an empty value (see "Putting secret values in" in
   [`tofu/openbao/README.md`](../../../tofu/openbao/README.md#putting-secret-values-in)).

The client secret of Grafana's login goes into `secret/grafana-oidc`: ["An admin UI's client
secret"](../../../tofu/zitadel/README.md#an-admin-uis-client-secret).

After the first sync, the Watchdog on the status page turns green within two minutes, and
Gatus sends a "resolved" message if it had reported it down. While Gatus is unreachable,
Alertmanager reports the failed heartbeats as `AlertmanagerFailedToSendAlerts` after a few
minutes.

### Growing Prometheus' volume

The operator does not resize an existing volume. Grow the volume before pushing a larger
`retentionSize`, or Prometheus fills the old one:

1. Grow the PVC; the CSI driver enlarges the Hetzner volume and its filesystem while Prometheus
   runs:
   ```shell
   kubectl --context d3strukt0r-prod -n monitoring patch pvc prometheus-kube-prometheus-stack-prometheus-db-prometheus-kube-prometheus-stack-prometheus-0 -p '{"spec":{"resources":{"requests":{"storage":"20Gi"}}}}'
   ```
   `kubectl get pvc` shows the new capacity within a minute or two.
2. Push `storage` and `retentionSize` in `values.yaml`.
3. The operator replaces the StatefulSet itself, since its volume template cannot change in
   place (seen 2026-11-02); Prometheus restarts once for the new `retentionSize`. Check:
   ```shell
   kubectl --context d3strukt0r-prod -n monitoring get statefulset prometheus-kube-prometheus-stack-prometheus -o jsonpath='{.spec.volumeClaimTemplates[0].spec.resources.requests.storage}'
   ```

### When an alert arrives

Its message says what fired and where. The cluster's own alerts (`rules.yaml`) carry what to do
in their description; the chart's are explained in the
[runbooks](https://runbooks.prometheus-operator.dev/), which each alert links as `runbook_url`.
A known cause being worked on can be silenced in Alertmanager's UI
(`https://alertmanager.d3strukt0r.dev`, Silences → New Silence),
for a fixed time. A warning that has fired for 2 hours has escalated: silence it as well as
`WarningUnresolved` with `warning=<its alertname>` - or both at once with one silence on a label
they share, such as the namespace.

**A volume alert** (80 %, 90 %, 95 %) is answered by growing the volume: raise the PVC's
storage request - in the values or manifest that defines it, then push - and Hetzner resizes
it while it stays mounted. A volume can never shrink; going smaller means a new volume and
losing its data.

**Testing the path to the phone** - an alert that resolves itself after five minutes:

```shell
kubectl --context d3strukt0r-prod -n monitoring exec alertmanager-kube-prometheus-stack-alertmanager-0 -c alertmanager -- \
  amtool alert add TestAlert severity=warning --annotation=summary="Test from the README" \
  --end="$(date -u -v+5M +%Y-%m-%dT%H:%M:%SZ)" --alertmanager.url=http://localhost:9093
```
