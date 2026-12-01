---
status: accepted
date: 2026-09-27
decision-makers: [D3strukt0r]
---

# Getting IPv4 and IPv6 traffic to Traefik: host network on ingress nodes, DNS across them

## Context and Problem Statement

Traffic enters the cluster through Traefik ([0034](0034-k3s-bundled-traefik-coredns.md)). k3s's
default puts it behind servicelb, which forwards the nodes' ports 80 and 443 into the pod with
iptables - IPv4 only, since a pod without an IPv6 address has nothing to rewrite IPv6 to
([0036](0036-ipv4-only-cluster.md)). Visitors come over both IPv4 and IPv6, mostly through
Cloudflare's proxy ([0015](0015-cloudflare-only-and-upload-scan.md)).

How does traffic reach Traefik, and how is it spread over the nodes?

## Decision Drivers

- IPv6 visitors must reach the sites, on a single-stack IPv4 cluster.
- More than one node answers, so a reboot or a failed node does not take the sites down.
- The visitor's address must stay visible to the `cloudflare-only` chain and the rate limit.

## Considered Options

- Traefik as a DaemonSet on the ingress nodes' host network, DNS records per node
- Traefik behind k3s's servicelb (the default)
- A Hetzner Load Balancer in front of the nodes

## Decision Outcome

Chosen option: "Traefik on the ingress nodes' host network, DNS records per node", because on the
host network Traefik accepts IPv6 directly and talks to the pods over the IPv4 pod network, while
servicelb could only forward IPv4
([`kubernetes/components/traefik/README.md`, "Why
the host network"](../../kubernetes/components/traefik/README.md#why-the-host-network)).

- **Ingress nodes** are those labelled `node-role.kubernetes.io/ingress=true` - on 2026-11-30
  the three servers; workers get no label, no Traefik and no DNS record. The label, the DNS map in
  `tofu/cloudflare` and a later load balancer's targets must list the same nodes.
- **`prod.d3strukt0r.dev`** has a proxied A and AAAA record per ingress node; Cloudflare spreads
  requests over them. A service gets a CNAME to it ([0044](0044-domains-registrar-and-dns.md)).
- Traefik binds 80 and 443 without root (`net.ipv4.ip_unprivileged_port_start = 80`).

**A Hetzner Load Balancer is not decided**: it is to be decided when the mail plan
([0029](0029-mail-split-by-concern.md)) or the first customer-domain login is built. It would fit
on top without changing Traefik: targets by label over the private network, TCP 80 and 443 passed
through (TLS stays at Traefik), PROXY protocol for the client address, one address in DNS
instead of one per node.

### Consequences

- Good, because IPv6 works without dual-stack.
- Good, because Traefik on the host network sees the connecting address itself - for proxied names
  that is Cloudflare's, so `cloudflare-only` needs no header to check it.
- Bad, because the node addresses are written into `tofu/cloudflare` by hand: adding or replacing
  an ingress node means updating that map.
- Bad, because a node that dies stays in DNS: Cloudflare keeps sending it its share of requests
  until the record changes. Updates replace Traefik one node at a time (`maxUnavailable: 1`), and
  that node's share fails for the seconds in between.
- Bad, because the nodes' ports 80 and 443 are open on their public side.

## Pros and Cons of the Options

### Traefik behind servicelb

- Good, because k3s's default, nothing to configure.
- Bad, because IPv4 only on this cluster.

### A Hetzner Load Balancer

- Good, because one address, health checks, nodes can close 80/443 to the public, TCP services
  (mail) on one entry point.
- Bad, because nothing needed it on 2026-11-19, and it costs money: "i dont want to pay for the load
  balancer yet" (admin, 2026-11-19, [0077](0077-mail-ports-via-traefik.md)).
- Researched 2026-11-30 for this record: the smallest type (LB11) costs EUR 5.39 a month; PROXY
  protocol must be supported by every target or the whole service fails; label-selector targets
  follow servers as they gain or lose the label.

## More Information

**Next stage (not decided):** a Hetzner Load Balancer with targets by label, on the private
network, with PROXY protocol trusted at Traefik - to be decided when the mail plan or the first
customer-domain login is built.

- Hetzner Load Balancers: https://docs.hetzner.com/cloud/load-balancers/overview
- Hetzner Load Balancer FAQ (PROXY protocol): https://docs.hetzner.com/cloud/load-balancers/faq/
- k3s service load balancer (servicelb): https://docs.k3s.io/networking/networking-services
- Traefik entry points, PROXY protocol:
  https://doc.traefik.io/traefik/reference/install-configuration/entrypoints/
