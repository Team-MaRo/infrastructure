# Priority classes

## Purpose

The cluster's PriorityClasses (Application `priority-classes`, no finalizer). A pod names one in
`priorityClassName`; pods without one have priority 0.

## Design

### `stateful-core`

For the pods holding data everything else depends on - the shared databases, OpenBao, the shared
state and the AMQP broker. The components that use it, from the manifests themselves:

```shell
grep -rl --include='*.yaml' 'priorityClassName: stateful-core' kubernetes/components
```

Its value ([`stateful-core.yaml`](stateful-core.yaml)) is far below k3s's own
`system-cluster-critical` and `system-node-critical`, which stay on top.

- **What it changes: the eviction order.** When a node drops below the kubelet's memory
  threshold (`evictionHard` in [`ansible/roles/k3s/README.md`](../../../ansible/roles/k3s/README.md)),
  the kubelet evicts pods using more than their requests, lower priority first - so these go
  last. A pod within its requests is evicted only if nothing else frees enough.
- **What it does not change: scheduling.** `preemptionPolicy: Never` - one of these that does
  not fit on a node waits like any other pod and pushes nothing off. Whenever a drained node's
  pods do not all fit on the others, preemption would turn every drain (kured, upgrades) into a
  chain of evictions. Worth reconsidering only once a drained node's pods always fit elsewhere.
- **No finalizer**: a pod naming a class that does not exist is refused at creation, so
  removing the Application must not delete the classes.
- **Adding a workload**: only for state the rest of the cluster cannot do without. Everything
  in this class competes only with itself, so a crowded class protects nobody.

## Decisions

- [0041](../../../docs/adr/0041-priority-class-stateful-core.md) Protecting shared data services
  under memory pressure: a priority class without preemption

## Runbooks

### Checking it

```shell
kubectl --context d3strukt0r-prod-admin get priorityclass
kubectl --context d3strukt0r-prod-admin get pods -A -o custom-columns=NS:.metadata.namespace,POD:.metadata.name,PRIORITY:.spec.priorityClassName | grep stateful-core
```
