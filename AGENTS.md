# AGENTS.md

Guidance for AI coding agents (Claude Code, Codex, OpenCode, Cursor, …) working in this
repository. Claude Code reads `CLAUDE.md` instead, which is not in git: create it once per
checkout as a one-line import of this file:

```sh
printf '@AGENTS.md\n' > CLAUDE.md
```

Path-scoped rules for Claude Code are in `.claude/rules/`; they point at the rules for the
directory being edited, in the READMEs that own them.

## What this is

Infrastructure for a small Kubernetes cluster, `prod`, on Hetzner Cloud
(`Team-MaRo/infrastructure`), running the k3s distribution. Three servers and one worker in
nbg1, private network, one public firewall. There is no application code here - everything is
declarative infrastructure. Only what this repo deploys or runs is its business: an app's own
code, CI and dependency updates belong to that app's repository and its sessions (a
frontend-only app gets no notes, research or watch items here - like the new portfolio in the
repository `rubynnn-portfolio`; the WordPress site of that name here is the old one).

- `tofu/` - the cloud resources, one root module and state key per directory
  ([`tofu/README.md`](tofu/README.md), [ADR 0065](docs/adr/0065-independent-tofu-modules.md))
- `cloud-init/node.yaml` - node bootstrap, consumed over HTTPS ([`cloud-init/README.md`](cloud-init/README.md))
- `ansible/` - configures the running nodes, installs k3s, bootstraps Argo CD ([`ansible/README.md`](ansible/README.md))
- `kubernetes/` - what runs on the cluster, deployed by Argo CD from `master` ([`kubernetes/README.md`](kubernetes/README.md))

The layers run in order and do not reach back
([ADR 0005](docs/adr/0005-layers-tofu-cloud-init-ansible-argo-cd.md)): OpenTofu creates a node,
cloud-init prepares it once as it boots, Ansible configures it from then on, and Argo CD deploys
onto the cluster from `kubernetes/`. Editing cloud-init changes only nodes created or rebuilt
afterwards; editing Ansible changes nodes on the next run; pushing to `kubernetes/` changes the
cluster within minutes. Each directory has its own README; the root one is only an index.
**Before changing files under a directory, read the `README.md` of that directory (and of its
component or role); update it in the same change.** The index is at the end of this file.

## Commands

Once per clone, turn on the repo's git hooks (`.githooks/`: the pre-commit hook tests our Traefik
plugins when a commit touches them; GitHub Actions runs the same tests on every push,
`.github/workflows/traefik-plugins.yml`). The same hook refuses a broken relative link in a
staged Markdown file (`.githooks/check-markdown-links`, `--all` checks every file; the workflow
`.github/workflows/markdown-links.yml` runs it with `--all` on every push). It replaces
`.git/hooks` - Git LFS's hooks there stop running, harmless while the repo has no LFS files:

```sh
git config core.hooksPath .githooks
```

The other workflows in `.github/workflows/` look after pull requests and issues, not the code:
`label.yml` labels a pull request by the files it changes (`.github/labeler.yml`; on
`pull_request_target`, so forks too, which is why it never checks out their code), `stale.yml`
closes what waits for its author's answer (only with the label `awaiting-feedback` or
`awaiting-answers`, set by hand and removed when the author comments), and
`dependabot-validate.yml` checks `.github/dependabot.yml`, by which Dependabot proposes new
majors of the GitHub Actions once a week ("Conventions" below).

Procedures that span the layers are skills in `.claude/skills/` (Claude Code loads them; other
agents read their `SKILL.md`): `resize-server` for a node's server type, `upgrade-versions` for
finding and upgrading outdated versions - its `scripts/inventory.sh` lists every version location
and how far it is behind -, `rate-limits` for how close each namespace's `cloudflare-only` rate
limit comes to refusing genuine use (`scripts/rate-limits.sh [namespace] [--since 7d]`),
`resources` for memory, CPU and disk per node and container against the sizing rule
(`scripts/resources.py [namespace|node] [--window 14d]`).

No credential is ever exported by hand, and no value belongs in a `.tf` file. Credentials are
"Credentials" in [`tofu/README.md`](tofu/README.md#credentials) (and what to check when a plan
cannot reach the state bucket), the state bucket and restoring an old state are
["State backend"](tofu/README.md#state-backend), running a module is
["Running a module"](tofu/README.md#running-a-module); read-only inspection of the
live project with the `hcloud` CLI is in
[`tofu/hcloud/README.md`, "Running it"](tofu/hcloud/README.md#running-it); running Ansible is "Usage" in [`ansible/README.md`](ansible/README.md#usage).

Applies and playbook runs that change something are the admin's to run, not an agent's. Every
lasting change to the live infrastructure goes through `tofu/`, `ansible/` or `kubernetes/` -
never directly through an API (Cloudflare's, `hcloud`, `kubectl apply`/`patch` of a managed
object), even where that would be atomic. Where a change would leave a gap (a CNAME replacing A
records), propose a way through the configs and let the admin decide. Read-only API calls are
fine; a temporary test record outside the configs needs the admin's go for that test and is
deleted afterwards.

### Rules for OpenTofu, Ansible and cloud-init

- **OpenTofu**: never `tofu destroy`, never apply a plan that does more than the change made,
  adoption through `import` blocks - "Rules" in [`tofu/README.md`](tofu/README.md#rules).
- **Ansible**: run from `ansible/`, inventory decides membership and `hosts:` what it means, never
  `hosts: all`, no feature flags - "Rules" in [`ansible/README.md`](ansible/README.md#rules).
  Workers are k3s agents and never run as servers - "Workers" in
  [`ansible/roles/k3s/README.md`](ansible/roles/k3s/README.md#workers).
- **cloud-init**: `user_data` includes `cloud-init/node.yaml` from `master`, so an edit reaches
  only nodes created or rebuilt afterwards; `cloud-init/k3s.yaml` must stay, without comments -
  [`cloud-init/README.md`](cloud-init/README.md#why-k3syaml-still-exists).

## Design principles

- **As little manual care as necessary** ([ADR 0008](docs/adr/0008-as-little-manual-care-as-possible.md)):
  prefer self-healing; every manual step left gets a runbook, every silent failure an alert.
  Before recommending a tool, look for open bugs in its failure paths
  ([ADR 0064](docs/adr/0064-adopting-a-tool.md)).
- **Self-hosted, with the source available** ([ADR 0007](docs/adr/0007-self-sufficient-open-source.md)):
  hosted services only as a bridge with a named replacement (ntfy.sh,
  [ADR 0056](docs/adr/0056-alert-delivery-ntfy.md); mailomat,
  [ADR 0080](docs/adr/0080-postal-for-app-mail.md)); the notification channels and the limit on
  Cloudflare are in the record too. A hosted service that already does the job is never a reason
  against self-hosting it: name the blocker that still keeps it instead.
- **Use the tool's own mechanism** before adding another program: a module's
  `terraform.tfvars`, the backend's AWS profile, a chart value. No sourced env files or extra
  tools just to hold credentials.
- **Never co-locate pods for speed** (no pod affinity to another pod's node;
  [ADR 0010](docs/adr/0010-no-pod-co-location.md)): latency is cut in the client instead - a
  local cache, a faster driver.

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
"Single Sign-On" and "SSO", and "Single Sign-On" is the most widely understood of those. Every
login says "Single Sign-On" (WordPress, Argo CD, Grafana, pgAdmin, Matomo and zot relabelled from
"OpenID Connect" on 2026-12-02). Where a tool fixes the label itself, it stays: OpenBao's own
"OIDC Provider" and RabbitMQ's login button. Only the button's label - internal names (a provider
key, a config section) may still say `zitadel`.

**Every directory documents itself in its `README.md`**, updated in the same change: a tofu
module, an Ansible role, a Kubernetes component or cluster subdirectory. The README holds the
design, what each setting that differs from upstream is for with a link to its file (the value
and its reason sit beside it there, [ADR 0001](docs/adr/0001-one-fact-one-home.md)), and the
runbooks; this file holds only what applies across directories.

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
workflow's token. No workflow holds a secret; the ones that test the code run only GitHub's own
actions with a token limited to `contents: read`; the ones that look after pull requests and
issues ("Commands") hold a token that writes labels and comments there, never contents, and
`dependabot-validate.yml` runs the only action from outside GitHub
(`marocchino/validate-dependabot`), with a token limited to `contents: read`. The steps of those
three are in `Team-MaRo/.github`, called from its `master`. A new major is a
pull request by Dependabot (`.github/dependabot.yml`, since 2026-12-02: all actions in one, on
Mondays), merged by the admin - nothing merges itself. A SHA pin is immutable but means an
update per release instead of per major (researched 2026-11-30); with Dependabot that would be
a pull request each rather than a commit by hand, and the major-version rule stands until
decided otherwise.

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
every change (`CLAUDE.md`, `.claude/rules/`: the top of this file). Procedures that span layers
are skills (listed under "Commands"), since they have no single directory to live in and their
preflight checks are scripts, not prose. A committed symlink `CLAUDE.md` -> `AGENTS.md` would
save the per-checkout step, but needs extra privileges on Windows and allows no local additions
(researched 2026-11-30).

**Nobody points at an IP address** (user decision 2026-12-04,
[ADR 0091](docs/adr/0091-names-instead-of-addresses.md)): people, configs, DNS records and
customers use names - `<node>.nodes.d3strukt0r.dev`, `api.prod.d3strukt0r.dev`, the pool
`prod.nodes.d3strukt0r.dev`, a customer application's alias - which
[`tofu/cluster-dns`](tofu/cluster-dns/README.md) generates from the servers. Addresses stay only
where they are one by nature: firewall sources, Cloudflare's ranges, cluster-internal addresses.
**Every proxied name has a valid origin certificate**, so Cloudflare's automatic SSL/TLS can reach
strict; `tofu/cloudflare/scripts/origin-certs.sh` checks it
([`tofu/cloudflare/README.md`, "Design"](tofu/cloudflare/README.md#design)).

**Every `kubectl` command names its context** (`--context d3strukt0r-prod`, the login through
Zitadel) - the admin's current context may be another cluster. **An agent uses `d3strukt0r-prod-claude`
instead**, also where a README writes `d3strukt0r-prod`: the same login, acting as `Claude`, so the
audit log tells the two apart and a mistake cannot change the cluster
([`kubernetes/components/cluster-rbac/README.md`](kubernetes/components/cluster-rbac/README.md)). It
may read and run commands in pods; for a change the admin has approved, the agent takes
`d3strukt0r-prod` for that one command. A command with
`d3strukt0r-prod-admin` is for the break-glass kubeconfig, which is only in 1Password and only for
when that login does not work ("Using the break-glass kubeconfig" in
[`ansible/README.md`](ansible/README.md#using-the-break-glass-kubeconfig)); an agent asks before
fetching it. When `kubectl` waits for a browser login, the admin has to sign in.

### Kubernetes

Each rule lives in the README that owns it; the line here says where.

- **Pushing to `master` is deploying**, pruning included; never re-apply `kubernetes/` by hand
  while Argo CD runs - "Pushing to `master` is deploying" in
  [`kubernetes/components/argocd/README.md`](kubernetes/components/argocd/README.md#pushing-to-master-is-deploying).
- **`clusters/<name>/` decides what runs where, `components/<app>/` holds how** - "Clusters and
  components" in
  [`kubernetes/components/argocd/README.md`](kubernetes/components/argocd/README.md#clusters-and-components).
- **Versions update themselves wherever the tool can** (user decision 2026-11-17,
  [ADR 0009](docs/adr/0009-versions-update-themselves.md)): charts follow a patch range, a minor
  or major is a deliberate change, render a chart before trusting a key - "Chart versions" in
  [`kubernetes/components/argocd/README.md`](kubernetes/components/argocd/README.md#chart-versions);
  floating image tags through Keel. **An app type with several instances gets a chart of our
  own**, rendered from `master` -
  [`kubernetes/charts/wordpress/README.md`](kubernetes/charts/wordpress/README.md).
- **The Application finalizer** decides whether deleting a file from `clusters/<name>/` deletes
  what it deployed - "Pruning and the finalizer" in
  [`kubernetes/components/argocd/README.md`](kubernetes/components/argocd/README.md#pruning-and-the-finalizer);
  which apps carry it: `grep -l resources-finalizer kubernetes/clusters/prod/*.yaml`.
- **Sync options** (`ServerSideApply`, `ServerSideDiff`, `SkipDryRunOnMissingResource`) - "Sync
  options an Application needs" in
  [`kubernetes/components/argocd/README.md`](kubernetes/components/argocd/README.md#sync-options-an-application-needs).
- **Every namespace runs the restricted Pod Security Standard** - "Pod Security" below.
- **Default resources, no CPU limits, the memory sizing rule** (user decision 2026-11-18,
  [ADR 0011](docs/adr/0011-memory-sizing.md)) - "Default resources" in
  [`kubernetes/components/kyverno/README.md`](kubernetes/components/kyverno/README.md#default-resources).
  A value's derivation is the comment beside it in the YAML.
- **Only Cloudflare reaches a proxied name, and only files clamd calls clean**
  ([ADR 0015](docs/adr/0015-cloudflare-only-and-upload-scan.md)) -
  [`kubernetes/charts/cloudflare-only/README.md`](kubernetes/charts/cloudflare-only/README.md).
- **A redirect lives with the app it leads to** (user rule, 2026-11-24) -
  [`kubernetes/components/domain-redirects/README.md`](kubernetes/components/domain-redirects/README.md).
- **Images come only from the allowed registries** - "Allowed registries" in
  [`kubernetes/components/kyverno/README.md`](kubernetes/components/kyverno/README.md#allowed-registries);
  **our own images go to Docker Hub** unless decided otherwise per image (user decision
  2026-11-19, [ADR 0022](docs/adr/0022-images-on-docker-hub.md)) -
  [`kubernetes/components/zot/README.md`](kubernetes/components/zot/README.md).
- **Secret values never enter git or OpenTofu state**; they reach workloads through an
  ExternalSecret, each key listed in `data`, never `dataFrom` (user rule, 2026-10-20) - "Using it"
  in [`kubernetes/components/external-secrets/README.md`](kubernetes/components/external-secrets/README.md#using-it),
  [`kubernetes/shared/external-secret-defaults/README.md`](kubernetes/shared/external-secret-defaults/README.md),
  [`tofu/openbao/README.md`](tofu/openbao/README.md); only the bootstrap Secrets come from
  1Password - [`ansible/roles/cluster_secrets/README.md`](ansible/roles/cluster_secrets/README.md).
- **An app that reads a Secret or ConfigMap only at start opts in to Reloader** - "Which workloads
  opt in" in [`kubernetes/components/reloader/README.md`](kubernetes/components/reloader/README.md#which-workloads-opt-in).
- **An app on a floating tag opts in to Keel** - "Opting an app in" in
  [`kubernetes/components/keel/README.md`](kubernetes/components/keel/README.md#opting-an-app-in).
- **The databases and the AMQP broker are shared**, an app's objects in its own component
  ([ADR 0016](docs/adr/0016-central-shared-databases.md),
  [ADR 0052](docs/adr/0052-app-objects-in-app-component.md)) -
  [`kubernetes/components/postgres/README.md`](kubernetes/components/postgres/README.md),
  [`kubernetes/components/mariadb/README.md`](kubernetes/components/mariadb/README.md),
  [`kubernetes/components/rabbitmq/README.md`](kubernetes/components/rabbitmq/README.md).
- **Persistent data is on Hetzner Volumes**, never a node disk
  ([ADR 0017](docs/adr/0017-hetzner-volumes-retain.md)) -
  [`kubernetes/components/hcloud-csi/README.md`](kubernetes/components/hcloud-csi/README.md).

### Pod Security

Every namespace runs under the **restricted** Pod Security Standard, enforced by the API server
itself, with a reviewed exemption list
([ADR 0012](docs/adr/0012-pod-security-restricted.md)) - what restricted means, the exemptions
and the namespace label are "Pod Security admission" in
[`ansible/roles/k3s/README.md`](ansible/roles/k3s/README.md#pod-security-admission); what a
manifest needs is "What an app pod must look like" in
[`kubernetes/README.md`](kubernetes/README.md#what-an-app-pod-must-look-like).

## The night's maintenance order

Everything that restarts or changes a node happens at night and is done by 06:00 Zurich
time, in windows that never overlap ([ADR 0059](docs/adr/0059-night-maintenance-order.md)).
All times are Europe/Zurich; the nodes' clocks stay on UTC.

| Time | What |
|---|---|
| 02:00 (01:00 in winter) | etcd snapshot (00:00 UTC, k3s's schedule) |
| 02:30-03:30 | k3s upgrades (system-upgrade-controller Plan window) |
| 03:00 + up to 5 min | package lists fetched (changes nothing on the node) |
| 03:30 + up to 15 min | OS updates (unattended-upgrades) |
| 04:00-05:30 | reboots by kured, only where a kernel update asks for one |
| 05:50 | pods moved back onto a node the reboots left empty (descheduler; moves pods, never touches a node) |
| 05:55 | WordPress sites restarted where a newer plugin or theme release is due (CronJob `plugin-updates`; restarts a pod, never touches a node) |

This table is the one place that shows the times together; each time is a copy of the schedule
in its owner's files, which are the source - whoever changes a schedule updates its row
([0001](docs/adr/0001-one-fact-one-home.md)). Each owner's README says what it does: etcd
snapshots in [`kubernetes/clusters/prod/etcd-snapshots/README.md`](kubernetes/clusters/prod/etcd-snapshots/README.md),
k3s upgrades in
[`kubernetes/components/system-upgrade-controller/README.md`](kubernetes/components/system-upgrade-controller/README.md),
OS updates in [`ansible/roles/os_updates/README.md`](ansible/roles/os_updates/README.md),
reboots in [`kubernetes/components/kured/README.md`](kubernetes/components/kured/README.md),
rebalancing in
[`kubernetes/components/descheduler/README.md`](kubernetes/components/descheduler/README.md),
WordPress restarts in [`kubernetes/charts/wordpress/README.md`,
"Nightly updates"](kubernetes/charts/wordpress/README.md#nightly-updates). A new scheduled job that
touches nodes must fit between them.

## What a second cluster would need

`kubernetes/` and all names are per cluster already; the rest (inventory, playbooks,
`tofu/hcloud/`) stays single-cluster until a second cluster comes - what that one would need is
in [ADR 0068](docs/adr/0068-per-cluster-layout.md#decision-outcome).

## Index

Before changing files under a directory, read the `README.md` of that directory (and of its
component); update it in the same change. Every README is reachable from one of these indexes:

- [`docs/architecture.md`](docs/architecture.md) - the entry point in arc42's twelve chapters:
  external systems, cross-component flows, quality goals, accepted risks, glossary
- [`docs/adr/README.md`](docs/adr/README.md) - the architecture decision records, how to write one
- [`tofu/README.md`](tofu/README.md) - the seven modules, credentials, the state backend
- [`cloud-init/README.md`](cloud-init/README.md) - node bootstrap at first boot
- [`ansible/README.md`](ansible/README.md) - the roles, playbooks, inventories, kubeconfigs
- [`kubernetes/README.md`](kubernetes/README.md) - the component table (every component, chart
  and shared Component), kubectl, the UIs, what a pod must look like
