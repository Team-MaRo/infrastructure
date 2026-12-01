---
status: accepted
date: 2026-10-06
decision-makers: [D3strukt0r]
---

# Protecting shared data services under memory pressure: a priority class without preemption

## Context and Problem Statement

When a node runs short of memory, the kubelet evicts pods
([`ansible/roles/k3s/README.md`, "Memory: eviction and
reservation for k3s"](../../ansible/roles/k3s/README.md#memory-eviction-and-reservation-for-k3s)).
Without priorities, the shared MariaDB, the shared PostgreSQL or OpenBao could go before a website,
and with them every app that depends on them. A priority also affects scheduling: by default a
high-priority pod that does not fit pushes lower-priority pods off a node (preemption).

How are the stateful services everything depends on protected under memory pressure, without
turning every drain into a chain of evictions?

## Decision Drivers

- The databases and OpenBao should be evicted last.
- Drains (kured, upgrades) must not cascade: with preemption, one drain could chain evictions.
- k3s's own `system-cluster-critical` and `system-node-critical` stay on top.

## Considered Options

- A PriorityClass with `preemptionPolicy: Never`
- A PriorityClass with preemption (the default `PreemptLowerPriority`)
- No priority class

## Decision Outcome

Chosen option: "a PriorityClass with `preemptionPolicy: Never`", for the data everything
depends on - the shared databases and broker, OpenBao, valkey-state
([`kubernetes/components/priority-classes/README.md`](../../kubernetes/components/priority-classes/README.md)).
Which pods carry it is not listed here ([0001](0001-one-fact-one-home.md)):
`grep -rl 'priorityClassName: stateful-core' kubernetes/` prints them.

- **It changes the eviction order**: among pods using more than their requests, lower priority
  goes first, so these go last.
- **It does not change scheduling**: such a pod that does not fit waits like any other and pushes
  nothing off - with preemption every drain could turn into a chain of evictions.
- **Only for state the rest of the cluster cannot do without**: everything in the class competes
  only with itself, so a crowded class protects nobody.

### Consequences

- Good, because under memory pressure the websites go before the data they depend on.
- Good, because a drain never preempts anything.
- Bad, because the kubelet ranks "above its request" before priority: a database over its request
  can still go before a pod within its own. The class orders pods within each group, it does not
  make a database safe.
- Bad, because a database that does not fit after a drain waits instead of making room.
  Preemption is worth reconsidering only once a drained node's pods always fit elsewhere.
- The Application has no finalizer: a pod naming a class that does not exist is refused at
  creation.

## Pros and Cons of the Options

### A PriorityClass with preemption

- Good, because a database would always find room, at the cost of other pods.
- Bad, because every drain could become a chain of preemptions.

### No priority class

- Good, because nothing to maintain.
- Bad, because the databases and OpenBao would be evicted in the same order as any website.

## More Information

- Pod priority and preemption:
  https://kubernetes.io/docs/concepts/scheduling-eviction/pod-priority-preemption/
- Node-pressure eviction (ranking by usage above requests, then priority):
  https://kubernetes.io/docs/concepts/scheduling-eviction/node-pressure-eviction/#pod-selection-for-kubelet-eviction
- KEP-902, non-preempting priority classes: https://www.kubernetes.dev/resources/keps/902/
