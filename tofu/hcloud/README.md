# hcloud

## Purpose

OpenTofu config for the Hetzner Cloud project, named after the provider like the other
modules. Today that is the `prod` cluster: three k3s servers and one worker, their network,
placement groups and firewall. Resources are named after the cluster, not after the
Kubernetes distribution running on it.

## Context

Shared rules, credentials and the state backend are in [`../README.md`](../README.md).

### Account limits

Hetzner limits each customer across all its projects, and raising a limit is self-service and
instant in the Console. Raised on 2026-11-01: shared vCPUs **40**, primary IPs **20**. At
the time, 16 vCPUs (4 servers x 4) and 8 primary IPs (IPv4 + IPv6 per server) were in use. The
others: dedicated vCPUs 8, volumes 1024 GB, floating IPs 10, load balancers 5, snapshots 30, DNS
zones 25, storage boxes 2. A new server or a resize that fails with a limit error needs one of
these raised first.

### Not managed here

The per-server primary IPs: `public_net` is deliberately omitted from `hcloud_server`, and
the provider suppresses that diff when unset.

## Design

### Everything was created by hand and adopted afterwards

The Hetzner resources predate this repo; they were clicked together in the console.
`tofu/hcloud/imports.tf` adopts each one by its live ID. The config therefore describes
reality rather than an ideal, which is why some values look arbitrary:

- Each server's type is `server_type` in [`locals.tf`](locals.tf). `prod-01` became a `cx43` on
  2026-11-05 (the first step towards bigger servers, once the type was orderable again in nbg1;
  its disk stayed at 40 GB); `prod-02` followed on 2026-12-20, after failed attempts since
  2026-11-05 - see "Resizing inside the placement group". A failed
  resize has already powered the server off (power it on again:
  `hcloud --context d3strukt0r-infrastructure server poweron <node>`). `prod-03` was created as
  `cx23` and resized in the console (2026-10-02, CPU and RAM only, so its disk stayed at 40 GB
  and a downgrade stays possible).
  Every server now has `keep_disk = true`, so a `server_type` change in `locals.tf` does the
  same: CPU and RAM only, the disk keeps its size and the server can be scaled down again. The
  change powers the server off and on - drain it first.
- Private IPs follow the node number: `prod-NN` = `10.0.0.1NN`. Not `10.0.0.NN`, because
  Hetzner reserves the first address of a network for its gateway, so `.1` can never be
  assigned. Changing a node's IP replaces its network attachment - never while k3s runs
  on it, since etcd peers find each other by these addresses.
- The network is `10.0.0.0/16` but its single auto-created subnet is `10.0.0.0/24`.

`tofu/hcloud/locals.tf` holds the `servers` map, which is the single source of truth: it
drives `hcloud_server`, `hcloud_server_network` **and** the `for_each` import blocks
(the live server IDs live in that map; `id = null` for a server OpenTofu creates itself, which
the import blocks skip). Adding a node means adding one map entry. Its `role` goes into the
server's labels: `server` runs the control plane and etcd, `agent` is a worker, which the
Ansible inventory groups into `prod_agents` and installs as a k3s agent - etcd stays at three
members (see "Workers" in
[`ansible/roles/k3s/README.md`](../../ansible/roles/k3s/README.md#workers)). A node's role never
changes in place. Its `ingress` goes into the labels too: whether the node takes web traffic.
[`tofu/cluster-dns`](../cluster-dns/README.md) reads both labels and writes the node's names - its
own name for every node, the API name for servers, the pool `prod.nodes.d3strukt0r.dev` for ingress
nodes ([0091](../../docs/adr/0091-names-instead-of-addresses.md)). Until the web names point at
that pool, an ingress node also needs its public IP in `local.prod_nodes` in `tofu/cloudflare`.
Ansible gives the nodes with `ingress=true` the Kubernetes label Traefik is placed by (group
`prod_ingress`, [`ansible/roles/k3s/README.md`](../../ansible/roles/k3s/README.md)), so both
follow this one label; a node leaves the pool before its Traefik stops and joins it after Traefik
runs.

**Reverse DNS** ([`rdns.tf`](rdns.tf)): each server's IPv4 and IPv6 address points back at its node
name, `<node>.nodes.d3strukt0r.dev`, which `tofu/cluster-dns` points forward at the same
addresses - the match a mail server checks. This module is applied first, since `tofu/cluster-dns`
reads the servers and their labels from here; the name follows with its apply right after.

- **`prod-04` is the first worker** (2026-10-07): with every node's memory reserved for k3s,
  two servers could no longer hold all pods' requests if the third failed
  (`KubeMemoryOvercommit`). A worker adds room without an API server or etcd of its own.
  Created as `cx23` and scaled to `cx33` the same night (`keep_disk`, so its disk stayed at
  40 GB and it can go back to `cx23`): about 6.6 GiB for pods instead of 2.8.

**The server name is the host's identity** - the OS hostname, the Kubernetes node name
and the etcd member name. On the nodes, cloud-init runs `update_hostname` and
`update_etc_hosts` on every boot (`preserve_hostname: false`, `manage_etc_hosts: true`)
and by default takes the name from Hetzner's metadata. **That metadata keeps the name a
server was created with; renaming the server does not change it.** The rename from
`k3s-0N` to `prod-0N` showed this: after the apply the metadata still said `k3s-0N`. So
[`ansible/roles/hostname`](../../ansible/roles/hostname/README.md) pins the name for cloud-init with a drop-in,
`/etc/cloud/cloud.cfg.d/90-hostname.cfg` (`hostname: <inventory name>`), and sets it
immediately. cloud-init still does the work on every boot, just from that name. Renaming a
server therefore means a tofu apply plus a `prod.yml` run - and **never while k3s runs on
it**; uninstall k3s first, as that rename did.

Names follow the naming rule in [`AGENTS.md`, "Conventions"](../../AGENTS.md#conventions).
The module used to be called `k3s`, with state key `k3s/terraform.tfstate`. `moved.tf`
maps the old resource addresses to the new ones; the state was copied to the new key with
`tofu init -migrate-state`.

### Attributes OpenTofu cannot see

The Hetzner API returns neither `user_data` nor `ssh_keys` for a server, so both are
null in state and both force replacement. They are under `ignore_changes` on
`hcloud_server`. Editing either in `servers.tf` has **no effect on existing nodes** -
it only applies to nodes created from then on.

### Firewall attaches by label, not by server

`hcloud_firewall.prod_public` attaches by `apply_to { label_selector = "cluster=prod" }`.
There are no per-server attachments. Two consequences:

- Removing the `cluster = prod` label from a server silently removes its firewall.
- Do not add a `hcloud_firewall_attachment` resource; it fights with `apply_to` over
  the same API field. Pick one mechanism, and the chosen one is the label selector.

**Changing the label needs two applies.** Swapping the servers' label and the selector in
one apply has no guaranteed order; if the servers relabel first they are briefly
unfirewalled, with 6443, 10250 and etcd open. Several `apply_to` blocks are a union, so:
first add the new label and a second `apply_to`, then remove the old ones. The switch from
`role=k3s` to `cluster=prod` was done that way.

### The API port is open to admin_ips only

Port 6443 is open to `var.admin_ips` only, applied in commit `40ffa27`. `admin_ips` has
no default on purpose: an empty list makes an invalid rule, and a default would risk
silently opening the API. So a plan stops and asks for a value until `admin_ips` is set in
`tofu/hcloud/terraform.tfvars`. It takes full CIDRs (`/32` for one IPv4, `/128` for one IPv6)
and goes stale whenever the ISP reassigns the address - `kubectl` then hangs until it is
updated and re-applied. It also hangs from any other network (a train, a phone's hotspot), and
sometimes from an allowed address when that network filters the port. A rule added by hand in
the Hetzner console for such a network is gone with the next apply. To see whether the cluster
itself is up without the API port, ask a server from inside:
`cd ansible && ansible prod-01 -b -m shell -a 'k3s kubectl get --raw /readyz'`.

### Network attachments

`hcloud_server_network` addresses the network by `network_id` + `ip`, never by
`subnet_id`. `subnet_id` is `RequiresReplace` and is not read back from the API, so
using it would plan a replace of every attachment on import.

### Destroy protection is two-layered

- `delete_protection` and `rebuild_protection` are `true` on every server - the API
  refuses the operation. Both default to `false` in the provider, so both must stay
  set explicitly or the next plan turns them off.
- `prevent_destroy = true` on `hcloud_server`, `hcloud_network` and
  `hcloud_network_subnet` - OpenTofu refuses to even produce such a plan, and
  `tofu destroy` fails, so does any plan that would destroy or replace a node (why:
  [ADR 0066](../../docs/adr/0066-tofu-safety-rules.md)). Retiring a node means removing that
  line first, deliberately.

`prevent_destroy` does not block in-place updates, so a `server_type` resize still
works (it is a resize with a reboot, not a replace).

## Decisions

- [0002](../../docs/adr/0002-k3s-on-hetzner-cloud.md) Where sites and tools run: k3s on Hetzner
  Cloud instead of managed Kubernetes or plain hosting
- [0003](../../docs/adr/0003-three-etcd-servers-plus-agents.md) Control-plane availability: three
  etcd servers, further capacity as agents
- [0037](../../docs/adr/0037-cx-servers-only.md) Server types when the wanted one is not
  orderable: Hetzner's CX only, never CPX
- [0038](../../docs/adr/0038-cloud-init-from-git.md) Changing a node's bootstrap when Hetzner's
  `user_data` is immutable: an `#include` of a file in git
- [0066](../../docs/adr/0066-tofu-safety-rules.md) Keeping OpenTofu from destroying adopted
  resources: import blocks, no destroy, apply only the change made

**Two spread placement groups, chosen by the node's role** (`placement_group_id` in
[`servers.tf`](servers.tf), decided 2026-12-21,
[0094](../../docs/adr/0094-redundant-pairs-on-servers.md)): the servers in `prod`, so one
physical host failing never takes two etcd members nor both copies of a redundant pair, which
run only on servers; the workers (k3s agents) in `prod-workers`, spread among themselves only, since they carry
nothing whose loss with a server's host matters. A new worker therefore needs no thought about
placement, and workers do not narrow the hosts a server can be placed or resized on. Until
2026-12-21 every node was in `prod`. A spread group holds at most ten servers, a server can be in
only one group, a project holds up to 50 groups
([Hetzner's docs, "Limits"](https://docs.hetzner.com/cloud/placement-groups/overview/)). The
groups are free. The price is the resize constraint below; decided 2026-11-20 not to use the
three-apply procedure but to retry the normal resize now and then until it succeeds. Weighed
besides, in the record: all nodes in one group; workers in their own group without restricting
the pairs to servers. Researched 2026-11-30:

- **No placement group**: any host with room would do for a new server or a resize, but two etcd
  members could land on the same host without anyone noticing.

## Risks

### Resizing inside the placement group

Every server is in the spread placement group `prod`, every worker in `prod-workers`: each runs
on a different physical host from the rest of its group, so one host failing never takes two
etcd members. A resize therefore needs a host that holds no other member of the node's group and
has room for the new type - the server type's `available` flag only says nbg1
sells it. `prod-02`'s resizes to cx43 failed with `resource_unavailable` (2026-11-05, twice on
2026-11-19 while the API listed cx43 as available, the console's rescale too); Hetzner's API
documents the error only as "currently unavailable (e.g. not available for order)", and
Hetzner's support named a general capacity shortage as the cause (2026-11-20), not the placement
group. On 2026-12-20 the same resize, still inside the group, went through in 1m20s - a
`resource_unavailable` is worth retrying later before taking a server out of the group.

Taking a server out of the group for the resize is possible, but not in one apply (hcloud
provider 1.69, `internal/server/resource.go`):

- `placement_group_id` changes in place, never by replacement - but the provider refuses to
  remove a **running** server, and adding one needs it powered off too (Hetzner's API). Moving a
  stopped server from one group to another is one apply: `prod-04` went from `prod` to
  `prod-workers` on 2026-12-21 (drain, `hcloud server shutdown`, apply in 9 s), and was running
  again right after it without a `poweron`.
- In one apply the provider changes `server_type` **before** `placement_group_id`, using the
  server's status from the start of the apply. Leave, resize and rejoin are three applies, with
  the server shut down before the first and the last.
- `change_type` starts the server again by itself, outside the group until it rejoins.
- **Not documented:** whether the spread rule is checked when a stopped server rejoins or at its
  next power-on - a server could rejoin and then fail to start. Ask Hetzner before relying on it.
  The move of `prod-04` joined an empty group, so it settles nothing here.

A server left outside the group for good could share a host with another etcd member - not an
option for `prod-01..03`.

## Runbooks

### Running it

Needs `hcloud_token` and `admin_ips` in `hcloud/terraform.tfvars` - see
[Credentials](../README.md#credentials).

```sh
cd tofu/hcloud
tofu init
tofu plan
```

Read-only inspection of the live project uses the `hcloud` CLI, which is configured
with its own token (context `d3strukt0r-infrastructure`), independent of
`HCLOUD_TOKEN`:

```sh
hcloud server list -o json
hcloud firewall list -o json
```
