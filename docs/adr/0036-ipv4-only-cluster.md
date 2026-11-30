---
status: accepted
date: 2026-09-26
decision-makers: [D3strukt0r]
---

# IPv6 on a k3s cluster in a Hetzner private network: single-stack IPv4, IPv6 accepted at Traefik

## Context and Problem Statement

Every Hetzner server has a public IPv4 and IPv6 address, and visitors (through Cloudflare, or
directly for DNS-only names) arrive over both. The cluster was installed on 2026-09-22 as k3s's
default, single-stack IPv4: pods in `10.42.0.0/16`, services in `10.43.0.0/16`. When the cluster
was first pointed at by DNS (2026-09-26), the question was whether to make it dual-stack.

How does IPv6 reach the cluster, and do pods get IPv6 addresses?

## Decision Drivers

- IPv6 visitors must reach every site.
- Pod traffic between nodes stays on the private network, encrypted
  ([0035](0035-wireguard-pod-network.md)).
- No rebuild of a running cluster for it.

## Considered Options

- Stay single-stack IPv4; accept IPv6 at Traefik on the host network
- Dual-stack pods and services
- A forward proxy on the host network for pods that need IPv6 destinations

## Decision Outcome

Chosen option: "stay single-stack IPv4; accept IPv6 at Traefik on the host network", because:

- dual-stack can only be chosen when a cluster is created (k3s's documentation), so it would mean
  a rebuild;
- on Hetzner it would also move pod traffic onto the public interface: private networks are
  IPv4-only, and Flannel uses one interface for both families
  ([`tofu/cloudflare/README.md`, "Web names point at the
  cluster"](../../tofu/cloudflare/README.md#web-names-point-at-the-cluster)).

Traefik listens on the nodes' host network, IPv4 and IPv6, and talks to the pods over the IPv4 pod
network ([0042](0042-ingress-on-host-network.md),
[`kubernetes/components/traefik/README.md`, "Why
the host network"](../../kubernetes/components/traefik/README.md#why-the-host-network)).
`prod.d3strukt0r.dev` has an A and an AAAA record per ingress node.

### Consequences

- Good, because every site answers over IPv6, with no change to the cluster's network.
- Good, because all pod traffic stays on the private network and inside the WireGuard tunnels.
- Bad, because pods cannot reach IPv6-only destinations. If that is ever needed, a forward proxy on
  the host network is the targeted fix, dual-stack (a rebuild) the complete one.
- Bad, because the decision cannot be reversed in place: changing it means a new cluster.

## Pros and Cons of the Options

### Dual-stack pods and services

- Good, because pods could reach IPv6-only destinations, and Services could take IPv6 directly.
- Bad, because only at cluster creation - a rebuild.
- Bad, because pod traffic would move to the public interface, since Hetzner's private networks
  are IPv4-only.

### A forward proxy on the host network

- Good, because it reaches IPv6-only destinations without touching the cluster's network.
- Bad, because nothing needed it on 2026-11-30; kept as the fix for when something does.

## More Information

- Hetzner Cloud Networks FAQ ("Networks only support IPv4"):
  https://docs.hetzner.com/cloud/networks/faq
- k3s dual-stack (only at creation): https://docs.k3s.io/networking/basic-network-options
- Hetzner's new network stack (hcnet, beta, opt-in) does not list private IPv6 either; a private
  IPv6 network from Hetzner would be the trigger to look at this again:
  https://docs.hetzner.com/cloud/technical-details/hcnet/
