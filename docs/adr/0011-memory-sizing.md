---
status: accepted
date: 2026-11-02
decision-makers: [D3strukt0r]
---

# Sizing container memory: request from measured use, limit from the expected peak

## Context and Problem Statement

Every container's memory request decides how much of a node the scheduler holds back for it; its
limit decides when the kernel kills it. Set too high, requests leave nodes looking full while
their memory sits unused; set too low, a node is overbooked and pods are evicted. The nodes are
small ([0002](0002-k3s-on-hetzner-cloud.md)) and money is a hobby's.

How are a container's memory request and limit chosen?

The rule was decided on 2026-11-02, when every container was first sized from measured use, and
its limit part changed on 2026-11-18.

## Decision Drivers

- Enough resources without overbooking: never everything is under load at once.
- No warnings or errors in normal operation.
- In Freelens, a pod's request should sit slightly above its actual use.

## Considered Options

- Request at the p95 of real memory, limit at the expected peak ÷ 0.8
- Request equal to limit (Guaranteed QoS)
- Request at the p99
- Requests and limits set automatically by the VPA

## Decision Outcome

Chosen option: "request at the p95 of real memory, limit at the expected peak ÷ 0.8", because
request = limit would leave too few resources - never is everything loaded at once - and a limit
whose 80 % is never crossed raises no warnings or errors.

- **Request**: the p95 of real memory (working set minus active file cache) over a window of
  days, so it sits slightly over actual use.
- **Limit**: the highest **expected** working set ÷ 0.8, so the expected peak stays at 80 % of
  the limit, where the near-limit warning starts. Expected peaks are the ones the software
  genuinely has (a backup, a heavy query, a start) - never a leak or a bug: the limit is there to
  reveal those, so they are investigated, not sized for (2026-11-18; before, the limit was also at
  least twice the working set's p95).
- The figures and rounding are in
  [`kubernetes/components/kyverno/README.md`,
  "Default resources"](../../kubernetes/components/kyverno/README.md#default-resources), next to the
  defaults for containers that set nothing.

The **VPA only recommends**: it is a second opinion next to the rule, its updater and admission
controller are off, since requests stay in git and Argo CD's self-heal would undo anything else
([`kubernetes/components/vertical-pod-autoscaler/README.md`](../../kubernetes/components/vertical-pod-autoscaler/README.md)).

### Consequences

- Good, because the sum of the requests matches what the pods really use together, so nodes hold
  back only what is used.
- Good, because a limit that is reached means something unexpected happened - a warning, then an
  OOM kill that shows the leak.
- Bad, because a container above its request is first in line for eviction when a node runs out
  of memory; it is neither slowed nor killed before that.
- Bad, because not every container can be sized from samples. The limit comes from the kernel's
  own peak, but a container caught by only one or two scrapes per run (Jobs, init steps) cannot
  be measured: its limit is the last one that ran without a kill
  ([`kubernetes/components/kyverno/README.md`](../../kubernetes/components/kyverno/README.md)).
- **Compare requests with the pods' memory, not the node's.** Freelens' node tooltip shows
  both: "Memory" is the pods' own use (its percentage is of the allocatable memory), "Usage" -
  and the bar in the node list - is the whole node, including k3s, etcd and containerd outside
  the pods: several GiB on each server, about one on a worker without etcd (2026-11-30). The goal
  above is "Requests" slightly over "Memory"; "Usage" over "Requests" is expected. The memory
  outside the pods is covered by the kubelet's `kubeReserved`, never by pod requests
  ([`ansible/roles/k3s/README.md`, "Memory: eviction and
  reservation for k3s"](../../ansible/roles/k3s/README.md#memory-eviction-and-reservation-for-k3s)).

### Confirmation

The alert `ContainerMemoryNearLimit` warns when a container crosses 80 % of its limit. Grafana's
dashboard "Memory sizing" and the `resources` skill compare every container with the rule.

## Pros and Cons of the Options

### Request equal to limit (Guaranteed QoS)

- Good, because a pod never uses more than it reserved; it is evicted last.
- Bad, because every container books its peak all the time; the nodes would have too few
  resources, though never is everything loaded at once.

### Request at the p99

- Good, because a container is rarely above its request.
- Bad, because each container reserves its own rare peak, and they never peak together. On
  2026-11-02 the p95s summed to 12.2 GiB, matching the most the pods ever used at once
  (12.9 GiB); p99 x 1.1 booked about 15 GiB.

### Requests set by the VPA

- The VPA was added on 2026-11-13, after this decision of 2026-11-02; the option is weighed
  here in hindsight.
- Good, because requests follow use without anyone measuring.
- Bad, because requests live in git: the VPA updater would evict pods to change them and Argo
  CD's self-heal would set them back.
- Researched 2026-11-30 for this record: in-place pod resize is stable since Kubernetes 1.35, and
  the VPA's `InPlaceOrRecreate` mode is beta - it would resize without restarts, but still against
  the values in git. The VPA's own formula (p90 of daily peaks + 15 %, working set including file
  cache) also differs from the rule here.

## More Information

- [`kubernetes/components/kyverno/README.md`, "Default
  resources"](../../kubernetes/components/kyverno/README.md#default-resources) - the rule
- [`kubernetes/components/goldilocks/README.md`](../../kubernetes/components/goldilocks/README.md)
  - VPA recommendations per workload
- Kubernetes resource management:
  https://kubernetes.io/docs/concepts/configuration/manage-resources-containers/
- Pod quality of service classes: https://kubernetes.io/docs/concepts/workloads/pods/pod-qos/
- Node-pressure eviction: https://kubernetes.io/docs/concepts/scheduling-eviction/node-pressure-eviction/
- In-place pod resize GA:
  https://kubernetes.io/blog/2025/12/19/kubernetes-v1-35-in-place-pod-resize-ga/
- Vertical Pod Autoscaler: https://github.com/kubernetes/autoscaler/tree/master/vertical-pod-autoscaler
- Goldilocks: https://github.com/FairwindsOps/goldilocks
