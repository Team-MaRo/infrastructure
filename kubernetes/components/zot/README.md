# zot

## Purpose

The container registry at `registry.d3strukt0r.dev` (`kubernetes/clusters/prod/zot.yaml`, the
zot Helm chart's patch range there with `values.yaml` and this directory's manifests, namespace
`zot`). It can hold our own images - decided per image; otherwise they go to Docker Hub (user
decision 2026-11-19, [ADR 0022](../../../docs/adr/0022-images-on-docker-hub.md)) - and mirrors the
registries Kyverno allows (the list in
[`../kyverno/allowed-registries.yaml`](../kyverno/allowed-registries.yaml)). Either way the
nodes pull Docker Hub through this mirror. A Docker Hub image on a free account is public:
nothing secret goes into it. Its web UI is at `https://registry.d3strukt0r.dev/`, login through
Zitadel ("Sign in with Single Sign-On", role `infra-admin`).

## Design

- **One replica, nothing on the pod**: images in the bucket `d3strukt0r-prod-zot`
  (`tofu/objectstorage`), users and API keys in [`valkey-state`](../valkey-state/README.md)
  database 4 (`remoteCache` + `cacheDriver` redis), so a new pod anywhere has everything. zot's
  scale-out mode gives each repository one owner instance, so more replicas would not make it
  highly available. While it is down, the nodes pull public images from their origin registries;
  images only in this registry cannot be pulled by a node that lacks them (the nodes' embedded
  registry, which would have covered that, is off: it froze floating tags - [k3s role README,
  "Pulling through zot"](../../../ansible/roles/k3s/README.md#pulling-through-zot)).
- **Deduplication and garbage collection as zot ships them** (both on by default): a layer that
  several repositories share is stored once. From 2026-10 to 2026-11 deduplication was off, because
  with it on S3 garbage collection deleted freshly pushed layers (zot#4550, fixed in v2.1.23 by
  #4551). Garbage collection also deletes untagged images - what a rebuilt floating tag leaves
  behind - after its delay of an hour; no retention rule is set, so that is zot's default. On S3 a
  duplicate is an empty placeholder, and which copy holds its content is recorded only in the cache
  (valkey-state database 4, where the users and API keys are too): without that record a shared
  layer reads as missing. **Should valkey-state's volume ever be lost or come back from an older
  state, restart zot** once it runs again ("After valkey-state lost its data" under "Runbooks"):
  every start walks the bucket and records each placeholder's original again before it deletes
  anything the cache does not know. The bucket is versioned for 14 days, so a layer that garbage
  collection, a bug or a mistake deletes can be restored ("Restoring a deleted layer").
- **Docker-format manifests are accepted** (`http.compat: ["docker2s2"]`): without it a push from
  Docker's classic builder gets 415, and the mirror would convert Docker Hub's images to OCI and
  change their digests, so images pinned by digest would not be found.
- **DNS-only**: `registry.d3strukt0r.dev` is a CNAME to `prod.nodes.d3strukt0r.dev`, the ingress
  nodes' own addresses (`tofu/cloudflare`, `tofu/cluster-dns`). Cloudflare's proxy limits the size of one request
  ([`tofu/cloudflare/README.md`](../../../tofu/cloudflare/README.md#context)) and a push sends
  each layer in one request - the official PHP image's base layer is 118 MB. So the Ingress (`ingress.yaml`) has no `cloudflare-only`, carries the label
  `d3strukt0r.dev/dns-only: "true"` for Kyverno's guard, and a rate limit of its own
  (`middleware-rate-limit.yaml`, per connection address, generous because a pull asks for every
  layer in parallel). After it, `middleware-drop-cf-connecting-ip.yaml` deletes
  `CF-Connecting-IP`, which only a client can send on a DNS-only name
  ([`../traefik/README.md`, "Client address and forwarded
  headers"](../traefik/README.md#client-address-and-forwarded-headers)). The whole host is
  routed - the registry API, zot's login and the UI - so `/metrics` needs a login as well:
  Prometheus logs in as `metrics`.
- **The UI and its sessions**: `extensions.ui` and `search`; a browser login is a session cookie
  whose session lives in valkey-state (`sessionDriver` redis, keys `zotsession:*`, 2 hours), so
  a restart of zot logs nobody out. A fixed cookie key (`sessionKeysFile`) does not do that: the
  sessions themselves would stay on the pod's disk - tested 2026-10-29.
- **Restricted Pod Security**: the image runs as root; here as 10001 with a read-only root, `/tmp`
  and its root directory as emptyDirs (tested 2026-10-28).
- **The mirror downloads to the pod first** (`extensions.sync.downloadDir`,
  `/var/lib/registry/sync`): with remote storage zot refuses to start without it - its first start
  on the cluster failed on exactly that. Hence more local storage than the LimitRange's default
  ([`default-resources.yaml`](../kyverno/default-resources.yaml)), set in
  [`values.yaml`](values.yaml).
- **Memory** (`resources` in [`values.yaml`](values.yaml), the figures and their derivation
  beside it; [sizing rule](../kyverno/README.md#default-resources)): layer uploads stream through
  to S3, so a push does not hold a layer in memory.
- **Configuration in git**: `external-secrets.yaml` renders `config.json` from a template, with
  only zot's Valkey password and the htpasswd file from OpenBao; the S3 key reaches zot's driver
  as `AWS_ACCESS_KEY_ID`/`AWS_SECRET_ACCESS_KEY`. Reloader restarts zot when either changes.

### Logins

Every request needs one; nothing is anonymous. zot answers every registry client with a Bearer
challenge, so a client exchanges its credential at `/zot/auth/token`:

| Who | Credential | May |
|---|---|---|
| GitHub Actions of `Team-MaRo` and `D3strukt0r` | the workflow's OIDC token (audience `registry.d3strukt0r.dev`, `permissions: id-token: write`) - no secret stored at GitHub | read and push `team-maro/**`, `d3strukt0r/**` |
| the nodes (user `cluster`) | an API key | read everything, the mirror included |
| people with `infra-admin` in Zitadel | the UI's login ("Sign in with Single Sign-On", app `zot` in project Infrastructure, `tofu/zitadel`); for `docker login` an API key of their own, made in the UI | everything, deleting included (`adminPolicy` group `infra-admin`) |
| `admin` | an API key | everything - the break-glass login for when Zitadel is down, and for making the keys anew after valkey-state lost them |
| Prometheus (user `metrics`) | its password, directly (Basic) | `/metrics` only |

`admin`, `cluster` and `metrics` are htpasswd users (hashes in `secret/zot`). zot refuses the first
two's passwords at the token endpoint once GitHub's tokens are on - tested 2026-10-28. The password
only creates API keys ("Making an API key for `cluster` or `admin`"). Keys live in Valkey and
survive restarts; if valkey-state's data is lost, they are gone and must be made again.

### Mirror

zot fetches from the registries [Kyverno allows](../kyverno/README.md#allowed-registries) other
than our own on demand, under a prefix per registry:
`registry.d3strukt0r.dev/docker.io/library/busybox` is `docker.io/library/busybox`. The nodes are
pointed at it in `/etc/rancher/k3s/registries.yaml`, with the `cluster` user's API key, and fall
back to the origin registry when zot fails ([`ansible/roles/k3s/README.md`, "Pulling through
zot"](../../../ansible/roles/k3s/README.md#pulling-through-zot)). **Every tag request is checked
upstream** (zot v2.1.23's on-demand default, `manifestCheckInterval` unset: a HEAD request, which
Docker Hub does not count against its pull limit), so a floating tag always answers with the image
it points to now; a new image is downloaded once. Docker Hub limits anonymous pulls per address;
zot's cache keeps that low.

**zot gives up on upstream within seconds**, so containerd's fallback comes quickly - containerd
waits as long as zot holds a request, it has no response timeout for a mirror. On 2026-11-09,
with cluster DNS down, zot held CoreDNS's own image request for minutes before answering 404,
and the moved CoreDNS pod waited for it (the outage in [`coredns`](../coredns/README.md)). Two
settings, measured against zot v2.1.23 with every DNS query dropped (2026-11-12):

- **`dnsConfig`** in `values.yaml`: `ndots: 1`, so `registry-1.docker.io` is looked up as it is
  rather than through the cluster's search list first, and an unanswered query gives up after a
  second (`timeout: 1`, `attempts: 2`). Its own in-cluster name, Valkey's, is written in full for
  the same reason.
- **`maxRetries: 1`, `retryDelay: 2s`** per upstream registry (`external-secrets.yaml`): without
  a limit, zot's registry client retries inside one attempt; with one, zot answers after the
  first failed attempt and keeps retrying in the background.

| Without cluster DNS | zot answers |
|---|---|
| before (neither setting) | after more than 150 s |
| DNS options only | 404 after 40 s |
| retry limit only | 404 after 30 s |
| both | 404 after 8 s |

With DNS working a pull through zot is unchanged (0.9 s). The cost: a single failed upstream
request makes zot answer 404 at once, so containerd pulls that image from the origin instead of
waiting for zot's retry.

### Secrets

| OpenBao | Fields | 1Password |
|---|---|---|
| `secret/zot` | `htpasswd` (three lines, bcrypt), `metrics-password` | [`Zot \| Prod \| metrics`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=76i4r6k6moxwyrhttdfebbkf3u&h=my.1password.com), [`Zot \| Prod \| admin`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=lrqbyetnryci7g73usfq2ls2em&h=my.1password.com), [`Zot \| Prod \| cluster`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=od76biljijf6a7umrlojyd45ya&h=my.1password.com) (the passwords) |
| `secret/zot-s3` | `access-key`, `secret-key` | [`Hetzner \| S3 \| prod zot`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=iiiac6kigz57va4kxpfk2c2tc4&h=my.1password.com) |
| `secret/valkey-apps/zot` | `password` | [`Valkey \| Prod \| zot`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=233swwvse6eihstd2sxh222xsu&h=my.1password.com) |
| `secret/zot-oidc` | `client-secret` | [`Zitadel \| Prod \| zot`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=44rf2knxnk3y4wvjbn5yg7w44i&h=my.1password.com) |

## Decisions

- [0022](../../../docs/adr/0022-images-on-docker-hub.md) Publishing our own images: Docker Hub
  until zot is known to handle the load
- [0040](../../../docs/adr/0040-image-pulls-spegel-zot.md) Image pulls without rate limits or
  registry outages: Spegel between nodes, then zot's mirror
- [0061](../../../docs/adr/0061-two-kubeconfigs-break-glass.md) Access when the identity provider
  is down: Zitadel daily, a local break-glass login per system

**Our charts go to zot as OCI artifacts** (user decision 2026-12-09; not built on that day): CI
pushes a chart such as [`../../charts/wordpress`](../../charts/wordpress/README.md), and the sites
pin its version instead of rendering it from `master`. zot came as the pull-through mirror
([0040](../../../docs/adr/0040-image-pulls-spegel-zot.md)), not for charts, but holds them as well.
The version is real SemVer, set by hand in `Chart.yaml` in the same commit as the change, without
git tags:

- **patch**: a fix that changes no value and no behaviour; sites on a `~X.Y.0` range take it by
  themselves ([0009](../../../docs/adr/0009-versions-update-themselves.md));
- **minor**: a compatible addition; each site is raised to it deliberately;
- **major**: incompatible values; the chart's README says what to adjust.

CI publishes the version in `Chart.yaml` and refuses one that already exists in zot.

**Kyverno is to check the signatures of our own images** (user decision 2026-12-09), once image
pipelines exist and sign them: one rule for our own image paths only, every
other image unaffected. Not before, since there is nothing signed to check.

## Runbooks

### Making your own API key

In the UI, logged in through Zitadel: the user menu → API keys → create one. It is shown once;
`docker login registry.d3strukt0r.dev -u <your Zitadel username>` takes it as the password.

### Making an API key for `cluster` or `admin`

With the user's password, once; the key is shown only in the answer. The password goes through a
variable - piped into `curl -u "cluster:$(cat)"` it arrived wrong and zot answered 401
(2026-10-28):

```shell
pw=$(op item get 'Zot | Prod | cluster' --account my.1password.com --fields password --reveal) && \
  curl -fsS -u "cluster:$pw" -X POST -H 'Content-Type: application/json' \
    -d '{"label":"nodes"}' https://registry.d3strukt0r.dev/zot/auth/apikey | jq -r .apiKey; unset pw
```

Store it in the user's 1Password item (field `api-key`). `docker login registry.d3strukt0r.dev -u
cluster` takes it as the password.

### Rotating a key

Make a new one as above and roll it out - the nodes' key: into the field `api-key` of
`Zot | Prod | cluster`, then `ansible-playbook prod.yml` from `ansible/`, which restarts every
node in turn - then remove the old one:
`curl -u cluster:<password> -X DELETE 'https://registry.d3strukt0r.dev/zot/auth/apikey?id=<uuid>'`
(`GET /zot/auth/apikey` lists them with their ids).

### Restoring a deleted layer

The bucket keeps deleted objects for 14 days as old versions. List them for the blob's digest and
copy the last version back over the current key (admin S3 key, profile `d3strukt0r-hetzner`):

```shell
aws --profile d3strukt0r-hetzner --endpoint-url https://nbg1.your-objectstorage.com s3api list-object-versions --bucket d3strukt0r-prod-zot --prefix <path to the blob>
aws --profile d3strukt0r-hetzner --endpoint-url https://nbg1.your-objectstorage.com s3api copy-object --bucket d3strukt0r-prod-zot --key <key> --copy-source 'd3strukt0r-prod-zot/<key>?versionId=<id>'
```

### After valkey-state lost its data

When valkey-state's volume was lost or came back from an older state, restart zot once
valkey-state runs again ("Deduplication and garbage collection" under "Design"):

```shell
kubectl --context d3strukt0r-prod-admin -n zot rollout restart deploy/zot
```

### Checking it

```shell
kubectl --context d3strukt0r-prod-admin -n zot get pods,externalsecrets,ingress
kubectl --context d3strukt0r-prod-admin -n zot logs deploy/zot
curl -sI https://registry.d3strukt0r.dev/v2/    # 401 with a Bearer challenge
```

Gatus checks `/v2/` for the 401; `ZotDown` (`rules.yaml`) fires when Prometheus cannot scrape it.
