---
status: accepted
date: 2026-12-08
decision-makers: [D3strukt0r]
---

# The visitor's address for apps behind Cloudflare: our own Traefik plugin in the `cloudflare-only` chain

## Context and Problem Statement

Every request to a proxied name reaches Traefik from a Cloudflare server, which names the visitor
in `CF-Connecting-IP`. Traefik trusts no sender's forwarded headers
(`forwardedHeaders.trustedIPs` is empty), so it writes the connecting address into
`X-Forwarded-For` and `X-Real-Ip`: Cloudflare's edge. The WordPress sites and Matomo take the
visitor from `CF-Connecting-IP` in their own nginx, but every app without that nginx - Zitadel,
Grafana, pgAdmin, the wedding API, oauth2-proxy - recorded Cloudflare's edge as the client on
2026-12-08: in its sessions, logs and login protection. Teaching each of them to read
`CF-Connecting-IP` is not possible for apps that are not ours, and each would have to trust the
header only from Traefik.

How do the apps behind Cloudflare get the visitor's address in the standard headers, without
trusting what a client can send?

## Decision Drivers

- The apps are not all ours: the address has to arrive where every framework looks for it
  (`X-Forwarded-For`, `X-Real-Ip`), as one value.
- Nothing a client sends may name the visitor; only Cloudflare, proven by the allowlist.
- No other `X-Forwarded-*` header from outside may be trusted (`X-Forwarded-Host` in particular).
- No download at Traefik's start: plugins run only in local mode
  ([`kubernetes/components/traefik/README.md`, "How it is set
  up"](../../kubernetes/components/traefik/README.md#how-it-is-set-up)).
- As little code of our own as gives a correct result.

## Considered Options

- Trusting Cloudflare's ranges in `forwardedHeaders.trustedIPs`
- Setting `X-Forwarded-For` from `CF-Connecting-IP` in a headers middleware
- A plugin from Traefik's catalogue (researched 2026-12-08)
- Our own plugin in the `cloudflare-only` chain

## Decision Outcome

Chosen option: "our own plugin in the `cloudflare-only` chain", because it is the only option that
gives the apps one value, the visitor's, without trusting any other forwarded header - with a small
amount of code of our own. Planned and approved by the admin on 2026-12-08 ("plan the plugin").

The plugin `cloudflare-client-ip` runs right after `cloudflare-allowlist`. When `CF-Connecting-IP`
is one plain address, it makes that the request's client address and deletes `X-Forwarded-For`,
so Traefik's proxy writes the visitor alone; anything else leaves the request as it was. How it
works and how it is loaded: [`kubernetes/components/traefik/README.md`, "Cloudflare client
IP"](../../kubernetes/components/traefik/README.md#cloudflare-client-ip); its place in the chain:
[`kubernetes/charts/cloudflare-only/README.md`](../../kubernetes/charts/cloudflare-only/README.md).

### Consequences

- Good, because every app behind a proxied name sees its visitor through the headers its
  framework already reads, trusted from the pod network as before; so does a forwardAuth such as
  the Zitadel gate.
- Good, because `forwardedHeaders.trustedIPs` stays empty: no `X-Forwarded-Host` or other header
  from outside reaches an app.
- Bad, because it is one more plugin to maintain and to test under each Traefik's Yaegi.
- Bad, because the access log's `ClientHost` and the traces' `client.address` stay Cloudflare's:
  Traefik takes them before any route's middleware runs. The access log keeps `CF-Connecting-IP`
  beside it.

### Confirmation

- The plugin's tests run in the pre-commit hook and in GitHub Actions on every push touching it,
  compiled and under Yaegi, and check that its source hash, its ConfigMap's files and its
  Middleware match the code
  ([`kubernetes/components/traefik/README.md`, "Testing the
  plugins"](../../kubernetes/components/traefik/README.md#testing-the-plugins)).

## Pros and Cons of the Options

### Trusting Cloudflare's ranges in `forwardedHeaders.trustedIPs`

- Good, because no code: Traefik keeps the `X-Forwarded-For` Cloudflare sends.
- Bad, because Traefik then keeps every `X-Forwarded-*` a request arrives with, and Cloudflare
  passes on what a client sent - `X-Forwarded-Host` among them.

### Setting `X-Forwarded-For` from `CF-Connecting-IP` in a headers middleware

- Good, because Traefik's own configuration only.
- Bad, because Traefik's proxy appends the connection's address afterwards, so the app gets
  `visitor, edge`, and Symfony and pgAdmin take the last value: the edge (tested with Traefik
  3.7.19 in Docker, 2026-12-08).

### A plugin from Traefik's catalogue (researched 2026-12-08)

- Good, because someone else maintains it.
- Bad, because none found gives a single value: they set `X-Forwarded-For` the same way and get
  `visitor, edge`, or fetch Cloudflare's ranges at start.
- Bad, because a catalogue plugin is downloaded at Traefik's start, and a failed download breaks
  every route that uses it.

### Our own plugin in the `cloudflare-only` chain

- Good, because it changes the client address itself, so Traefik writes one value, and it trusts
  `CF-Connecting-IP` only behind the allowlist.
- Bad, because the code is ours.

## More Information

- Follow-ups once it has run for a day, each a change of its own: the wedding API's
  `TRUSTED_PROXIES`, pgAdmin's `ENHANCED_COOKIE_PROTECTION`, Grafana's login protection by
  address.
