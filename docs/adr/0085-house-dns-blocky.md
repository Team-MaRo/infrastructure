---
status: proposed
date: 2026-11-20
decision-makers: [D3strukt0r]
---

# House DNS on the home cluster: Blocky with a fallback DNS from the router

## Context and Problem Statement

The small PC in the home lab runs the house network's services and is the house network node of
the home cluster ([0082](0082-home-lab-cluster.md)). One of those services is DNS with ad
blocking, which every device in the house uses. How Home Assistant and its services run there is
decided in [0086](0086-home-assistant-containers.md).

How does the house's DNS run, and what keeps the house online when it fails?

The plan of 2026-11-20 had Pi-hole for DNS, replaced by Blocky on 2026-11-30.

## Decision Drivers

- The house keeps internet when DNS or the cluster is sick.
- One way of deploying: GitOps like every other home service.
- DNS configured with Kubernetes YAML, not through a UI (the admin, 2026-11-30).

## Considered Options

- Blocky in the cluster, the router handing out a fallback DNS server
- Pi-hole instead of Blocky
- AdGuard Home or Technitium instead of Blocky (researched 2026-11-30 for this record)
- DNS outside the cluster (on the router or its own VM; researched 2026-11-30 for this record)

## Decision Outcome

Chosen option: "Blocky in the cluster, a fallback DNS from the router", because Blocky is
configured with Kubernetes YAML - a ConfigMap - instead of a UI (the admin, 2026-11-30).

- Blocky runs in the cluster, its configuration a ConfigMap in git. The router hands out a
  second, fallback DNS server, so the house still resolves names when Blocky or the cluster is
  down.
- Blocky also answers for the home names ([0087](0087-https-at-home.md)): its `customDNS`
  mapping holds local records, subdomains included, and `conditional` forwards a domain to
  another resolver (its configuration reference, read 2026-11-30).

### Consequences

- Good, because DNS is deployed and updated like the rest of the home cluster: a change to
  blocking or local records is a commit.
- Good, because a broken cluster costs ad blocking, not the internet.
- Bad, because clients do not strictly prefer the first DNS server: some queries go to the
  fallback even while Blocky runs, are not filtered, and do not resolve the home names
  (researched 2026-11-30 for this record).
- Bad, because Blocky has no UI for looking at queries; its logs and metrics have to do
  (researched 2026-11-30 for this record).
- Bad, because the house's DNS depends on a cluster on three machines, not one box.

## Pros and Cons of the Options

### Blocky

- Good, because configured entirely from a YAML file, which in the cluster is a ConfigMap (the
  admin, 2026-11-30).
- Good, because small and stateless, with local records and conditional forwarding (researched
  2026-11-30 for this record).

### Pi-hole

- Good, because widely used, with a web UI, DHCP and local records.
- Bad, because it is configured through its UI rather than Kubernetes YAML (the admin,
  2026-11-30).

### AdGuard Home (researched 2026-11-30 for this record)

- Good, because one binary with DNS-over-HTTPS/TLS built in, GPL-3.0, active.
- Bad, because, like Pi-hole, built around its web UI.

### Technitium DNS Server (researched 2026-11-30 for this record)

- Good, because a full authoritative and recursive server (also a candidate for own DNS,
  [0033](0033-own-dns-eventually.md)).
- Bad, because not weighed by the admin.

### DNS outside the cluster (researched 2026-11-30 for this record)

- Good, because DNS does not depend on the cluster.
- Bad, because a second way of deploying; the fallback DNS covers the same failure.

## More Information

- Blocky: https://0xerr0r.github.io/blocky/ - configuration reference (`customDNS`,
  `conditional`): https://0xerr0r.github.io/blocky/latest/configuration/
- Pi-hole: https://pi-hole.net/, https://docs.pi-hole.net/
- AdGuard Home: https://github.com/AdguardTeam/AdGuardHome
- Technitium DNS Server: https://technitium.com/dns/
