---
status: accepted
date: 2026-09-22
decision-makers: [D3strukt0r]
---

# Control-plane availability: three etcd servers, further capacity as agents

## Context and Problem Statement

The cluster ([0002](0002-k3s-on-hetzner-cloud.md)) needs a control plane. A single server is
cheapest but every reboot, upgrade or failure of it stops the cluster. The nodes are rebooted for
kernel updates and k3s is upgraded automatically at night
([0008](0008-as-little-manual-care-as-possible.md)), so maintenance happens all the time.

How many control-plane nodes, with which datastore, and how is capacity added beyond them?

The three servers were installed on 2026-09-22; the first worker joined as a k3s agent on
2026-10-07.

## Decision Drivers

- Some high availability, so maintenance disturbs as little as possible.
- It is a hobby: cost matters (about 60 EUR a month on 2026-11-30).
- etcd keeps its quorum through a reboot or an upgrade of one node.

## Considered Options

- Three k3s servers with embedded etcd; further nodes as k3s agents
- A single k3s server (researched 2026-11-30 for this record)
- Every node a server (researched 2026-11-30 for this record)
- An external datastore through kine, e.g. PostgreSQL (researched 2026-11-30 for this record)

The admin weighed no alternatives; the options besides the chosen one were researched for this
record.

## Decision Outcome

Chosen option: "three k3s servers with embedded etcd, further nodes as agents", because it gives
enough high availability that maintenance passes without disturbing the sites - few alerts prove
it - while keeping the bill at a hobby's size.

- Three servers run the API server and etcd. Three is the smallest etcd that survives one member
  down.
- A worker is a k3s agent: kubelet, containerd and flannel, no API server and no etcd. It adds
  capacity without touching etcd's quorum and costs far less memory than a server. A Hetzner
  label `role=agent` puts a node into `prod_agents`; it must never run as a server, so etcd stays
  at three members ([`ansible/roles/k3s/README.md`,
  "Workers"](../../ansible/roles/k3s/README.md#workers)).
- Only one node is restarted or upgraded at a time; the night's windows never overlap, so two
  etcd members are never down at once ([AGENTS.md, "The night's maintenance
  order"](../../AGENTS.md#the-nights-maintenance-order)).

### Consequences

- Good, because a reboot, a k3s upgrade or the loss of one server leaves the cluster working.
- Good, because capacity grows by adding agents, without changing etcd.
- Bad, because each server pays memory for k3s and etcd outside the pods, reserved through
  `kubeReserved` ([`ansible/roles/k3s/README.md`, "Memory:
  eviction and reservation for
  k3s"](../../ansible/roles/k3s/README.md#memory-eviction-and-reservation-for-k3s)).
- Bad, because losing two servers at once loses quorum; recovery is from an etcd snapshot
  ([`kubernetes/clusters/prod/etcd-snapshots/README.md`](../../kubernetes/clusters/prod/etcd-snapshots/README.md)).
- Bad, because all nodes sit in one Hetzner location (nbg1); the spread placement group keeps
  them on different hosts, not in different sites.

## Pros and Cons of the Options

### A single k3s server (researched 2026-11-30 for this record)

- Good, because cheapest; k3s's default SQLite datastore needs no etcd at all.
- Bad, because every reboot and every upgrade of that node stops the API and with it every
  rollout, and its loss loses the cluster's state.

### Every node a server (researched 2026-11-30 for this record)

- Good, because no separate node role to maintain.
- Bad, because an even number of etcd members adds no fault tolerance, and each server costs the
  extra memory of the API server and etcd; more members also slow etcd's writes.

### External datastore through kine (researched 2026-11-30 for this record)

- Good, because k3s servers become stateless; two servers suffice for an available API.
- Bad, because the datastore itself (a PostgreSQL or MySQL) has to be highly available outside
  the cluster - another service to run and pay for.

## More Information

- [`ansible/roles/k3s/README.md`](../../ansible/roles/k3s/README.md) - three plays, joining
  servers and agents
- [`tofu/hcloud/README.md`](../../tofu/hcloud/README.md) - the servers, their roles and the
  placement group
- k3s high availability with embedded etcd: https://docs.k3s.io/datastore/ha-embedded
- k3s with an external datastore: https://docs.k3s.io/datastore/ha
- etcd on cluster size: https://etcd.io/docs/v3.5/faq/#why-an-odd-number-of-cluster-members
