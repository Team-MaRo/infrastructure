---
status: accepted
date: 2026-11-20
decision-makers: [D3strukt0r]
---

# Authoritative DNS: Cloudflare while its proxy is used, own DNS once it goes

## Context and Problem Statement

All zones are on Cloudflare's free plan, managed in OpenTofu
([`tofu/cloudflare/README.md`](../../tofu/cloudflare/README.md)). Cloudflare is the authoritative
DNS and proxies the web names: it hides the nodes' addresses, absorbs HTTP floods and caps
uploads, and the cluster admits only Cloudflare on proxied names
([0015](0015-cloudflare-only-and-upload-scan.md)). AGENTS.md allows no deeper coupling to
Cloudflare than DNS, since DNS may move in-house one day
([0007](0007-self-sufficient-open-source.md)).

On the free plan the proxy requires Cloudflare as authoritative DNS: a partial (CNAME) setup is
for Business and Enterprise, and zone transfers in either direction are Enterprise only. So the
proxy and the DNS go together.

Should DNS move to a server of our own, and when?

## Decision Drivers

- Self-sufficiency ([0007](0007-self-sufficient-open-source.md)): manage DNS ourselves
  eventually (admin).
- What works stays: the proxy and DNS work as they are (admin, 2026-11-20).
- Several apexes are CNAMEs to `prod.d3strukt0r.dev`, flattened by Cloudflare, so the nodes'
  addresses live in one place: our own DNS must support apex flattening (admin).
- Leaving the proxy means replacing what it does at layer 7; a distributed HTTP flood had no
  self-hosted answer on 2026-11-20.

## Considered Options

- Keep Cloudflare's proxy and DNS until a trigger, own DNS then
- Own authoritative DNS right away (PowerDNS or Technitium as hidden primary, public secondaries),
  without Cloudflare's proxy
- Own DNS with Cloudflare as secondary, keeping the proxy

## Decision Outcome

Chosen option: "keep Cloudflare's proxy and DNS until a trigger; own DNS then", because it works
as it is (2026-11-20), and own DNS only matters the day the proxy goes. When it does, the server
must support apex flattening.

The trigger is a change to Cloudflare's free plan, or a self-hostable answer to distributed HTTP
floods. Nothing is built before it; the server is PowerDNS (chosen over Technitium on
2026-12-03).

### Consequences

- Good, because nothing changes while the proxy protects the sites.
- Good, because the zones stay in git as OpenTofu, so moving them later is a provider change, not
  a reconstruction.
- Bad, because DNS stays with a hosted company until the proxy goes.
- Bad, because the proxy keeps tying the HTTP path to Cloudflare; everything built meanwhile must
  use Cloudflare only as DNS and proxy, nothing deeper.

## Pros and Cons of the Options

### Keep Cloudflare until a trigger

- Good, because origin hidden, HTTP floods absorbed, CNAME flattening, free.
- Bad, because a hosted dependency, and on the free plan no zone transfer to keep a copy outside
  (the copy is the OpenTofu code).

### Own authoritative DNS right away

- Good, because self-hosted (details researched 2026-11-13). PowerDNS (GPL-2.0, PostgreSQL
  backend, HTTP API, `ALIAS` for flattening, OpenTofu provider) or Technitium (GPL-3.0, built-in web UI, `ANAME`, stores on a
  volume); public secondaries through zone transfers; a home server only as hidden secondary.
- Bad, because it ends the proxy, and with it the origin hiding and flood absorption. Hetzner's
  DDoS filtering covers layers 3 and 4, is not in the Cloud contract, and its page names nothing at
  layer 7, only attacks at layers 3 and 4 (read 2026-11-16).

### Own DNS with Cloudflare as secondary

- Bad, because Cloudflare as secondary with proxying is Enterprise only - not possible on the free
  plan.

## More Information

- **Next stage (decided, not built):** our own authoritative DNS, with apex flattening, once the
  proxy goes. Before that, separate decisions reduce the coupling: acme-dns for certificates
  ([0043](0043-certificates-dns-01.md)) and a WAF ([0046](0046-coraza-waf.md)).
- Anubis, a self-hostable proof-of-work gate for whole sites, is noted as a possible answer to
  scraping floods (2026-11-20, not decided). Decided 2026-12-09 (admin): only for a site under a
  scraping flood or a site without Cloudflare's proxy, never in advance.
- CrowdSec, which bans addresses for their behaviour across many requests (probing, login
  attempts, crawling) where the rate limit and a WAF judge one request or one second: decided
  2026-12-09 (admin) to use it, built together with leaving Cloudflare's proxy, not before.
- Cloudflare partial setup: <https://developers.cloudflare.com/dns/zone-setups/partial-setup/>
- Cloudflare zone transfers: <https://developers.cloudflare.com/dns/zone-setups/zone-transfers/>
- Cloudflare CNAME flattening: <https://developers.cloudflare.com/dns/cname-flattening/>
- PowerDNS `ALIAS`: <https://doc.powerdns.com/authoritative/guides/alias.html>
- Technitium DNS Server: <https://technitium.com/dns/>
- Anubis: <https://github.com/TecharoHQ/anubis>
- CrowdSec: <https://docs.crowdsec.net/>
- Hetzner DDoS protection: <https://www.hetzner.com/unternehmen/ddos-schutz/>
