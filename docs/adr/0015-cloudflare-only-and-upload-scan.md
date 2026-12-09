---
status: accepted
date: 2026-10-27
decision-makers: [D3strukt0r]
---

# Protecting proxied sites that are not all ours: one fail-closed Traefik chain (Cloudflare only, rate limit, upload scan)

## Context and Problem Statement

The public sites sit behind Cloudflare's proxy, but the nodes' addresses are public too: names
that are DNS-only (the registry, and Git over SSH once Forgejo runs) point straight at them, on
their default ports: the registry shares 443 with the proxied sites, Git over SSH will use 22.
Anyone could reach a proxied site around Cloudflare and set the headers the cluster trusts from
it (`CF-Connecting-IP`). Visitors also upload files - to WordPress, to forms, to our own apps
to come - and an uploaded file can be malware.

The apps are not all ours (WordPress, Matomo, upstream Symfony apps), so neither check can be
left to each app.

How do we make sure only Cloudflare reaches a proxied site, that one visitor cannot flood it, and
that no app ever receives an uploaded file that was not scanned?

## Decision Drivers

- Visitors are untrustworthy; every uploaded file is scanned.
- The apps are not always ours, so the protection sits in front of them, not in them.
- Cluster-wide, without each app setting anything up.
- An unscanned file could be malware, so when the scan cannot decide, the upload is refused.

## Considered Options

- One Traefik middleware chain in front of every proxied route: Cloudflare's IP ranges only, a
  rate limit per visitor, the upload scan (our own Traefik plugin handing each body to clamd);
  refuse when not clean
- Filtering at the Hetzner firewall
- Scanning in each app (a PHP-level or WordPress-plugin scan)
- The same scan, but fail open (pass the upload when clamd cannot answer)
- Cloudflare's own upload scanning (researched 2026-11-30 for this record)
- A WAF or ICAP proxy with ClamAV (researched 2026-11-30 for this record)

## Decision Outcome

Chosen option: "one middleware chain, `cloudflare-only`, in front of every proxied route,
failing closed", in steps: the chain with the Cloudflare allowlist (2026-10-27); the rate limit,
per visitor on the entry point since 2026-10-07, moved into the chain (2026-10-28); the upload
scan in it (2026-11-08); refusing what clamd does not call clean (2026-11-10).

- **How a route uses the chain**, the DNS-only label, each namespace's copy and raising one app's
  limit are in
  [`kubernetes/charts/cloudflare-only/README.md`](../../kubernetes/charts/cloudflare-only/README.md#how-it-is-used).
- **The rate limit counts per visitor and per route** (`CF-Connecting-IP`), not on Traefik's entry
  point: DNS-only routes share that port without the header, so there all their clients would
  count as one visitor. The entry-point limit had come after a scanner's burst OOM-killed a
  Traefik ([Traefik README](../../kubernetes/components/traefik/README.md#how-it-is-set-up)).
- **The scan comes last** in the chain, so a client that is not Cloudflare or is over its rate
  costs no buffering, and refuses what clamd flags or cannot answer; how it reads bodies and what
  it calls ambiguous is "Upload scan" in
  [`kubernetes/components/traefik/README.md`](../../kubernetes/components/traefik/README.md#upload-scan).

### Consequences

- Good, because every app on the cluster is covered without doing anything, including apps we
  did not write.
- Good, because refusing ambiguous bodies closes parser differences for every language at once.
- Bad, because while clamd is down, every scanned upload on every site is refused (503) - also a
  login form the scan reads. Report mode is the documented way back.
- Bad, because it proves "from Cloudflare", not "from our Cloudflare account" - until the next
  stage under "More Information".
- Bad, because the plugin is ours to maintain, and Traefik runs it in its Go interpreter (Yaegi),
  so it is tested per Traefik version.

### Confirmation

- Kyverno refuses a route without `cloudflare-only` unless it carries the DNS-only label
  ([`kubernetes/components/kyverno/README.md`,
  "Routes only through
  Cloudflare"](../../kubernetes/components/kyverno/README.md#routes-only-through-cloudflare)).
- The plugin's tests run in the pre-commit hook and in GitHub Actions on every push touching it;
  `compare/run.sh` checks it byte-exact against PHP.
- `UploadScanInfected` and `UploadScanRefusing` alert on what it finds and refuses.

## Pros and Cons of the Options

### One middleware chain in Traefik, failing closed

- Good, because one place, one setting for all; switching to report mode is one line.
- Bad, because Traefik buffers bodies, which its memory limit has to allow for.

### Filtering at the Hetzner firewall

- Good, because packets from outside Cloudflare would never reach a node.
- Bad, because it cannot tell proxied from DNS-only names: it sees ports, not hostnames, and the
  registry shares 443 with the proxied sites.

### Scanning in each app

- Good, because the app knows what is a file.
- Bad, because each app needs it set up, and apps we did not write may not offer it.
- Bad, because the bytes an app stores are only what its own parser makes of the body; the
  comparison with PHP in the Traefik README shows how many ways parsers differ.

### Fail open

- Good, because uploads keep working while clamd restarts.
- Bad, because an unscanned file could be malware - exactly what the scan is there to stop.

### Cloudflare's malicious uploads detection (researched 2026-11-30 for this record)

- Good, because nothing to run.
- Bad, because only on Cloudflare's Enterprise plan with a paid add-on, and it would bind the
  cluster to Cloudflare beyond DNS ([0007](0007-self-sufficient-open-source.md)).

### A WAF or ICAP proxy with ClamAV (researched 2026-11-30 for this record)

- Good, because established patterns (an ICAP server such as c-icap with a squid or nginx in
  front, or a WAF with a ClamAV hook).
- Bad, because another proxy in every request's path, with its own parser - the same
  parser-difference problem.

## More Information

- **Next stage (decided 2026-12-09, not built): proving "from our account"** with zone-level
  authenticated origin pulls and a CA of our own. Cloudflare presents a client certificate that
  our CA signed, uploaded to each proxied zone; Traefik requires it on every proxied route
  through a TLS option in the `cloudflare-only` chart, and the IP allowlist stays as a second
  layer. Cloudflare's global certificate was not chosen: every Cloudflare customer's requests
  carry it, so it proves nothing more than the allowlist (researched 2026-12-09).
  - The certificate and its key are uploaded once by hand, with a runbook; OpenTofu manages only
    the zone setting (`cloudflare_authenticated_origin_pulls_settings`). The provider's
    certificate resource needs the private key with no write-only variant, so the key would land
    in the state ([0013](0013-secrets-in-openbao.md)) - the admin chose the manual upload over
    that.
  - Order: first no zone left on SSL mode `flexible` (Cloudflare's automatic SSL/TLS scans of
    2026-12-21 to 2027-01-06), then the redirect from HTTP to HTTPS in Traefik
    ([`kubernetes/components/traefik/README.md`,
    "Decisions"](../../kubernetes/components/traefik/README.md#decisions)), then origin pulls.
    Origin pulls do not apply to plain HTTP, so another customer's zone on `flexible` could still
    reach port 80 until port 80 answers proxied names only with the redirect.
  - Rejected (researched 2026-12-09): Cloudflare Tunnel, which proves the account but puts a
    `cloudflared` pod in every request's path and ties the cluster deeper to Cloudflare
    ([0033](0033-own-dns-eventually.md)); a secret header set by a Cloudflare rule, which would
    sit in the OpenTofu state and leak through logs.
- [`kubernetes/charts/cloudflare-only/README.md`](../../kubernetes/charts/cloudflare-only/README.md) -
  the chain, how an app gets its copy, raising an app's rate limit.
- [`kubernetes/components/traefik/README.md`,
  "Upload scan"](../../kubernetes/components/traefik/README.md#upload-scan) - what it scans and
  skips, memory, refusing, the comparison with PHP, report mode.
- [`kubernetes/components/clamav/README.md`](../../kubernetes/components/clamav/README.md) - the
  shared clamd.
- A WAF for other probes: [0046](0046-coraza-waf.md).
- [Traefik plugins](https://doc.traefik.io/traefik/plugins/), [ClamAV](https://docs.clamav.net/)
- [Cloudflare malicious uploads detection](https://developers.cloudflare.com/waf/detections/malicious-uploads/)
- [Cloudflare authenticated origin pulls](https://developers.cloudflare.com/ssl/origin-configuration/authenticated-origin-pull/) -
  what would prove "from our account".
