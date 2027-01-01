# Architecture

The entry point to this repository's architecture, in the twelve chapters of
[arc42](https://arc42.org/overview). A chapter whose content already lives elsewhere is a link
to that place ([ADR 0001](adr/0001-one-fact-one-home.md)); only what spans components and has no
other home is written here ([ADR 0089](adr/0089-documentation-arranged-by-arc42.md)).

## 1. Introduction and goals

A small Kubernetes cluster, `prod`, on Hetzner Cloud, run by one admin as a hobby: websites,
web analytics and a growing set of self-hosted tools that replace hosted services. Everything is
declarative and deployed from this repository. What it is and how the directories fit together:
[AGENTS.md, "What this is"](../AGENTS.md#what-this-is). The quality goals are in chapter 10.

## 2. Constraints

- A hobby budget ([0002](adr/0002-k3s-on-hetzner-cloud.md), [0037](adr/0037-cx-servers-only.md)).
- One admin, who should not need a laptop at hand around the clock
  ([0008](adr/0008-as-little-manual-care-as-possible.md)).
- Self-hosted software with its source available; external services only as bridges
  ([0007](adr/0007-self-sufficient-open-source.md)).
- A public repository: nothing private in it ([0067](adr/0067-public-and-private-repo.md)).

## 3. Context and scope

What the cluster depends on outside itself, and what for. Anything here going away is a risk
(chapter 11).

| External system | What for | Record |
|---|---|---|
| Hetzner Cloud | Servers, private network, firewall, volumes | [0002](adr/0002-k3s-on-hetzner-cloud.md), [0017](adr/0017-hetzner-volumes-retain.md) |
| Hetzner Object Storage | Backups, snapshots, logs, traces, uploads, images, OpenTofu state | [0047](adr/0047-object-storage-buckets.md) |
| Cloudflare | Authoritative DNS, and the proxy in front of the public sites | [0033](adr/0033-own-dns-eventually.md), [0015](adr/0015-cloudflare-only-and-upload-scan.md) |
| Infomaniak | Domain registrar (delegation and DNSSEC are checked, not managed) | [0044](adr/0044-domains-registrar-and-dns.md) |
| Let's Encrypt | Certificates over DNS-01 | [0043](adr/0043-certificates-dns-01.md) |
| GitHub | The repositories Argo CD deploys from, their webhook, Actions | [0004](adr/0004-gitops-with-argo-cd.md), [0026](adr/0026-forgejo.md) |
| Container registries | Images, pulled through zot's mirror | [0040](adr/0040-image-pulls-spegel-zot.md), [0022](adr/0022-images-on-docker-hub.md) |
| Upstream update sources | WordPress.org, the Matomo Marketplace, ClamAV's signatures, WPVulnerability.net | [WordPress chart](../kubernetes/charts/wordpress/README.md), [0015](adr/0015-cloudflare-only-and-upload-scan.md) |
| mailomat | Outgoing mail until Postal replaces it | [0080](adr/0080-postal-for-app-mail.md) |
| ntfy.sh | Alerts to the admin's phone, on purpose outside the cluster | [0056](adr/0056-alert-delivery-ntfy.md) |
| 1Password | The source of every secret value (copied into OpenBao and the tfvars by hand); only the bootstrap Secrets reach the cluster from it directly - until Vaultwarden | [0013](adr/0013-secrets-in-openbao.md), [`tofu/README.md`](../tofu/README.md), [0025](adr/0025-vaultwarden.md) |

Inside the boundary: the cluster's own identity provider, secrets store, databases, broker,
caches and monitoring - chapter 5.

## 4. Solution strategy

The principles every other decision follows:
[0007](adr/0007-self-sufficient-open-source.md) self-sufficient,
[0008](adr/0008-as-little-manual-care-as-possible.md) little manual care,
[0009](adr/0009-versions-update-themselves.md) versions update themselves,
[0010](adr/0010-no-pod-co-location.md) no co-location,
[0016](adr/0016-central-shared-databases.md) shared services with a tenant per app,
[0004](adr/0004-gitops-with-argo-cd.md) git is what runs,
[0005](adr/0005-layers-tofu-cloud-init-ansible-argo-cd.md) four layers that never reach back.

## 5. Building block view

- The layers and their directories: [AGENTS.md, "What this is"](../AGENTS.md#what-this-is), and the
  index at its end.
- What runs on the cluster: the component table in
  [`kubernetes/README.md`](../kubernetes/README.md).
- Cloud resources: [`tofu/README.md`](../tofu/README.md); node configuration:
  [`ansible/README.md`](../ansible/README.md).

## 6. Runtime view

Flows that cross several components; each step's details are in the component linked.

**A visitor's request to a public site**

1. DNS at Cloudflare answers with Cloudflare's proxy; Cloudflare follows the site's name to the
   cluster's pool `prod.nodes.d3strukt0r.dev` - a customer application's through its own alias
   ([0091](adr/0091-names-instead-of-addresses.md), [0092](adr/0092-customer-domain-aliases.md)) -
   and connects to one of the ingress nodes, whose addresses are all in DNS
   ([0042](adr/0042-ingress-on-host-network.md)).
2. Traefik receives it on the node's host network and runs the namespace's `cloudflare-only`
   chain: only Cloudflare's addresses pass, the visitor's address replaces Cloudflare's
   ([0090](adr/0090-visitor-address-from-cloudflare.md)), each visitor is rate-limited, and an
   upload is scanned by clamd before the app sees it - refused if the scan cannot run
   ([0015](adr/0015-cloudflare-only-and-upload-scan.md),
   [`kubernetes/charts/cloudflare-only/README.md`](../kubernetes/charts/cloudflare-only/README.md)).
3. The app answers from its pod on any node ([0010](adr/0010-no-pod-co-location.md)); its data
   comes from the shared databases and broker over verified TLS
   ([0016](adr/0016-central-shared-databases.md), [0050](adr/0050-database-tls-trust-manager.md))
   and from the shared Valkey caches in plain text, protected between nodes only by the
   WireGuard pod network ([0020](adr/0020-valkey-cache-and-state.md),
   [0035](adr/0035-wireguard-pod-network.md)).

A DNS-only name (not proxied - the registry, and Forgejo once built) skips the whole
`cloudflare-only` chain - **no upload scan**
([`kubernetes/charts/cloudflare-only/README.md`](../kubernetes/charts/cloudflare-only/README.md)).

**A change reaching the cluster**

1. A push to `master` triggers GitHub's webhook; Argo CD syncs, prunes and self-heals
   ([0004](adr/0004-gitops-with-argo-cd.md),
   [Argo CD's README](../kubernetes/components/argocd/README.md)).
2. Chart patch releases and images on floating tags arrive without a commit
   ([0009](adr/0009-versions-update-themselves.md)).
3. A secret value is written into OpenBao, and External Secrets brings it into the namespace;
   apps that read it only at start are restarted by Reloader
   ([0013](adr/0013-secrets-in-openbao.md)).

**A login**

A person signs in through Single Sign-On at Zitadel - in the app itself where it can, through
the oauth2-proxy gate where it cannot; every system keeps a local break-glass login
([0014](adr/0014-zitadel-single-sign-on.md), [0062](adr/0062-login-gate-oauth2-proxy.md),
[0061](adr/0061-two-kubeconfigs-break-glass.md)).

**The night**

Snapshots, k3s upgrades, OS updates, reboots, rebalancing and WordPress restarts run in windows
that never overlap: the table in [AGENTS.md, "The night's maintenance
order"](../AGENTS.md#the-nights-maintenance-order), and [0059](adr/0059-night-maintenance-order.md).

## 7. Deployment view

Servers, network and firewall: [`tofu/hcloud/README.md`](../tofu/hcloud/README.md). Node
bootstrap: [`cloud-init/README.md`](../cloud-init/README.md). k3s on the nodes:
[`ansible/roles/k3s/README.md`](../ansible/roles/k3s/README.md). Records:
[0003](adr/0003-three-etcd-servers-plus-agents.md),
[0042](adr/0042-ingress-on-host-network.md).

## 8. Cross-cutting concepts

Each has its record; its details live in the README of the directory that owns it:

- Security: Pod Security ([0012](adr/0012-pod-security-restricted.md)), secrets
  ([0013](adr/0013-secrets-in-openbao.md)), logins ([0014](adr/0014-zitadel-single-sign-on.md)),
  the public edge ([0015](adr/0015-cloudflare-only-and-upload-scan.md)).
- Resources: memory sizing ([0011](adr/0011-memory-sizing.md)); default resources and policies
  in [`kubernetes/components/kyverno/README.md`](../kubernetes/components/kyverno/README.md).
- Data: volumes ([0017](adr/0017-hetzner-volumes-retain.md)), backups
  ([0018](adr/0018-backups-versioned-crosswise.md)), an app's objects in its own component
  ([0052](adr/0052-app-objects-in-app-component.md)).
- Observability: [0054](adr/0054-monitoring-stack.md) to
  [0058](adr/0058-watching-external-providers.md).
- What a pod must look like: [`kubernetes/README.md`](../kubernetes/README.md).

## 9. Architecture decisions

[`docs/adr/`](adr/README.md).

## 10. Quality requirements

The admin's goals, as the records state them:

1. **Maintenance barely disturbs.** Upgrades, reboots and node changes happen without visible
   downtime; the few alerts that arrive are the proof
   ([0003](adr/0003-three-etcd-servers-plus-agents.md), [0059](adr/0059-night-maintenance-order.md)).
2. **No data loss from a mistake.** Deleting YAML never deletes data; every backup is versioned
   and can be rolled back, and stays deletable
   ([0017](adr/0017-hetzner-volumes-retain.md), [0018](adr/0018-backups-versioned-crosswise.md)).
3. **Little manual care.** What can heal itself does; what cannot has a runbook; what can fail
   silently has an alert - and an alert only from an exact number
   ([0008](adr/0008-as-little-manual-care-as-possible.md), [0055](adr/0055-alerts-from-exact-numbers.md)).
4. **Secure by default.** Restricted pods, secrets never in git, every upload to a proxied site
   scanned (DNS-only names are not, chapter 6), logins
   through Single Sign-On ([0012](adr/0012-pod-security-restricted.md),
   [0013](adr/0013-secrets-in-openbao.md), [0015](adr/0015-cloudflare-only-and-upload-scan.md)).
5. **Privacy.** Visitors' and users' data stays on our own systems, and telemetry keeps no more
   of it than finding faults needs ([0070](adr/0070-matomo-replaces-google-analytics.md),
   [0057](adr/0057-no-personal-data-in-telemetry.md)).
6. **A hobby's cost.** Fewer, cheaper servers and as few volumes as possible
   ([0002](adr/0002-k3s-on-hetzner-cloud.md), [0016](adr/0016-central-shared-databases.md)).

## 11. Risks and technical debt

Accepted on purpose; each record says why and what would change it.

| Risk | Record |
|---|---|
| One Hetzner location: an outage there takes the cluster down | [0002](adr/0002-k3s-on-hetzner-cloud.md) |
| One clamd: while it restarts, every upload to every proxied site is refused (the scan fails closed) | [0015](adr/0015-cloudflare-only-and-upload-scan.md) |
| A complete outage of the cluster sends no alert (every sender runs inside it) | [0056](adr/0056-alert-delivery-ntfy.md), [Gatus' README](../kubernetes/components/gatus/README.md) |
| Single replicas: a workload with one replica is down while its pod restarts or moves to another node (a reboot, a drain, an OOM kill). The list: `kubectl --context d3strukt0r-prod get deploy,sts -A -o json \| jq -r '.items[] \| select(.spec.replicas == 1) \| "\(.metadata.namespace)/\(.metadata.name)"'` | [0051](adr/0051-openbao-single-replica.md), [0019](adr/0019-rabbitmq-shared-broker.md), [0020](adr/0020-valkey-cache-and-state.md), [Gatus' README](../kubernetes/components/gatus/README.md), [Argo CD's README](../kubernetes/components/argocd/README.md), [0062](adr/0062-login-gate-oauth2-proxy.md), [Zitadel's README](../kubernetes/components/zitadel/README.md), [oauth2-proxy's README](../kubernetes/components/oauth2-proxy/README.md) |
| OpenBao's UI and API reachable from the internet | [0051](adr/0051-openbao-single-replica.md) |
| External Secrets' store reads every secret | [0013](adr/0013-secrets-in-openbao.md) |
| The old wedding app runs unmaintained until its successor | [its README, "Decisions"](../kubernetes/components/wedding-manuele-robine/README.md#decisions) |
| Whoever has the admin's login can delete audit entries once their lock has ended, and a secret in a log cannot be removed before | [0095](adr/0095-kubernetes-api-audit-log.md) |
| Cloudflare and ntfy.sh as external dependencies | [0033](adr/0033-own-dns-eventually.md), [0056](adr/0056-alert-delivery-ntfy.md) |
| Our images are public on Docker Hub | [0022](adr/0022-images-on-docker-hub.md) |

Known open bugs of the tools in use are listed in their component READMEs.

## 12. Glossary

| Term | Meaning |
|---|---|
| `prod` | The cluster this repository runs; nodes are named after it (`prod-01`...) |
| Server, agent | A k3s node with etcd and the control plane, or a worker without ([0003](adr/0003-three-etcd-servers-plus-agents.md)) |
| Ingress node | A node Traefik answers on, listed in DNS ([0042](adr/0042-ingress-on-host-network.md)) |
| Pool | `prod.nodes.d3strukt0r.dev`: the ingress nodes' addresses, generated from the servers; every web name ends there ([0091](adr/0091-names-instead-of-addresses.md)) |
| Application alias | `<two words>.customers.d3strukt0r.dev`: a customer application's own name for its cluster's pool, so it moves to another cluster on its own ([0092](adr/0092-customer-domain-aliases.md)) |
| Component, cluster directory | `kubernetes/components/<app>/` says how something runs; `kubernetes/clusters/<name>/` says what runs where ([0068](adr/0068-per-cluster-layout.md)) |
| `root`, `private` | The Argo CD Applications deploying this repository and the private one ([0067](adr/0067-public-and-private-repo.md)) |
| Finalizer | Decides whether removing an app from git also removes what it deployed ([0060](adr/0060-argo-cd-finalizer.md)) |
| `cloudflare-only` | The middleware chain in front of every proxied route ([0015](adr/0015-cloudflare-only-and-upload-scan.md)) |
| DNS-only route | A route not proxied by Cloudflare, labelled `d3strukt0r.dev/dns-only` |
| Upload scan | The Traefik plugin that sends every uploaded file to clamd |
| `cloudflare-client-ip` | The Traefik plugin that makes the visitor's address the request's client address ([0090](adr/0090-visitor-address-from-cloudflare.md)) |
| `stateful-core` | The priority class of the data everything depends on ([0041](adr/0041-priority-class-stateful-core.md)) |
| Real memory | Working set minus active file cache: what a container cannot give back ([0011](adr/0011-memory-sizing.md)) |
| Break-glass | A local login that works when Single Sign-On does not ([0061](adr/0061-two-kubeconfigs-break-glass.md)) |
| Bridge | An external service used until its self-hosted replacement runs ([0007](adr/0007-self-sufficient-open-source.md)) |
| Next stage | A planned part of a live decision, named in its record until built |
