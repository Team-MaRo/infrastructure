# Traefik

## Purpose

Traffic enters through Traefik, which k3s ships. Traefik is k3s's own - k3s installs and
upgrades it from its bundled chart - and is configured only through the `HelmChartConfig` in
`kubernetes/components/traefik/` (`helmchartconfig.yaml`, Application `traefik`), next to the
dashboard's certificate (`certificate.yaml`), its Zitadel gate
(`middleware-oauth2-proxy.yaml`), our two plugins - the upload scan (`plugins/upload-scan/`,
"Upload scan") and the visitor's address (`plugins/cloudflare-client-ip/`, "Cloudflare client
IP"), their Middlewares in `charts/cloudflare-only` - and
the PodMonitor for its metrics (`pod-monitor.yaml`). It
runs as a **DaemonSet on every ingress node's host network** and listens on the node's ports 80
and 443 itself, IPv4 and IPv6. `prod.nodes.d3strukt0r.dev` has an A and an AAAA record per ingress
node (DNS-only, from `tofu/cluster-dns`); a service on the cluster gets a CNAME to it, proxied by
its own record, and an `Ingress` (class `traefik`, the
default).

## Design

### The image

k3s's image (`rancher/mirrored-library-traefik`) and k3s's tag: 3.7.19 with v1.37.3+k3s1. From
2026-11-16 to 2026-12-08 [`helmchartconfig.yaml`](helmchartconfig.yaml) set a newer tag
(3.7.18) for six high-severity fixes (ForwardAuth's NTLM identity leaks - our Zitadel gate is a
ForwardAuth -, the `/..;x/` path bypass, the Compress middleware's memory exhaustion) that k3s
did not ship yet; it went once k3s's own tag had caught up. Such an override would hold back
every later k3s upgrade until removed ("Checking the image override" under "Runbooks"). Every
Traefik version change also moves the Yaegi pin of the plugin tests to
the version in that Traefik's `go.mod` (`.github/workflows/traefik-plugins.yml`, which
`.githooks/test-traefik-plugins` reads it from) and the Traefik tag in
`plugins/upload-scan/compare/run.sh` ("Testing the plugins" under "Runbooks").

### Why the host network

Traefik runs on the host network
([0042](../../../docs/adr/0042-ingress-on-host-network.md)). Its Service is `ClusterIP`
(`service.spec.type` in this chart, not `service.type`), so servicelb no longer claims 80/443.

### How it is set up

- **Ingress nodes are the ones labelled `node-role.kubernetes.io/ingress=true`** (`k3s_node_labels`,
  on 2026-12-01 the three servers; the worker `prod-04` has none). **Both that label and the DNS
  pool `prod.nodes.d3strukt0r.dev` follow one fact, the Hetzner label `ingress`** in
  [`tofu/hcloud`](../../../tofu/hcloud/README.md) (Ansible's group `prod_ingress`, and
  [`tofu/cluster-dns`](../../../tofu/cluster-dns/README.md)); a load balancer's targets would
  select by it too ([0091](../../../docs/adr/0091-names-instead-of-addresses.md)). A node in DNS
  without Traefik answers nothing, so a node leaves the pool before its Traefik stops. Until the
  web names point at the pool, the typed map `local.prod_nodes` in `tofu/cloudflare` must list the
  same nodes. A workload-only node gets no label: no Traefik, not internet-facing. There is no standard ratio; keep at least two or three for
  redundancy and size them by traffic, not by node count.
- **Ports below 1024 without root**: Traefik runs as UID 65532 without capabilities;
  `net.ipv4.ip_unprivileged_port_start = 80` on the nodes (`k3s_sysctls`) lets it bind 80 and
  443. Its other entrypoints, metrics `:9100` and `:8080`, also open on the host but are closed by
  the Hetzner firewall. (node-exporter therefore listens on 9101, not its default 9100.)
- **Its metrics** are scraped through a PodMonitor (`components/traefik/pod-monitor.yaml`, port
  `metrics` 9100 on the host network), which gets `SkipDryRunOnMissingResource=true` from the
  shared Component `shared/monitoring-sync-options`, since the CRD belongs to another
  Application.
- **The access log records only failed and slow requests** (`accessLog` in
  `helmchartconfig.yaml`, user decision 2026-10-06; the thresholds are its `filters`), as JSON
  on stdout, so Alloy ships it to Loki. Headers are dropped except `CF-Connecting-IP` (the
  visitor; the log's `ClientHost` is the connecting Cloudflare server, taken before
  `cloudflare-client-ip` runs) and `User-Agent`; query strings are
  dropped from the path. Search it in Grafana's Explore:
  `{namespace="kube-system", container="traefik"} | json | DownstreamStatus >= 500`. Traefik's
  own log (start, configuration, backend and TLS errors) is JSON as well (`log.format`), in the
  same stream: `| json | level="error"`.
- **Alias headers are dropped** (`aliasHeadersStrategy: delete` on every entry point): a header
  such as `X_Forwarded_For` becomes `X-Forwarded-For` in PHP's `$_SERVER`, so a client could
  otherwise forge what Traefik sets. Dropped, not rejected - odd clients still get an answer.
- **Safe naming** (`providers.kubernetesCRD.safeNaming`): names Traefik generates from CRDs join
  namespace and name with `_` instead of `-`, so two objects can never collide. A Middleware is
  referenced from an Ingress as `<namespace>_<name>@kubernetescrd`
  (`traefik.ingress.kubernetes.io/router.middlewares`); an IngressRoute names it by `name` and
  `namespace` and is unaffected. A wrong reference fails closed - the router is not served (404)
  and the dashboard lists its error. The same names appear in the access log (`RouterName`,
  `ServiceName`) and in the metrics' `router`/`service` labels.
- **Memory: the request measured, the limit by design** (`resources` in
  [`helmchartconfig.yaml`](helmchartconfig.yaml), the derivation - a scanner's burst, the upload
  scan's peak - in the comment beside it). Every ingress node needs the headroom, since any of
  them can take such a burst. Since the upload scan the limit is sized by the bodies it holds plus
  one being joined (["Upload scan"](#upload-scan)); the chart sets Go's `GOMEMLIMIT` from the
  limit.
- **Only through Cloudflare, with a rate limit per visitor** (Middleware
  `cloudflare-only`, [`../../charts/cloudflare-only/README.md`](../../charts/cloudflare-only/README.md)):
  every route of a name Cloudflare proxies puts this chain first. It admits only Cloudflare's IP
  ranges (anyone else gets 403 - Traefik on the host network sees the connecting Cloudflare
  server as the client, so that check needs no header), then limits each visitor, grouped by
  `CF-Connecting-IP` (429 above it, logged; the default numbers in that chart's
  `files/middleware.yaml`); an app whose genuine use needs more raises its own copy
  ([cloudflare-only README, "Raising the limit for one
  app"](../../charts/cloudflare-only/README.md#raising-the-limit-for-one-app)). The limit came after
  the burst under "Memory" above. Both are per route, not on the entry point
  ([0015](../../../docs/adr/0015-cloudflare-only-and-upload-scan.md)).
  Behind the allowlist, `CF-Connecting-IP` can only come from Cloudflare, which the chain's next
  step relies on - it makes that address the request's client address ("Cloudflare client IP"
  below) - and so do the rate limit, the sites' nginx and the xmlrpc allowlist. A route that names
  the middleware without its namespace's copy existing is switched off (404) - it fails closed.
  The chain's last step is the upload scan ("Upload scan" below).
- **Every request is traced** (`tracing.otlp` in `helmchartconfig.yaml`, the default sample rate
  1.0): Traefik sends a span per request over OTLP gRPC to the Alloy on its node
  (`alloy.kube-system.svc:4317`, resolved through `ClusterFirstWithHostNet`), which forwards it
  to Tempo ([`../tempo/README.md`](../tempo/README.md)). The access log then carries the
  request's `TraceId` (and `trace_id`, the OpenTelemetry name Traefik writes alongside), and
  Grafana links a logged request to its trace. The apps behind Traefik show up in a trace only
  once they send their own spans (Zitadel does, continuing Traefik's trace). Traefik continues a
  trace context the visitor sends (`traceparent`) and follows its sampled flag - a request with
  `00` is not traced at all (tested 2026-11-12); it has no setting to ignore it. The trace ID is
  never sent back, and the access log keeps failed and slow requests either way.
- **The dashboard is at `https://traefik.d3strukt0r.dev`** (read-only), switched on through the
  chart's `ingressRoute.dashboard` in the HelmChartConfig - an IngressRoute on `websecure` with
  certificate `traefik-tls` and the Zitadel gate (see [`../oauth2-proxy/README.md`](../oauth2-proxy/README.md)).
- **Default certificate**: a name that no router's TLS matches gets `traefik-default-tls`
  ([`certificate-default.yaml`](certificate-default.yaml), `tlsStore` in the HelmChartConfig)
  instead of Traefik's self-signed certificate. It covers the proxied names nothing serves yet -
  on 2026-12-09 only `manuele-vaccari.ch`, whose apex is gone since 2026-12-11 and whose zone
  runs out on 2027-02-12, when the certificate and the `tlsStore` default go too - because
  Cloudflare's
  automatic SSL/TLS likely moves a zone to strict only when every proxied name there shows a valid
  origin certificate (suspected since 2026-12-08, when d3strukt0r.dev and manuele-vaccari.ch were
  found stuck on `full` with such names; the reasoning in
  [`tofu/cloudflare/README.md`](../../../tofu/cloudflare/README.md), "Design"). A new proxied name
  nothing serves joins its list;
  `tofu/cloudflare/scripts/origin-certs.sh` finds the ones missing
  ([`tofu/cloudflare/README.md`](../../../tofu/cloudflare/README.md)). Until the Secret exists,
  Traefik keeps the self-signed one.
- **Ingresses report `prod.nodes.d3strukt0r.dev` as their address** (`ingressEndpoint.hostname`).
  k3s's values copy the address from Traefik's Service (`publishedService`), which as
  `ClusterIP` has none, and Argo CD counts an Ingress without an address as Progressing - the
  first Ingresses (Zitadel's) blocked their sync that way.
- **Plugins only in local mode**: the source in a volume, not downloaded at start - a failed
  download would break every route that uses its middleware. On 2026-12-08 they are our own two:
  the upload scan ("Upload scan") and `cloudflare-client-ip` ("Cloudflare client IP").
- **With a Hetzner Load Balancer** ([0042](../../../docs/adr/0042-ingress-on-host-network.md),
  not decided), TLS stays at Traefik, and Traefik trusts PROXY protocol from the balancer in
  `proxyProtocol.trustedIPs` on the entry points, so `cloudflare-only` keeps working unchanged.

### Client address and forwarded headers

Which header may name a visitor, and who may set it:

- **Traefik sets `X-Forwarded-*` and `X-Real-Ip` itself** and deletes what a client sent in
  them: `forwardedHeaders.trustedIPs` is empty on every entry point (the chart's default), so no
  sender is trusted. `X-Forwarded-For` and `X-Real-Ip` name the request's client address: on a
  proxied name the visitor, which `cloudflare-client-ip` in the `cloudflare-only` chain takes
  from `CF-Connecting-IP` ("Cloudflare client IP"); on a DNS-only name the connecting client.
  Every header whose name holds anything but letters, digits and dashes is
  deleted too (`aliasHeadersStrategy: delete`, "How it is set up"), so `X_Forwarded_For` or
  `True_Client_IP` cannot stand in for the real names.
- **The other client-IP headers are deleted on both entry points**: `Forwarded`,
  `Forwarded-For`, `X-Forwarded`, `X-Original-Forwarded-For`, `True-Client-IP`, `Client-IP`,
  `X-Client-IP`, `X-Cluster-Client-IP`, `Fastly-Client-IP` - the Middleware
  `drop-client-ip-headers`, in `extraObjects` of [`helmchartconfig.yaml`](helmchartconfig.yaml),
  named `kube-system_drop-client-ip-headers@kubernetescrd` in
  `ports.<entry point>.http.middlewares` there. So none reaches an app on any route, the DNS-only
  ones included. Neither Cloudflare nor Traefik adds them - Cloudflare adds `True-Client-IP` only
  through a managed transform that needs the Enterprise plan - while both pass on what a client
  sent (Traefik copies `Forwarded` unchanged). So whatever an app finds in one is the client's
  own claim, and some IP-detection code reads them before `CF-Connecting-IP`: WPForms takes
  `True-Client-IP` first, WordPress core and Jetpack fall back to `Client-IP`, `Forwarded` and
  the rest (installed plugins checked 2026-12-08). **Deleted, not refused**: a forward proxy can
  be set to add or pass `Client-IP` for genuine visitors (FortiGate's `header-client-ip`, Blue
  Coat's `http add-header client-ip`), and a 403 would lock those visitors out. The
  Middleware ships with the chart rather than as a file of this component, so it is there
  whenever Traefik is: the entry points name it, and without it every route fails.
- **`CF-Connecting-IP` comes only from Cloudflare on a proxied name** - `cloudflare-only` admits
  nothing else there ("How it is set up"). It is not deleted on the entry points, since the
  proxied apps need it. **A DNS-only route deletes it itself**, since there only a client can
  send it: the registry's route does (`zot_drop-cf-connecting-ip@kubernetescrd`,
  [`../zot/README.md`](../zot/README.md)), and every new DNS-only route needs the same
  ([`../kyverno/README.md`](../kyverno/README.md#routes-only-through-cloudflare)). The apps'
  nginx trust it only from the pod network, where Traefik connects from
  (`set_real_ip_from 10.42.0.0/16`; plus `127.0.0.1` for Varnish in the WordPress chart):
  [`../../charts/wordpress/README.md`](../../charts/wordpress/README.md),
  [`../matomo/README.md`](../matomo/README.md).
- **`forwardedHeaders.trustedIPs` stays empty, not Cloudflare's ranges** (decided 2026-12-08):
  trusting Cloudflare would keep the `X-Forwarded-*` a request arrives with, `X-Forwarded-Host`
  among them, which a client can send through Cloudflare and Cloudflare passes on. The visitor's
  address comes from the plugin instead
  ([0090](../../../docs/adr/0090-visitor-address-from-cloudflare.md)).

An app behind Traefik follows Symfony's guide to proxies
(<https://symfony.com/doc/8.0/deployment/proxies.html>), the same in any framework:

- `trusted_proxies`: the pod network `10.42.0.0/16`, where Traefik connects from, as in the
  nginx configs - not `REMOTE_ADDR`: without network policies any pod can reach the app's pod;
- `trusted_headers`: `x-forwarded-for`, `x-forwarded-proto`, `x-forwarded-port` - never
  `forwarded` as well (two sources of the same fact), never `x-forwarded-host`;
- `framework.trusted_hosts` pinned to the app's own names.

The request's client IP is then the visitor's on a proxied name, without the app reading
`CF-Connecting-IP` itself.

### Cloudflare client IP

Our own plugin, `plugins/cloudflare-client-ip` (Go, standard library only, with tests;
`client_ip.go`), second in the `cloudflare-only` chain, right after the allowlist
([0090](../../../docs/adr/0090-visitor-address-from-cloudflare.md)). When `CF-Connecting-IP` is
one header field holding one address (no list, no zone; an IPv4 address written as IPv6 becomes
IPv4), it sets `X-Real-Ip` to it, makes it the request's client address (`RemoteAddr`, the port
kept) and deletes `X-Forwarded-For`; Traefik's proxy then writes the visitor alone into
`X-Forwarded-For`. Setting `X-Forwarded-For` in a middleware is not enough: the proxy appends the
connection's address after it. Any other header value changes nothing - the request goes on with
Cloudflare's address. Every later step sees the visitor: the rate limit (which groups by the
header anyway), the upload scan's limits per address, a forwardAuth such as the Zitadel gate
(its `X-Forwarded-For`), and the app. It has no settings (`cloudflare-client-ip: {}` in the
Middleware).

- **Loaded as the upload scan is** ("Upload scan" below): `kustomization.yaml` puts its source
  into the ConfigMap `traefik-cloudflare-client-ip`, `helmchartconfig.yaml` mounts it and declares
  it under `experimental.localPlugins`, and the pod annotation `cloudflare-client-ip/source` is a
  hash of its source, so a change rolls Traefik. `go test` in `plugins/cloudflare-client-ip`
  fails until the hash matches and prints the right one.
- **What stays Cloudflare's**: the access log's `ClientHost` and the traces' `client.address`,
  which Traefik takes when the request arrives, before any route's middleware; the log keeps
  `CF-Connecting-IP` beside it.

### Upload scan

Our own plugin, `plugins/upload-scan` (Go, standard library only, with tests), hands every
uploaded file to the shared clamd ([`clamav/README.md`](../clamav/README.md)) before the app gets
it ([0015](../../../docs/adr/0015-cloudflare-only-and-upload-scan.md)). Its settings are the
Middleware `upload-scan` in
[`../../charts/cloudflare-only/files/middleware.yaml`](../../charts/cloudflare-only/files/middleware.yaml),
which every app with a proxied route gets a copy of, so all copies carry the same settings - the
scan's memory is sized by the first one Traefik builds.

- **Loaded as a local plugin**: `kustomization.yaml` puts its source into the ConfigMap
  `traefik-upload-scan`, `helmchartconfig.yaml` mounts it under `/plugins-local/src/…` and
  declares it (`experimental.localPlugins`, type `localPath`). No image, no plugin registry;
  Traefik runs it in its Go interpreter (Yaegi). **Traefik reads plugins only at start**: the pod
  annotation `upload-scan/source` in `helmchartconfig.yaml` is a hash of the plugin's source, so a
  change to it changes the HelmChartConfig in the same commit, which rolls Traefik one node at a
  time. The limits that size its memory (100 MiB per body, 4 at once) are therefore in the code
  (`body.go`), not in the Middleware, whose settings Traefik applies without a restart.
  `go test` in `plugins/upload-scan` fails until the hash matches and prints the right one.
  Reloader is not used for it: it would need to read Secrets in `kube-system`.
- **What it scans**: every request with a body, whatever its method (apps parse uploads on
  DELETE and others too). A multipart body is **not parsed the way
  one parser would**: parsers differ (PHP, Node, Python, Go each split some bodies differently,
  2026-11-06), and every difference was a way around the scan. It is cut wherever any parser
  would cut: at every `--boundary` at a line start (after a CRLF or an LF, after a closing
  delimiter too), for the boundary values a parser could take from the `Content-Type` headers
  (the first `boundary` anywhere, as PHP reads it, and the first and last parameter of that
  name, in up to 4 header values). Of each piece what follows its headers (the first empty line,
  `\n\n` or `\n\r\n`) is scanned on its own, without the line break that belongs to the next
  delimiter - exactly the bytes a parser stores, which clamd's whole-file hash signatures need.
  Form fields are scanned as well - telling fields from files is where parsers disagree - so the
  log's `parts` counts them (those clamd answered). Pieces are scanned as they are found, never
  collected, each once even where two boundary values cut at the same lines, over one buffer per
  request; the time budget or the 1,000th part ends the scan (`incomplete`). A multipart body
  without its boundary, or without any part with content, is scanned whole. A multipart type
  other than `multipart/form-data` (`multipart/mixed` and the like) is scanned whole and in parts:
  parsers turn only form-data into files, the app gets any other as it is (WordPress stores such a
  body as the file when it comes with a `Content-Disposition`). Any other body as one file
  (WordPress' media upload through its REST API, SVGs).
- **Ambiguous multipart is marked, not puzzled out**: reading every body exactly like every parser
  does cannot be kept up (each review round found another quirk of PHP's parser alone,
  2026-11-06). Browsers and HTTP libraries send one plain kind - one `Content-Type` header,
  `multipart/form-data` with one clean `boundary`, no `Content-Encoding`, at most 1,000 parts, a
  part's headers under 4 KiB (PHP reads them through a 5120-byte buffer and at some line lengths
  takes the rest of a part's headers for its content, measured 2026-11-07), the body starting with
  the delimiter, delimiters only at line starts and with the same line breaks, each delimiter line
  ending right after it (only `--` or spaces between), a closing delimiter with nothing after it,
  parts Go's strict parser accepts and none with a `Content-Transfer-Encoding` (Go decodes
  quoted-printable before an app stores it, PHP does not, so the scan may have seen other bytes).
  A body that departs from that gets `ambiguous` with the reason in its log line (`ambiguous.go`),
  next to the verdict of the scan above, and is refused (422), which closes parser differences
  for every language at once. Any other body with a `Content-Encoding` is marked too: clamd saw
  the compressed bytes, and an app that inflates the body would store what it never saw.
- **Not scanned**: gRPC, gRPC-web, Connect and `application/proto` (Argo CD's and Zitadel's
  consoles and CLIs) - never read, since a stream that keeps its body open would hang; JSON (and
  `+json`) and `application/x-www-form-urlencoded` up to 64 KiB of known length - the type is
  the client's word, and never a multipart one (some parsers take `multipart/form-data+json` for
  form-data); likewise a Next.js server action, `text/plain` marked by a `Next-Action` header,
  up to 64 KiB. Zitadel's login posts its login name, password and OTP that way: scanned, they
  cost four scans per login, made every login through Zitadel fail while clamd was down, and sent
  passwords to clamd (2026-11-10). Other `text/plain` bodies are scanned - a small text file
  uploaded on its own is a file. A request with any `Content-Disposition` header is scanned
  whatever its type (WordPress' raw media upload needs that header). Nothing is excluded by host
  or path on 2026-12-01 (`exclude` in the Middleware: a host, or a host with an exact path).
- **Memory**: a body is read in pieces of up to 1 MiB, the first one starting at 64 KiB and
  doubled each time it is full - 128 KiB, 256 KiB, 512 KiB, 1 MiB, copying what it holds (at most
  960 KiB per body) - so a body with a known length up to 1 MiB stays one piece and is never
  joined (a chunked one too, unless it ends one byte past a piece); the memory pool counts them in
  units of 64 KiB (16 for a full piece) as they are allocated, and a piece is asked for only once
  the one before is full, so a client holds 64 KiB or about twice what it has sent, whichever is
  more: one that sends one byte and stalls holds one unit, one that stalls after 64 KiB two (one
  for a chunked body, which reads a byte ahead before it grows), after 1 MiB 32 (what it sent and
  the piece being filled). One-byte clients fill a pool after about 6,400 connections at almost no
  cost; what keeps that from one address are the limits per address. A small API call holds one
  unit, an upload that only connects none, since a body asks for memory only once its first byte
  has arrived. The pool is 6464 units (404 MiB) per Traefik, room for four bodies of 100 MiB
  (about Cloudflare's own limit per request,
  [`tofu/cloudflare/README.md`](../../../tofu/cloudflare/README.md#context)) and the chunk that tells a chunked one is too large,
  shared by however many bodies there are; each piece is counted until Traefik has passed
  it on to the app - a joined multipart body is one piece, so its memory goes back only once it
  has been passed on completely. A body is admitted once its announced size (one unit when it is
  unknown) fits next to what the bodies being read have set aside. What a body sets aside follows
  its pace: what it would send in the next 30 s at its rate so far, all of it during its first
  3 s - a fast upload keeps its room, a slow or stalled one holds back little, and holding the
  whole pool takes about 13 MiB/s of real uploads. That is a bet on the pace: room a body held
  back may have gone to another by the time it needs it, and then both wait. A body takes only
  units not set aside for another; freed units go first to the bodies being read that wait for a
  chunk, oldest first among those they are enough for, then to the waiting bodies that now fit.
  So a steady stream of small requests can keep a large one - a body waiting to be admitted, or
  for a full 1 MiB piece while smaller ones get theirs - waiting until its time is up. Accepted:
  memory mostly comes back a full piece at a time, and then the oldest waiting body gets it; making
  later bodies wait behind it instead blocked them, and every new upload, while memory was free.
  While two or more bodies being read wait for a chunk, one that has waited a second gives up its
  scan if it is the one to give way - the newest waiting one that took more than it announced,
  such as a chunked body, else the newest waiting one - and no other gave way in the last second,
  so stuck bodies free memory one at a time whoever else holds some; its memory comes back once
  the app has it. A body waiting alone waits out its time, since memory comes back as the others
  finish. Waiting - to be admitted, for a chunk, for a clamd slot, for the join - takes at most
  10 s together; reading a slow body does not count. A body that does not get in, or gets no
  chunk in time, is not scanned (`skipped:busy`; for a chunked body `bytes` is then what was read
  so far) and refused with 503 - in report mode the app gets what was read followed by the
  rest. Cutting a multipart body
  needs it in one piece, so one with a usable boundary is joined: its pieces are copied into one
  buffer, one body at a time per Traefik, then cleared, and for a body from 16 MiB their memory is
  returned to the system at once (`debug.FreeOSMemory`), since a later large buffer could not
  reuse 1 MiB pieces and would take fresh memory while they wait for the garbage collector. Every
  other body is scanned and passed on straight from its pieces. A client that hangs up gives up
  its clamd slot, and its wait for one, at once; while its body is still being read, Go
  notices the hang-up (HTTP/1.1) only at the body's end, so one that disconnects halfway keeps its
  place until its 10 s of waiting are up. Measured 2026-11-09 in Docker under the cluster's limits:
  four 90 MB multipart uploads at once, with a size header and chunked, all scanned within the
  limit (the peaks are its derivation, beside `resources` in
  [`helmchartconfig.yaml`](helmchartconfig.yaml); reserving up front before needed 408 MiB with a
  size header but scanned only two of four chunked ones); two clients
  trickling chunked uploads no longer make a normal upload `skipped:busy`; and more uploads than
  fit at once are all scanned, the later ones waiting for room; 300 and 400 multipart uploads of
  1 MB at once, each growing its first piece through every step, peaked at 97-253 MiB, all
  scanned (the doubling's copies and garbage included). Larger bodies are not scanned
  (`skipped:too-large`) and refused with 413.
- **Per address** (2026-11-09): one address may have at most 16 uploads checked at once and hold at
  most one full-size body's memory (1616 units, a quarter of the pool) - taken, and set aside for
  what its bodies announced, so it cannot announce four bodies of 100 MiB and hold the pool's room
  with them; a body takes only what is not set aside for the address's other bodies, as in the
  pool - so neither many stalled uploads nor a few large ones from one address make every other
  upload `skipped:busy`. A 17th upload is not read at all, logged `skipped:too-many` and refused
  with 429. A body that would go over the memory waits for the address's own memory to
  come back, without counting as stuck next to other addresses' bodies (it never makes one give
  way). Only when all of the address's memory is held by its bodies waiting on its share - none of
  it with a body still being read, scanned or passed on, which gives it back by itself, or with
  one waiting on the pool, which the pool's rule settles - do they settle it among themselves like
  bodies stuck on the pool: after a second the one beyond its announcement, else the newest,
  gives way, at most one per address per second, apart from the pool's give-ways. The other may
  still not fit afterwards, or run out of time, and fail too (rare, accepted). Such a body ends
  `skipped:too-many` (refused with 429, like a 17th upload) when the pool, set-aside
  room included, had room for it, else `skipped:busy`. The address is the visitor's that
  Cloudflare passes on (`CF-Connecting-IP`), else the connection's; IPv6 counts by its `/64`,
  since one network holds more addresses than could be counted one by one. The header can be
  trusted because the scan runs only behind `cloudflare-only`, which lets nothing but Cloudflare
  reach it. Each Traefik counts for itself, though Cloudflare may send all of a client's
  connections to one of them (2026-11-10: 60 parallel uploads from one address all reached the
  Traefik on prod-01 - 16 scanned, 44 refused with 429), and a shared
  address - a household, a venue's Wi-Fi, a mobile carrier - shares these limits. Several
  addresses together are not held back; memory going to whoever is actually sending would be the
  answer to that, should it matter.
- **Time**: at most 10 s waiting plus one budget of 45 s for all files of a request, clamd's
  reload wait (~9 s) included; clamd itself ends one file's scan after 30 s and answers
  `limits-exceeded`, so a single slow file does not use up the request's time unanswered. clamd
  unreachable ends the request's scan after the first attempt. A request scans within one of the
  four clamd slots per Traefik, and all its parts go to clamd over one connection, a session
  (`IDSESSION`), so a body of many small parts costs one connection and one DNS lookup instead of
  one each, and its budget goes to scanning (1000 parts against the real clamd in Docker,
  2026-11-09: 0.7-1.1 s with a session, 1.4-1.5 s with a connection each; the first run after
  clamd's start took about 7 s either way). A session clamd breaks off fails the part it was on,
  and the next part opens a new one within the same slot. clamd keeps an open session among the
  connections it polls, so its `MaxQueue` has to stay above four per Traefik
  ([`clamav/README.md`](../clamav/README.md)). Traefik's own read timeout (`readTimeout` on `web`
  and `websecure` in `helmchartconfig.yaml`, raised because the default cut off large uploads
  over slow connections) bounds receiving the body, counted from the request's start; the scan
  after it does not count, since Go lifts that deadline once the body is read. Waits for memory -
  once the first byte is there, and between pieces - fall inside it. Cloudflare passes an upload
  on as it arrives, apparently after collecting about its first MiB (2026-11-08: 2 MiB sent
  throttled took 44 s in the browser and 21 s at the plugin), so a slow sender's time counts here. Cloudflare
  waits up to 125 s for the first bytes of the answer and then between any two (its Proxy Read
  Timeout, fixed below Enterprise), and allows 30 s for writing the request to us (its Proxy Write
  Timeout, fixed; its docs do not say whether per write or in total). A 10 s stall passed
  (2026-11-10: a chunked 4 MiB upload pausing 10 s halfway through was scanned clean, in 10.6 s
  at the plugin).
- **Code**: `config.go` (settings, defaults), `filter.go` (which requests), `body.go` (reading,
  holding and joining the body), `pool.go` (memory), `queue.go` (the time a request may wait),
  `client.go` (the limits per address), `check.go` (the request's path), `multipart.go` (cutting
  a multipart body into what is scanned), `ambiguous.go`, `clamd.go`, `log.go`, `refuse.go`
  (which verdict is refused how), `negotiate.go` (the answer's format and language), `respond.go`
  (writing it), `messages.go` (its texts); each has its
  tests in `<name>_test.go`, the fake clamd and the shared helpers in `fakeclamd_test.go` and
  `setup_test.go`. Yaegi 0.16 knows no
  built-in `min`/`max`, drops the first value of a double assignment with a call on the right,
  loops forever on `for i := 0; ; {`, and keeps a named result from the function's previous call
  when this call does not set it (2026-11-09: a body's copied first piece reappeared as an offset in
  its later pieces) - the code avoids all four; `safeScan`'s named result is set on every path.
- **Refusing** (`mode: block`, phase 3, 2026-11-10): only `clean` passes - everything else the
  scan looked at is refused and never reaches the app; a request with nothing to scan (no body, a
  type not scanned) passes as before. 422 for `infected` and `limits-exceeded` (their text names
  the signature) and for any body marked `ambiguous` whatever else its scan said (one of more than
  1,000 parts, whose scan stops at the 1,000th, would otherwise end `incomplete` with a retry);
  413 for `skipped:too-large`; 429 for `skipped:too-many`
  and 503 for `skipped:busy`, both with `Retry-After: 10`; 503 with `Retry-After: 30` for
  `incomplete`, `skipped:time`, `limits-exceeded` of `MaxScanTime` and `error` (clamd
  unreachable, a fault in the scan); 400 for `aborted`. No `Retry-After` where the same upload
  would fail again: a limit the file itself exceeds outweighs another part's `MaxScanTime`, and
  stays the verdict when time runs out afterwards. A client that already left gets 499 without a
  body, the status Traefik's proxy gives it, so the access log and the metrics count it alike;
  one that hangs up halfway through its body over HTTP/1.1 is `aborted` with 400 instead, since
  Go notices the hang-up only as a broken body - an answer it no longer gets. The
  answer follows the client's `Accept` - JSON (`code`, `message`, `retry_after`; WordPress's REST
  errors name them so, and its block editor shows `message`, while its media library shows its
  own "unexpected response" whatever the answer - 2026-11-10) when it prefers
  `application/json` or a `+json` type, a minimal HTML page (no script, no branding, the same for
  every site) when it prefers `text/html`, plain text otherwise, `*/*` included - and its
  `Accept-Language`: English, German (Swiss spelling), French, Italian or Spanish, English for any
  other (`messages.go`). An answer before the body's end (413 by its size header, busy or too-many
  partway) leaves the rest unread: Go's server reads up to 256 KiB more, then closes the
  connection. Through Cloudflare the answer reaches the client (2026-11-10: a 17th upload sent at
  40 KB/s got the 429 with its text, no Cloudflare error page) - after Cloudflare has collected
  about its first MiB, 26 s at that rate, though Traefik answered at once. With one clamd
  ([`clamav/README.md`](../clamav/README.md)), scanned uploads get 503 while it restarts - every
  body the scan reads, not only files: a JSON, form or server-action body over 64 KiB (a long
  post saved in the block editor) too, since its type is the client's word and an upload
  labelled JSON must not pass whenever clamd is busy. Report mode (`mode: report`, the plugin's
  default) lets every request pass, also when looking at the read body or scanning it fails, and
  only logs - "Switching back to report mode" under "Runbooks".
- **The log**: one JSON line per upload in Traefik's log - the mode (`upload_scan`), host, path
  without query, number of parts clamd answered, size, verdict (`clean`, `infected` with the
  signature, `limits-exceeded` for a file beyond ClamAV's own limits - `AlertExceedsMax`, not
  malware found -, `error`, `aborted` when the client stopped sending, sent less than it
  announced or left while waiting, `incomplete` when time ran out or the client left with parts
  unscanned and none of the scanned ones decided the request already, `skipped:time`
  when that happened before the first part, `skipped:busy`, `skipped:too-many` when its address
  was over one of its limits, `skipped:too-large`), why a body was scanned whole or stopped early
  (`note`), `ambiguous` with its reason, `refused` with the status of a refused request, and the
  milliseconds it took. No client address and no file names.
- **Alerts** (`rules.yaml`): Alloy counts these lines as `loki_process_custom_upload_scan_total`
  by `verdict` and `refused` ([`../alloy/README.md`](../alloy/README.md)), and Prometheus alerts on
  the counter like on every other metric - no rule engine in Loki to keep alive. A counter made
  of log lines starts a series at its first line's count, which `increase()` does not see, so the
  recording rule `upload_scan:lines:new10m` counts a series new within the last 10 minutes with
  its whole value, and Alloy keeps a series for 24 hours without lines rather than 5 minutes -
  the pattern for any alert on log lines. **`UploadScanInfected`** (warning, so it reaches the
  phone - info goes nowhere): malware found. **`UploadScanRefusing`** (warning): more refusals
  than its threshold in `rules.yaml`, malware and clients that hung up (`aborted`, 499) left out;
  silenced while `ClamavDown` fires, which explains it
  ([`../kube-prometheus-stack/README.md`](../kube-prometheus-stack/README.md)). Both resolve by
  themselves; the thresholds are a start, to be tuned once sites send traffic.
- **On every site Cloudflare proxies**: the last step of the **`cloudflare-only` chain**
  ([`../../charts/cloudflare-only/README.md`](../../charts/cloudflare-only/README.md),
  [0015](../../../docs/adr/0015-cloudflare-only-and-upload-scan.md)). Not on the entry points: an
  entry-point middleware runs before a route's `cloudflare-only`, so a client talking to a node
  directly would be buffered and scanned before its 403, and DNS-only routes would be scanned too.
  On the routes behind the Zitadel gate the scan runs before the login, like on any public form.
  While clamd is down, every scanned body on every site is refused - also a login form the scan
  reads; the way back needs no login (`ClamavDown` in [`../clamav/README.md`](../clamav/README.md)).
- **Rolled out in steps**, each one only once the one before was live: the plugin loaded with no
  route using it (a node whose Traefik has not restarted yet does not know the plugin and would
  answer a route that uses it with 404; a plugin that fails to load would take that route down
  everywhere), then the dashboard route, then the Middleware into every app's namespace, and only
  then into the chain - a chain naming a middleware its namespace does not have yet switches the
  route off. Likewise a setting only new code knows goes in after every Traefik runs that code
  (`mode: block` came with its code in one push, accepted while only the dashboard used the scan).

## Runtime

- **Updates replace one node at a time** (`maxUnavailable: 1`, `maxSurge: 0`): two Traefiks
  cannot hold the same host port. That node's share of requests fails for the seconds in
  between, as during a kured reboot - DNS keeps pointing at it. About every second start logs
  81 errors `middleware "<namespace>_cloudflare-only@kubernetescrd" does not exist` within its
  first second, then never again: the Ingress provider delivers its routes before the CRD
  provider delivers the Middlewares they name, and Traefik leaves those routes out until it
  does (23 of 42 starts in 30 days, 2026-11-10). Harmless beyond that second of 404s. The
  entry points' `kube-system_drop-client-ip-headers@kubernetescrd` comes with the chart but is
  still a Middleware object read by the same provider, so until it arrives every route of that
  node can fail the same way - closed, for that second.

## Decisions

- [0015](../../../docs/adr/0015-cloudflare-only-and-upload-scan.md) Protecting proxied sites that
  are not all ours: one fail-closed Traefik chain (Cloudflare only, rate limit, upload scan)
- [0032](../../../docs/adr/0032-gateway-api.md) Routing after Ingress was frozen: Gateway API with
  ListenerSet (proposed)
- [0034](../../../docs/adr/0034-k3s-bundled-traefik-coredns.md) Ingress controller and cluster DNS:
  k3s's bundled ones, changed only through overlays
- [0036](../../../docs/adr/0036-ipv4-only-cluster.md) IPv6 on a k3s cluster in a Hetzner private
  network: single-stack IPv4, IPv6 accepted at Traefik
- [0042](../../../docs/adr/0042-ingress-on-host-network.md) Getting IPv4 and IPv6 traffic to
  Traefik: host network on ingress nodes, DNS across them
- [0046](../../../docs/adr/0046-coraza-waf.md) Inspecting requests without depending on Cloudflare:
  Coraza with the Core Rule Set, report-only first (proposed)
- [0077](../../../docs/adr/0077-mail-ports-via-traefik.md) Mail traffic with the client's real
  address: Traefik TCP entry points with PROXY protocol
- [0090](../../../docs/adr/0090-visitor-address-from-cloudflare.md) The visitor's address for apps
  behind Cloudflare: our own Traefik plugin in the `cloudflare-only` chain

**HTTP is redirected to HTTPS in Traefik, not in Cloudflare** (decided 2026-10-07, not built on
2026-11-30). On 2026-11-30 Cloudflare's zone setting `always_use_https` redirects in most zones;
where it is off, a plain HTTP request reaches Traefik, which answers without redirecting. The
cluster is meant to depend on Cloudflare for no more than DNS and its proxy (the admin,
2026-11-30), and there must be no redirect loops. Steps 2-5 run back to back:

1. No zone on SSL mode `flexible`: there Cloudflare talks plain HTTP to the origin even for HTTPS
   visitors, so a redirect at Traefik would loop (`tofu output ssl_modes` in `tofu/cloudflare`).
2. `always_use_https = "off"` in `tofu/cloudflare`.
3. Check with plain `http://` requests that they reach Traefik.
4. The redirect on the `web` entry point to `websecure`.
5. Check: a 301 to the same host and path, and no loops.

HTTPS is then enforced by the cluster itself, for proxied and DNS-only names alike, and port 80
needs nothing else, since certificates come over DNS-01. Names served by Cloudflare Workers or
GitHub Pages never reach Traefik; their upgrade stays with the Worker or GitHub, per zone. The
price: it waits on Cloudflare's scanner leaving `flexible`, whose timing is not documented.
Rejected: **keeping Cloudflare's `always_use_https`** - it works without a change, also with
`flexible` zones, but it is gone with the proxy, and names that are not proxied get no redirect.

## Risks

- Pods cannot reach IPv6-only destinations ([0036](../../../docs/adr/0036-ipv4-only-cluster.md)).
- The upload scan: base64 inside small JSON stays unscannable (accepted).
- Renaming the Middleware `drop-client-ip-headers` in `extraObjects` without its reference in
  the entry points' `middlewares` makes every route a 404, on every node
  ("Client address and forwarded headers"); both are in
  [`helmchartconfig.yaml`](helmchartconfig.yaml).
- k3s-io/k3s#15097: since v1.37.3+k3s1 the upgrade of k3s's chart `gateway-api-crd` fails and is
  retried every few seconds - k3s's Helm job passes `--force-conflicts` together with
  `--server-side=false`, which Helm 4 refuses. Each try wrote a release Secret of about 670 KB,
  so etcd's writes rose ninefold and its file from 132 to 350 MB within three hours (2026-12-04,
  found through `etcdDatabaseHighFragmentationRatio`).
  [`helmchartconfig-gateway-api-crd.yaml`](helmchartconfig-gateway-api-crd.yaml) switches the
  option off for that chart. It stays until a k3s release has the fix (k3s-io/klipper-helm#151):
  the job runs `helm upgrade` every time it runs, and removing the file makes it run.

## Runbooks

### Checking it

```shell
kubectl --context d3strukt0r-prod-admin -n kube-system get ds traefik -o wide
kubectl --context d3strukt0r-prod-admin get nodes                   # ROLES shows ingress
```

### Checking the image override

No override is set since 2026-12-08. If one is set again (`image.tag` in
[`helmchartconfig.yaml`](helmchartconfig.yaml)), compare k3s's tag on each k3s upgrade and remove
the override once k3s's is at least as new:

```shell
kubectl --context d3strukt0r-prod-admin -n kube-system get helmchart traefik -o jsonpath='{.spec.valuesContent}'
```

### Testing the upload scan

The verdicts in Grafana → Explore → Loki:

```logql
{namespace="kube-system", container="traefik"} |= "upload_scan" | json | upload_scan != ""
```

A test with the EICAR string (it counts only as a small file of its own), through the dashboard
route, where the scan sits behind the login: logged in at `https://traefik.d3strukt0r.dev/`, in
the browser's developer console - the string is built in memory, so it never lands on the disk,
where a virus scanner on the machine would flag it. It comes back 422 with the text in the
browser's language, and Traefik's log shows `infected` with `refused: 422`:

```js
const eicar = 'X5O!P%@AP[4\\PZX54(P^)7CC)7}$' + 'EICAR-STANDARD-ANTIVIRUS-TEST-FILE!$H+H*';
const form = new FormData();
form.append('file', new Blob([eicar]), 'eicar.txt');
fetch('/', { method: 'POST', body: form, headers: { Accept: 'application/json' } })
  .then(async r => console.log(r.status, await r.text()));
```

The plugin's own tests (a fake clamd; EICAR built at run time, never kept in a file) are in
"Testing the plugins" below.

Checked against PHP itself (2026-11-06, again 2026-11-16 with Traefik 3.7.18 and Yaegi 0.16.3,
same result): Traefik 3.7.15 with the plugin in front of PHP 8.3, by the method in
[`compare/README.md`](plugins/upload-scan/compare/README.md). 40 crafted uploads, real uploads
from Chrome and 1,600 random multipart bodies: no stored file was missed. The random bodies
found two cases the crafted ones had not (a part whose content starts with a `--boundary` line -
PHP treats it as content when the part has a `Content-Disposition`, as a delimiter when not);
both are unit tests now. The only bodies not scanned are the small form and JSON bodies without
`Content-Disposition` skipped on purpose, which PHP does not store as files. Repeat it after
every change to how the plugin cuts multipart bodies: `plugins/upload-scan/compare/run.sh`.

### Testing the plugins

Each plugin's tests, in its directory under `plugins/` - compiled Go, and under Yaegi in the
version the running Traefik ships (pinned in
[`.github/workflows/traefik-plugins.yml`](../../../.github/workflows/traefik-plugins.yml), next to
the Traefik tag in `plugins/upload-scan/compare/run.sh`; which Traefik they follow is in [The
image](#the-image)), since that is what runs them in the cluster (Yaegi 0.16 dropped a value from
a double assignment that compiled Go kept, 2026-11-06, and lost a struct a test's closure assigned
to a captured variable, 2026-12-08):

```shell
go test ./...
go run github.com/traefik/yaegi/cmd/yaegi@<version> test .
```

The repo's pre-commit hook
([`.githooks/test-traefik-plugins`](../../../.githooks/test-traefik-plugins)) runs both for every
plugin on the staged versions whenever a commit touches a plugin, `helmchartconfig.yaml`,
`kustomization.yaml` or the Middlewares' file in `charts/cloudflare-only` (a test hands each
plugin its settings), so neither a source hash, a half-staged plugin nor a setting a plugin
refuses goes in unnoticed; it reads the Yaegi version from the workflow. A clone turns it on once
with `git config core.hooksPath .githooks` (`AGENTS.md`). GitHub runs the same two, one job per
plugin, on every push and pull request touching those files
(`.github/workflows/traefik-plugins.yml`, the tests under `-race`), also for a clone without the
hook; its actions follow their major version (`@v7`). A new plugin joins the workflow's
`matrix.plugin`; the hook finds it by itself. Making the jobs a required check of `master`'s
branch protection is a setting on GitHub, not in the repo.

### Switching back to report mode

When the scan refuses uploads it should not - a false positive on a real file, or clamd down for
longer than a restart (`ClamavDown`) - report mode lets every upload pass again while the verdicts
are still logged. In `../../charts/cloudflare-only/files/middleware.yaml` set `mode: report` -
one line for every app's copy - and push to `master`; Argo CD syncs the copies and Traefik
applies them without a restart. The next upload's log line says
`"upload_scan":"report"`:

```logql
{namespace="kube-system", container="traefik"} |= "upload_scan" | json | upload_scan != ""
```

Only one host or path affected (an app whose uploads clamd misreads): put it on `exclude` in the
same file instead, and block mode stays for every other. Set `mode: block` again once the cause
is gone.

### When `UploadScanInfected` fires

Someone uploaded a file clamd flags. In block mode it was refused - nothing to undo; in report
mode it reached the app, which then holds it: find and delete it there. Every such upload since
the alert started - a later one only keeps the alert firing, it sends no new message - with host,
path, signature and mode, in Grafana → Explore → Loki:

```logql
{namespace="kube-system", container="traefik"} |= "upload_scan" | json | verdict="infected"
```

An EICAR test of your own fires it too. Otherwise look at what the path is (a public form, an
admin page - the latter means someone was logged in), and whether more came from the same place
(`refused` lines around it). A signature that looks wrong for an ordinary file (a PDF or a photo a
person meant to upload) is a false positive: put that host or path on `exclude` for the time
being, or switch back to report mode (above), and report it to ClamAV.

### When `UploadScanRefusing` fires

Uploads fail for people. The refusals the alert counts, by what they say:

```logql
sum by (verdict, ambiguous, refused) (count_over_time({namespace="kube-system", container="traefik"} |= "upload_scan" | json | refused != "" | refused != "499" | verdict !~ "infected|aborted" [10m]))
```

- `ambiguous` set (whatever the verdict) - bodies browsers do not send: a client of an unusual
  kind, or someone probing the scan.
- `skipped:busy` - the Traefiks' memory or clamd slots are taken: many large uploads at once, or
  slow senders holding memory ("Memory" in "Upload scan" under "Design").
- `skipped:too-many` - one address over its limits ("Per address" in "Upload scan" under "Design");
  one network sending a lot.
- `error`, `incomplete`, `skipped:time`, `limits-exceeded` of `MaxScanTime` - clamd is down or
  slow (`ClamavDown`, its memory and CPU in Grafana).
- `skipped:too-large` (413), `limits-exceeded` of another limit (422) - files beyond what is
  scanned: over 100 MiB, or beyond ClamAV's own limits. They fail on every retry; a site that
  needs such files gets its host or path on `exclude`, or the limit raised.

When it is the scan itself and cannot be fixed quickly, switch back to report mode (above).
