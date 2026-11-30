---
status: accepted
date: 2026-09-29
decision-makers: [D3strukt0r]
---

# Where an app's objects in shared services live: in the app's own component

## Context and Problem Statement

Apps share one PostgreSQL, one MariaDB, one RabbitMQ and two Valkeys
([0016](0016-central-shared-databases.md), [0019](0019-rabbitmq-shared-broker.md),
[0020](0020-valkey-cache-and-state.md)). Each app needs objects in those services' namespaces: a
database and a role, a vhost and a user, a Valkey user, and the Secrets with their passwords.
Those objects can sit with the shared service or with the app.

Where does an app's database, broker and cache configuration live?

## Decision Drivers

- "Everything about an app stays in one folder" (user decision, 2026-09-29).
- Adding or removing an app should touch one place.

## Considered Options

- In the app's own component, with the shared service's namespace set on each object
- In the shared service's component, one entry per app

## Decision Outcome

Chosen option: "in the app's own component", because everything about an app stays in one
folder.

- `components/<app>/` holds the app's `Database` and `DatabaseRole` with `namespace: postgres`,
  or `Database`, `User` and `Grant` with `namespace: mariadb`, its `Vhost`, `User` and
  `Permission` with `namespace: rabbitmq`, and the ExternalSecrets for its Valkey users - each
  next to the app's own manifests.
- The shared service's component holds only the service itself.
- Where the app's Application carries the finalizer, its database objects are made to outlive it:
  CloudNativePG keeps databases and roles by default, MariaDB objects set
  `cleanupPolicy: Skip` ([0060](0060-argo-cd-finalizer.md)).

### Consequences

- Good, because one directory shows everything an app needs and owns.
- Good, because removing an app is removing its directory and its Application.
- Bad, because the shared service's own directory does not list its tenants; that list is in the
  cluster (`kubectl --context d3strukt0r-prod-admin get databases.k8s.mariadb.com -A` and the
  like), not in one file.
- Bad, because an app's Application must be allowed to create objects in the shared services'
  namespaces.

## Pros and Cons of the Options

### In the shared service's component

- Good, because every tenant of a service is listed in one place.
- Bad, because an app is spread over several directories, and removing it means finding each.

## More Information

- "Adding an app" in
  [`kubernetes/components/postgres/README.md`](../../kubernetes/components/postgres/README.md#adding-an-app),
  [`kubernetes/components/mariadb/README.md`](../../kubernetes/components/mariadb/README.md),
  [`kubernetes/components/rabbitmq/README.md`](../../kubernetes/components/rabbitmq/README.md),
  [`kubernetes/components/valkey-cache/README.md`](../../kubernetes/components/valkey-cache/README.md)
  and
  [`kubernetes/components/valkey-state/README.md`](../../kubernetes/components/valkey-state/README.md).
- The same principle for redirects: [0045](0045-redirects-live-with-their-app.md).
- [CloudNativePG declarative database management](https://cloudnative-pg.io/documentation/current/declarative_database_management/),
  [mariadb-operator SQL resources](https://github.com/mariadb-operator/mariadb-operator/blob/main/docs/sql_resources.md),
  [RabbitMQ Messaging Topology Operator](https://www.rabbitmq.com/kubernetes/operator/using-topology-operator)
