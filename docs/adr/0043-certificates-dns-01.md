---
status: accepted
date: 2026-09-26
decision-makers: [D3strukt0r]
---

# TLS certificates including internal names and wildcards: Let's Encrypt over DNS-01, CAA limited to it

## Context and Problem Statement

Every name served by the cluster needs a TLS certificate at Traefik: proxied names for the
connection from Cloudflare (whose edge has its own certificates), DNS-only names such as the
registry for clients directly. Some names never reach the cluster from outside, and wildcards are
wanted (also for the home lab once built, [0087](0087-https-at-home.md)).

How does the cluster get its certificates, and which certificate authorities may issue for the
domains?

cert-manager and the CAA records came on 2026-09-26.

## Decision Drivers

- No records to prepare per name; nothing by hand at renewal.
- Works for names Let's Encrypt cannot reach and for wildcards.
- Only the CAs actually in use may issue.

## Considered Options

- cert-manager with Let's Encrypt over DNS-01, through the Cloudflare API
- HTTP-01 challenges through Traefik
- DNS-01 through acme-dns (decided 2026-11-19 as the next stage, below)

## Decision Outcome

Chosen option: "cert-manager with Let's Encrypt over DNS-01, through the Cloudflare API", because
no records need preparing, Let's Encrypt never has to reach the cluster, and it works for
cluster-internal names and wildcards
([`kubernetes/components/cert-manager/README.md`,
"How it issues"](../../kubernetes/components/cert-manager/README.md#how-it-issues)). HTTP-01 was
rejected.

- **Two tokens, one per Cloudflare account** ([0044](0044-domains-registrar-and-dns.md)), each
  limited to DNS edit and zone read on its own account, without expiry (an expiring token would
  silently stop renewals) and without an IP filter (nodes may change).
- **CAA allows only Let's Encrypt** on every zone, `issue` and `issuewild`, since every
  certificate for these names comes from it. Cloudflare adds CAA records for its own edge CAs by
  itself once a zone has any
  ([`tofu/cloudflare/README.md`, "CAA: only Let's
  Encrypt"](../../tofu/cloudflare/README.md#caa-only-lets-encrypt)).
- Let's Encrypt's `classic` profile, so shorter lifetimes arrive by themselves (renewal timing:
  [`kubernetes/components/cert-manager/README.md`](../../kubernetes/components/cert-manager/README.md)).

### Consequences

- Good, because a new name is one annotation on its Ingress; renewals need nothing.
- Good, because a certificate can be issued before a name points at the cluster.
- Bad, because the cluster holds Cloudflare tokens that can edit every record of their account's
  zones - a stolen token can redirect any name. This is what the next stage removes.
- Bad, because issuing depends on Cloudflare's API as well as Let's Encrypt.
- Bad, because a new certificate source with another CA needs that CA in the CAA records first.

## Pros and Cons of the Options

### HTTP-01 through Traefik

- Good, because no DNS credentials at all.
- Bad, because Let's Encrypt must reach the name: no wildcards, no cluster-internal names, and no
  certificate before the name points at the cluster.

### DNS-01 through acme-dns

- Good, because the Cloudflare tokens leave the cluster: each domain gets one fixed
  `_acme-challenge` CNAME into acme-dns, which answers only those lookups. It works with any DNS
  host, so a later move off Cloudflare ([0033](0033-own-dns-eventually.md)) does not touch
  certificates, and a customer can delegate their own domain with one CNAME.
- Bad, because acme-dns needs public port 53 (UDP and TCP) on the ingress nodes, an NS delegation
  for its zone, and one acme-dns account per domain.
- Researched 2026-11-30 for this record: acme-dns v2.0.2 (2026-02) is the current release;
  cert-manager's built-in `acmeDNS` solver needs the accounts registered beforehand, and one set of
  credentials solves at most two names reliably at once - separate credentials per domain, or at
  most two concurrent challenges.

## More Information

**Next stage (decided 2026-11-19, not built): acme-dns.** cert-manager's DNS-01 solver moves to
acme-dns, so the Cloudflare API tokens leave the cluster. cert-manager renews long before a
certificate expires, so a short outage of acme-dns does not matter. A customer's
`_acme-challenge` CNAME delegates trust: we can then issue for their domain at any time, which belongs in the agreement.

- cert-manager ACME DNS-01: https://cert-manager.io/docs/configuration/acme/dns01/
- cert-manager acme-dns solver: https://cert-manager.io/docs/configuration/acme/dns01/acme-dns/
- acme-dns: https://github.com/acme-dns/acme-dns
- Let's Encrypt challenge types: https://letsencrypt.org/docs/challenge-types/
- CAA: https://letsencrypt.org/docs/caa/
