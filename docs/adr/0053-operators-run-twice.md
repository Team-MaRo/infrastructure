---
status: accepted
date: 2026-09-28
decision-makers: [D3strukt0r]
---

# Failover blocked by a dead operator pod: two replicas of failover operators and webhooks

## Context and Problem Statement

The shared databases fail over automatically ([0048](0048-mariadb-semi-sync.md),
[0049](0049-postgres-cloudnative-pg.md)) - and it is the operator that performs the failover.
Every change to a database object, the failover's own included, also passes the operator's
admission webhook, which refuses everything when it cannot be reached (`failurePolicy: Fail`).
With one pod each, the operator and its webhook may sit on the very node that dies.

In the first failover test (2026-09-28) the primary's node was powered off; the single webhook
pod died with it, the failover could not write, and it hung until the node was declared gone by
hand, with the out-of-service taint.

How many replicas do the operators that perform failovers run?

## Decision Drivers

- A failover must not depend on the node it fails over from.
- No manual step during a node loss ([0008](0008-as-little-manual-care-as-possible.md)).

## Considered Options

- Two replicas of the operator and of its webhook, on different nodes, with leader election
- One replica each (the charts' default)
- One replica with a webhook that fails open (`failurePolicy: Ignore`)

## Decision Outcome

Chosen option: "two replicas, on different nodes", because the standby takes over once the
leader's lease runs out - about 15 seconds - instead of waiting about five minutes for
Kubernetes to move a single pod off a dead node.

- Required anti-affinity, so the two pods never share a node; mariadb-operator's chart also adds
  PodDisruptionBudgets, so a drain never takes both.
- Applies to the operators that perform failovers: mariadb-operator (operator and webhook, two
  Deployments) and CloudNativePG (one Deployment that serves its own webhook).

### Consequences

- Good, because a node loss leaves a working operator and webhook for the failover.
- Bad, because each runs a second pod's memory.
- Bad, because the rule covers only these operators; other operators run once, since a short
  absence of theirs delays changes but no failover.

### Confirmation

The failover tests in the MariaDB and PostgreSQL READMEs, with the primary's node powered off.
`ControllerReconcileStuck` warns when an operator's leader hangs on one item
([`kubernetes/components/kube-prometheus-stack/README.md`](../../kubernetes/components/kube-prometheus-stack/README.md)).

## Pros and Cons of the Options

### One replica each

- Good, because less memory.
- Bad, because the failover can hang with the node that holds the operator or webhook - seen in
  the first test.

### A webhook that fails open

- Good, because a missing webhook does not block writes.
- Bad, because objects then reach the operator unvalidated, and the operator itself is still
  gone with its node.

## More Information

- [`kubernetes/components/mariadb-operator/README.md`,
  "Design"](../../kubernetes/components/mariadb-operator/README.md#design).
- [`kubernetes/components/cloudnative-pg/README.md`,
  "Design"](../../kubernetes/components/cloudnative-pg/README.md#design).
- [Kubernetes leader election (Leases)](https://kubernetes.io/docs/concepts/architecture/leases/),
  [admission webhook failure policy](https://kubernetes.io/docs/reference/access-authn-authz/extensible-admission-controllers/#failure-policy),
  [PodDisruptionBudget](https://kubernetes.io/docs/tasks/run-application/configure-pdb/)
