---
status: accepted
date: 2026-10-06
decision-makers: [D3strukt0r]
---

# Background work for our apps: one shared RabbitMQ instead of database or Valkey queues

## Context and Problem Statement

Our own apps (Symfony, with Messenger) need to hand work to background workers: processing
uploads, building downloads, sending mail, scheduled jobs. Messenger can queue in the database
(Doctrine transport), in Redis/Valkey, or in an AMQP broker. Whatever is chosen becomes part of
every app built afterwards, and switching later means touching each of them.

Where do the apps queue their work?

## Decision Drivers

- More than Messenger's database transport can do (delays, retries, routing, other
  consumers to come), and no load on the shared databases.
- No switching later.
- Shared like the databases: one instance, a tenant per app
  ([0016](0016-central-shared-databases.md)), as few volumes as possible.
- Runs under the restricted Pod Security Standard ([0012](0012-pod-security-restricted.md)).

## Considered Options

- RabbitMQ, run by its Cluster and Messaging Topology operators
- LavinMQ
- Messenger's Doctrine transport (the database as queue)
- Messenger's Redis transport on Valkey
- NATS, ActiveMQ Artemis (both from the research before the decision, 2026-10-06)

## Decision Outcome

Chosen option: "RabbitMQ", decided 2026-10-06 and deployed 2026-11-19, before its first consumer,
so it runs and is measured first: it handles more than Messenger's Doctrine or Redis transport
and takes load off the databases.

- One node with one volume, a vhost and a user per app; the vhosts, users and permissions are
  objects in each app's component ([0052](0052-app-objects-in-app-component.md)).
- TLS only, its CA reaching the apps' namespaces like the databases' CAs
  ([0050](0050-database-tls-trust-manager.md)).
- RabbitMQ over LavinMQ, because LavinMQ has no operator and its image runs as root (the admin,
  2026-11-30).

### Consequences

- Good, because every app gets the same broker, with routing, delays, dead-lettering and
  confirms, and its topology in git.
- Good, because queue load stays off PostgreSQL and MariaDB.
- Bad, because RabbitMQ takes several times LavinMQ's memory.
- Bad, because free patches come only for the newest minor (RabbitMQ's support policy on
  2026-11-30), so each new minor means a planned upgrade.
- Bad, because a single node: while it restarts, publishing waits; a lost volume costs the
  messages waiting at that moment (no backups - messages are work in transit, the definitions are
  in git).

## Pros and Cons of the Options

### RabbitMQ

- Good, because the reference AMQP broker, with official operators for the broker and for its
  topology as CRDs.
- Good, because MPL-2.0 and actively released (4.4.1 on 2026-11-16).
- Bad, because heavier than the alternatives, and owned by Broadcom - a governance risk the
  Bitnami images already showed.

### LavinMQ

- Good, because far lighter, Apache-2.0, AMQP 0-9-1 compatible, actively released (2.11.2 on
  2026-11-23).
- Bad, because no official operator or chart, and its image runs as root.
- Stays the fallback: switching is a DSN change after a test of Messenger's delays, retries and
  failure transport.

### Doctrine transport

- Good, because nothing new to run.
- Bad, because queue polling and writes land on the shared database.

### Redis transport on Valkey

- Good, because Valkey runs already ([0020](0020-valkey-cache-and-state.md)).
- Bad, because fewer broker features than AMQP (no exchanges or routing), and the queue shares
  a store built for state and cache (researched 2026-11-30 for this record).

### NATS, ActiveMQ Artemis

- NATS: light and fast, Apache-2.0, but not AMQP.
- ActiveMQ Artemis: speaks AMQP, but Java and heavy.

## More Information

- [`kubernetes/components/rabbitmq/README.md`](../../kubernetes/components/rabbitmq/README.md) -
  the broker, its CA, the UI's login, alerts, adding an app;
  [`kubernetes/components/rabbitmq-operators/README.md`](../../kubernetes/components/rabbitmq-operators/README.md) -
  the operators.
- [RabbitMQ](https://www.rabbitmq.com/docs), [release information](https://www.rabbitmq.com/release-information),
  [Cluster Operator](https://github.com/rabbitmq/cluster-operator)
- [LavinMQ](https://lavinmq.com/documentation)
- [Symfony Messenger transports](https://symfony.com/doc/current/messenger.html#transport-configuration)
- [NATS](https://nats.io/)
