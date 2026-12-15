# Hetzner watch

## Purpose

A regular look at the Hetzner Cloud API that tells ntfy when something there
**changed** - and nothing as long as it stays the same
(`kubernetes/clusters/prod/hetzner-watch.yaml`, plain manifests in this directory, namespace
`hetzner-watch`). How the cluster's manifests fit together
is in [`kubernetes/README.md`](../../README.md).

## Design

### What it watches, and why

Signals that no other part of the cluster sees:

| Key | Values | Why |
|---|---|---|
| `server-type/<type>/nbg1` | `orderable`, `not orderable`, `not offered` | Whether a server of that type can be created in Nuremberg - for a resize waiting on it, or a new node. Only for the types in `WATCH_SERVER_TYPES` ([`cronjob.yaml`](cronjob.yaml)) - the types a pending resize waits for ([`tofu/hcloud/README.md`](../../../tofu/hcloud/README.md)). `cx33` (`prod-02..04`) is left out since 2026-11-05: its availability flips several times a day and nothing waits for it - so nothing warns that a rebuilt or replaced cx33 node could not be created right now; check by hand first (`hcloud server-type describe cx33`). |
| `server-type/<type>/deprecation` | `none` or the announced dates | Hetzner announcing the end of a server type before a rebuild runs into it - for the types in `WATCH_SERVER_TYPES` and every type a server currently uses. |
| `image/<image>/deprecation` | `none` or the announced dates | The same for the image the servers were created from. |
| `primary-ip/<ip>/blocked` | `yes`, `no` | Hetzner blocking an address for abuse - since 2026-11-01 outbound mail ports are open, so a compromised app could send spam from them. |
| `server/<name>/rescue` | `on`, `off` | Rescue mode switched on - someone working in the console, or not us. |
| `server/<name>/locked` | `yes`, `no` | Hetzner running an action on the server. |
| `server/<name>/traffic` | `below 80 %`, `at or above 80 % …` | Outgoing traffic against the 20 TB included; above them costs extra. |

Not watched here, because something else does: a server being off (Kubernetes alerts on a
missing node), volume state (the CSI driver), delete protection (drift in `tofu/hcloud`).
Not in the API at all: Hetzner's maintenance notices (email, status.hetzner.com) and the limits.

Since 2026-10 the API no longer has the datacenter endpoint; availability per location is part of
the server type (`GET /v1/server_types?name=…` → `locations[].available`).

### How it works

- **`watch.py`** (stdlib Python in `python:3.15-slim`, mounted from a ConfigMap) collects the
  values above as `key: value` lines, compares them with the previous run's and sends one ntfy
  message listing every line that changed (`old -> new`). The first run sends "Hetzner watch
  started" with the current values, so a working setup is visible once.
- **Only changes are sent** ([0058](../../../docs/adr/0058-watching-external-providers.md)). An
  unchanged run prints "No changes" in the job's log and nothing else.
- **The message goes out before the state is saved**, so a failed notification is sent again at the
  next run rather than being lost. Any error (API, ntfy, Kubernetes) fails the job, and nothing
  is saved.
- **Only a standstill alerts, not a failed run** (since 2026-12-15): `HetznerWatchStale`
  ([`rules.yaml`](rules.yaml)) fires when no run has succeeded for an hour. Finished runs are
  deleted before kube-prometheus-stack's `KubeJobFailed` would fire for them
  (`ttlSecondsAfterFinished` in [`cronjob.yaml`](cronjob.yaml)), so a run's log is in Loki only
  after that. On 2026-12-15 Hetzner's API answered 503 and 504 for ten minutes; the failed runs
  were then kept for a day, so `KubeJobFailed` went on for hours after the job had recovered and
  became critical. A lasting outage, on the other hand, might never have alerted: only the
  newest failed runs are kept, so each was deleted about when its alert was due.
- **Every few minutes, off the full hour** (`schedule` in [`cronjob.yaml`](cronjob.yaml)): server
  types sell out within minutes - CX43 in nbg1 was gone 20 minutes after it became orderable
  (2026-11-05: in time for prod-01, gone for prod-02), and on 2026-11-19 the 15-minute look left
  too little time to act. A run makes a
  handful of API calls, far below Hetzner's 3600 calls an hour. A hung run ends before the next
  one is due (`activeDeadlineSeconds`).
- **The same ntfy topic as Alertmanager and Gatus** (OpenBao `secret/ntfy`), priority 3.

### The state

The previous run's values live in the ConfigMap `hetzner-watch-state`, which **the job creates
and updates itself - it is deliberately not in git**: Argo CD resets anything it manages to the
git version (self-heal), and would wipe the state every few minutes. Objects it did not create it
leaves alone, and removing the Application removes them with the namespace.

The job's ServiceAccount may create ConfigMaps in this namespace and read and replace exactly
`hetzner-watch-state` (`rbac.yaml`) - nothing else in the cluster.

### The token

A **read-only** Hetzner Cloud API token of the project, only for this job, so it can never change
anything: 1Password [`Hetzner | Cloud API | prod hetzner-watch`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=6w2j3saopdpmtpa447cp5gnhke&h=my.1password.com), OpenBao `secret/hetzner-watch`
(field `hcloud-token`), delivered by the ExternalSecret `hetzner-watch` ("Creating the token"
under "Runbooks").

## Decisions

- [0056](../../../docs/adr/0056-alert-delivery-ntfy.md) Alert delivery that works when the cluster
  does not: ntfy, priority by severity
- [0058](../../../docs/adr/0058-watching-external-providers.md) Changes at providers that push
  nothing: small own watchers reporting changes only

## Runbooks

### When HetznerWatchStale fires

Read why the runs fail, in Grafana (Explore, Loki):

```logql
{namespace="hetzner-watch"} |= "Error"
```

- `HTTP Error 5xx`, a timeout: the service that was called is down. The lines above in the same
  log name the call; for Hetzner's API see <https://status.hetzner.com>. It recovers on its own.
- `HTTP Error 401` from Hetzner's API: the token was revoked - "Creating the token" below.
- No log lines at all: no run starts. `kubectl --context d3strukt0r-prod-admin -n hetzner-watch
  describe cronjob hetzner-watch` and the events there say why.

### Creating the token

Once: Hetzner console → project → Security → API tokens → Generate, name `prod hetzner-watch`
(the 1Password title ends the same way, like the S3 keys' `prod <user>` labels), permission
**Read**, then

```shell
op item create --account my.1password.com --category 'API Credential' --title 'Hetzner | Cloud API | prod hetzner-watch' 'credential[password]=<token>'
```
```shell
jq -n --arg t "$(op item get 'Hetzner | Cloud API | prod hetzner-watch' --account my.1password.com --fields credential --reveal)" '{"hcloud-token":$t}' | bao kv put secret/hetzner-watch -
```

### Run it now

```shell
kubectl --context d3strukt0r-prod-admin -n hetzner-watch create job --from=cronjob/hetzner-watch manual-$(date +%s)
```
```shell
kubectl --context d3strukt0r-prod-admin -n hetzner-watch logs job/<name of that job>
```

### See or reset the state

```shell
kubectl --context d3strukt0r-prod-admin -n hetzner-watch get configmap hetzner-watch-state -o jsonpath='{.data.state\.json}'
```

Deleting the ConfigMap makes the next run a first run again ("Hetzner watch started" with all
values).

### Watch another server type or location

Add it to `WATCH_SERVER_TYPES` (or change `WATCH_LOCATION`) in `cronjob.yaml`. The next run
reports the new keys as changes from `(not watched)`. Taking a type off the list does the
reverse once: its availability line is reported as `-> (gone)`, which means no longer watched,
not gone from Hetzner (cx33 on 2026-11-05).

### Test the script locally

With a token in `HCLOUD_TOKEN`, a state file instead of the ConfigMap and the message printed
instead of sent:

```shell
docker run --rm -e HCLOUD_TOKEN -e WATCH_SERVER_TYPES=cx43 -e STATE_FILE=/tmp/state.json -e DRY_RUN=1 -v "$PWD/kubernetes/components/hetzner-watch:/app:ro" python:3.15-slim python /app/watch.py
```
