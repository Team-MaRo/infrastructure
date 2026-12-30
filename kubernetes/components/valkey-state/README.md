# valkey-state

## Purpose

The cluster's shared state (`kubernetes/clusters/prod/valkey-state.yaml`, plain manifests here,
namespace `valkey-state`), reached as `valkey-state.valkey-state.svc:6379`: sessions, locks, rate
limits and logins of the apps that keep them in Valkey. Its sibling
[`valkey-cache`](../valkey-cache/README.md) holds what may be lost (its README also says what
Valkey is); this one holds what must not.

## Design

Everything valkey-cache's README says about **a database per app enforced by ACL**, **the default
user off**, **each app bringing its own user**, **users applied while it runs, and never able to
stop it** (`acl-sync`; a refused line raises `ValkeyStateUsersBroken`), **Reloader restarting it
only for the Secret `users`**, **labelled namespaces only**, **probes on the port only**, **the 9.2
line, kept current by Keel** and **restricted Pod Security** holds here as well, with `valkey-state`
for `valkey-cache` and the namespace label `valkey.d3strukt0r.dev/state: "true"`. What differs:

- **Every write is on disk before Valkey confirms it**: the append-only file with
  `appendfsync always`, no RDB snapshots (`save ""`). A crash or a killed pod loses nothing it
  confirmed - `everysec` could lose the last second, and with it a lock a second process would
  then take while the first still works.
- **Nothing is evicted** (`maxmemory` and `noeviction` in [`valkey.conf`](valkey.conf)): when it is
  full, writes fail for every app, hence `ValkeyStateMemoryHigh` (`rules.yaml`). Every key an app
  writes should carry a TTL.
- **Memory** ([`statefulset.yaml`](statefulset.yaml), the measurement next to it): Valkey's
  limit holds `maxmemory` plus the fork that rewrites the append-only file - sized from
  `maxmemory`, not from use, and written out although it equals the namespace's defaults, so it
  stays tied to `maxmemory`. `maxmemory` itself as in valkey-cache's
  ["Design"](../valkey-cache/README.md#design), here in [`kustomization.yaml`](kustomization.yaml)
  and [`valkey.conf`](valkey.conf). The exporter is on the defaults.
- **One instance on a volume, no replica or Sentinel.** Replication is asynchronous, so a failover
  could lose locks again; a single instance whose writes are on its volume is the safe form. A lost
  node costs about 6 minutes until the volume is detached and attached elsewhere ("A node is lost"
  under "Runbooks"). `stateful-core` priority: evicted last (`components/priority-classes`).
  A rollout (Keel, a new 9.2 build) stops the pod before the new one starts and pulls its images,
  about 2.5 minutes without valkey-state on 2026-12-13 (zot, its only app then).
- **A StatefulSet** for the volume (`volumeClaimTemplates`, PVC `data-valkey-state-0`), with
  `fsGroup: 999` so the image's user can write to it. Its Application has **no finalizer** (why: its
  comment in `kubernetes/clusters/prod/valkey-state.yaml`).

### What `appendfsync always` costs

Measured 2026-10-18 (Valkey 9.1, prod-01, `valkey-benchmark -t set -n 20000 -d 256`, c = parallel
clients):

| Storage | Persistence | c=1 writes/s | c=1 p50 / p99 | c=10 writes/s | c=10 p50 / p99 |
|---|---|---|---|---|---|
| Hetzner volume | none | 17,575 | 0.05 / 0.18 ms | 51,414 | 0.13 / 0.39 ms |
| Hetzner volume | `everysec` | 14,316 | 0.06 / 0.20 ms | 81,633 | 0.09 / 0.30 ms |
| Hetzner volume | `always` | 111 | 8.5 / 16.8 ms (max 221 ms) | 559 | 17.2 / 29.2 ms |
| Local disk (emptyDir) | none | 15,601 | 0.05 / 0.24 ms | 68,729 | 0.09 / 0.42 ms |
| Local disk (emptyDir) | `everysec` | 14,631 | 0.06 / 0.20 ms | 70,671 | 0.10 / 0.34 ms |
| Local disk (emptyDir) | `always` | 640 | 1.4 / 3.7 ms | 3,077 | 3.0 / 8.5 ms |

`always` waits about 9 ms per write for the volume's fsync; several writes share one fsync, so
the ceiling is about 560 writes/s - around a hundred times the few writes per second expected.
Reads are not affected. Should an app with many fast, session-heavy requests ever need more, the
way out is a split: sessions here with `everysec`, locks in a Valkey without a volume that only
reports ready after the longest lock TTL of every app.

### What runs

One pod (`statefulset.yaml`, `valkey-state-0`) with a Hetzner Volume:

| Container | Image | Does |
|---|---|---|
| `valkey` | `valkey/valkey` | the state, configured by `valkey.conf`; its users from the aclfile `acl-sync` builds from the Secret `users` and each app's Secret `db-<n>` |
| `exporter` | `oliver006/redis_exporter` | Valkey's figures for Prometheus on port 9121 (`pod-monitor.yaml`), logged in as the user `exporter` |
| `acl-sync` | `valkey/valkey` | builds Valkey's aclfile from the users Secrets, every line checked, and loads it again when they change ([`../../shared/valkey-acl-sync/README.md`](../../shared/valkey-acl-sync/README.md)); its initContainer `acl-sync-init` writes the first one |

### Databases

The same number per app as in valkey-cache, so an app has one number for both:

| Database | Taken by |
|---|---|
| 0 | nobody - where a connection lands before it selects its own |
| 1-3 | kept for the WordPress sites' numbers in valkey-cache |
| 4 | zot - its users and API keys (`components/zot`) |
| 5 | Cap - its site keys and tokens (`components/cap`) |

Which are taken right now:
`kubectl --context d3strukt0r-prod-admin -n valkey-state get secrets -o name | grep /db-`.

### Secrets

| OpenBao | Fields | From |
|---|---|---|
| `secret/valkey-state` | `exporter-password` (20 characters) | 1Password [`Valkey \| Prod \| valkey-state`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=scdbf2irlstgsxy4apbn4ggati&h=my.1password.com) |
| `secret/valkey-apps/<app>` | `password` (20 characters) | 1Password `Valkey \| Prod \| <app>`, the same as for valkey-cache |

## Decisions

- [0016](../../../docs/adr/0016-central-shared-databases.md) Backing services on a small cluster:
  shared, tenant-capable instances instead of one per app
- [0020](../../../docs/adr/0020-valkey-cache-and-state.md) Cache and fast state: two shared Valkey
  instances instead of Redis or one instance
- [0041](../../../docs/adr/0041-priority-class-stateful-core.md) Protecting shared data services
  under memory pressure: a priority class without preemption
- [0052](../../../docs/adr/0052-app-objects-in-app-component.md) Where an app's objects in shared
  services live: in the app's own component

## Risks

- **No backup.** What it holds can be recreated: sessions mean logging in again, locks expire, zot's
  API keys are made again ("zot lost its keys" under "Runbooks"), Cap's site keys too
  ([`components/cap`](../cap/README.md#the-site-keys-are-lost)). Hetzner keeps no backups of
  volumes; the volume is `Retain` (`components/hcloud-csi`).

## Runbooks

### Adding an app

As in valkey-cache's "Adding an app", with these differences: the ExternalSecret `db-<n>` goes to
`namespace: valkey-state`, the namespace label is `valkey.d3strukt0r.dev/state: "true"`, the number
is the app's number in valkey-cache if it has one, and it goes into the table under "Databases". An
app in both instances uses one password (`secret/valkey-apps/<app>`).

### A node is lost

The pod's volume is attached to the lost node. Kubernetes moves the pod only once the node is
marked gone and the volume force-detached - about 6 minutes; until then `ValkeyStateDown`
fires. Nothing to do unless it takes longer:

```shell
kubectl --context d3strukt0r-prod-admin -n valkey-state get pods,pvc -o wide
kubectl --context d3strukt0r-prod-admin -n valkey-state describe pod valkey-state-0
```

### zot lost its keys

If the volume or its data is ever lost, zot's users and API keys go with it: the nodes can no
longer pull from zot until a new key for the user `cluster` is made and handed to them
(`components/zot`).

### Resizing the volume

`hcloud-volumes` can grow a volume in place: raise `storage` in the PVC (not the template -
a StatefulSet's `volumeClaimTemplates` cannot change), then the template to match:

```shell
kubectl --context d3strukt0r-prod-admin -n valkey-state patch pvc data-valkey-state-0 -p '{"spec":{"resources":{"requests":{"storage":"20Gi"}}}}'
```

The template change needs the StatefulSet recreated with `--cascade=orphan` (the pod and volume
stay); Argo CD then recreates it from git.

### Looking inside

As an app's user, in its own database (`--askpass`: valkey-cache's ["Looking
inside"](../valkey-cache/README.md#looking-inside)):

```shell
kubectl --context d3strukt0r-prod-admin -n valkey-state exec -it valkey-state-0 -c valkey -- valkey-cli --user <app> --askpass -n <n> DBSIZE
```

The append-only file's state and who is connected, as the exporter:

```shell
kubectl --context d3strukt0r-prod-admin -n valkey-state exec -it valkey-state-0 -c valkey -- valkey-cli --user exporter --askpass INFO persistence
kubectl --context d3strukt0r-prod-admin -n valkey-state exec -it valkey-state-0 -c valkey -- valkey-cli --user exporter --askpass CLIENT LIST
```

### Checking it

```shell
kubectl --context d3strukt0r-prod-admin -n valkey-state get pods,pvc,externalsecrets
kubectl --context d3strukt0r-prod-admin -n valkey-state logs valkey-state-0 -c valkey
kubectl --context d3strukt0r-prod-admin -n valkey-state logs valkey-state-0 -c acl-sync
```

In Prometheus: `redis_up{job="valkey-state/valkey-state"}`, `redis_memory_used_bytes` against
`redis_memory_max_bytes`, `redis_aof_last_write_status`, `redis_db_keys`. Alerts (`rules.yaml`):
`ValkeyStateDown`, `ValkeyStateMemoryHigh`, `ValkeyStateAofWriteFailing`,
`ValkeyStateRejectedConnections`, `ValkeyStateUsersBroken`.
