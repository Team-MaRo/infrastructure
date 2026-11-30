---
status: proposed
date: 2026-10-02
decision-makers: [D3strukt0r]
---

# Trusted HTTPS for home services: a public wildcard name with split-horizon DNS instead of an own CA

## Context and Problem Statement

The home lab's services ([0082](0082-home-lab-cluster.md)) need HTTPS that every device in the
house trusts without warnings, including phones and their apps. Most of them are never reachable
from the internet; some may become reachable through a port forward.

Which names and certificates do home services use?

## Decision Drivers

- Every device trusts the certificates as they are, with nothing installed.
- Home services do not appear in public DNS.
- The same names work at home, and from outside over a VPN.

## Considered Options

- `*.home.d3strukt0r.dev`: a Let's Encrypt wildcard over DNS-01, no public records, the names
  answered with private addresses only by the home DNS (split horizon)
- Own CA for `.local` names or IP addresses
- Public DNS records pointing at private addresses
- Tailscale's MagicDNS names and certificates (researched 2026-11-30 for this record)

## Decision Outcome

Chosen option: "`*.home.d3strukt0r.dev` with split-horizon DNS", worked out on 2026-10-02,
because an own CA would have to be installed on every device, and Android apps ignore
user-installed CAs.

- A Let's Encrypt **wildcard** for `*.home.d3strukt0r.dev`, issued over DNS-01 like `prod`'s
  certificates ([0043](0043-certificates-dns-01.md)); the CAA records already allow
  `issuewild` from Let's Encrypt. Certificate Transparency logs then show only the wildcard, not
  each service's name.
- **No public records** for the home names. Blocky answers them with the home addresses through
  its `customDNS` mapping, which covers subdomains too
  ([0085](0085-house-dns-blocky.md)).
- From outside: a VPN (WireGuard or Tailscale) with Blocky as its DNS.
- `.local` stays for mDNS discovery only.
- A service published through a port forward on a public name: split DNS answers that
  name with the internal address at home, preferred over a hairpin NAT rule on the router
  (2026-10-27).

### Consequences

- Good, because every device and app trusts the certificates.
- Good, because no home name or address is published.
- Bad, because a client that bypasses Blocky - a browser with its own DNS-over-HTTPS, Android's
  Private DNS with a hostname, the fallback DNS ([0085](0085-house-dns-blocky.md)) -
  does not resolve the home names.
- Bad, because issuing needs a Cloudflare token at home that can edit the zone, as on `prod`,
  until acme-dns ([0043](0043-certificates-dns-01.md), next stage).
- Bad, because the home names depend on a public domain staying registered
  ([0044](0044-domains-registrar-and-dns.md)).

## Pros and Cons of the Options

### Own CA

- Good, because no public domain or DNS provider involved; step-ca could automate it over ACME
  (researched 2026-11-30 for this record).
- Bad, because the CA must be installed on every device, and since Android 7 apps trust
  user-installed CAs only if they opt in - most do not.

### Public records with private addresses

- Good, because no local DNS needed.
- Bad, because it publishes the home's internal layout, and many resolvers and routers drop
  public answers that contain private addresses (DNS rebinding protection).

### Tailscale MagicDNS and HTTPS (researched 2026-11-30 for this record)

- Good, because names and Let's Encrypt certificates per machine come built in.
- Bad, because the names live under a Tailscale-owned domain, the coordination server is
  Tailscale's (Headscale is the self-hosted alternative), and the names are per machine, not
  per service.

## More Information

- Let's Encrypt wildcards and challenge types: https://letsencrypt.org/docs/challenge-types/
- Android network security configuration (user CAs):
  https://developer.android.com/privacy-and-security/security-config
- Certificate Transparency: https://certificate.transparency.dev/
- Split-horizon DNS: https://en.wikipedia.org/wiki/Split-horizon_DNS - in Blocky, `customDNS`:
  https://0xerr0r.github.io/blocky/latest/configuration/
- Tailscale HTTPS certificates: https://tailscale.com/kb/1153/enabling-https - Headscale:
  https://headscale.net/
- step-ca: https://smallstep.com/docs/step-ca/
- The CAA records: [`tofu/cloudflare/README.md`](../../tofu/cloudflare/README.md)
