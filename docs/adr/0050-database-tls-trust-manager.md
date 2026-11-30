---
status: accepted
date: 2026-09-29
decision-makers: [D3strukt0r]
---

# Verifying shared services' certificates: full verification, CAs distributed by trust-manager

## Context and Problem Statement

Apps reach the shared databases and the broker over the pod network
([0016](0016-central-shared-databases.md), [0019](0019-rabbitmq-shared-broker.md)). Pod traffic
between nodes is already encrypted by WireGuard ([0035](0035-wireguard-pod-network.md)), but that
does not tell a client it is talking to the real database. Each service has its own CA
(CloudNativePG's, mariadb-operator's, one from cert-manager for RabbitMQ), and a pod can only
mount a ConfigMap or Secret from its own namespace.

Do apps verify the database's certificate, and how does each app get the CA to verify it with?

Apps connected with `verify-full` from the first one, Zitadel, on 2026-09-29; the CAs were
copied per app until trust-manager took over on 2026-10-02.

## Decision Drivers

- A client must know it talks to the real server, not just over an encrypted link.
- No copy of a CA per app, which goes stale when the operator rotates it
  ([0001](0001-one-fact-one-home.md), [0008](0008-as-little-manual-care-as-possible.md)).
- Nothing that grants broad rights for a public certificate.

## Considered Options

- TLS with full verification, the CAs distributed by trust-manager
- TLS with full verification, a copy of the CA in each app's namespace
- TLS without verification (encrypt only), or no TLS inside the cluster
- External Secrets' Kubernetes provider alone (researched 2026-11-30 for this record)

## Decision Outcome

Chosen option: "full verification, CAs from trust-manager", because it keeps one CA per service
in every namespace that asks for it, updated when the operator rotates it, instead of a copy per
app.

- Apps connect with `verify-full` (or the client's equivalent) against the service's CA.
- One trust-manager Bundle per CA - PostgreSQL, MariaDB, RabbitMQ - so an app trusts only the
  service it uses. A namespace opts in with a label and mounts the ConfigMap.
- **Its own namespace as trust namespace**, not the default `cert-manager`: trust-manager may
  read every Secret in its trust namespace, and `cert-manager` holds the Cloudflare tokens and
  the ACME account keys. Only the three CA certificates are copied there.
- ConfigMaps, not Secrets: a CA certificate is public, and Secret targets would need cluster-wide
  rights on Secrets.

### Consequences

- Good, because a rotated CA reaches every app without a commit.
- Good, because adding an app is a namespace label and a volume.
- Bad, because deleting a Bundle deletes its ConfigMap in every namespace, and pods that mount it
  no longer start; the Bundles are never removed casually.
- Bad, because one more component, and its `Bundle` API is due to be replaced by `ClusterBundle`.

## Pros and Cons of the Options

### A CA copy per app

What was done before 2026-10-02.

- Good, because no extra component.
- Bad, because every copy has to follow every rotation; a missed one breaks the app's connection.

### Encrypt without verifying, or plain connections

- Good, because nothing to distribute.
- Bad, because a client cannot tell the real server from another one answering at that address.

### External Secrets' Kubernetes provider alone (researched 2026-11-30 for this record)

- Good, because External Secrets is already there and can copy a Secret's key into other
  namespaces.
- Bad, because every app namespace would need its own copy object and a reader for the source;
  trust-manager writes all namespaces from one Bundle and checks that what it copies is a
  certificate. External Secrets is still used, once, to bring the three CAs into trust-manager's
  namespace.

## More Information

- [`kubernetes/components/trust-manager/README.md`](../../kubernetes/components/trust-manager/README.md) -
  the Bundles, rotation, giving an app a CA.
- [`kubernetes/components/postgres/README.md`](../../kubernetes/components/postgres/README.md),
  [`kubernetes/components/mariadb/README.md`](../../kubernetes/components/mariadb/README.md),
  [`kubernetes/components/rabbitmq/README.md`](../../kubernetes/components/rabbitmq/README.md).
- [trust-manager](https://cert-manager.io/docs/trust/trust-manager/)
- [PostgreSQL SSL modes](https://www.postgresql.org/docs/current/libpq-ssl.html)
- [External Secrets Kubernetes provider](https://external-secrets.io/latest/provider/kubernetes/)
