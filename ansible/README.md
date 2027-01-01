# ansible

## Purpose

Configures the running nodes. Where [`../cloud-init/`](../cloud-init/README.md) prepares a
node once at first boot, this keeps it configured from then on. This file covers what spans
the playbooks - layout, inventories, how to run them, and `kubeconfig.yml`, which has no role
of its own; each role's design and runbooks are in its own README:

| Role | Run by | README |
|---|---|---|
| `hostname` | `prod.yml` | [`roles/hostname/README.md`](roles/hostname/README.md) |
| `os_updates` | `prod.yml` | [`roles/os_updates/README.md`](roles/os_updates/README.md) |
| `kernel_modules` | `prod.yml` | [`roles/kernel_modules/README.md`](roles/kernel_modules/README.md) |
| `node_metrics` | `prod.yml` | [`roles/node_metrics/README.md`](roles/node_metrics/README.md) |
| `k3s` | `prod.yml` | [`roles/k3s/README.md`](roles/k3s/README.md) |
| `swap` | nothing yet | [`roles/swap/README.md`](roles/swap/README.md) |
| `argocd` | `argocd.yml` | [`roles/argocd/README.md`](roles/argocd/README.md) |
| `cluster_secrets` | `secrets.yml` | [`roles/cluster_secrets/README.md`](roles/cluster_secrets/README.md) |

## Design

### Rules

- **Run from this directory** - ["Usage"](#usage).
- **Inventory decides membership, a playbook's `hosts:` decides what that means, no feature
  flags, never `hosts: all`** - ["The selection model"](#the-selection-model).
- **`prod-01` is written out literally** in host patterns, in step with `k3s_init_node` - "Why
  it is three plays" in [`roles/k3s/README.md`](roles/k3s/README.md#why-it-is-three-plays).
- **Install tasks are guarded by `creates:`**; what may change later goes into `k3s_config` -
  [`roles/k3s/README.md`](roles/k3s/README.md#k3s_config-settings-that-may-change-later).
- **Secrets come from 1Password through `op`** at run time, `no_log`, no Ansible Vault -
  [`roles/cluster_secrets/README.md`](roles/cluster_secrets/README.md).
- **The admin runs playbooks that change something.** An agent may run
  `ansible-playbook <playbook> --check --diff` and `ansible-inventory --graph`.

### Layout

```
ansible/
├── ansible.cfg
├── requirements.yml          # collection floors; install once (hetzner.hcloud 7 over the bundle)
├── site.yml                  # the whole estate: imports the playbooks below
├── prod.yml                  # the prod cluster, three plays  ->  roles
├── kubeconfig.yml            # everyday kubeconfig here, break-glass one into 1Password; not part of site.yml
├── argocd.yml                # bootstraps Argo CD from this machine; not part of site.yml
├── secrets.yml               # writes bootstrap Secrets from 1Password; not part of site.yml
├── inventories/
│   ├── hcloud.yml            # dynamic, Hetzner API, group: prod
│   ├── home.yml              # static, group: home (no hosts yet)
│   └── group_vars/
│       ├── prod.yml
│       └── home.yml
├── tasks/
│   └── with-break-glass-kubeconfig.yml   # runs a role with that kubeconfig in a temporary file
└── roles/
    ├── argocd/
    │   └── tasks/main.yml    # bootstraps Argo CD once, then hands over to git
    ├── cluster_secrets/
    │   └── tasks/main.yml    # diffs and server-side applies Secrets from 1Password
    ├── hostname/
    │   └── tasks/main.yml    # pins the hostname to the inventory name, for cloud-init
    ├── os_updates/
    │   ├── defaults/main.yml # when the package lists are fetched and unattended-upgrades installs
    │   └── tasks/main.yml    # drop-ins for apt-daily.timer and apt-daily-upgrade.timer
    ├── kernel_modules/
    │   ├── defaults/main.yml # the kernel modules the nodes never load (sctp)
    │   └── tasks/main.yml    # /etc/modprobe.d/ansible-blocked.conf, unloads a loaded one
    ├── node_metrics/
    │   ├── defaults/main.yml # node-exporter's textfile directory
    │   ├── files/inotify-metrics.sh  # inotify instances per user and the limit
    │   └── tasks/main.yml    # the script and its systemd timer, every minute
    ├── k3s/
    │   ├── defaults/main.yml # version and server flags
    │   └── tasks/
    │       ├── main.yml      # detect iface, assemble flags, install, wait
    │       ├── server_init.yml
    │       ├── server_join.yml
    │       ├── agent_join.yml   # workers: k3s agent with the server token
    │       ├── wait_ready.yml   # a server's API answers
    │       ├── wait_node_ready.yml  # an agent's node is Ready, asked of prod-01
    │       └── labels.yml    # node labels via kubectl, on prod-01
    └── swap/
        ├── defaults/main.yml # swap_size and the three sysctls
        └── tasks/main.yml    # the six tasks
```

Every role directory also holds its `README.md`.

### The selection model

The selection model is the thing to understand: **inventory decides membership, the
playbook's `hosts:` decides what that means, and there are no feature flags.** A role
either appears in a playbook's `roles:` list or it does not. This follows the layout in
Ansible's own sample setup and in the Red Hat CoP good practices, both of which map a
group to roles in one playbook per type; neither uses conditional `*_enabled` gating.

- **One inventory directory, two sources.** `inventories/hcloud.yml` is dynamic (Hetzner
  API, `label_selector: cluster=prod`, `group: prod`) and `inventories/home.yml` is static.
  They load together, so `prod` and `home` are groups in a single inventory rather than
  separate inventories.
- **A default inventory is set**, which is safe only because `hosts:` constrains each
  playbook - every play in `prod.yml` names hosts of `prod` only (`prod-01`,
  `prod:!prod-01:!prod_agents`, `prod_agents`), so it cannot touch a home server no matter what
  is passed. The protection is structural rather than a habit of typing `-i`.
- The corollary: **do not write a playbook with `hosts: all`**, or that guarantee is gone.
- **`site.yml` imports the per-type playbooks.** Run it for everything, or one playbook
  for one type. `kubeconfig.yml` is deliberately not among them.

#### If you are used to one playbook.yml plus tasks/

The pieces are the same, just placed differently:

| Playbook-and-tasks | Here |
|---|---|
| `inventory.ini` | `inventories/hcloud.yml` and `inventories/home.yml` |
| the `vars:` block in `playbook.yml` | `roles/swap/defaults/main.yml` - only that role's vars |
| `tasks/swap.yml` | `roles/swap/tasks/main.yml` - the same tasks, unchanged |
| `include_tasks: tasks/swap.yml` | one entry in a playbook's `roles:` list |
| `playbook.yml` | `prod.yml`, or `site.yml` to run every type |

The variables moved for one reason: precedence. Ansible ranks a playbook's `vars:` block
*above* inventory (12 vs 4), so values kept there cannot be overridden per group or host.
Role defaults are the weakest thing in Ansible (rank 2), so `group_vars/prod.yml` can set
`swap_size: 8G` for one fleet and the same role serves both.

### The prod inventory

Dynamic, so the three addresses are not copied out of `../tofu/hcloud/locals.tf` a third
time and adding a node needs no edit here. It selects by the same `cluster=prod` label the
firewall attaches by, and puts the results in the **`prod` group** rather than the plugin's default
`hcloud` - the group name should say what the hosts are, not where they are hosted. Workers
carry the extra label `role=agent` and land in **`prod_agents`** too (a constructed group in
`inventories/hcloud.yml`); its group_vars make the k3s role install an agent. Nodes with the
label `ingress=true` land in **`prod_ingress`**, whose group_vars give them the Kubernetes label
Traefik is placed by - the same Hetzner label `tofu/cluster-dns` builds the pool from.

**The prod inventory connects by name.** `ansible_host` is the node's name
`<node>.nodes.d3strukt0r.dev` (`compose` in `inventories/hcloud.yml`), which
[`tofu/cluster-dns`](../tofu/cluster-dns/README.md) points at its public addresses
([0091](../docs/adr/0091-names-instead-of-addresses.md)). `network: prod` filters to nodes on the
private network and exposes each node's `hcloud_private_ipv4` as a hostvar. That is a value
the cluster is configured with, **not** how Ansible connects, since the private network is
internal to Hetzner and a laptop cannot route to `10.0.0.0/24`. Connections go over the public
address on port 22.

**Its token comes from `tofu/hcloud/terraform.tfvars`** via a `lookup`, rather than a
second copy or an environment variable. `HCLOUD_TOKEN` overrides it if that breaks.

### The playbooks

- **`prod.yml`** - the `prod` cluster, in three plays: `hosts: prod-01` initialises the first
  server, `hosts: prod:!prod-01:!prod_agents` joins the other servers and `hosts: prod_agents`
  the workers, each with `serial: 1`. Each play runs
  [`hostname`](roles/hostname/README.md), [`os_updates`](roles/os_updates/README.md),
  [`kernel_modules`](roles/kernel_modules/README.md),
  [`node_metrics`](roles/node_metrics/README.md) and
  [`k3s`](roles/k3s/README.md); why it has to be three plays, and why `prod-01` is written out
  literally, is in the k3s role's README.
- **`site.yml`** - imports the per-type playbooks (only `prod.yml` on 2026-11-30).
- **`kubeconfig.yml`** - writes the everyday kubeconfig onto this machine and the break-glass one into 1Password; below, since it has no
  role.
- **`argocd.yml`** - bootstraps Argo CD once, from this machine; the
  [`argocd` role](roles/argocd/README.md).
- **`secrets.yml`** - writes the bootstrap Secrets from 1Password, from this machine; the
  [`cluster_secrets` role](roles/cluster_secrets/README.md).

### `kubeconfig.yml`

Two kubeconfigs: Zitadel every day, the admin certificate as break-glass
([ADR 0061](../docs/adr/0061-two-kubeconfigs-break-glass.md)).

`ansible/kubeconfig.yml` is its own playbook and is **not** imported by `site.yml`. Writing
into `~/.kube` and 1Password through `delegate_to: localhost` provisions a workstation;
it is not configuring a server, and it does not belong inside a role named after what it
installs on the nodes. The everyday file goes beside `~/.kube/config` (rather than into it,
because the playbook writes the file whole and would otherwise clobber an existing one):

| Context | Kept in | Logs in as |
|---|---|---|
| `d3strukt0r-prod` | `~/.kube/d3strukt0r-prod.yaml` | `zitadel:<username>`, through the browser - every day |
| `d3strukt0r-prod-claude` | the same file | the same login, acting as `Claude` - the coding agent ([its rights](../kubernetes/components/cluster-rbac/README.md)) |
| `d3strukt0r-prod-admin` | 1Password only: [`Kubernetes \| Prod \| Break-glass kubeconfig`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=33hxcvjzs2rzznf5y24vzegode&h=my.1password.com) | `system:admin`, a client certificate - break-glass |

```shell
brew install kubelogin              # once; the everyday kubeconfig runs it
ansible-playbook kubeconfig.yml     # asks for 1Password
kubectl --context d3strukt0r-prod auth whoami   # zitadel:<username>, group zitadel:infra-admin
```

Chain the files so kubectl sees both; writes go to the first:

```shell
export KUBECONFIG="$HOME/.kube/config:$HOME/.kube/d3strukt0r-prod.yaml"
```

#### The Zitadel kubeconfig

**The Zitadel kubeconfig holds no credential.** Its user runs kubelogin
(`brew install kubelogin`, called as `kubectl oidc-login get-token`), which opens the browser,
logs in with PKCE against the public app `Kubernetes` (`tofu/zitadel/apps_kubernetes.tf`,
redirects `http://localhost:8000` and `:18000` - a native app, so no development mode) and
keeps the tokens in the macOS keychain. It asks for `profile` (the username claim) and
`offline_access` (a refresh token, so the hourly ID token renews without the browser). Server
and CA are the break-glass file's. How the API server accepts those tokens (`authn.yaml`) is
"Authentication: Zitadel's ID tokens" in the [k3s role's
README](roles/k3s/README.md#authentication-zitadels-id-tokens).

What that login may do, and how revoking it works, is in
[`kubernetes/components/cluster-rbac/README.md`](../kubernetes/components/cluster-rbac/README.md).

#### The break-glass kubeconfig

It comes from the node: `/etc/rancher/k3s/k3s.yaml` embeds a client certificate whose subject is
`CN=system:admin, O=system:masters` - why it is break-glass only: [ADR 0061](../docs/adr/0061-two-kubeconfigs-break-glass.md).
Nobody can revoke it, so **it is never kept on a workstation** (user decision 2026-12-31): the
playbook hands it from the node to the 1Password note [`Kubernetes | Prod | Break-glass kubeconfig`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=33hxcvjzs2rzznf5y24vzegode&h=my.1password.com),
and `argocd.yml` and `secrets.yml`, which set a cluster up before it has a Zitadel, fetch it into a
temporary file they delete at the end (`tasks/with-break-glass-kubeconfig.yml`).

Two things are rewritten on the way out of the node. The server address, from the node's
`127.0.0.1` to the API's name `api.prod.d3strukt0r.dev` (`k3s_api_name`), which holds every
server's addresses, so `kubectl` tries the next when one is down; without DNS, "Reaching the API
without DNS" in [`roles/k3s/README.md`](roles/k3s/README.md#reaching-the-api-without-dns).
And the cluster, user and context names, which k3s all calls `default`. The name rewrites are
anchored to their keys (`name: default`, not `default`) because base64 contains no colon or
space, so an anchored pattern cannot collide with the certificate blobs.

**Re-run the playbook before the certificate expires** (23.09.2027). k3s issues 365-day
certificates and renews them on startup within 120 days of expiry, on the node. The note does not
follow; the playbook updates it when it differs.

#### Using the break-glass kubeconfig

Only when the login through Zitadel does not work: Zitadel, its database, the ingress or DNS is
down, or the cluster is new. Fetch it into a private temporary file, for this shell only:

```shell
export KUBECONFIG="$(mktemp)"
op read --account my.1password.com 'op://Private/33hxcvjzs2rzznf5y24vzegode/notesPlain' > "$KUBECONFIG"
kubectl --context d3strukt0r-prod-admin get nodes
```

Other commands in these READMEs then need `--context d3strukt0r-prod-admin` in place of
`d3strukt0r-prod`. Afterwards delete the file and close the shell:

```shell
rm "$KUBECONFIG"
```

Without 1Password, the same access is on every server: `sudo k3s kubectl get nodes` over SSH.

### Not here yet

- **A `common` role.** One real role is enough to prove the layout.
- **The home fleet's hosts.**

## Decisions

- [0005](../docs/adr/0005-layers-tofu-cloud-init-ansible-argo-cd.md) Which tool owns which part
  of the system: OpenTofu, cloud-init, Ansible and Argo CD as one-way layers
- [0061](../docs/adr/0061-two-kubeconfigs-break-glass.md) Access when the identity provider is
  down: Zitadel daily, a local break-glass login per system
- [0068](../docs/adr/0068-per-cluster-layout.md) Preparing for a second cluster: per-cluster
  layout only where Argo CD paths are live

**The selection model** (decided 2026-09-22). A run against `prod` must never touch a home
server, whatever is passed on the command line, and that protection should be structural, not
a habit; the layout follows Ansible's own conventions rather than inventing one. The price: a
play's host pattern cannot use inventory variables, so `prod-01` is written out literally in
`prod.yml` and kept in step with `k3s_init_node`
([`roles/k3s/README.md`, "Why it is three plays"](roles/k3s/README.md#why-it-is-three-plays)), and a
second cluster needs its own copies of the playbooks or a restructuring ([AGENTS.md, "What a second
cluster would need"](../AGENTS.md#what-a-second-cluster-would-need)). Rejected:

- **Feature flags per role** (`<role>_enabled`): one playbook for every host, but what a host
  gets is spread over variables in many files, and a missing flag silently changes what runs.
- **`hosts: all` with `--limit` or `-i`**: flexible, but the protection is a habit - one
  forgotten flag runs everything everywhere.

## Runbooks

### Prerequisites

```shell
brew install ansible
```

The `ansible` package bundles every collection used here - `ansible.posix` (sysctl, mount),
`community.general` (filesize) and `hetzner.hcloud` (the dynamic inventory). Install from
`requirements.yml` once anyway:

```shell
ansible-galaxy collection install -r requirements.yml
```

The bundled hetzner.hcloud is 6.12, which prints a `hcloud_datacenter` deprecation warning
for every server on every run - unconditionally, although nothing here uses that variable.
7.0 removed it, so `requirements.yml` requires `>=7.0.0`. The install goes to
`.collections/`, which takes precedence over the bundle.

Host key checking is **on** - these nodes are on the public internet. Seed `known_hosts` once
per node, by name, and compare the fingerprints with the console's or a known entry before
trusting them:

```shell
for n in prod-01 prod-02 prod-03 prod-04; do ssh-keyscan "$n.nodes.d3strukt0r.dev"; done > /tmp/prod-keys
ssh-keygen -lf /tmp/prod-keys
cat /tmp/prod-keys >> ~/.ssh/known_hosts && rm /tmp/prod-keys
```

`hcloud_token` must be filled in in `../tofu/hcloud/terraform.tfvars`; the inventory reads
it from there rather than keeping a second copy.

### Usage

Run **from this directory** - `ansible.cfg` is only read from the current directory, and the
inventory's token lookup uses a path relative to it.

```shell
ansible-inventory --graph        # prod with four hosts (prod_agents: prod-04, prod_ingress: prod-01..03), home empty
ansible prod -m ansible.builtin.ping

ansible-playbook prod.yml --check --diff
ansible-playbook prod.yml
ansible-playbook kubeconfig.yml  # afterwards, to get a working kubectl
ansible-playbook argocd.yml      # then, once, to bootstrap Argo CD
ansible-playbook secrets.yml     # and whenever a bootstrap secret changes in 1Password
```

`site.yml` runs everything. Running a single playbook configures one type, which is more
explicit than `--limit`. `kubeconfig.yml`, `argocd.yml` and `secrets.yml` are not in it -
all three depend on this machine, not only on the nodes.

Re-running is safe: every install task is guarded, so a second run reports `changed=0`.
