---
status: accepted
date: 2026-11-05
decision-makers: [D3strukt0r]
---

# Latency to shared services: cut in the client, never by pod affinity

## Context and Problem Statement

Apps reach the shared databases, caches and brokers over the network
([0016](0016-central-shared-databases.md), [0020](0020-valkey-cache-and-state.md)). When the app
and its cache or database run on different nodes, each request crosses the private network, and
that adds latency. Pod affinity could place an app on the same node as the pod it talks to.

May a pod be tied to another pod's node to make it faster?

## Decision Drivers

- A pod must be able to run on any node.
- The cluster has to scale to many sites.
- Nodes are small.

## Considered Options

- No co-location; cut latency in the client
- Pod affinity: place an app next to its cache or database
- Same-node traffic preference for Services (researched 2026-11-30 for this record)

## Decision Outcome

Chosen option: "no co-location; cut latency in the client", because nothing can depend on it:
fifty WordPress sites cannot all sit on the node of the database, Varnish or Valkey - the nodes
are too small - and tying pods together is not what a cluster is for.

- No pod affinity that ties a pod to another pod's node.
- Latency is cut in the client instead: a local cache, a faster driver.

### Consequences

- Good, because the scheduler can place, move and drain every pod freely; a node can go without
  dragging a group of pods with it.
- Good, because shared services stay shared: one database or cache serves any number of apps on
  any node.
- Bad, because every request to a shared service pays a network round-trip between nodes.
- Bad, because the latency work moves into each app (client-side caches, faster drivers).

## Pros and Cons of the Options

### Pod affinity next to the cache or database

- Good, because the fastest path to the service - no network hop.
- Bad, because it cannot scale: all apps sharing one database or cache would have to fit on its
  node, which is too small.
- Bad, because when that node goes, every tied pod has nowhere to go; the cluster's ability to
  move pods is lost.

### Same-node traffic preference (researched 2026-11-30 for this record)

- Good, because a Service's `trafficDistribution: PreferSameNode` (Kubernetes 1.34 beta, KEP-3015)
  sends traffic to an endpoint on the client's node when there is one and falls back to others,
  without constraining scheduling.
- Bad, because it only helps for services with a replica on every node (a DaemonSet-style cache),
  not for a single database primary.

## More Information

- [AGENTS.md, "Design principles"](../../AGENTS.md#design-principles)
- Kubernetes inter-pod affinity:
  https://kubernetes.io/docs/concepts/scheduling-eviction/assign-pod-node/#inter-pod-affinity-and-anti-affinity
- Traffic distribution: https://kubernetes.io/docs/reference/networking/virtual-ips/#traffic-distribution,
  KEP-3015: https://www.kubernetes.dev/resources/keps/3015/
