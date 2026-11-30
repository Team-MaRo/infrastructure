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
ansible-inventory --graph          # prod with four hosts (prod_agents: prod-04), home empty
ansible-playbook prod.yml --check --diff
```

Applies and playbook runs that change something are the admin's to run, not an agent's.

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
every change. `CLAUDE.md` is the one-line import at the top; `.claude/rules/` point at the rules
for the directory being edited, without restating them. Procedures that span layers
are skills with scripts of their own (`.claude/skills/`, listed under "Commands"), since they
have no single directory to live in and their preflight checks are scripts, not prose; other
agents read their `SKILL.md`. A committed symlink `CLAUDE.md` -> `AGENTS.md` would save the
per-checkout step, but needs extra privileges on Windows and allows no local additions
(researched 2026-11-30).

**Every `kubectl` command names its context** (`--context d3strukt0r-prod-admin`, or
`d3strukt0r-prod` through Zitadel) - the admin's current context may be another cluster.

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
component); update it in the same change. Every README is reachable from one of these indexes:

- [`docs/architecture.md`](docs/architecture.md) - the entry point in arc42's twelve chapters:
  external systems, cross-component flows, quality goals, accepted risks, glossary
- [`docs/adr/README.md`](docs/adr/README.md) - the architecture decision records, how to write one
- [`tofu/README.md`](tofu/README.md) - the six modules, credentials, the state backend
- [`cloud-init/README.md`](cloud-init/README.md) - node bootstrap at first boot
- [`ansible/README.md`](ansible/README.md) - the roles, playbooks, inventories, kubeconfigs
- [`kubernetes/README.md`](kubernetes/README.md) - the component table (every component, chart
  and shared Component), kubectl, the UIs, what a pod must look like
