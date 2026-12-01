# Domain redirects

## Purpose

Whole domains that send their visitors to another one (`kubernetes/clusters/prod/domain-redirects.yaml`,
plain manifests in this directory, namespace `domain-redirects`). Traefik answers the redirect
itself, so there are no pods.

**A redirect lives with the app it leads to** (user rule, 2026-11-24;
[ADR 0045](../../../docs/adr/0045-redirects-live-with-their-app.md)): a name that leads to an app
on the cluster is redirected in that app's own component, as a Middleware and an Ingress
(`components/weleda-webcenter-text-export/redirect.yaml`). Only redirects to targets **outside**
the cluster live here. When a target here moves onto the cluster, its redirects move into its
component. Redirects are temporary (302): browsers keep a permanent one forever.

| From | To |
|---|---|
| `d3st.dev`, `d3st.org`, `d3strukt0r.me` | `https://d3strukt0r.dev`, path and query kept |
| `wundexpertinplus.ch`, `wundexpertin-bl.ch` and their `www.` | `https://www.wundexpertinplus.com`, path and query kept (the old site's former names, since 2026-11-23) |

The `d3st...` domains only at their apexes: their wildcards (`*.d3st.dev`, ...) reach the cluster too and still get Traefik's
404 ([`tofu/cloudflare/README.md`, "Names and what serves
them"](../../../tofu/cloudflare/README.md#names-and-what-serves-them)).

## Design

- **Temporary (302)**, not permanent: browsers keep a 301 forever, and `d3st.dev` may serve
  something of its own later (`middleware-redirect.yaml`).
- **A route per entry point** (`ingress-route.yaml`): an IngressRoute's `tls` covers all its entry
  points, so plain HTTP needs its own. Both are needed while a zone's SSL mode is `flexible`, where
  Cloudflare sends even HTTPS visitors to the origin over HTTP.
- **A certificate of its own** (`certificate.yaml`, cert-manager, DNS-01 with the personal
  account's token): before, these names got Traefik's self-signed default certificate, which kept
  Cloudflare's automatic SSL/TLS from moving their zones off `flexible`. With a valid certificate
  its next scan (about monthly) should pick `full` or `strict`; `tofu output ssl_modes` in
  `tofu/cloudflare` shows the current mode.
- **The route's service is `noop@internal`**, Traefik's own empty service: the redirect answers
  before it is reached.
- **`cloudflare-only` first**, like every proxied route (charts/cloudflare-only).

## Decisions

- [0015](../../../docs/adr/0015-cloudflare-only-and-upload-scan.md) Protecting proxied sites that
  are not all ours: one fail-closed Traefik chain (Cloudflare only, rate limit, upload scan)
- [0043](../../../docs/adr/0043-certificates-dns-01.md) TLS certificates including internal names
  and wildcards: Let's Encrypt over DNS-01, CAA limited to it
- [0045](../../../docs/adr/0045-redirects-live-with-their-app.md) Where redirects live: with the
  app they lead to, always temporary

## Runbooks

### Adding a domain

Point its apex at the cluster (`tofu/cloudflare`, a proxied CNAME to `prod.d3strukt0r.dev`), add
the name to `dnsNames` in `certificate.yaml` and to the `match` of both routes - or, for another
target, a middleware and routes of its own.

### Checking it

```shell
kubectl --context d3strukt0r-prod-admin -n domain-redirects get certificate,ingressroute,middleware
curl -sI https://d3st.dev/some/path?x=1    # 302, location: https://d3strukt0r.dev/some/path?x=1
curl -sI http://d3strukt0r.me/             # 302 to https://d3strukt0r.dev/
```
