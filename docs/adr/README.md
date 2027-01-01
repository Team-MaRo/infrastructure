# Architecture decision records

One record per decision that is significant beyond one directory. Each says what was decided,
what else was weighed, and why - so the reason survives the people and the conversations it came
from, and nobody has to rediscover why the obvious alternative was not taken.

A decision gets a record when it meets at least one of these:

- it changes how other components are built or behave;
- it is costly or slow to reverse (a data migration, rebuilt servers, many components to change);
- it sets a principle or convention that other decisions follow.

A dependency or a hard choice alone does not make a record. What is not a record goes into the
README of the directory it belongs to, under a heading "Decisions": a tool chosen for one app or
component, one component's topology, a single setting and why it differs from upstream
([0001](0001-one-fact-one-home.md)). A tool for a component that does not exist stays a
`proposed` record until the component is built, then moves into its README. Working rules for
people and agents (naming, GitHub Actions, upstream contributions) are in [AGENTS.md,
"Conventions"](../../AGENTS.md#conventions). A README links the record that explains its decision
instead of re-explaining it.

## Rules

- **One file per decision**, `NNNN-<slug>.md`, numbered in order. A number is never reused. (The
  first pass was renumbered once, on 2026-11-30, when decisions that are not records moved into
  their READMEs.)
- **Status** in the front matter:
  - `proposed` - decided or planned, not built. It becomes `accepted` once built, or is
    updated while still `proposed` if building changes the design.
  - `accepted` - decided and in effect: built, or a principle the repo already follows. A
    planned next stage of a live decision is named under "More Information" until it gets a
    record of its own.
  - `rejected`, `deprecated` - kept for the reasoning.
  - `superseded by [NNNN](NNNN-<slug>.md)` - a reversed decision gets a new record; the old
    one stays, with this status, and is not rewritten.
- **`decision-makers`** is always filled with git usernames, also when it is one person.
- **Reasons are the decision-makers' own.** Alternatives found later, when a record was
  written, are marked as researched then - a reader must be able to tell a reason from
  hindsight. A field nobody recorded says "not recorded" - but only after researching it: an
  obvious candidate (OpenTofu over Terraform: the licence) goes to the decision-makers as a
  question, and only a confirmed answer is written.
- **No value that can change.** A record says what was decided and why; a schedule, interval,
  threshold, size, retention, count or version lives in the file that applies it, and the record
  links that file ([0001](0001-one-fact-one-home.md)). What cannot change may stay: the date of a
  decision, a measurement with its date, a quote.
- **No relative time.** "Today", "now", "for now", "yet", "so far", "soon" mean nothing a year
  later. A state is dated ("on 2026-11-30"), a temporary choice names its end condition ("until
  zot can serve our images").
- **First pass**: the records written on 2026-11-30 fold in changes made up to that day, dated
  in their text. From then on a reversed decision gets a new record, as below.
- **Nothing private**: this repository is public. What belongs to the private sibling
  repository, people's names, addresses, IPs and account identifiers stay out of the records.

## Template

[MADR 4](https://adr.github.io/madr/)'s full template without `consulted` and `informed` (the
decisions here have one maker, named in `decision-makers`). "Confirmation" only where something
enforces the decision (a policy, a test, an alert).

```markdown
---
status: proposed
date: YYYY-MM-DD
decision-makers: [D3strukt0r]
---

# Short title of the solved problem and the solution

## Context and Problem Statement

## Decision Drivers

## Considered Options

## Decision Outcome

Chosen option: "...", because ...

### Consequences

- Good, because ...
- Bad, because ...

### Confirmation

## Pros and Cons of the Options

### Option

- Good, because ...
- Bad, because ...

## More Information
```

## Index

`proposed` records are marked; every other record is `accepted`.

**Principles and conventions**

- [0001](0001-one-fact-one-home.md) Facts duplicated across the docs: one home per fact, links everywhere else
- [0007](0007-self-sufficient-open-source.md) Which software and services the cluster may depend on: self-hosted, source available, open source preferred
- [0008](0008-as-little-manual-care-as-possible.md) One part-time admin: self-healing by design over manual runbooks
- [0009](0009-versions-update-themselves.md) Keeping versions current: each tool's own update mechanism instead of hand-bumped pins
- [0010](0010-no-pod-co-location.md) Latency to shared services: cut in the client, never by pod affinity
- [0011](0011-memory-sizing.md) Sizing container memory: request from measured use, limit from the expected peak
- [0045](0045-redirects-live-with-their-app.md) Where redirects live: with the app they lead to, always temporary
- [0052](0052-app-objects-in-app-component.md) Where an app's objects in shared services live: in the app's own component
- [0055](0055-alerts-from-exact-numbers.md) Alerting where no metric exists: only the source's exact figure, otherwise no alert
- [0057](0057-no-personal-data-in-telemetry.md) Personal data in logs and traces: redacted before storage
- [0063](0063-rehearsals-in-kind.md) Trying untested procedures with only one cluster: a throwaway kind cluster, never prod
- [0064](0064-adopting-a-tool.md) Trusting a tool with unattended failure paths: read its open bugs, then prove it in a throwaway app
- [0066](0066-tofu-safety-rules.md) Keeping OpenTofu from destroying adopted resources: import blocks, no destroy, apply only the change made
- [0067](0067-public-and-private-repo.md) Keeping private things out of a public GitOps repository: a private sibling synced by the same Argo CD
- [0068](0068-per-cluster-layout.md) Preparing for a second cluster: per-cluster layout only where Argo CD paths are live
- [0089](0089-documentation-arranged-by-arc42.md) Finding the same content in the same place: documentation arranged by arc42

**Platform and nodes**

- [0002](0002-k3s-on-hetzner-cloud.md) Where sites and tools run: k3s on Hetzner Cloud instead of managed Kubernetes or plain hosting
- [0003](0003-three-etcd-servers-plus-agents.md) Control-plane availability: three etcd servers, further capacity as agents
- [0005](0005-layers-tofu-cloud-init-ansible-argo-cd.md) Which tool owns which part of the system: OpenTofu, cloud-init, Ansible and Argo CD as one-way layers
- [0012](0012-pod-security-restricted.md) What a pod may do: the restricted Pod Security Standard, enforced by the API server
- [0034](0034-k3s-bundled-traefik-coredns.md) Ingress controller and cluster DNS: k3s's bundled ones, changed only through overlays
- [0035](0035-wireguard-pod-network.md) Unencrypted private network: pod traffic through Flannel's WireGuard backend
- [0036](0036-ipv4-only-cluster.md) IPv6 on a k3s cluster in a Hetzner private network: single-stack IPv4, IPv6 accepted at Traefik
- [0037](0037-cx-servers-only.md) Server types when the wanted one is not orderable: Hetzner's CX only, never CPX
- [0038](0038-cloud-init-from-git.md) Changing a node's bootstrap when Hetzner's `user_data` is immutable: an `#include` of a file in git
- [0039](0039-kubeelasti-scale-to-zero.md) Rarely used apps holding memory: scale to zero with KubeElasti, which holds the first request
- [0040](0040-image-pulls-spegel-zot.md) Image pulls without rate limits or registry outages: Spegel between nodes, then zot's mirror
- [0041](0041-priority-class-stateful-core.md) Protecting shared data services under memory pressure: a priority class without preemption
- [0053](0053-operators-run-twice.md) Failover blocked by a dead operator pod: two replicas of failover operators and webhooks
- [0059](0059-night-maintenance-order.md) Automation that restarts nodes: fixed night windows that never overlap
- [0094](0094-redundant-pairs-on-servers.md) Adding workers without thinking about hosts: redundant pairs on the servers, workers in a placement group of their own
- [0095](0095-kubernetes-api-audit-log.md) Who did what on the cluster: the Kubernetes API's audit log, people completely and components hardly

**Delivery, images and repositories**

- [0004](0004-gitops-with-argo-cd.md) Bringing changes onto the cluster: GitOps with Argo CD instead of manual or Ansible deployments
- [0022](0022-images-on-docker-hub.md) Publishing our own images: Docker Hub until zot is known to handle the load
- [0023](0023-php-not-on-alpine.md) PHP image base: Debian (glibc) instead of Alpine (musl)
- [0024](0024-own-charts-official-images.md) Charts and images: own chart for repeated apps, the project's official images over rebundles
- [0026](0026-forgejo.md) Where repositories and CI live: Forgejo as primary, GitHub as mirror (proposed)
- [0060](0060-argo-cd-finalizer.md) Deleting an app from git: the Argo CD finalizer only where its data lives elsewhere
- [0065](0065-independent-tofu-modules.md) One failing provider blocking every plan: one OpenTofu root module and state key per provider

**Edge, network and DNS**

- [0015](0015-cloudflare-only-and-upload-scan.md) Protecting proxied sites that are not all ours: one fail-closed Traefik chain (Cloudflare only, rate limit, upload scan)
- [0032](0032-gateway-api.md) Routing after Ingress was frozen: Gateway API with ListenerSet (proposed)
- [0033](0033-own-dns-eventually.md) Authoritative DNS: Cloudflare while its proxy is used, own DNS once it goes
- [0042](0042-ingress-on-host-network.md) Getting IPv4 and IPv6 traffic to Traefik: host network on ingress nodes, DNS across them
- [0043](0043-certificates-dns-01.md) TLS certificates including internal names and wildcards: Let's Encrypt over DNS-01, CAA limited to it
- [0044](0044-domains-registrar-and-dns.md) Domains and DNS as code across a registrar without a readable API: registrar checked, zones in OpenTofu per account
- [0046](0046-coraza-waf.md) Inspecting requests without depending on Cloudflare: Coraza with the Core Rule Set, report-only first (proposed)
- [0090](0090-visitor-address-from-cloudflare.md) The visitor's address for apps behind Cloudflare: our own Traefik plugin in the `cloudflare-only` chain
- [0091](0091-names-instead-of-addresses.md) Reaching the nodes and the cluster without typed addresses: names generated from the servers
- [0092](0092-customer-domain-aliases.md) Customer applications: one random alias each, pointing at a cluster's pool

**Identity and secrets**

- [0013](0013-secrets-in-openbao.md) Secrets in a public GitOps repository: OpenBao with External Secrets instead of encrypted values in git
- [0014](0014-zitadel-single-sign-on.md) One login for every tool: Zitadel instead of Keycloak, Authentik or Authelia
- [0025](0025-vaultwarden.md) Password manager: self-hosted Vaultwarden instead of 1Password (proposed)
- [0051](0051-openbao-single-replica.md) Running OpenBao on a small cluster: one replica, a static seal key, snapshots
- [0061](0061-two-kubeconfigs-break-glass.md) Access when the identity provider is down: Zitadel daily, a local break-glass login per system
- [0062](0062-login-gate-oauth2-proxy.md) UIs without their own Zitadel login: an oauth2-proxy gate
- [0069](0069-wordpress-logins-via-sso.md) Linking identity-provider users to app accounts: by user ID, never by email
- [0071](0071-claude-edits-sites-over-mcp.md) An AI agent editing the WordPress sites: Claude over MCP, logged in through Single Sign-On

**Data, storage and backups**

- [0016](0016-central-shared-databases.md) Backing services on a small cluster: shared, tenant-capable instances instead of one per app
- [0017](0017-hetzner-volumes-retain.md) Where persistent data lives: retained Hetzner Volumes instead of node disks or replicated storage
- [0018](0018-backups-versioned-crosswise.md) Backups against losing the provider: versioned, always deletable, crosswise between Hetzner and home
- [0019](0019-rabbitmq-shared-broker.md) Background work for our apps: one shared RabbitMQ instead of database or Valkey queues
- [0020](0020-valkey-cache-and-state.md) Cache and fast state: two shared Valkey instances instead of Redis or one instance
- [0047](0047-object-storage-buckets.md) S3 keys valid for every bucket: one bucket per purpose, each key confined by bucket policy
- [0048](0048-mariadb-semi-sync.md) High availability for the shared MariaDB: primary and replica, semi-synchronous, through mariadb-operator
- [0049](0049-postgres-cloudnative-pg.md) Running the shared PostgreSQL: CloudNativePG with the Barman Cloud plugin
- [0050](0050-database-tls-trust-manager.md) Verifying shared services' certificates: full verification, CAs distributed by trust-manager

**Observability and alerting**

- [0054](0054-monitoring-stack.md) Metrics, logs and traces on a small cluster: the Prometheus and Grafana stack, single binaries on Object Storage
- [0056](0056-alert-delivery-ntfy.md) Alert delivery that works when the cluster does not: ntfy, priority by severity
- [0058](0058-watching-external-providers.md) Changes at providers that push nothing: small own watchers reporting changes only

**Services and apps**

- [0021](0021-centrifugo-per-app.md) Pushing events to browsers: Centrifugo, one instance per app (proposed)
- [0027](0027-gokapi-file-sharing.md) Sharing files with people: Gokapi as an app of its own (proposed; moves into its README once built)
- [0028](0028-cap-captcha.md) Bot protection for every app's forms: one self-hosted Cap service instead of hosted or per-app captchas
- [0030](0030-matrix-synapse-mas.md) Chat, bridges and alerts: Matrix with Synapse and the Matrix Authentication Service (proposed)
- [0031](0031-nextcloud.md) Calendars, contacts, tasks and files: Nextcloud instead of Google and instead of the mail server (proposed)
- [0070](0070-matomo-replaces-google-analytics.md) Counting visitors without Google: one Matomo instance for every site
- [0072](0072-kutt-short-links.md) Short links: Kutt on d3st.dev (proposed; moves into its README once built)
- [0073](0073-paperless-ngx.md) Scanned documents: paperless-ngx, on prod first (proposed; moves into its README once built)

**Mail** (all proposed)

- [0029](0029-mail-split-by-concern.md) Building the mail system: one tool per concern instead of an all-in-one suite
- [0074](0074-stalwart-alone.md) Mail server without volumes or root: Stalwart alone, on PostgreSQL and Object Storage
- [0075](0075-rspamd-with-ai.md) Spam filtering: Rspamd in front of Stalwart, asking an AI only about uncertain mail (moves into its README once built)
- [0076](0076-simplelogin-aliases.md) Mail aliases: a self-hosted SimpleLogin, forwarding to any verified address (moves into its README once built)
- [0077](0077-mail-ports-via-traefik.md) Mail traffic with the client's real address: Traefik TCP entry points with PROXY protocol
- [0078](0078-bulwark-webmail.md) Webmail: Bulwark (moves into its README once built)
- [0079](0079-mail-login-per-device.md) Mail apps that cannot use Single Sign-On: Zitadel as directory, a generated password per device
- [0080](0080-postal-for-app-mail.md) Apps' outgoing mail without a hosted relay's limits: Postal, mailomat only as a bridge
- [0081](0081-mail-reports-to-alertmanager.md) Mail delivery reports: DMARC and TLS reports to Alertmanager, not to a mailbox (moves into Stalwart's README once built)

**Home lab** (all proposed)

- [0006](0006-home-lab-on-proxmox.md) Home lab hardware: Proxmox VE under every workload instead of bare-metal Linux
- [0082](0082-home-lab-cluster.md) Running the home services: a separate three-node k3s cluster deployed from this repository
- [0083](0083-home-lab-storage.md) Volumes and buckets for the home cluster: from TrueNAS through its own CSI driver, objects through versitygw
- [0084](0084-gpu-outside-k3s.md) Sharing one consumer GPU: LXC containers on the Proxmox host, outside k3s
- [0085](0085-house-dns-blocky.md) House DNS on the home cluster: Blocky with a fallback DNS from the router
- [0086](0086-home-assistant-containers.md) Home Assistant as containers in the home cluster (moves into its README once built)
- [0087](0087-https-at-home.md) Trusted HTTPS for home services: a public wildcard name with split-horizon DNS instead of an own CA
- [0088](0088-ci-in-throwaway-vms.md) CI for contributors' code: a throwaway VM per job in a trusted or untrusted pool

**Decisions kept in READMEs** (moved out of this directory on 2026-11-30)

- k3s's memory reservation and eviction: [`ansible/roles/k3s/README.md`,
  "Decisions"](../../ansible/roles/k3s/README.md#decisions)
- k3s upgrades from the `stable` channel:
  [`kubernetes/components/system-upgrade-controller/README.md`,
  "Decisions"](../../kubernetes/components/system-upgrade-controller/README.md#decisions)
- The spread placement group: [`tofu/hcloud/README.md`,
  "Decisions"](../../tofu/hcloud/README.md#decisions)
- HTTP to HTTPS in Traefik: [`kubernetes/components/traefik/README.md`,
  "Decisions"](../../kubernetes/components/traefik/README.md#decisions)
- etcd snapshots to Object Storage: [`kubernetes/clusters/prod/etcd-snapshots/README.md`,
  "Decisions"](../../kubernetes/clusters/prod/etcd-snapshots/README.md#decisions)
- Gatus as status page and heartbeat watch: [`kubernetes/components/gatus/README.md`,
  "Decisions"](../../kubernetes/components/gatus/README.md#decisions)
- Pending OS updates and PatchMon: [`ansible/roles/node_metrics/README.md`,
  "Decisions"](../../ansible/roles/node_metrics/README.md#decisions)
- WordPress sites assembled at start: [`kubernetes/charts/wordpress/README.md`,
  "Decisions"](../../kubernetes/charts/wordpress/README.md#decisions)
- The frozen wedding app: [`kubernetes/components/wedding-manuele-robine/README.md`,
  "Decisions"](../../kubernetes/components/wedding-manuele-robine/README.md#decisions)
- Argo CD's installation (one per cluster, non-HA, self-managing):
  [`kubernetes/components/argocd/README.md`,
  "Decisions"](../../kubernetes/components/argocd/README.md#decisions)
- Credentials through each tool's own mechanism: [`tofu/README.md`,
  "Decisions"](../../tofu/README.md#decisions)
- Ansible's selection model: [`ansible/README.md`, "Decisions"](../../ansible/README.md#decisions)
- Naming, login button labels, GitHub Actions by major version, upstream contributions, AGENTS.md
  and skills: [`AGENTS.md`, "Conventions"](../../AGENTS.md#conventions)
