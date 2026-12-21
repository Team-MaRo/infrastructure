---
status: accepted
date: 2026-12-21
decision-makers: [D3strukt0r]
---

# Adding workers without thinking about hosts: redundant pairs on the servers, workers in a placement group of their own

## Context and Problem Statement

Every node sat in one Hetzner spread placement group, `prod`: each on a different physical host,
so a failing host takes one node. Hetzner allows at most ten servers in a spread group and one
group per server ([Hetzner's docs, "Limits"](https://docs.hetzner.com/cloud/placement-groups/overview/)),
and every new node or resize needs a host free of all other members. The servers need the group
for etcd ([0003](0003-three-etcd-servers-plus-agents.md)). Workers would not, except for what
runs twice so that one failure leaves the other: two copies on different nodes are on different
hosts only if both nodes are in the group. On 2026-12-21 `postgres-2`, `mariadb-1`, a
CloudNativePG operator and a mariadb-operator webhook ran on the worker `prod-04`, their partners
on servers. Where should workers go, so that adding one needs no thought about placement?

## Decision Drivers

- One hardware failure must never take both copies of a database, of a database's failover
  (its operator and webhook, [0053](0053-operators-run-twice.md)) or of cluster DNS, nor two etcd
  members.
- A new worker should need no decision about hosts, and the cluster should grow past ten nodes.
- The servers' group should stay as easy to place in as possible.

## Considered Options

- All nodes in one spread group
- Servers in `prod`, workers in a spread group `prod-workers`
- Like the second, with every redundant pair allowed only on servers

## Decision Outcome

Chosen option: "Like the second, with every redundant pair allowed only on servers", decided
2026-12-21, because it is the only option where a worker's host never matters: the servers'
group keeps etcd and every pair on separate hosts, and a worker carries only what one host
failure may take - stateless pods and single copies, which Kubernetes starts elsewhere, a
single copy with its Hetzner Volume.

The pairs today: Postgres and MariaDB (two instances each), the CloudNativePG operator, the
mariadb-operator and its webhook, and CoreDNS.

### Consequences

- Good, because a new worker gets its group from its role in `tofu/hcloud`, nothing else to
  decide; each group holds ten.
- Good, because workers no longer narrow the hosts a server can be placed or resized on.
- Bad, because the pairs need room on the servers: with three servers and two copies, a drained
  server leaves two to choose from, and the anti-affinity takes both.
- Bad, because a worker may share a host with a server; a single copy there is down for the
  minutes Kubernetes needs to move it, as it would be on a server.

### Confirmation

A required node affinity or `nodeSelector` on `node-role.kubernetes.io/control-plane` in
[`postgres/cluster.yaml`](../../kubernetes/components/postgres/cluster.yaml),
[`mariadb/mariadb.yaml`](../../kubernetes/components/mariadb/mariadb.yaml),
[`cloudnative-pg/values.yaml`](../../kubernetes/components/cloudnative-pg/values.yaml),
[`mariadb-operator/values.yaml`](../../kubernetes/components/mariadb-operator/values.yaml) and
[`coredns/replicas.yaml`](../../kubernetes/components/coredns/replicas.yaml); the group per role
in [`tofu/hcloud/servers.tf`](../../tofu/hcloud/servers.tf). A new pair gets the same.

## Pros and Cons of the Options

### All nodes in one spread group

- Good, because one host failure always takes exactly one node.
- Bad, because ten nodes is the ceiling, and every placement needs a host free of all others.

### Servers in `prod`, workers in `prod-workers`

- Good, because each group has its own ten, and workers stay apart from each other.
- Bad, because a pair split across a worker and a server sharing a host fails together.

## More Information

- [`tofu/hcloud/README.md`](../../tofu/hcloud/README.md) - the groups and resizing inside them
- [0003](0003-three-etcd-servers-plus-agents.md) - three etcd servers, capacity as agents
- [0053](0053-operators-run-twice.md) - why the operators run twice
