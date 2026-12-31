# kubernetes

## Purpose

What runs on the cluster, deployed by Argo CD from this directory on `master`. Every component
documents itself in its own `README.md` - design, what each setting that differs from upstream
is for with a link to its file (the value and its reason sit beside it there,
[ADR 0001](../docs/adr/0001-one-fact-one-home.md)), and its runbooks; this file is the overview.
Before changing a component, read its README, and update it in the same change.

## Design

### Layout

```
kubernetes/
├── clusters/                  # what runs where - one directory per cluster
│   └── prod/
│       ├── root.yaml          # syncs this directory - itself and every sibling
│       ├── private.yaml       # syncs Team-MaRo/infrastructure-private, what must not be public
│       ├── argocd.yaml        # Argo CD managing its own installation
│       ├── argocd-integrations.yaml  # its webhook secret, private repository access, monitors
│       ├── hcloud-csi.yaml    # persistent volumes
│       ├── openbao.yaml       # the secret store: Helm chart (patch range) here, values in components/
│       ├── external-secrets.yaml  # delivers OpenBao values as Kubernetes Secrets
│       ├── system-upgrade-controller.yaml  # upgrades k3s on the nodes
│       ├── kured.yaml             # reboots nodes after kernel updates
│       ├── descheduler.yaml       # moves pods back onto emptied nodes: chart (patch range) here
│       ├── kyverno.yaml           # policies: chart (patch range) here, values and policies in components/
│       ├── cert-manager.yaml      # certificates from Let's Encrypt
│       ├── traefik.yaml           # k3s's Traefik: DaemonSet on the ingress nodes' host network
│       ├── gatus.yaml             # the public status page and the alerting heartbeat
│       ├── hetzner-watch.yaml     # reports changes in the Hetzner Cloud API to ntfy
│       ├── mailomat-watch.yaml    # copies mailomat's events into Loki, alerts on lost mail
│       ├── domain-redirects.yaml  # d3st.dev, d3st.org, d3strukt0r.me to d3strukt0r.dev
│       ├── cap.yaml               # the captcha service for every app's forms
│       ├── clamav.yaml            # the shared virus scanner for uploads
│       ├── kube-prometheus-stack.yaml  # metrics and alerts: chart (patch range) here, values in components/
│       ├── loki.yaml              # log storage: chart (patch range) here, values in components/
│       ├── tempo.yaml             # trace storage: chart (patch range) here, values in components/
│       ├── alloy.yaml             # log collection and traces' entry on every node: chart (patch range) here
│       ├── mariadb-operator-crds.yaml  # the operator's CRDs - never pruned
│       ├── mariadb-operator.yaml  # the operator running the app database
│       ├── rabbitmq-operators.yaml  # RabbitMQ's two operators: pinned manifests, CRDs - never pruned
│       ├── rabbitmq.yaml          # the shared AMQP broker itself
│       ├── mariadb.yaml           # the app database itself
│       ├── cloudnative-pg.yaml    # the PostgreSQL operator and its backup plugin: charts (patch ranges) here
│       ├── postgres.yaml          # the shared PostgreSQL itself
│       ├── zitadel.yaml           # the identity provider (SSO)
│       ├── oauth2-proxy.yaml      # the Zitadel login gate for UIs without a login of their own
│       ├── phpmyadmin.yaml        # the shared MariaDB's web UI
│       ├── pgadmin.yaml           # the shared PostgreSQL's web UI
│       ├── reloader.yaml          # restarts apps on changed Secrets: chart (patch range) here, values in components/
│       ├── trust-manager.yaml     # the databases' CAs in the apps' namespaces: chart (patch range) here
│       ├── keel.yaml              # rolls out new images under floating tags: chart (patch range) here
│       ├── valkey-cache.yaml      # the shared cache, a database per app
│       ├── valkey-state.yaml      # the shared state (sessions, locks) on a volume, a database per app
│       ├── zot.yaml               # the container registry: chart (patch range) here, values in components/
│       ├── spegel.yaml            # layer sharing between the nodes: chart (patch range, OCI) here, values in components/
│       ├── wedding-manuele-robine.yaml  # the wedding website
│       ├── rubynnn-portfolio.yaml  # the old WordPress portfolio: the WordPress chart and its values
│       ├── arepazo.yaml       # the WooCommerce shop: the WordPress chart and its values
│       ├── wundexpertinplus.yaml  # the old Wund Expertin Plus site: the WordPress chart and its values
│       ├── d3strukt0r-portfolio.yaml  # the WordPress portfolio: the WordPress chart and its values
│       ├── weleda-webcenter-text-export.yaml  # the Web Center text converter
│       ├── matomo.yaml            # web analytics for every site
│       ├── kubeelasti.yaml        # scale to zero: chart (patch range) here, values in components/
│       ├── vertical-pod-autoscaler.yaml  # VPA's recommendations only: chart (patch range) here
│       ├── goldilocks.yaml        # a VPA object per workload and their page: chart (patch range) here
│       ├── cluster-rbac.yaml      # cluster-wide rights for kubectl logins through Zitadel
│       ├── priority-classes.yaml  # the cluster's PriorityClasses
│       ├── coredns.yaml           # two replicas for k3s's CoreDNS
│       ├── etcd-snapshots.yaml    # syncs the subdirectory below
│       └── etcd-snapshots/        # prod-only: the S3 settings k3s uploads snapshots with
├── charts/                    # charts of our own, rendered from master
│   ├── cloudflare-only/       # what every proxied route needs: only Cloudflare, the visitor's address, a rate limit, the upload scan; a subchart, and files/ for Kustomize
│   └── wordpress/             # every WordPress site; the sites' values are in components/
├── shared/                    # Kustomize Components a component lists under components:
│   ├── external-secret-defaults/  # the openbao store and the refresh interval for every ExternalSecret
│   ├── monitoring-sync-options/   # SkipDryRunOnMissingResource for every monitor and rule
│   └── valkey-acl-sync/       # the scripts of both Valkeys' sidecar that applies users while they run
└── components/                # how each component is deployed, shared by clusters
    ├── argocd/                # pinned upstream install.yaml plus patches
    │   ├── kustomization.yaml
    │   ├── namespace.yaml
    │   ├── ingress.yaml       # UI and API behind Traefik
    │   └── patches/           # argocd-cm (Zitadel login), RBAC, plain HTTP, Dex removed, memory, webhook secret
    ├── argocd-integrations/   # what Argo CD needs from other components' CRDs
    │   ├── kustomization.yaml
    │   └── external-secrets.yaml  # the GitHub webhook secret
    ├── hcloud-csi/            # Hetzner's CSI driver, its Helm chart on a patch range
    │   └── values.yaml        # Helm values: reclaimPolicy Retain, memory per container
    ├── openbao/
    │   ├── values.yaml        # Helm values: one replica, Raft storage, static seal, Ingress
    │   └── kustomization.yaml
    ├── external-secrets/
    │   ├── values.yaml            # Helm values: memory
    │   ├── kustomization.yaml
    │   └── cluster-secret-store.yaml  # the store named openbao
    ├── traefik/
    │   ├── kustomization.yaml
    │   ├── helmchartconfig.yaml   # values merged into k3s's bundled Traefik, the dashboard
    │   ├── certificate.yaml       # traefik.d3strukt0r.dev
    │   ├── middleware-oauth2-proxy.yaml  # the Zitadel gate for the dashboard
    │   ├── rules.yaml             # the upload scan's alerts: malware found, many refused
    │   └── plugins/               # our Traefik plugins (Go, with tests):
    │       ├── upload-scan/       # uploads to clamd; compare/ checks it against PHP
    │       └── cloudflare-client-ip/  # the visitor's address from CF-Connecting-IP
    ├── cert-manager/
    │   ├── values.yaml            # Helm values (chart on a patch range)
    │   ├── kustomization.yaml
    │   ├── external-secret.yaml   # the two Cloudflare tokens from OpenBao
    │   └── cluster-issuers.yaml   # letsencrypt-staging and letsencrypt
    ├── kured/
    │   ├── values.yaml            # Helm values (chart on a patch range): the reboot window
    │   └── kustomization.yaml
    ├── descheduler/
    │   ├── values.yaml            # Helm values: the morning schedule, only LowNodeUtilization, protections
    │   ├── kustomization.yaml
    │   └── namespace.yaml
    ├── kyverno/
    │   ├── values.yaml            # Helm values
    │   ├── kustomization.yaml
    │   ├── default-resources.yaml # LimitRange for every app namespace
    │   ├── allowed-registries.yaml # images only from known registries
    │   └── rbac-limitranges.yaml  # lets Kyverno create LimitRanges
    ├── system-upgrade-controller/
    │   ├── kustomization.yaml     # pinned release manifests
    │   └── plan.yaml              # which k3s version, when, one node at a time
    ├── kube-prometheus-stack/
    │   ├── values.yaml            # Helm values: k3s scrape targets, retention, ntfy routing
    │   ├── kustomization.yaml
    │   ├── external-secrets.yaml  # ntfy URLs and token, Grafana's admin, from OpenBao
    │   ├── scrape-etcd.yaml       # etcd's metrics, servers found from the nodes
    │   ├── rules.yaml             # this cluster's own alerts
    │   └── middleware-oauth2-proxy.yaml  # the Zitadel gate for Prometheus and Alertmanager
    ├── loki/
    │   ├── values.yaml            # Helm values: one instance, S3, retention
    │   ├── kustomization.yaml
    │   └── external-secret.yaml   # its S3 key from OpenBao
    ├── tempo/
    │   ├── values.yaml            # Helm values: one instance, S3, retention, metrics generator
    │   ├── kustomization.yaml
    │   ├── namespace.yaml
    │   ├── external-secret.yaml   # its S3 key from OpenBao
    │   └── rules.yaml             # alerts: no spans, bucket errors, failing blocks and remote write
    ├── mariadb-operator/
    │   └── values.yaml            # Helm values: securityContexts, cert-manager, images
    ├── rabbitmq-operators/
    │   ├── kustomization.yaml     # both operators: no CPU limits, measured memory
    │   ├── cluster-operator/      # its pinned release manifest
    │   ├── topology-operator/     # its pinned release manifest, minus the shared namespace
    │   └── patches/               # resources; the topology operator's trust in the broker's CA
    ├── rabbitmq/
    │   ├── kustomization.yaml
    │   ├── namespace.yaml         # labelled for the broker's CA (trust-manager)
    │   ├── tls.yaml               # its own CA and server certificate (cert-manager)
    │   ├── ca-reader.yaml         # trust-manager may read the CA certificate
    │   ├── rabbitmq-cluster.yaml  # one node, TLS only, Zitadel login for the UI, restricted PSS
    │   ├── ingress.yaml           # rabbitmq.d3strukt0r.dev; Traefik verifies the broker's certificate
    │   ├── network-policy.yaml    # AMQPS only for labelled namespaces; Traefik per node (Kyverno)
    │   ├── pod-monitor.yaml       # /metrics and two per-queue families, over TLS
    │   └── rules.yaml             # alerts: down, memory/disk alarm, queues without consumer, backlog, unacked
    ├── mariadb/
    │   ├── kustomization.yaml
    │   ├── mariadb.yaml           # primary + replica, the failover settings
    │   ├── backups.yaml           # daily physical backup, binary log archiving, replica rebuild
    │   ├── flush-binlogs.yaml     # closes the active binary log on a schedule, for archiving
    │   ├── backup-after-switchover.yaml  # a backup after every switch of the primary
    │   ├── external-secrets.yaml  # root/replication passwords and the S3 key from OpenBao
    │   ├── s3-ca.yaml             # the roots Hetzner's S3 certificate chains to
    │   └── rules.yaml             # alerts: no ready primary, broken or lagging replication
    ├── cloudnative-pg/
    │   ├── values.yaml            # Helm values: two replicas, memory, monitoring
    │   └── plugin-values.yaml     # the Barman Cloud plugin: quick move off a dead node
    ├── postgres/
    │   ├── kustomization.yaml
    │   ├── cluster.yaml           # primary + replica, synchronous replication
    │   ├── admin-role.yaml        # the superuser role `admin` for people
    │   ├── backups.yaml           # the object store, WAL archiving, the nightly base backup
    │   ├── external-secrets.yaml  # the S3 key from OpenBao
    │   ├── pod-monitor.yaml       # the instances' metrics
    │   └── rules.yaml             # alerts: no ready primary, replication, archiving, backups
    ├── zitadel/
    │   ├── values.yaml            # Helm values: domain, database, first admin, securityContexts
    │   ├── kustomization.yaml
    │   ├── database.yaml          # its role and database, in the postgres namespace
    │   ├── external-secrets.yaml  # masterkey, first admin password, database password
    │   ├── certificates.yaml      # auth.d3strukt0r.dev, and the login page's key pair
    │   └── groups-webhook.yaml    # adds the flat `groups` claim to Zitadel's tokens
    ├── oauth2-proxy/
    │   ├── values.yaml            # Helm values: Zitadel, allowed group, cookie domain
    │   ├── kustomization.yaml
    │   └── external-secrets.yaml  # client and cookie secret from OpenBao
    ├── kubeelasti/
    │   └── values.yaml            # Helm values: Prometheus address, queue, timeout
    ├── vertical-pod-autoscaler/
    │   ├── values.yaml            # Helm values: recommender only, floors, Pod Security
    │   ├── kustomization.yaml
    │   └── namespace.yaml
    ├── goldilocks/
    │   ├── values.yaml            # Helm values: on by default, no Jobs, no cost calls, Ingress
    │   ├── kustomization.yaml
    │   ├── namespace.yaml
    │   └── middleware-oauth2-proxy.yaml  # the Zitadel gate's copy for this namespace
    ├── cluster-rbac/
    │   ├── kustomization.yaml
    │   └── infra-admin.yaml       # Zitadel's infra-admin group is cluster-admin
    ├── priority-classes/
    │   ├── kustomization.yaml
    │   └── stateful-core.yaml     # the databases and OpenBao, evicted last
    ├── coredns/
    │   ├── kustomization.yaml
    │   ├── replicas.yaml          # partial: only k3s's Deployment's replica count
    │   └── pdb.yaml               # a drain evicts one pod at a time
    ├── alloy/
    │   ├── values.yaml            # Helm values: the collection pipeline, the upload scan's counter
    │   ├── kustomization.yaml
    │   └── clusterrole.yaml       # only what the pipeline reads
    ├── cap/
    │   ├── kustomization.yaml     # settings.json becomes the ConfigMap cap
    │   ├── settings.json          # Cap's instance settings, applied at every start
    │   ├── namespace.yaml
    │   ├── external-secrets.yaml  # the admin key, the Valkey address and user from OpenBao
    │   ├── deployment.yaml
    │   ├── service.yaml
    │   ├── middleware-oauth2-proxy.yaml  # the Zitadel gate's copy for this namespace
    │   ├── ingress.yaml           # the dashboard, behind the gate
    │   ├── ingress-route.yaml     # what is public: a site key's three calls, the MCP server
    │   └── rules.yaml             # the alert for refused visitors
    ├── gatus/
    │   ├── kustomization.yaml     # config.yaml becomes the ConfigMap gatus
    │   ├── config.yaml            # what is checked, the Watchdog heartbeat, ntfy
    │   ├── namespace.yaml
    │   ├── deployment.yaml        # one replica, pinned image, read-only
    │   ├── database.yaml          # its role and database, in the postgres namespace
    │   ├── external-secrets.yaml  # ntfy, the heartbeat token, the database password
    │   ├── service.yaml
    │   └── ingress.yaml           # status.d3strukt0r.dev, public, no login
    ├── hetzner-watch/
    │   ├── kustomization.yaml     # watch.py becomes the ConfigMap hetzner-watch
    │   ├── watch.py               # what is watched; sends only changes to ntfy
    │   ├── namespace.yaml
    │   ├── rbac.yaml              # may only create, read and replace its state ConfigMap
    │   ├── external-secrets.yaml  # the read-only Hetzner token, ntfy
    │   └── cronjob.yaml           # its schedule
    ├── mailomat-watch/
    │   ├── kustomization.yaml     # watch.py becomes the ConfigMap mailomat-watch
    │   ├── watch.py               # new events into the log, counted for alerts
    │   ├── namespace.yaml
    │   ├── rbac.yaml              # its state ConfigMap, and listing the apps' token Secrets here
    │   ├── external-secrets.yaml  # the tokens of the shared domains; apps bring their own
    │   ├── deployment.yaml        # one pod, its polling loop and metrics
    │   ├── pod-monitor.yaml
    │   └── rules.yaml             # MailomatMailLost, MailomatWatchStale
    ├── domain-redirects/
    │   ├── kustomization.yaml
    │   ├── namespace.yaml
    │   ├── certificate.yaml       # the redirected names, so Cloudflare can leave flexible
    │   ├── middleware-redirect.yaml  # 302 to d3strukt0r.dev, path kept
    │   └── ingress-route.yaml     # one route for HTTPS, one for HTTP; no pods
    ├── clamav/
    │   ├── kustomization.yaml     # clamd.conf and freshclam.conf become the ConfigMap clamav
    │   ├── namespace.yaml
    │   ├── external-secrets.yaml  # the key to its private bucket
    │   ├── deployment.yaml        # clamd, freshclam, exporter; signatures kept in its bucket
    │   ├── service.yaml
    │   ├── network-policy.yaml    # only Traefik (per ingress node, Kyverno) and Prometheus
    │   ├── pod-monitor.yaml
    │   └── rules.yaml             # clamd down, signatures stale
    ├── phpmyadmin/
    │   ├── kustomization.yaml
    │   ├── namespace.yaml
    │   ├── database.yaml          # its configuration storage and control user, in the mariadb namespace
    │   ├── external-secrets.yaml  # the control user's password
    │   ├── deployment.yaml        # one replica, php-fpm (Debian) + nginx as www-data, Keel on the 5.x line
    │   ├── default.conf           # nginx: only the four entry points reach PHP, the upload size
    │   ├── php-fpm.conf           # php-fpm beside the image's: stop timeout, worker recycling
    │   ├── php.ini                # errors into the log, not the page (the image loads no php.ini)
    │   ├── service.yaml
    │   ├── middleware-oauth2-proxy.yaml  # the Zitadel gate
    │   └── ingress.yaml
    ├── pgadmin/
    │   ├── kustomization.yaml     # config_system.py and servers.json become the ConfigMap pgadmin
    │   ├── config_system.py       # the Zitadel login, cookie settings
    │   ├── servers.json           # the shared server "PostgreSQL"
    │   ├── namespace.yaml
    │   ├── database.yaml          # its configuration database and role, in the postgres namespace
    │   ├── external-secrets.yaml  # the configuration database's URI, the internal user's password
    │   ├── deployment.yaml        # one replica, pinned image, no volume
    │   ├── service.yaml
    │   └── ingress.yaml           # no gate: pgAdmin logs in through Zitadel itself
    ├── reloader/
    │   ├── values.yaml            # Helm values: annotations strategy, watched namespaces, securityContext
    │   ├── kustomization.yaml
    │   └── namespace.yaml
    ├── trust-manager/
    │   ├── values.yaml            # Helm values: its own trust namespace
    │   ├── kustomization.yaml
    │   ├── namespace.yaml
    │   ├── ca-copies.yaml         # the two CA certificates copied into its trust namespace
    │   ├── bundles.yaml           # postgres-ca and mariadb-ca for labelled namespaces
    │   └── service-monitor.yaml
    ├── keel/
    │   ├── values.yaml            # Helm values: polling, RBAC without Secrets, securityContext
    │   ├── kustomization.yaml
    │   ├── namespace.yaml
    │   ├── external-secrets.yaml  # the ntfy URL for its notifications
    │   └── service-monitor.yaml
    ├── valkey-cache/
    │   ├── kustomization.yaml     # valkey.conf becomes the ConfigMap valkey-cache; Valkey's pinned tag; acl-sync
    │   ├── valkey.conf            # the memory cap, least recently used keys go, nothing on disk, users from acl-sync's aclfile
    │   ├── namespace.yaml
    │   ├── external-secrets.yaml  # the users: default off, the exporter, one per app and database
    │   ├── deployment.yaml        # one replica, read-only, the exporter beside it (acl-sync from shared/)
    │   ├── service.yaml
    │   ├── network-policy.yaml    # only labelled namespaces, metrics only from Prometheus
    │   ├── pod-monitor.yaml
    │   └── rules.yaml             # alerts: down, refused connections, an app's user refused
    ├── valkey-state/
    │   ├── kustomization.yaml     # valkey.conf becomes the ConfigMap valkey-state; Valkey's pinned tag; acl-sync
    │   ├── valkey.conf            # the memory cap, nothing evicted, every write on disk before it is confirmed, users from acl-sync's aclfile
    │   ├── external-secrets.yaml  # the users: default off, the exporter; the apps bring their own
    │   ├── statefulset.yaml       # one replica on a volume, the exporter beside it (acl-sync from shared/)
    │   ├── service.yaml
    │   ├── network-policy.yaml    # only labelled namespaces, metrics only from Prometheus
    │   ├── pod-monitor.yaml
    │   └── rules.yaml             # alerts: down, memory near maxmemory, disk writes failing, refused connections, an app's user refused
    ├── wedding-manuele-robine/
    │   ├── kustomization.yaml
    │   ├── namespace.yaml         # exempt from restricted Pod Security (root images, TODO)
    │   ├── database.yaml          # its database and user, in the mariadb namespace
    │   ├── external-secrets.yaml  # app secrets, database URL, S3 key, JWT keys, Maps key
    │   ├── api.yaml               # the Symfony API and its Service
    │   ├── pwa.yaml               # the website and its Service
    │   └── ingresses.yaml         # Ingresses for the four names
    ├── rubynnn-portfolio/
    │   └── values.yaml            # the WordPress chart's values: old.robines.space, its plugins
    ├── arepazo/
    │   └── values.yaml            # the WordPress chart's values: www.arepazo.ch, the shop's plugins
    ├── wundexpertinplus/
    │   └── values.yaml            # the WordPress chart's values: old.wundexpertinplus.com, its plugins
    ├── d3strukt0r-portfolio/
    │   └── values.yaml            # the WordPress chart's values: old.d3strukt0r.dev, its plugins
    ├── weleda-webcenter-text-export/
    │   └── deployment.yaml        # the converter's server, its Service and Ingress beside it
    ├── matomo/
    │   ├── kustomization.yaml
    │   ├── deployment.yaml        # php-fpm and nginx, assembled by prepare.sh at every start
    │   ├── cronjob-archive.yaml   # builds the reports on a schedule
    │   ├── cronjob-geoip.yaml     # the monthly DB-IP city database into its bucket
    │   └── common.config.ini.php  # Matomo's settings beside its defaults
    ├── zot/
    │   ├── values.yaml            # Helm values: config from a Secret, non-root, the S3 key as env
    │   ├── kustomization.yaml
    │   ├── external-secrets.yaml  # config.json as a template, the S3 key, its user in valkey-state
    │   ├── ingress.yaml           # registry.d3strukt0r.dev, DNS-only, /v2 and /zot only
    │   ├── middleware-rate-limit.yaml  # its own limit per connection address
    │   ├── middleware-drop-cf-connecting-ip.yaml  # deletes the client's own CF-Connecting-IP
    │   ├── service-monitor.yaml
    │   └── rules.yaml             # alert: down
    └── spegel/
        ├── values.yaml            # Helm values: k3s's containerd paths, every tag refused, no containerd config of its own
        ├── kustomization.yaml
        ├── namespace.yaml
        └── pod-monitor.yaml       # served layers and lookups per node
```

| Component | What it is |
|---|---|
| [`argocd`](components/argocd/README.md) | Argo CD managing its own installation; pruning, bootstrap, upgrades, its UI |
| [`argocd-integrations`](components/argocd-integrations/README.md) | Argo CD's webhook secret and metrics monitors |
| [`hcloud-csi`](components/hcloud-csi/README.md) | Persistent volumes on Hetzner Volumes; released volumes |
| [`openbao`](components/openbao/README.md) | The secret store: seal, recovery keys, snapshots, restore |
| [`external-secrets`](components/external-secrets/README.md) | Delivers OpenBao values as Kubernetes Secrets |
| [`system-upgrade-controller`](components/system-upgrade-controller/README.md) | Upgrades k3s on the nodes |
| [`kured`](components/kured/README.md) | Reboots nodes after kernel updates |
| [`descheduler`](components/descheduler/README.md) | Once a morning, moves pods from full nodes onto the one a reboot night left empty |
| [`kyverno`](components/kyverno/README.md) | Default resources (LimitRange), allowed registries, routes only through Cloudflare |
| [`traefik`](components/traefik/README.md) | k3s's Traefik on the ingress nodes' host network, the dashboard |
| [`cert-manager`](components/cert-manager/README.md) | Certificates from Let's Encrypt over DNS-01 |
| [`gatus`](components/gatus/README.md) | The public status page and the alerting heartbeat |
| [`hetzner-watch`](components/hetzner-watch/README.md) | A look at the Hetzner Cloud API every 5 minutes; tells ntfy only what changed (server type availability, deprecations, blocked IPs, rescue mode, traffic) |
| [`mailomat-watch`](components/mailomat-watch/README.md) | Copies every mailomat event (all sending domains) into Loki for 30 days; alerts when a mail is lost or the events stop arriving |
| [`cap`](components/cap/README.md) | The captcha service for every app's forms: a puzzle for the browser, a site key per app |
| [`clamav`](components/clamav/README.md) | The shared virus scanner that Traefik hands uploads to |
| [`domain-redirects`](components/domain-redirects/README.md) | Whole domains redirected to another by Traefik (`d3st.dev`, `d3st.org`, `d3strukt0r.me` to `d3strukt0r.dev`) |
| [`kube-prometheus-stack`](components/kube-prometheus-stack/README.md) | Prometheus, Alertmanager, Grafana; the cluster's own alerts |
| [`loki`](components/loki/README.md) | Log storage in Object Storage, 30 days |
| [`tempo`](components/tempo/README.md) | Trace storage in Object Storage, 30 days; metrics from traces into Prometheus |
| [`alloy`](components/alloy/README.md) | Log collection on every node; receives traces and forwards them to Tempo; counts the upload scan's lines for its alerts |
| [`mariadb-operator`](components/mariadb-operator/README.md) | The operator running the app database |
| [`rabbitmq-operators`](components/rabbitmq-operators/README.md) | RabbitMQ's operators: the broker from a RabbitmqCluster, vhosts and users as objects in Git |
| [`rabbitmq`](components/rabbitmq/README.md) | The shared AMQP broker: a vhost and user per app, TLS only, the UI with Zitadel login |
| [`mariadb`](components/mariadb/README.md) | The shared MariaDB: failover, backups, restore runbooks |
| [`cloudnative-pg`](components/cloudnative-pg/README.md) | The PostgreSQL operator and its backup plugin |
| [`postgres`](components/postgres/README.md) | The shared PostgreSQL: adding an app, failover, restore runbooks |
| [`zitadel`](components/zitadel/README.md) | The identity provider (SSO) |
| [`oauth2-proxy`](components/oauth2-proxy/README.md) | The Zitadel login gate for UIs without a login of their own |
| [`phpmyadmin`](components/phpmyadmin/README.md) | The shared MariaDB's web UI, behind the Zitadel gate |
| [`pgadmin`](components/pgadmin/README.md) | The shared PostgreSQL's web UI, with its own Zitadel login |
| [`reloader`](components/reloader/README.md) | Restarts apps when a Secret or ConfigMap they read at start changes |
| [`trust-manager`](components/trust-manager/README.md) | The databases' CA certificates as ConfigMaps in the namespaces that ask for them |
| [`keel`](components/keel/README.md) | Rolls out new images under floating tags without a commit |
| [`valkey-cache`](components/valkey-cache/README.md) | The shared cache (Valkey): a database per app, the WordPress object cache |
| [`valkey-state`](components/valkey-state/README.md) | The shared state (Valkey) on a volume: sessions, locks, zot's logins, Cap's site keys |
| [`zot`](components/zot/README.md) | The container registry `registry.d3strukt0r.dev`: the mirror, our own images where decided per image |
| [`spegel`](components/spegel/README.md) | Image layers from the other nodes, by digest; tags always from zot |
| [`wedding-manuele-robine`](components/wedding-manuele-robine/README.md) | The wedding website (moved from prod-old) |
| [`rubynnn-portfolio`](components/rubynnn-portfolio/README.md) | The old WordPress portfolio at old.robines.space (moved from prod-old), from the WordPress chart |
| [`arepazo`](components/arepazo/README.md) | The WooCommerce shop at www.arepazo.ch (moved from prod-old), from the WordPress chart |
| [`wundexpertinplus`](components/wundexpertinplus/README.md) | The old Wund Expertin Plus site at old.wundexpertinplus.com (from prod-old's last backup), from the WordPress chart |
| [`d3strukt0r-portfolio`](components/d3strukt0r-portfolio/README.md) | The WordPress portfolio at old.d3strukt0r.dev (a fresh install), from the WordPress chart |
| [`weleda-webcenter-text-export`](components/weleda-webcenter-text-export/README.md) | Esko Web Center's XML exports as plain-text leaflets (moved from a Cloudflare Worker) |
| [`matomo`](components/matomo/README.md) | Web analytics for every site at matomo.d3strukt0r.dev, with its own Zitadel login |
| [`kubeelasti`](components/kubeelasti/README.md) | Scale to zero; letting an app sleep |
| [`vertical-pod-autoscaler`](components/vertical-pod-autoscaler/README.md) | VPA's recommended requests per container, a second opinion next to our sizing rule; changes nothing |
| [`goldilocks`](components/goldilocks/README.md) | A VPA object per workload and the page showing VPA's numbers at goldilocks.d3strukt0r.dev, behind the Zitadel gate |
| [`cluster-rbac`](components/cluster-rbac/README.md) | Cluster-wide rights for kubectl logins through Zitadel |
| [`priority-classes`](components/priority-classes/README.md) | `stateful-core`: the shared databases and OpenBao, evicted last under memory pressure |
| [`coredns`](components/coredns/README.md) | Two replicas of k3s's CoreDNS on two nodes, and a drain that never evicts both |
| [`clusters/prod/etcd-snapshots`](clusters/prod/etcd-snapshots/README.md) | prod-only: the S3 settings k3s uploads etcd snapshots with; restore |
| [`charts/wordpress`](charts/wordpress/README.md) | The WordPress chart every site uses: values, design, rolling out a chart change, adding a site |
| [`charts/cloudflare-only`](charts/cloudflare-only/README.md) | The Middleware every proxied route puts first: only Cloudflare, the visitor's address, a rate limit per visitor, the upload scan |
| [`shared/external-secret-defaults`](shared/external-secret-defaults/README.md) | The Kustomize Component giving every ExternalSecret its store and refresh interval |
| [`shared/monitoring-sync-options`](shared/monitoring-sync-options/README.md) | The Kustomize Component giving every monitor and rule its Argo CD sync option |
| [`shared/valkey-acl-sync`](shared/valkey-acl-sync/README.md) | The Kustomize Component with the sidecar scripts that apply both Valkeys' users while they run |

Where upstream publishes a Helm chart, the cluster's Application names the chart with a patch
range (`~X.Y.Z`, "Chart versions" in
[`components/argocd/README.md`](components/argocd/README.md#chart-versions)), so its patch releases arrive
by themselves, and reads its values from `components/<app>/values.yaml` through a second source.
A component is Kustomize over a pinned upstream manifest only where upstream has no chart
(system-upgrade-controller) or a reason demands it (Argo CD's bootstrap).
An app type with several instances gets a chart of our own under `charts/`, rendered from
`master` for each instance's Application, with its values from `components/<app>/values.yaml`
the same way ([`charts/wordpress/README.md`](charts/wordpress/README.md)).
What many components repeat lives once as a Kustomize Component under `shared/`, which a
component's `kustomization.yaml` lists under `components:`
([`shared/external-secret-defaults/README.md`](shared/external-secret-defaults/README.md)).
An object every app needs a copy of lives in a chart instead: `charts/cloudflare-only`, which our
charts import as a subchart and a Kustomize directory lists as `../../charts/cloudflare-only/files`
under `resources:` ([`charts/cloudflare-only/README.md`](charts/cloudflare-only/README.md)).

`clusters/<name>/` decides what runs where, `components/<app>/` holds how - "Clusters and
components" in
[`components/argocd/README.md`](components/argocd/README.md#clusters-and-components), which also
covers a cluster that needs something different.

- **Adding a component** means a directory under `components/` with its own `README.md`, and
  one Application file in each cluster directory that should run it. If the app reads a Secret
  or ConfigMap only at start, it opts in to Reloader: the annotation on its workload and its
  namespace in Reloader's list ([`components/reloader/README.md`](components/reloader/README.md)).
  An app on a floating tag opts in to Keel ([`components/keel/README.md`](components/keel/README.md)).
- **Adding a cluster** means a new `clusters/<name>/` with its own `root.yaml` and
  `argocd.yaml`, and `cluster_name` set for its inventory group. See "What a second cluster
  would need" in [`AGENTS.md`](../AGENTS.md#what-a-second-cluster-would-need) for what else in
  Ansible and OpenTofu still assumes a single cluster.

### What an app pod must look like

Every app namespace enforces the **restricted** Pod Security Standard - the rule, its
exemptions and why are "Pod Security admission" in
[`ansible/roles/k3s/README.md`](../ansible/roles/k3s/README.md#pod-security-admission). A pod
that breaks it is rejected when it is created, and the error lists what is missing. In a
manifest, each container needs at least:

```yaml
securityContext:
  runAsNonRoot: true             # the image must not run as root, or set runAsUser
  allowPrivilegeEscalation: false
  capabilities:
    drop: [ALL]
  seccompProfile:
    type: RuntimeDefault         # may also sit once in the pod's securityContext
```

Many official images run as root by default; set `runAsUser` to a non-zero ID or use the
image's rootless variant.

- **Images** come only from the registries Kyverno allows - "Allowed registries" in
  [`components/kyverno/README.md`](components/kyverno/README.md#allowed-registries), which also
  says what adding one takes.
- **Resources**: a container that sets none gets Kyverno's defaults; one that needs more sets its
  own, sized by the rule in "Default resources" in
  [`components/kyverno/README.md`](components/kyverno/README.md#default-resources).
- **The visitor's address** is in `X-Forwarded-For` and `X-Real-Ip` on a proxied name (Traefik
  takes it from `CF-Connecting-IP`), trusted only from the pod network; which forwarded headers an
  app may trust - "Client address and forwarded headers" in
  [`components/traefik/README.md`](components/traefik/README.md#client-address-and-forwarded-headers).

## Runtime

**Pushing to `master` is deploying**, pruning included - "Pushing to `master` is deploying" in
[`components/argocd/README.md`](components/argocd/README.md#pushing-to-master-is-deploying).
Deleting a file from `clusters/<name>/` removes what it deployed only where the Application
carries the finalizer - "Pruning and the finalizer" in
[`components/argocd/README.md`](components/argocd/README.md#pruning-and-the-finalizer); which do:
`grep -l resources-finalizer kubernetes/clusters/prod/*.yaml`.

### When a node dies

Running workloads on the other nodes carry on; what stops depends on the component, and
`node.kubernetes.io/out-of-service` is the taint that declares a node gone:

- Argo CD stops syncing until the node returns - "When a node dies" in
  [`components/argocd/README.md`](components/argocd/README.md#when-a-node-dies).
- The dead node keeps its volumes until the taint - [`components/hcloud-csi/README.md`](components/hcloud-csi/README.md).
- A database failover can hang - "Failover hangs" in
  [`components/mariadb/README.md`](components/mariadb/README.md#failover-hangs) and
  [`components/postgres/README.md`](components/postgres/README.md).

## Decisions

- [0004](../docs/adr/0004-gitops-with-argo-cd.md) Bringing changes onto the cluster: GitOps with
  Argo CD instead of manual or Ansible deployments
- [0009](../docs/adr/0009-versions-update-themselves.md) Keeping versions current: each tool's own
  update mechanism instead of hand-bumped pins
- [0011](../docs/adr/0011-memory-sizing.md) Sizing container memory: request from measured use,
  limit from the expected peak
- [0012](../docs/adr/0012-pod-security-restricted.md) What a pod may do: the restricted Pod Security
  Standard, enforced by the API server
- [0024](../docs/adr/0024-own-charts-official-images.md) Charts and images: own chart for repeated
  apps, the project's official images over rebundles
- [0060](../docs/adr/0060-argo-cd-finalizer.md) Deleting an app from git: the Argo CD finalizer only
  where its data lives elsewhere
- [0068](../docs/adr/0068-per-cluster-layout.md) Preparing for a second cluster: per-cluster layout
  only where Argo CD paths are live

## Runbooks

### Bootstrap

Argo CD cannot deploy itself the first time, so `ansible/argocd.yml` installs it once and
applies `clusters/<cluster_name>/root.yaml` - see "Bootstrap" in
[`components/argocd/README.md`](components/argocd/README.md#bootstrap) and
[`ansible/roles/argocd/README.md`](../ansible/roles/argocd/README.md).

### kubectl

Both contexts, `d3strukt0r-prod` through Zitadel every day and `d3strukt0r-prod-admin` as
break-glass, are "`kubeconfig.yml`" in [`ansible/README.md`](../ansible/README.md#kubeconfigyml);
the role that makes a Zitadel user cluster admin is
[`components/cluster-rbac/README.md`](components/cluster-rbac/README.md). The commands in this
README use `d3strukt0r-prod-admin`; the Zitadel context works for all of them as well, except where
Zitadel itself is broken.

### Accessing the UI

Every UI logs in through Zitadel with the role `infra-admin`; each README has the break-glass
way in (a local admin and a port-forward).

- **Argo CD** - `https://argocd.d3strukt0r.dev`, CLI `argocd login argocd.d3strukt0r.dev --sso --grpc-web`:
  "Accessing the UI" in
  [`components/argocd/README.md`](components/argocd/README.md#accessing-the-ui)
- **Grafana, Prometheus, Alertmanager** - `https://grafana.d3strukt0r.dev`,
  `https://prometheus.d3strukt0r.dev` and `https://alertmanager.d3strukt0r.dev` (the last two
  behind the Zitadel gate): "Accessing the UIs" in
  [`components/kube-prometheus-stack/README.md`](components/kube-prometheus-stack/README.md#accessing-the-uis)
- **OpenBao** - `https://openbao.d3strukt0r.dev`, method OIDC: "Logging in" in
  [`components/openbao/README.md`](components/openbao/README.md#logging-in)
- **Traefik dashboard** - `https://traefik.d3strukt0r.dev`, behind the Zitadel gate:
  [`components/traefik/README.md`](components/traefik/README.md),
  [`components/oauth2-proxy/README.md`](components/oauth2-proxy/README.md)
- **phpMyAdmin** - `https://phpmyadmin.d3strukt0r.dev`, behind the Zitadel gate, then a MariaDB
  login: [`components/phpmyadmin/README.md`](components/phpmyadmin/README.md)
- **Cap** - `https://cap.d3strukt0r.dev`, behind the Zitadel gate, then its admin key:
  [`components/cap/README.md`](components/cap/README.md)
- **Goldilocks** - `https://goldilocks.d3strukt0r.dev`, behind the Zitadel gate:
  [`components/goldilocks/README.md`](components/goldilocks/README.md)
- **pgAdmin** - `https://pgadmin.d3strukt0r.dev`, "Login with Single Sign-On", then a PostgreSQL role
  (`admin`): [`components/pgadmin/README.md`](components/pgadmin/README.md)
- **zot (container registry)** - `https://registry.d3strukt0r.dev`, "Sign in with Single
  Sign-On"; API keys for `docker login` from its user menu:
  [`components/zot/README.md`](components/zot/README.md)
- **Zitadel console** - `https://auth.d3strukt0r.dev`:
  [`components/zitadel/README.md`](components/zitadel/README.md)
- **Status page** - `https://status.d3strukt0r.dev`, public, no login:
  [`components/gatus/README.md`](components/gatus/README.md)

