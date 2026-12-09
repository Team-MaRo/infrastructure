# ClamAV

## Purpose

The cluster's virus scanner: one `clamd` that uploads are handed to before they reach an app
(`kubernetes/clusters/prod/clamav.yaml`, plain manifests in this directory, namespace `clamav`).
Traefik's plugin `upload-scan` hands each uploaded file to `clamav.clamav.svc:3310`
([`traefik/README.md`, "Upload scan"](../traefik/README.md#upload-scan)) and refuses what clamd does
not call clean. Since 2026-11-10 it scans every site Cloudflare proxies
([0015](../../../docs/adr/0015-cloudflare-only-and-upload-scan.md)).

## Design

- **One pod, five containers** (`deployment.yaml`), each started directly instead of through
  the image's entrypoint, which runs clamd and freshclam in the background and stays up when
  clamd dies:
  - `clamd` scans, over TCP 3310 (`clamd.conf`);
  - `freshclam` fetches new signatures into the folder both share (`freshclam.conf`, 12 checks a
    day, its default) and tells clamd to reload right away (`--daemon-notify`, over localhost:3310
    - the containers of a pod share its network); without that clamd would find them only at its
    self-check, up to 10 minutes later;
  - `exporter` ([`sergeymakinen/clamav_exporter`](https://github.com/sergeymakinen/clamav_exporter))
    reports clamd's state and the signatures' build time to Prometheus - since 2026-11-17; the
    one before (`rekzi/clamav-prometheus-exporter`) had no release since 2026-01 and left
    security fixes unmerged;
  - `backup` keeps the last good signatures in the private bucket `d3strukt0r-prod-clamav`
    (below);
  - `published` (`busybox:1`) reads the newest signatures ClamAV has published, for
    `ClamavSignaturesBehind` ("Signatures behind" below).
- **Floating tags through Keel** (`clamav/clamav:stable_base`, the exporter's `latest`,
  `busybox:1`;
  [`keel/README.md`](../keel/README.md)): every new release rolls the pod by itself, a new
  feature release (1.6) included - nothing to change here (user decision 2026-11-06). `stable` is
  not among the tags ClamAV's image documentation describes (it names `X.Y`, `X.Y.Z` and
  `unstable`); should it stop being updated, `ClamavSignaturesStale` does not notice, so check
  Keel's messages and the image's age now and then. `_base`
  carries no signatures - the tags that do are rebuilt every day, which would restart clamd every
  day. So an init container downloads them at every start into the shared folder (an emptyDir,
  about 110 MB, 3 s in a test); the mirrors limit downloads per address, which a pod starting a
  few times a month stays far below. **The mirror's limit is strict**: on 2026-11-06 the first
  start downloaded four times (the init container was OOM-killed at the LimitRange's default
  limit) and the node's address was blocked for six hours; freshclam then exited 0 without
  `main.cvd`. So the init container checks that all three files exist before clamd starts, and
  both it and freshclam have room for a whole set of signatures in memory
  ([`deployment.yaml`](deployment.yaml)). A start during such a cool-down waits in the init
  container (`ClamavDown`) until it ends - unless the bucket has a copy.
- **The last good signatures in a private bucket**, so a start never depends on ClamAV's mirror:
  `backup` uploads them as one archive (`signatures.tar`, about 115 MB) whenever they changed,
  checking every 6 hours; the init container `restore` unpacks it before freshclam runs, which then
  fetches only what changed since. When the mirror refuses this address, clamd starts with the copy
  (at most a few hours behind) and only freshness suffers (`ClamavSignaturesBehind`). The bucket
  stays private - S3 key `secret/clamav-s3`, its policy in `tofu/objectstorage`. Not a mirror of our
  own (ClamAV's cvdupdate): freshclam cannot sign S3 requests, so a mirror would need the bucket
  public or a server in front of it, and ClamAV recommends one only from more than ten hosts - here
  is one clamd for everything (2026-11-06). A failed upload only shows in `backup`'s log; it matters
  only for a start during a block.
- **One replica** (user decision 2026-11-06): a second would cost another ~1 GiB of memory. While
  the pod restarts - a node reboot, a resize, a drain - nothing can be scanned; clamd answers
  about 10 s after it starts.
- **Settings that differ from ClamAV's defaults** are the only ones in [`clamd.conf`](clamd.conf)
  and [`freshclam.conf`](freshclam.conf), each with its reason beside it; the probes' timings
  and theirs are in [`deployment.yaml`](deployment.yaml). Beyond this directory: `MaxQueue` stays
  above four sessions per Traefik plus room for the probes, so **a fourth Traefik needs it
  raised**; `MaxScanTime` stays inside Traefik's time for a request, so Traefik still gets the
  answer. A busy clamd answers again within minutes; the liveness probe restarts only one silent
  for longer, which is frozen, not busy ("When `ClamavDown` fires" below).
- **Size limits**: clamd reads at most 100 MB of a stream (`StreamMaxLength`, its default); the
  Traefik plugin does not send it larger uploads ([`traefik/README.md`, "Upload
  scan"](../traefik/README.md#upload-scan)). `/tmp` is clamd's spool and freshclam's downloads;
  at worst - four large archives unpacking at once plus twenty more uploads - it would need more
  than its `sizeLimit` in [`deployment.yaml`](deployment.yaml) allows (the arithmetic is the
  comment there). The limit stays below that worst case (user decision): beyond it the kubelet
  evicts the pod (it restarts from the bucket's signatures). That
  protects the node only if it has that much disk free: with less (2026-11-06: 6-14 GiB free,
  images taking most of the rest) the node reaches disk pressure first and the kubelet evicts by
  usage over request - which is why unused images are deleted after 3 days (the kubelet's
  `imageMaximumGCAge`, [`ansible/roles/k3s/README.md`](../../../ansible/roles/k3s/README.md)).
  Larger uploads would need the plugin to spool to disk, `StreamMaxLength` raised (at most 4 GB)
  and `/tmp` with it.
- **clamd has no login**, so `network-policy.yaml` admits only Prometheus (the ports of
  `exporter` and `published`) and Traefik (3310). Traefik runs on the host network: on clamav's
  own node kube-router admits it anyway, and from another node it arrives from that node's `.0` address, so the Kyverno
  GeneratingPolicy `clamav-from-nodes` creates a NetworkPolicy `clamav-from-<node>` for every
  ingress node - the pattern and Kyverno rights of `prometheus-from-nodes`
  ([`kube-prometheus-stack/README.md`](../kube-prometheus-stack/README.md)).
- **Restricted Pod Security**: the Alpine image's user `clamav` (100:101), read-only root.
- **Memory** by the cluster's sizing rule
  ([`kyverno/README.md`](../kyverno/README.md#default-resources)), each value and its derivation
  in [`deployment.yaml`](deployment.yaml): clamd's limit comes from a load test - four scans at
  once (two 90 MB random files, a zip unpacking to 90 MB, eight nested zips; the nested zips ran
  into `MaxScanTime`, as intended) -, freshclam's and the init container `signatures`' from a
  whole set of signatures checked in memory when `main.cvd` changes; exporter, backup and
  published fit the LimitRange's defaults. To repeat the load test: port-forward `svc/clamav`
  3310, send several `zINSTREAM` scans at once (EICAR built in memory from two halves, never a
  file), and read `/sys/fs/cgroup/memory.current` minus `inactive_file` from `memory.stat` in the clamd container every second.

### Secrets

| OpenBao | Fields | 1Password |
|---|---|---|
| `secret/clamav-s3` | `access-key`, `secret-key` | [`Hetzner \| S3 \| prod clamav`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=b4q73ophzc3gdk36l4djg4d2eu&h=my.1password.com) |

## Runtime

### Alerts

[`rules.yaml`](rules.yaml): `ClamavDown` fires when clamd does not answer,
`ClamavSignaturesBehind` when its signatures stay behind ClamAV's newest,
`ClamavPublishedVersionUnknown` when ClamAV's newest cannot be read, and `ClamavSignaturesStale`
when the signatures are old ("Signatures behind" below). Some scrapes fail although clamd is
fine: the exporter (`scrapeSocket` in its `exporter/exporter.go`) reads clamd's answer in a
goroutine that can take the connection's lock before all commands are sent, and then holds it
until the read deadline runs out, so the remaining commands never go out. That scrape reports
only `clamav_up 0`, without the signatures' version and build time. It is a scheduling race,
not load: every failure lasts exactly the timeout. It has happened since the first data
(2026-11-17), on 1.6-3.3 % of scrapes per node, most on the 8-vCPU prod-01 - 82-113 a day once
the pod moved there - evenly spread over the day, while clamd's own probes failed 0.008 %;
raising the timeout from 5 s to 8 s on 2026-11-29 did not reduce them. Reported upstream as
[sergeymakinen/clamav_exporter#50](https://github.com/sergeymakinen/clamav_exporter/issues/50),
with a fix in [#51](https://github.com/sergeymakinen/clamav_exporter/pull/51); the two flags
below go once a release has it. Until then the exporter tries twice (`--clamav.retries=1`,
`--clamav.timeout=4s` in [`deployment.yaml`](deployment.yaml)): a lost race costs one 4 s attempt, so both fit inside
Prometheus' 10 s scrape timeout. The deadline is per step, not per attempt - connecting, each
command and each read get 4 s of their own - so a clamd that hangs mid-answer could push a
scrape past 10 s; Prometheus then records it as failed, as before. `ClamavSignaturesBehind`
takes the highest version over a window, and both it and `ClamavSignaturesStale` keep firing
for a while after the condition last held (`keep_firing_for`), so a missed scrape no longer
resolves an alert and fires it again (the old age check did 9 times 2026-11-25..28).

## Decisions

- [0009](../../../docs/adr/0009-versions-update-themselves.md) Keeping versions current: each
  tool's own update mechanism instead of hand-bumped pins
- [0015](../../../docs/adr/0015-cloudflare-only-and-upload-scan.md) Protecting proxied sites that
  are not all ours: one fail-closed Traefik chain (Cloudflare only, rate limit, upload scan)

## Runbooks

### Checking it

```shell
kubectl --context d3strukt0r-prod-admin -n clamav get pods,networkpolicies
kubectl --context d3strukt0r-prod-admin -n clamav logs deploy/clamav -c clamd --tail=20
kubectl --context d3strukt0r-prod-admin -n clamav logs deploy/clamav -c freshclam --tail=20
kubectl --context d3strukt0r-prod-admin -n clamav logs deploy/clamav -c restore
kubectl --context d3strukt0r-prod-admin -n clamav logs deploy/clamav -c backup --tail=5
kubectl --context d3strukt0r-prod-admin -n clamav exec deploy/clamav -c clamd -- clamdcheck.sh
```

### When `ClamavDown` fires

clamd is busy, frozen or not running. Every body the upload scan reads, on every site Cloudflare
proxies, is refused meanwhile (the answers and time limits are "Upload scan" in
[`traefik/README.md`](../traefik/README.md#upload-scan)), and a frozen clamd is restarted by its liveness probe after a long silence
(`deployment.yaml`). When it takes longer than that, let uploads pass unscanned until it is
fixed: "Switching back to report mode" in
[`traefik/README.md`](../traefik/README.md#switching-back-to-report-mode) - a push to `master`,
which needs no login through Zitadel, and the admin kubeconfig (`d3strukt0r-prod-admin`) works
without one too. To tell which it is:

```shell
kubectl --context d3strukt0r-prod-admin -n clamav get pods
kubectl --context d3strukt0r-prod-admin -n clamav logs deploy/clamav -c clamd --since=15m
kubectl --context d3strukt0r-prod-admin -n clamav exec deploy/clamav -c clamd -- clamdcheck.sh
```

- **Not running** (`CrashLoopBackOff`, `Pending`, restarts climbing): the logs of `restore`
  and `clamd` say why - most often memory (`OOMKilled` in `kubectl describe pod`) or the
  signatures ("Signatures stale" below).
- **Busy**: in Grafana, `clamav_pool_queue_length` near 12 and `clamav_pool_live_threads` at 4 just
  before it stopped answering, and many `upload_scan` lines in Traefik's log at the same time.
  It answers again once the load drops.
- **Frozen**: running, no PONG, an empty queue before it went quiet and nothing new in its log.
  The liveness probe restarts it; to restart it sooner (scans fail until it has loaded the
  signatures again, about 10 s after the start):

```shell
kubectl --context d3strukt0r-prod-admin -n clamav rollout restart deploy/clamav
```

### Testing a scan

The EICAR test string is not kept in any file here - virus scanners on a developer's machine
flag it on checkout. Build it in the shell from two halves and send it through clamd's own
client, from the pod. The client needs `TCPAddr`, which `clamd.conf` leaves out - there it would
limit clamd to that address - so it gets a config of its own:

```shell
kubectl --context d3strukt0r-prod-admin -n clamav exec deploy/clamav -c clamd -- sh -c \
  'printf "TCPSocket 3310\nTCPAddr 127.0.0.1\n" > /tmp/client.conf;
   printf "%s%s" "X5O!P%@AP[4\PZX54(P^)7CC)7}\$" "EICAR-STANDARD-ANTIVIRUS-TEST-FILE!\$H+H*" |
     clamdscan --config-file=/tmp/client.conf --no-summary --stream -'
```

The answer is `stream: Eicar-Test-Signature FOUND` (tested 2026-11-06); a clean input says
`stream: OK`.

### Signatures behind

An age limit cannot tell a broken freshclam from ClamAV publishing nothing: over US Thanksgiving
it published nothing 2026-11-25..28, and the old two-day limit fired for days with nothing to do.
So the alert compares our signatures with what ClamAV has published. ClamAV announces its newest
versions in a DNS record, the one freshclam itself reads before it downloads anything:

```shell
dig +short TXT current.cvd.clamav.net
# "1.4.7:63:28196:1795982400:1:90:49192:339"
```

The third field is the newest daily version, the fourth the record's time. The container
`published` reads it every 30 minutes (busybox `nslookup`) and serves
`clamav_published_daily_version`, `clamav_published_daily_timestamp_seconds` and
`clamav_published_check_timestamp_seconds` (the last successful lookup) on port 9907
(`/metrics.txt`, which busybox `httpd` serves as `text/plain` - a type Prometheus 3 accepts); a
failed lookup keeps the last values and leaves the check's time as it was. Against the exporter's `clamav_db_version`:

- `ClamavSignaturesBehind`: our daily version below the published one for longer than newly
  published signatures take to reach the mirrors and freshclam's checks.
  freshclam does not get them: usually the mirror refusing our address for too many downloads (a
  cool-down it names in its log), which clears by itself once the cool-down is over; otherwise a
  network problem or freshclam itself. Restarting the pod does not help - it would only fetch again
  from the same address.
- `ClamavPublishedVersionUnknown`: no recent successful lookup, or `published` not scraped; without
  it `ClamavSignaturesBehind` compares against an old version and stays silent. `published`'s log
  says why. While `ClamavDown` fires, Alertmanager holds it back (a dead pod explains both; inhibit
  rule in `../kube-prometheus-stack/values.yaml`).
- `ClamavSignaturesStale`: signatures far older than a day's updates - a safety net for when the
  published check is broken itself.

To compare by hand, ClamAV's newest (above) against what clamd has loaded (the middle number):

```shell
kubectl --context d3strukt0r-prod-admin -n clamav exec deploy/clamav -c clamd -- sh -c 'echo VERSION | nc localhost 3310'
# ClamAV 1.5.5/28196/Sun Nov 29 06:25:42 2026
kubectl --context d3strukt0r-prod-admin -n clamav logs deploy/clamav -c freshclam --tail=20
kubectl --context d3strukt0r-prod-admin -n clamav logs deploy/clamav -c published --tail=5
```

### Signatures stale

`ClamavSignaturesStale` with `ClamavSignaturesBehind` silent: first check the published check
(`ClamavPublishedVersionUnknown`, the comparison above). When freshclam's log says "up-to-date"
and the versions match, ClamAV has published nothing for a week - nothing to do, the alert clears
with the next release. Otherwise it has the causes of "Signatures behind".
