# AGENTS.md

Guidance for AI coding agents (Claude Code, Codex, OpenCode, Cursor, …) working in this
repository. Claude Code reads `CLAUDE.md` instead, which is not in git: create it once per
checkout as a one-line import of this file:

```sh
printf '@AGENTS.md\n' > CLAUDE.md
```

Path-scoped rules for Claude Code are in `.claude/rules/`; they repeat the rules below for the
directory being edited.

## What this is

Infrastructure for a small Kubernetes cluster, `prod`, on Hetzner Cloud
(`Team-MaRo/infrastructure`), running the k3s distribution. Three servers and one worker in
nbg1, private network, one public firewall. There is no application code here - everything is
declarative infrastructure.

- `tofu/` - the cloud resources, one root module per directory ([`tofu/README.md`](tofu/README.md))
- `cloud-init/node.yaml` - node bootstrap, consumed over HTTPS ([`cloud-init/README.md`](cloud-init/README.md))
- `ansible/` - configures the running nodes, installs k3s, bootstraps Argo CD ([`ansible/README.md`](ansible/README.md))
- `kubernetes/` - what runs on the cluster, deployed by Argo CD from `master` ([`kubernetes/README.md`](kubernetes/README.md))

Each of the six tofu directories is a **separate root module with its own state key**
in the same bucket. They are deliberately independent: none can break another's plan,
and each needs only its own credentials.

The layers run in order and do not reach back: OpenTofu creates a node, cloud-init
prepares it once as it boots, Ansible configures it from then on, and Argo CD deploys onto
the cluster from `kubernetes/`. Each directory has its own README; the root one is only an
index. **Before changing files under a directory, read the `README.md` of that directory (and
of its component or role); update it in the same change.** The index is at the end of this
file.

## Commands

Once per clone, turn on the repo's git hooks (`.githooks/`: the pre-commit hook tests Traefik's
upload-scan plugin when a commit touches it; GitHub Actions runs the same tests on every push,
`.github/workflows/upload-scan.yml`). The same hook refuses a broken relative link in a
staged Markdown file (`.githooks/check-markdown-links`, `--all` checks every file). It replaces
`.git/hooks` - Git LFS's hooks there stop running, harmless while the repo has no LFS files:

```sh
git config core.hooksPath .githooks
```

Procedures that span the layers are skills in `.claude/skills/` (Claude Code loads them; other
agents read their `SKILL.md`): `resize-server` for a node's server type, `upgrade-versions` for
finding and upgrading outdated versions - its `scripts/inventory.sh` lists every version location
and how far it is behind -, `rate-limits` for how close each namespace's `cloudflare-only` rate
limit comes to refusing genuine use (`scripts/rate-limits.sh [namespace] [--since 7d]`),
`resources` for memory, CPU and disk per node and container against the sizing rule
(`scripts/resources.py [namespace|node] [--window 14d]`).

No credential is ever exported by hand, and no value belongs in a `.tf` file: each module
reads its own token from a gitignored `terraform.tfvars`, and every backend reads the Object
Storage keys from the `d3strukt0r-hetzner` profile in `~/.aws/credentials`. If a plan cannot
reach the state bucket, check that file first. The credentials model, the state bucket and
restoring an old state are in `tofu/README.md`.

```sh
cd tofu/hcloud         # or tofu/objectstorage, tofu/openbao, tofu/zitadel, tofu/infomaniak, tofu/cloudflare
tofu fmt            # must produce no output
tofu validate
tofu init
tofu plan
```

`tofu init -backend=false` initialises providers only and needs no credentials -
useful for `fmt`/`validate` when the S3 keys are not to hand.

Read-only inspection of the live project uses the `hcloud` CLI, which is configured
with its own token (context `d3strukt0r-infrastructure`), independent of
`HCLOUD_TOKEN`:

```sh
hcloud server list -o json
hcloud firewall list -o json
```

Ansible runs from `ansible/`, where `ansible.cfg` sets the default inventory:

```sh
cd ansible
ansible-inventory --graph          # prod with three hosts, home empty
ansible-playbook prod.yml --check --diff
```

Applies and playbook runs that change something are the admin's to run, not an agent's.

### Rules for OpenTofu in this repo

- **Never run `tofu destroy`.**
- **Never `tofu apply` a plan that does more than the change you made.** Without a change it
  is `0 to add, 0 to change, 0 to destroy`; with one, exactly the resources and attributes you
  edited (a resize: `1 to change`, the server's `server_type`). Anything else - another
  resource, `forces replacement`, `must be replaced`, `will be destroyed` - is a bug in the
  config: fix the config and re-plan.
- Adoption of existing resources goes through `import` blocks in the module's `imports.tf`,
  not `tofu import` CLI calls, so it stays reviewable in git.

### Rules for Ansible in this repo

Details are in `ansible/README.md` and each role's `ansible/roles/<role>/README.md`.

- Run **from the `ansible/` directory** - `ansible.cfg` is only read from the current
  directory, and the inventory's token lookup uses a path relative to it.
- **Inventory decides membership, the playbook's `hosts:` decides what that means, and there
  are no feature flags.** A default inventory is set, which is safe only because `hosts:`
  constrains each playbook. **Do not write a playbook with `hosts: all`**, or that guarantee
  is gone.
- `prod.yml` runs the k3s role in three plays (first server, other servers, workers), with
  `prod-01` written out literally in the host patterns and kept in step with `k3s_init_node` -
  see `ansible/roles/k3s/README.md`. Workers are k3s agents: a Hetzner label `role=agent` puts a
  node into `prod_agents`, and it must never run as a server (etcd stays at three members).
- `kubeconfig.yml`, `argocd.yml` and `secrets.yml` run from the admin's machine and are not
  imported by `site.yml`.

### cloud-init

`user_data` is a two-line `#include` of `cloud-init/node.yaml` on `master`, so editing it
changes only nodes created or rebuilt afterwards, never running ones. **`cloud-init/k3s.yaml`
must stay** until `prod-01..03` are gone, and it must hold no comments - every line of an
`#include` file is read as a URL. Details in [`cloud-init/README.md`](cloud-init/README.md).

## Design principles

- **As little manual care as necessary** ([ADR 0008](docs/adr/0008-as-little-manual-care-as-possible.md)).
  The cluster is run by one admin with limited
  operations experience: prefer a self-healing design, even at the cost of an extra component,
  as long as that component needs no care itself. Before recommending a tool, look for open
  bugs in the failure paths it would be trusted with. Every manual step that remains gets a
  written runbook in the README of its directory, and anything that can fail silently gets an
  alert.
- **Self-hosted, with the source available** ([ADR 0007](docs/adr/0007-self-sufficient-open-source.md)):
  open source preferred, source-available accepted. A hosted or SaaS service only as a bridge
  with a named replacement (ntfy.sh for alerts until ntfy runs self-hosted, mailomat for app
  mail until Postal runs); notifications never go
  through Telegram, Discord or Slack (ntfy, email or Matrix instead). No deeper coupling to
  Cloudflare than DNS and its proxy, since DNS may move in-house one day.
- **Use the tool's own mechanism** before adding another program: a module's
  `terraform.tfvars`, the backend's AWS profile, a chart value. No sourced env files or extra
  tools just to hold credentials.
- **Never co-locate pods for speed** (pod affinity to put an app next to its cache or database;
  user rule, 2026-11-05): a pod must be able to run on any node - tying it to another pod's
  node defeats what the cluster is for, and it cannot scale, since dozens of sites cannot all
  share the node of one shared Valkey or database. Latency is cut in the client instead: a local
  cache, a faster driver.

## Conventions

**A decision that changes other components, is costly to reverse or sets a principle gets a
record** in `docs/adr/` ([`docs/adr/README.md`](docs/adr/README.md) holds the test, the rules and
the template); any other decision goes under "Decisions" in the README of its directory;
[`docs/architecture.md`](docs/architecture.md) is the overview that links them.

**Every reference to a 1Password item carries its title and its link** (user rule,
2026-09-30), so either finds it: in Markdown `` [`Title`](link) ``, in code comments the title
and the link on the line below; values the code uses (`item:` in group_vars, titles in `op`
commands) stay titles, since `op` finds items by title. That covers the docs, the
`terraform.tfvars.example` files (and the local tfvars), `variables.tf`, group_vars and every
ExternalSecret whose OpenBao value comes from 1Password. The link is the app's "copy link",
built from IDs only:
`op item get '<title>' --account my.1password.com --format json | jq -r --arg a "$(op account list --format json | jq -r '.[] | select(.url=="my.1password.com") | .account_uuid')" '"https://start.1password.com/open/i?a=\($a)&v=\(.vault.id)&i=\(.id)&h=my.1password.com"'`.
It opens only for someone signed in with access to the vault; it exposes account, vault and
item IDs (accepted) and **goes stale when an item is recreated** - regenerate its links then.

**A login button says "Single Sign-On", never "Zitadel"** (user decision 2026-11-30): no text
people see names the identity provider. Zitadel is a tool name, not the concept, and nobody
outside needs to know which identity provider runs; people know "OpenID Connect", "OIDC",
"Single Sign-On" and "SSO", and "Single Sign-On" is the most widely understood of those. A new
login gets "Single Sign-On"; the existing ones in WordPress, Argo CD, Grafana, pgAdmin, Matomo
and zot still say "OpenID Connect" until they are relabelled (decided, not built on
2026-11-30). Where a tool fixes the label itself, it stays: OpenBao's own "OIDC Provider" and
RabbitMQ's login button. Only the button's label - internal names (a provider key, a config
section) may still say `zitadel`.

**Every directory documents itself in its `README.md`**, updated in the same change: a tofu
module, an Ansible role, a Kubernetes component or cluster subdirectory. The README holds the
design, every setting that differs from upstream and why, and the runbooks; this file holds
only what applies across directories.

**Things are named after what they are** - the `prod` cluster and its nodes - not after the
tool: `k3s` appears only where something genuinely is k3s (the Ansible role that installs it,
its paths and flags). Decided 2026-09-23 with the rename from `k3s` to `prod`, so a name stays
true when the tool behind it changes. Renaming is expensive where the name is an identity: the
rename from `k3s-0N` to `prod-0N` needed k3s uninstalled first, since the server name is the
hostname, the node name and the etcd member name
([`tofu/hcloud/README.md`](tofu/hcloud/README.md)).

**An app keeps its full name everywhere** - namespace, bucket, database, OpenBao paths,
1Password titles, Terraform names: `wedding-manuele-robine`, never a shortened `wedding` (user
rule, 2026-10-02), so a search for the name finds every piece; a shortened name drifts between
systems. Where a name cannot hold a hyphen, the hyphens become underscores
(`wedding_manuele_robine`). The app's own 1Password items carry its display name
(`Wedding Manuele Robine | Prod | App`); items of a cluster service keep the technical name
(`MariaDB | Prod | wedding-manuele-robine`). Kubernetes' recommended labels
(`app.kubernetes.io/name`) complement this rather than replace it: buckets, databases and
1Password items have no labels (researched 2026-11-30).

**GitHub Actions are referenced by their major version** (`actions/checkout@v7`), never a commit
SHA or an exact release tag (user decision 2026-11-09: "no need for actions/checkout@<sha>, just
use major version everywhere"), so minor and patch releases arrive without a commit, like a
chart's patch range. Look up the current major when writing a workflow
(`gh api repos/<owner>/<action>/releases/latest`). The accepted risk: a tag can be repointed if
an action's repository is compromised, so the next run uses the attacker's code with the
workflow's token; the workflows use only GitHub's own actions, no secrets, and a token limited
to `contents: read`. A SHA pin is immutable but means a commit per update, by hand without
Renovate or Dependabot; with one of them in place that trade changes (researched 2026-11-30).

**Upstream contributions go search, issue, then pull request** (user rule, 2026-11-20: "first
check if there are no issues or prs about this, create an issue first, which the pr then
references"). Search the project's issues and pull requests, open and closed, in several
phrasings, and its discussions or feedback portal; if one fits, comment there instead of
opening a duplicate. Otherwise open an issue with the project's template (where a project takes
feature requests only on a feedback portal, the portal post is the issue), then the pull request
referencing it ("Closes #N"), in the project's own commit style, following its template and
CONTRIBUTING, with checkboxes filled honestly. A CLA is the admin's to sign. Maintainers see the
problem before the code, and some projects accept feature pull requests only for an accepted
request. A workaround kept here names its upstream issue next to it and goes once the fix is
released; a fork exists only to hold a pull request and is deleted once it is merged.

**This file is for every coding agent; `CLAUDE.md` stays local** (decided 2026-10-01, when the
committed `CLAUDE.md` of almost 2000 lines moved here and was split into one README per
directory), so every agent reads the same rules and this file stays short enough to read before
every change. `CLAUDE.md` is the one-line import at the top; `.claude/rules/` repeat the rules
for the directory being edited and are kept in step with this file. Procedures that span layers
are skills with scripts of their own (`.claude/skills/`, listed under "Commands"), since they
have no single directory to live in and their preflight checks are scripts, not prose; other
agents read their `SKILL.md`. A committed symlink `CLAUDE.md` -> `AGENTS.md` would save the
per-checkout step, but needs extra privileges on Windows and allows no local additions
(researched 2026-11-30).

**Every `kubectl` command names its context** (`--context d3strukt0r-prod-admin`, or
`d3strukt0r-prod` through Zitadel) - the admin's current context may be another cluster.

### Kubernetes

- **Pushing to `master` is deploying**, pruning included; branch protection is a security
  control. Never re-apply `kubernetes/` manifests from Ansible or by hand while Argo CD runs -
  a working copy that differs from `master` fights its self-heal
  ([`kubernetes/components/argocd/README.md`](kubernetes/components/argocd/README.md)).
- **`kubernetes/clusters/<name>/` decides what runs where; `kubernetes/components/<app>/`
  holds how**, shared by clusters. A cluster that needs something different gets a Kustomize
  overlay in its own directory, not a copy of the component.
  **Versions update themselves wherever the tool can** (user decision 2026-11-17): an upstream
  that publishes a Helm chart gets that chart in the cluster's Application, its values from
  `components/<app>/` as a second source (a third for extra manifests); Kustomize over a pinned
  upstream manifest only where there is no chart or a reason demands it (Argo CD's bootstrap),
  written next to the pin. **A chart follows its patch releases by itself**
  (`targetRevision: "~X.Y.Z"` - no update commits in git); a minor or major is a deliberate
  change after reading its changelog and rendering it. An image we set ourselves runs on a
  `major.minor` or `major` tag with Keel (below) where the image has one; an exact tag only where
  floating is unsafe - operator-managed database images (both instances must match), Traefik (its
  plugin runs in Yaegi, tested per version) - or no floating tag exists, with the reason next to
  it. The running chart version is in Argo CD, not git ("Chart versions" in
  [`kubernetes/components/argocd/README.md`](kubernetes/components/argocd/README.md#chart-versions)).
  **An app type with several instances gets a chart of our own** in `kubernetes/charts/<name>/`
  (today `wordpress`): Argo CD renders it from git on `master` (no tags, no chart registry) and each
  instance's Application reads its values from `components/<app>/values.yaml`, so a chart change
  reaches every instance at once - render and diff them all first
  ([`kubernetes/charts/wordpress/README.md`](kubernetes/charts/wordpress/README.md)).
- **The Application finalizer** `resources-finalizer.argocd.argoproj.io` decides whether
  deleting a file from `clusters/<name>/` deletes what the Application deployed; without it
  only the Application goes and its resources keep running, untracked.
  - It is on apps whose data lives elsewhere or does not matter: `gatus`, `zitadel`,
    `oauth2-proxy`, `phpmyadmin`, `pgadmin`, `reloader`, `keel`, `wedding-manuele-robine`,
    `robines-portfolio`, `arepazo`, `wundexpertinplus`, `d3strukt0r-portfolio`,
    `weleda-webcenter-text-export`, `matomo`, `kured`, `alloy`, `etcd-snapshots`,
    `cluster-rbac`, `tempo`, `argocd-integrations`, `valkey-cache`, `hetzner-watch`,
    `mailomat-watch`, `domain-redirects`, `clamav`, `goldilocks`, `descheduler`, `spegel`,
    `zot`. A Postgres app's database and role stay when it goes (CloudNativePG's reclaim policies default to `retain`); a MariaDB
    app's objects set `cleanupPolicy: Skip`, since mariadb-operator's default is `Delete`.
  - **Never on an app that brings CRDs** (deleting a CRD deletes every object of its kind):
    cert-manager, external-secrets, kyverno, cloudnative-pg, the mariadb-operator ones,
    system-upgrade-controller, kube-prometheus-stack, kubeelasti, trust-manager,
    vertical-pod-autoscaler, rabbitmq-operators. **Never on an
    app with a volume** (openbao, mariadb, postgres, loki, kube-prometheus-stack, valkey-state, rabbitmq). **Never on the
    foundation**: root, private, argocd, hcloud-csi, traefik, coredns (it tracks k3s's CoreDNS
    Deployment). **Never on `priority-classes`**: a pod naming a missing class is refused.
  - An app with the finalizer brings its own `namespace.yaml` instead of `CreateNamespace`,
    since Argo CD never deletes a namespace it created that way. Apps in `kube-system` get no
    `namespace.yaml`, or removing them would delete `kube-system`.
  - Details: "Pruning and the finalizer" in
    [`kubernetes/components/argocd/README.md`](kubernetes/components/argocd/README.md#pruning-and-the-finalizer).
- **Render a chart with our values before trusting a key** (`helm template` with the pinned
  version and `components/<app>/values.yaml`): chart docs and READMEs drift from what the
  templates actually read.
- **Large CRDs need `ServerSideApply=true`** on the Application; operators that default fields
  in their objects need `ServerSideDiff=true`, or the app stays OutOfSync. A ServiceMonitor,
  PodMonitor, PrometheusRule or ScrapeConfig carries `SkipDryRunOnMissingResource=true`, since
  its CRD belongs to another Application: in a Kustomize directory through the shared Component
  `kubernetes/shared/monitoring-sync-options` (under `components:`), in a Helm template itself.
- **Every namespace runs the restricted Pod Security Standard** (see "Pod Security" below).
- **Default resources come from Kyverno's LimitRange** (requests 50m CPU, 32Mi memory, 50Mi
  ephemeral storage; limits 128Mi memory, 1Gi ephemeral storage). **No CPU limits**, anywhere:
  they throttle an idle node. A container sets its memory itself only where the defaults do
  not fit, and always in `kube-system` and `system-upgrade`, which have no LimitRange: the
  request the p95 of real memory (working set minus active file cache) over a window of days,
  rounded up to 16 MiB; the limit the highest **expected** working set ÷ 0.8 (x 1.25), rounded up to
  32 MiB - the peaks the software genuinely has (a backup, a heavy query, a start), never a leak
  or a bug: those are what the limit is there to reveal, so they are investigated, not sized for
  (user decision 2026-11-18). A container that holds data by design
  (Traefik with the upload scan's bodies) sizes its limit from that design instead, the
  derivation written next to it
  ([`kubernetes/components/kyverno/README.md`](kubernetes/components/kyverno/README.md)).
- **Only Cloudflare reaches a proxied name, and only files clamd calls clean.** Every route of a
  name Cloudflare proxies puts the Middleware `cloudflare-only` first
  (`<namespace>_cloudflare-only@kubernetescrd`) - a chain that admits only Cloudflare, limits each
  visitor (an app whose genuine use needs more raises its own copy's limit,
  [`kubernetes/charts/cloudflare-only/README.md`](kubernetes/charts/cloudflare-only/README.md))
  and ends with the upload scan
  ([`kubernetes/components/traefik/README.md`, "Upload
  scan"](kubernetes/components/traefik/README.md#upload-scan)); its app
  brings the namespace's copy - a chart of ours as the subchart `kubernetes/charts/cloudflare-only`,
  a Kustomize directory by listing `kubernetes/charts/cloudflare-only/files` (Traefik takes
  middlewares only from the route's own namespace). DNS-only routes leave it out and carry the
  label `d3strukt0r.dev/dns-only: "true"`; Kyverno refuses any other route without it
  ([`kubernetes/charts/cloudflare-only/README.md`](kubernetes/charts/cloudflare-only/README.md)).
- **A redirect lives with the app it leads to** (user rule, 2026-11-24): an app's former or
  extra names that redirect to it are a Middleware and an Ingress in its own component
  (`components/weleda-webcenter-text-export/redirect.yaml`). `components/domain-redirects` holds
  only redirects to targets outside the cluster; once such a target moves onto the cluster, its
  redirects move into its component. Redirects are temporary (302): browsers keep a permanent one
  forever.
- **Images come only from `docker.io`, `ghcr.io`, `quay.io`, `registry.k8s.io`,
  `public.ecr.aws`, `us-docker.pkg.dev` and our own `registry.d3strukt0r.dev`** (Kyverno's
  `allowed-registries`); a new registry is one entry there, one in zot's mirror and one in the
  nodes' `k3s_registries` (`ansible/roles/k3s/README.md`, "Pulling through zot"). **Our own
  images go to Docker Hub for now** (user decision 2026-11-19); zot (`registry.d3strukt0r.dev`)
  holds an image of ours only where that is decided for that image, not as a rule. Either way
  the nodes pull Docker Hub through zot's mirror. A Docker Hub image on a free account is public:
  nothing secret goes into it ([`kubernetes/components/zot/README.md`](kubernetes/components/zot/README.md)).
- **Secret values never enter git or OpenTofu state.** They go into OpenBao with
  `bao kv put` (JSON on stdin) and reach workloads through an ExternalSecret against the
  `ClusterSecretStore` `openbao`
  ([`kubernetes/components/external-secrets/README.md`](kubernetes/components/external-secrets/README.md),
  [`tofu/openbao/README.md`](tofu/openbao/README.md)), **each key listed in `data`**
  (`secretKey` -> `key`/`property`), never `dataFrom` (user rule, 2026-10-20). Every
  ExternalSecret refreshes every `5m` - the CRD's default is an hour: in a Kustomize directory
  the shared Component `kubernetes/shared/external-secret-defaults` sets that and the store
  (listed under `components:`, the ExternalSecret leaves both out); a Helm template or a plain
  directory sets them itself. Only the bootstrap Secrets come from 1Password through
  `ansible/secrets.yml`.
- **An app that reads a Secret or ConfigMap only at start opts in to Reloader**: the annotation
  `secret.reloader.stakater.com/reload: <name>` (or `configmap.`) on its workload and its
  namespace in `reloader.namespaces` - External Secrets updates Secrets in place, so nothing
  else restarts it after a change in OpenBao. Never on operator-managed databases or OpenBao;
  not on Traefik either, whose upload-scan plugin source restarts it through a hash annotation
  instead (Reloader would need to read Secrets in `kube-system`)
  ([`kubernetes/components/reloader/README.md`](kubernetes/components/reloader/README.md)).
- **An app on a floating tag** (`:latest`, `:1`) opts in to Keel: `keel.sh/policy: force`,
  `keel.sh/matchTag: "true"` and `keel.sh/trigger: poll` on its workload, `imagePullPolicy:
  Always`, and a Docker Hub image written **without** `docker.io/` - Keel writes the short form
  back, and the long one in git would make self-heal roll it out twice
  ([`kubernetes/components/keel/README.md`](kubernetes/components/keel/README.md)).
- **The databases are shared**: one PostgreSQL (CloudNativePG) and one MariaDB, a database per
  app. An app's database objects live in the app's own component with `namespace: postgres`
  (`DatabaseRole`/`Database`) or `namespace: mariadb` (`User`/`Grant`/`Database`); the database's
  CA reaches the app through a label on its namespace (trust-manager)
  ([`kubernetes/components/postgres/README.md`](kubernetes/components/postgres/README.md),
  [`kubernetes/components/mariadb/README.md`](kubernetes/components/mariadb/README.md)).
  **So is the AMQP broker**: one RabbitMQ, a vhost and user per app, as `Vhost`/`User`/`Permission`
  in the app's component with `namespace: rabbitmq`, its CA through the same kind of label
  ([`kubernetes/components/rabbitmq/README.md`](kubernetes/components/rabbitmq/README.md)).
- **Persistent data is on Hetzner Volumes** (`hcloud-volumes`, `Retain`), never a node disk;
  consolidate at the service, not the disk
  ([`kubernetes/components/hcloud-csi/README.md`](kubernetes/components/hcloud-csi/README.md)).

### Pod Security

Every namespace runs under the **restricted** Pod Security Standard, enforced by the API
server itself (Pod Security Admission) - not by Kyverno, which lets pods through unchecked while it
is down, refuses policy changes until it is back and generates nothing until the first background
scan after that ([`kubernetes/components/kyverno/README.md`, "When
Kyverno is down"](kubernetes/components/kyverno/README.md#when-kyverno-is-down)). The built-in
admission cannot be down while the API server is up. The k3s role configures it (`psa.yaml`,
`k3s_psa_exempt_namespaces`) - see "Pod Security admission" in `ansible/roles/k3s/README.md`.

- **Restricted means**, for every container: `runAsNonRoot`, `allowPrivilegeEscalation:
  false`, `capabilities.drop: [ALL]` (only `NET_BIND_SERVICE` may be added back),
  `seccompProfile: RuntimeDefault`, and no host namespaces, host paths or privileged mode.
  A pod that misses one is rejected at creation, with the reasons in the error.
- **Infrastructure namespaces are exempt** (`k3s_psa_exempt_namespaces` in
  `ansible/roles/k3s/defaults/main.yml`). A new infrastructure component that needs more than
  the restricted standard goes onto that list in the commit that deploys it. One app is on it as
  a temporary exception (`wedding-manuele-robine`, root images, frozen until its successor
  replaces it); apps otherwise never are.
- **The namespace label can override the default.** A namespace labelled
  `pod-security.kubernetes.io/enforce: baseline` (or `privileged`) gets that instead, so
  whoever may edit namespaces - today only the admin - can loosen it. Prefer adding a
  namespace to the exemption list over a label, so every exception stays in one reviewed
  place.
- The Kyverno default-resources exclusions and `k3s_psa_exempt_namespaces` are independent:
  one is about default resources, the other about privileges.

## The night's maintenance order

Everything that restarts or changes a node happens at night and is done by 06:00 Zurich
time, in windows that never overlap - so an upgrade and a reboot can never take out two
etcd members at once. All times are Europe/Zurich; the nodes' clocks stay on UTC.

| Time | What |
|---|---|
| 02:00 (01:00 in winter) | etcd snapshot (00:00 UTC, k3s's schedule) |
| 02:30-03:30 | k3s upgrades (system-upgrade-controller Plan window) |
| 03:00 + up to 5 min | package lists fetched (changes nothing on the node) |
| 03:30 + up to 15 min | OS updates (unattended-upgrades) |
| 04:00-05:30 | reboots by kured, only where a kernel update asks for one |
| 05:50 | pods moved back onto a node the reboots left empty (descheduler; moves pods, never touches a node - a moved single-replica site is down for minutes, so this stays in the night) |
| 05:55 | WordPress sites restarted where a plugin or theme has a newer release its range allows and the running pod has not installed it - one the reboots or the descheduler restarted is not restarted again (CronJob `plugin-updates`, from the sites' own check at 00:45; restarts a pod, never touches a node - a rolling update of 1-2.5 minutes, the site stays up; a stuck rollout keeps the old pod serving) |

Each window is described with its owner: etcd snapshots in
[`kubernetes/clusters/prod/etcd-snapshots/README.md`](kubernetes/clusters/prod/etcd-snapshots/README.md),
k3s upgrades in
[`kubernetes/components/system-upgrade-controller/README.md`](kubernetes/components/system-upgrade-controller/README.md),
OS updates in [`ansible/roles/os_updates/README.md`](ansible/roles/os_updates/README.md),
reboots in [`kubernetes/components/kured/README.md`](kubernetes/components/kured/README.md),
WordPress restarts in [`kubernetes/charts/wordpress/README.md`,
"Nightly updates"](kubernetes/charts/wordpress/README.md#nightly-updates). A new scheduled job that
touches nodes must fit between them.

## What a second cluster would need

`kubernetes/` is already laid out per cluster, because once Argo CD is bootstrapped its
paths are live and moving them risks pruning. Names are per cluster too - servers,
network, placement group, firewall, label, Ansible group and kubeconfig all say `prod`.
What is still single-cluster is the *structure*, deliberately left until a second cluster
is actually coming, since nothing live depends on it:

- **Inventory.** `inventories/hcloud.yml` selects `cluster=prod` into the `prod` group. A
  second cluster is a second source file selecting `cluster=<name>` into its own group,
  with its own `group_vars/<name>.yml` (`cluster_name`, `k3s_init_node`,
  `admin_kubeconfig`). A second cluster's nodes cannot leak into `prod`, because the label
  differs.
- **Playbooks.** `prod.yml`, `kubeconfig.yml` and `argocd.yml` name `prod-01` literally in
  their host patterns, so each cluster needs its own copies or the plays need
  restructuring.
- **`tofu/hcloud/`** has one network, placement group and firewall, all for `prod`, as
  single resources. A second cluster in the same project means turning those into
  per-cluster maps (or a local module), with a `moved` block per address.

## Index

Before changing files under a directory, read the `README.md` of that directory (and of its
component); update it in the same change.

| Document | What it covers |
|---|---|
| [`docs/architecture.md`](docs/architecture.md) | The entry point in arc42's twelve chapters: external systems, cross-component flows, quality goals, accepted risks, glossary; links for the rest |
| [`docs/adr/README.md`](docs/adr/README.md) | The architecture decision records: why each cross-cutting choice was made and what else was weighed; how to write one |
| [`tofu/README.md`](tofu/README.md) | Credentials model, state bucket and backend, restoring an old state |
| [`tofu/hcloud/README.md`](tofu/hcloud/README.md) | Servers, network, firewall, placement group; adopted resources, destroy protection |
| [`tofu/objectstorage/README.md`](tofu/objectstorage/README.md) | Buckets, lifecycle rules, bucket policies scoping each S3 key |
| [`tofu/openbao/README.md`](tofu/openbao/README.md) | OpenBao's engine, Kubernetes auth, policies, OIDC login; putting values in |
| [`tofu/zitadel/README.md`](tofu/zitadel/README.md) | Zitadel's policies, domains, projects, roles, apps and the groups claim |
| [`tofu/infomaniak/README.md`](tofu/infomaniak/README.md) | Registrar delegation and DNSSEC checks, drift correction |
| [`tofu/cloudflare/README.md`](tofu/cloudflare/README.md) | Both Cloudflare accounts, zones, records, every web name and what serves it, CAA and TLS settings |
| [`cloud-init/README.md`](cloud-init/README.md) | Node bootstrap at first boot; why `k3s.yaml` still exists |
| [`ansible/README.md`](ansible/README.md) | Layout, selection model, inventories, playbooks, the two kubeconfigs |
| [`ansible/roles/k3s/README.md`](ansible/roles/k3s/README.md) | Installing k3s, its config drop-ins, Pod Security, Zitadel authentication |
| [`ansible/roles/hostname/README.md`](ansible/roles/hostname/README.md) | Pinning the hostname for cloud-init |
| [`ansible/roles/os_updates/README.md`](ansible/roles/os_updates/README.md) | Moving unattended-upgrades into the night's window |
| [`ansible/roles/kernel_modules/README.md`](ansible/roles/kernel_modules/README.md) | Kernel modules the nodes never load (sctp) |
| [`ansible/roles/node_metrics/README.md`](ansible/roles/node_metrics/README.md) | Node numbers for node-exporter's textfile collector: inotify use and limit, pending apt updates |
| [`ansible/roles/argocd/README.md`](ansible/roles/argocd/README.md) | Bootstrapping Argo CD once |
| [`ansible/roles/cluster_secrets/README.md`](ansible/roles/cluster_secrets/README.md) | The bootstrap Secrets from 1Password |
| [`ansible/roles/swap/README.md`](ansible/roles/swap/README.md) | The unreferenced swap role and what its values claim |
| [`kubernetes/README.md`](kubernetes/README.md) | Layout, adding components and clusters, kubectl, UIs, what a pod must look like |
| [`kubernetes/components/argocd/README.md`](kubernetes/components/argocd/README.md) | Argo CD: pruning and the finalizer, installation, login, upgrades, runbooks |
| [`kubernetes/components/argocd-integrations/README.md`](kubernetes/components/argocd-integrations/README.md) | Argo CD's certificate, webhook secret and monitors |
| [`kubernetes/components/hcloud-csi/README.md`](kubernetes/components/hcloud-csi/README.md) | Hetzner Volumes, limits, `Retain`, removing released volumes |
| [`kubernetes/components/openbao/README.md`](kubernetes/components/openbao/README.md) | OpenBao: static seal, recovery keys, snapshots, restore |
| [`kubernetes/components/external-secrets/README.md`](kubernetes/components/external-secrets/README.md) | The `openbao` store and writing an ExternalSecret |
| [`kubernetes/components/system-upgrade-controller/README.md`](kubernetes/components/system-upgrade-controller/README.md) | k3s upgrades: channel, window, failed Jobs |
| [`kubernetes/components/kured/README.md`](kubernetes/components/kured/README.md) | Reboots after kernel updates, blocked drains |
| [`kubernetes/components/descheduler/README.md`](kubernetes/components/descheduler/README.md) | Rebalancing pods after the reboot window: what it may evict, its schedule, its log, running it by hand |
| [`kubernetes/components/coredns/README.md`](kubernetes/components/coredns/README.md) | Two replicas and a drain budget for k3s's CoreDNS, the partial-manifest trap |
| [`kubernetes/components/kyverno/README.md`](kubernetes/components/kyverno/README.md) | Default resources, allowed registries, routes only through Cloudflare |
| [`kubernetes/components/traefik/README.md`](kubernetes/components/traefik/README.md) | Ingress on the host network, ingress nodes, the dashboard; the upload scan plugin, its tests, its comparison with PHP, refusing and its alerts |
| [`kubernetes/components/cert-manager/README.md`](kubernetes/components/cert-manager/README.md) | DNS-01 issuers, the Cloudflare tokens, requesting a certificate |
| [`kubernetes/components/cluster-rbac/README.md`](kubernetes/components/cluster-rbac/README.md) | Cluster-wide rights for Zitadel logins, revoking |
| [`kubernetes/components/priority-classes/README.md`](kubernetes/components/priority-classes/README.md) | `stateful-core`: the databases and OpenBao evicted last |
| [`kubernetes/components/gatus/README.md`](kubernetes/components/gatus/README.md) | The status page, the Watchdog heartbeat, adding checks |
| [`kubernetes/components/hetzner-watch/README.md`](kubernetes/components/hetzner-watch/README.md) | What it watches in the Hetzner API, change-only messages, its state ConfigMap and token |
| [`kubernetes/components/mailomat-watch/README.md`](kubernetes/components/mailomat-watch/README.md) | mailomat's events in Loki, the lost-mail alerts, a token per domain, searching sent mail |
| [`kubernetes/components/domain-redirects/README.md`](kubernetes/components/domain-redirects/README.md) | Whole domains redirected to another by Traefik; adding a domain |
| [`kubernetes/components/clamav/README.md`](kubernetes/components/clamav/README.md) | The shared virus scanner: clamd, its signatures, who may reach it, testing a scan |
| [`kubernetes/components/kube-prometheus-stack/README.md`](kubernetes/components/kube-prometheus-stack/README.md) | Prometheus, Alertmanager, Grafana, scraping k3s, alerts |
| [`kubernetes/components/loki/README.md`](kubernetes/components/loki/README.md) | Log storage, retention, searching logs |
| [`kubernetes/components/tempo/README.md`](kubernetes/components/tempo/README.md) | Trace storage, retention, the metrics generator, searching traces |
| [`kubernetes/components/alloy/README.md`](kubernetes/components/alloy/README.md) | Log collection on every node; the traces' entry on the way to Tempo; the counter behind alerts on log lines |
| [`kubernetes/components/mariadb-operator/README.md`](kubernetes/components/mariadb-operator/README.md) | The MariaDB operator, its CRDs and webhook |
| [`kubernetes/components/rabbitmq-operators/README.md`](kubernetes/components/rabbitmq-operators/README.md) | RabbitMQ's Cluster and Messaging Topology operators: pinned manifests, upgrading |
| [`kubernetes/components/rabbitmq/README.md`](kubernetes/components/rabbitmq/README.md) | The shared AMQP broker: TLS only, its CA, the UI's Zitadel login, alerts, adding an app |
| [`kubernetes/components/mariadb/README.md`](kubernetes/components/mariadb/README.md) | The shared MariaDB: failover, backups, PITR, runbooks |
| [`kubernetes/components/cloudnative-pg/README.md`](kubernetes/components/cloudnative-pg/README.md) | The PostgreSQL operator and the Barman Cloud plugin |
| [`kubernetes/components/postgres/README.md`](kubernetes/components/postgres/README.md) | The shared PostgreSQL: adding an app, failover, restore |
| [`kubernetes/components/zitadel/README.md`](kubernetes/components/zitadel/README.md) | The identity provider, its database, keys and groups webhook |
| [`kubernetes/components/oauth2-proxy/README.md`](kubernetes/components/oauth2-proxy/README.md) | The login gate for UIs without their own Zitadel login |
| [`kubernetes/components/phpmyadmin/README.md`](kubernetes/components/phpmyadmin/README.md) | The shared MariaDB's web UI, its configuration storage |
| [`kubernetes/components/pgadmin/README.md`](kubernetes/components/pgadmin/README.md) | The shared PostgreSQL's web UI, its Zitadel login and configuration database |
| [`kubernetes/components/reloader/README.md`](kubernetes/components/reloader/README.md) | Restarting apps when a Secret or ConfigMap they read at start changes |
| [`kubernetes/components/trust-manager/README.md`](kubernetes/components/trust-manager/README.md) | The databases' CA certificates in the apps' namespaces |
| [`kubernetes/components/valkey-cache/README.md`](kubernetes/components/valkey-cache/README.md) | The shared cache: a database per app, its users, adding an app |
| [`kubernetes/components/valkey-state/README.md`](kubernetes/components/valkey-state/README.md) | The shared state on a volume: sessions, locks, zot's logins; a database per app, adding an app |
| [`kubernetes/components/zot/README.md`](kubernetes/components/zot/README.md) | The container registry: the mirror, our own images where decided per image, logins, API keys, restoring a layer |
| [`kubernetes/components/spegel/README.md`](kubernetes/components/spegel/README.md) | Layer sharing between the nodes: tags refused, the k3s endpoints, its open bugs, checking it |
| [`kubernetes/components/keel/README.md`](kubernetes/components/keel/README.md) | Rolling out new images under floating tags, opting an app in |
| [`kubernetes/components/wedding-manuele-robine/README.md`](kubernetes/components/wedding-manuele-robine/README.md) | The wedding website, frozen until its successor replaces it; moving it from prod-old |
| [`kubernetes/shared/external-secret-defaults/README.md`](kubernetes/shared/external-secret-defaults/README.md) | The Kustomize Component giving every ExternalSecret its store and refresh interval |
| [`kubernetes/shared/monitoring-sync-options/README.md`](kubernetes/shared/monitoring-sync-options/README.md) | The Kustomize Component giving every monitor and rule its Argo CD sync option |
| [`kubernetes/shared/valkey-acl-sync/README.md`](kubernetes/shared/valkey-acl-sync/README.md) | The Kustomize Component with the sidecar scripts that apply both Valkeys' users while they run; when a line is refused |
| [`kubernetes/charts/wordpress/README.md`](kubernetes/charts/wordpress/README.md) | The WordPress chart every site uses: values, design, rolling out a chart change, adding a site |
| [`kubernetes/components/robines-portfolio/README.md`](kubernetes/components/robines-portfolio/README.md) | The old WordPress portfolio: its values for the WordPress chart and what is particular to it |
| [`kubernetes/components/arepazo/README.md`](kubernetes/components/arepazo/README.md) | The WooCommerce shop: its values for the WordPress chart (private files, memory, languages) |
| [`kubernetes/components/wundexpertinplus/README.md`](kubernetes/components/wundexpertinplus/README.md) | The old Wund Expertin Plus site: its values for the WordPress chart, bringing it back from prod-old's backup, what was cleaned up, Content through Claude |
| [`kubernetes/components/d3strukt0r-portfolio/README.md`](kubernetes/components/d3strukt0r-portfolio/README.md) | The WordPress portfolio at old.d3strukt0r.dev: its values for the WordPress chart, installing it fresh, its accounts |
| [`kubernetes/components/weleda-webcenter-text-export/README.md`](kubernetes/components/weleda-webcenter-text-export/README.md) | The Web Center text converter: its image, tag policy and the Worker it replaced |
| [`kubernetes/components/matomo/README.md`](kubernetes/components/matomo/README.md) | Web analytics for every site: Zitadel login, installing, GeoIP, archiving, adding a site |
| [`kubernetes/components/kubeelasti/README.md`](kubernetes/components/kubeelasti/README.md) | Scale to zero, letting an app sleep |
| [`kubernetes/components/vertical-pod-autoscaler/README.md`](kubernetes/components/vertical-pod-autoscaler/README.md) | The VPA recommender: its formula, floors, history, open bugs, reading a recommendation |
| [`kubernetes/components/goldilocks/README.md`](kubernetes/components/goldilocks/README.md) | VPA objects for every workload and the page showing their recommendations; reading it, removing it |
| [`kubernetes/clusters/prod/etcd-snapshots/README.md`](kubernetes/clusters/prod/etcd-snapshots/README.md) | etcd snapshots to Object Storage, restoring one |
