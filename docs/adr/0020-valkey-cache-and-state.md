---
status: accepted
date: 2026-10-20
decision-makers: [D3strukt0r]
---

# Cache and fast state: two shared Valkey instances instead of Redis or one instance

## Context and Problem Statement

The WordPress sites need an object cache, and the apps to come need somewhere fast for sessions,
locks, rate limits and logins. Both speak the Redis protocol. A cache and state want opposite
things: a cache wants speed and may lose everything on a restart; state must be on disk before
it is confirmed.

Which server, and how many instances?

## Decision Drivers

- Open source without a licence that could turn against self-hosting
  ([0007](0007-self-sufficient-open-source.md)).
- Shared, a tenant per app ([0016](0016-central-shared-databases.md)).
- The cache's speed must not pay for durability it does not need.

## Considered Options

- Valkey, two instances: `valkey-cache` (memory only) and `valkey-state` (on a volume)
- Valkey, one instance for both
- Redis
- Dragonfly, KeyDB (researched 2026-11-30 for this record)

## Decision Outcome

Chosen option: "Valkey, two instances" - the cache on 2026-10-20, the state on 2026-10-27.

- **Valkey over Redis** because of Redis' licence change (from BSD to source-available in 2024).
  Valkey is the Linux Foundation's BSD fork, and every Redis client speaks to it.
- **Two instances**, so one persists data and the other, which needs none, keeps its
  performance: `valkey-cache` writes nothing to disk and evicts the least recently used keys when
  full; `valkey-state` writes every change to disk before confirming it.
- **A database per app, enforced by ACL**, in both.

### Consequences

- Good, because a restart of the cache costs only speed, and the state survives restarts and
  node losses on its volume.
- Good, because one app cannot read another's keys.
- Bad, because one app's keys can push out another's in the shared cache - that only costs speed.
- Bad, because `valkey-state` has no backups: what it holds can be recreated (sessions mean
  logging in again, locks expire, the registry's API keys are made again). A lost volume costs
  that, nothing more.
- Bad, because both are single pods without replicas: while one restarts, its apps run without
  the cache, or wait for their state.

## Pros and Cons of the Options

### Valkey, two instances

- Good, because each instance is configured for one job.
- Bad, because two instances to run and watch, and one more volume.

### Valkey, one instance

- Good, because one pod.
- Bad, because the cache would pay for the disk writes the state needs, or the state would lose
  data the cache may lose.

### Redis

- Good, because the original, with the newest features first.
- Bad, because of the licence change in March 2024. Researched 2026-11-30 for this record: since
  Redis 8 (May 2025) it is also available under the AGPL-3.0, which is open source again - but the
  project's licence has changed once and Valkey stays BSD.

### Dragonfly, KeyDB (researched 2026-11-30 for this record)

- Dragonfly: multi-threaded and memory-efficient, but under its own source-available licence
  (DSAL).
- KeyDB: BSD and multi-threaded, but its last release was in October 2023.

## More Information

- [`kubernetes/components/valkey-cache/README.md`](../../kubernetes/components/valkey-cache/README.md),
  [`kubernetes/components/valkey-state/README.md`](../../kubernetes/components/valkey-state/README.md) -
  what each holds, adding an app;
  [`kubernetes/shared/valkey-acl-sync/README.md`](../../kubernetes/shared/valkey-acl-sync/README.md) -
  how the users are applied.
- No co-location with the apps that use them: [0010](0010-no-pod-co-location.md).
- [Valkey](https://valkey.io/), [repository](https://github.com/valkey-io/valkey)
- [Redis licences](https://redis.io/legal/licenses/), [Redis 8 under AGPLv3](https://redis.io/blog/agplv3/)
- [Dragonfly](https://www.dragonflydb.io/), [KeyDB](https://docs.keydb.dev/)
