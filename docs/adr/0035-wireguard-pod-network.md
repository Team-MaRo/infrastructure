---
status: accepted
date: 2026-09-26
decision-makers: [D3strukt0r]
---

# Unencrypted private network: pod traffic through Flannel's WireGuard backend

## Context and Problem Statement

Pods on different nodes talk over the Hetzner private network. Hetzner's documentation says that
traffic inside a Cloud Network is private and isolated, but not encrypted. k3s's pod network,
Flannel, uses the `vxlan` backend by default, which does not encrypt either. The control plane
(API server, kubelet, etcd) already uses TLS; pod traffic - External Secrets reading from
OpenBao, apps talking to the shared databases - did not.

How is traffic between pods on different nodes protected?

## Decision Drivers

- Secrets and database traffic cross the private network between nodes.
- Encrypting once for all pods rather than per service.
- Nothing to manage afterwards ([0008](0008-as-little-manual-care-as-possible.md)).

## Considered Options

- Flannel's `wireguard-native` backend
- `vxlan` (the default) and TLS per service
- Another CNI with encryption, such as Cilium with WireGuard or IPsec - not weighed by the admin;
  researched 2026-11-30 for this record

## Decision Outcome

Chosen option: "Flannel's `wireguard-native` backend", because it encrypts all pod-to-pod traffic
that leaves a node, without TLS per service. Every pair of nodes is joined by a WireGuard tunnel
over the private interface; each node makes its own key pair and Flannel publishes the public keys
as node annotations, so there is nothing to manage
([`ansible/roles/k3s/README.md`, "Pod traffic between nodes
is encrypted"](../../ansible/roles/k3s/README.md#pod-traffic-between-nodes-is-encrypted)).

The switch from `vxlan` was made on 2026-09-26 with a rolling `prod.yml` run and a rolling reboot.

### Consequences

- Good, because every cross-node pod connection is encrypted, whatever the app does.
- Good, because the Hetzner firewall needs nothing: the tunnels run on the private network.
- Bad, because Flannel options must be identical on all servers; while nodes disagree, cross-node
  pod traffic breaks, so the backend is never changed casually.
- Bad, because a little CPU per packet and a smaller MTU than `vxlan` alone.
- The databases still use TLS ([0050](0050-database-tls-trust-manager.md)): WireGuard protects the
  path between nodes, not a connection inside one node or a misdirected one.

## Pros and Cons of the Options

### `vxlan` and TLS per service

- Good, because the default; no tunnel between nodes.
- Bad, because every service needs its own certificate and client configuration, and a service
  without TLS leaks in clear on the network.

### Cilium with encryption (researched 2026-11-30 for this record)

- Good, because WireGuard or IPsec encryption plus network policies, observability (Hubble) and an
  eBPF data path.
- Bad, because it replaces k3s's built-in network (`--flannel-backend=none`), a heavier component
  to run and upgrade separately.

### Flannel's `ipsec` backend (researched 2026-11-30 for this record)

- Bad, because deprecated by k3s and removed in v1.27, per the v1.27 release notes.

## More Information

- k3s basic network options (Flannel backends): https://docs.k3s.io/networking/basic-network-options
- Hetzner Cloud Networks FAQ (traffic not encrypted): https://docs.hetzner.com/cloud/networks/faq
- WireGuard: https://www.wireguard.com/
- Cilium transparent encryption: https://docs.cilium.io/en/stable/security/network/encryption/
