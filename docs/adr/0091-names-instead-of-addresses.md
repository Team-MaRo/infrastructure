---
status: proposed
date: 2026-12-08
decision-makers: [D3strukt0r]
---

# Reaching the nodes and the cluster without typed addresses: names generated from the servers

## Context and Problem Statement

On 2026-12-04 the nodes' public addresses were typed by hand in several places: the DNS map
`local.prod_nodes` in `tofu/cloudflare` (the two pools `prod.d3strukt0r.dev` and
`direct.prod.d3strukt0r.dev`, and `arepazo.ch`'s records), the admin's kubeconfig, the k3s
serving certificate's `--tls-san` flags, the admin's SSH aliases, and one `ssh-keyscan` line in the
Ansible README. A replaced node gets new addresses, so each of these has to be found and changed.
Two pools held the same addresses, one proxied and one DNS-only. Which nodes take web traffic
was three lists that had to agree: the Kubernetes label Traefik is
placed by, the DNS map, and a load balancer's targets later
([0042](0042-ingress-on-host-network.md)). Every node's reverse DNS was Hetzner's generic name,
and IPv6 had none - mail sent from a node later needs its address and its name to point at each
other ([0077](0077-mail-ports-via-traefik.md), [0080](0080-postal-for-app-mail.md)).

How do people, configs and DNS reach a node, the Kubernetes API and the ingress pool without
anyone typing an address?

## Decision Drivers

- Nobody points at an address (the admin, 2026-12-04: "i don't want anyone to be pointing to any
  ip ... a subdomain per node").
- One fact says which nodes take web traffic, and both DNS and Traefik's placement follow it.
- A problem in one provider must not block another's plan
  ([0065](0065-independent-tofu-modules.md)).
- Names a mail server can check: a node's address and name point at each other.
- DNS has no round robin over names: a name holds one CNAME and nothing beside it (RFC 1034
  3.6.2, RFC 2181 10.1), so a pool is one name with an address record per node, not aliases.

## Considered Options

- A glue module `tofu/cluster-dns`: reads the Hetzner servers, writes the names into one
  Cloudflare zone
- The servers read by a data source inside `tofu/cloudflare`
- The Cloudflare provider inside `tofu/hcloud`
- A `nodes.` subzone at Hetzner DNS
- external-dns in the cluster, publishing the nodes (researched 2026-12-04)

## Decision Outcome

Chosen option: "a glue module `tofu/cluster-dns`", because it generates every name from the
servers themselves and a failure in it blocks neither `tofu/hcloud` nor `tofu/cloudflare`
(decided by the admin on 2026-12-04: "less 'manual' tracking means less errors"). It is a
deliberate exception to [0065](0065-independent-tofu-modules.md)'s one provider per module: it
reads Hetzner with a read-only token and writes only these names, with a token limited to the one
zone.

- **Node names** `<node>.nodes.d3strukt0r.dev`, an address record per protocol, never proxied
  (2026-12-04: "so they can't conflict" with app names on the zone). SSH, Ansible and the reverse
  DNS use them.
- **The API name** `api.prod.d3strukt0r.dev`, the servers' addresses for both protocols
  (2026-12-04), for the kubeconfig and the k3s serving certificate's names, set through the k3s
  configuration file so a running server picks it up.
- **One pool** `prod.nodes.d3strukt0r.dev`, DNS-only, an address record per protocol and ingress
  node, generated from the servers labelled as ingress nodes (the admin, 2026-12-08: "one
  dns-only pool"). It replaces both typed pools, `prod.d3strukt0r.dev` (proxied) and
  `direct.prod.d3strukt0r.dev` (DNS-only). Every name points at it: a proxied service name is a
  proxied CNAME to it - the proxy is a property of the service's own record, not of its target -
  and a DNS-only name such as the registry a DNS-only one. A proxied pool in between would be one
  more proxied name that serves nothing and needs a certificate. A second cluster gets
  `<cluster>.nodes.d3strukt0r.dev`.
- **One ingress list**: a Hetzner label on the server says it takes web traffic; DNS reads it, and
  Ansible sets the Kubernetes label Traefik is placed by from it (2026-12-04, over external-dns).
- **Reverse DNS** for every node, IPv4 and IPv6, pointing at its node name, set in `tofu/hcloud`
  from the same servers (the admin, 2026-12-08: now, not with the mail work).

Cluster-internal addresses (k3s's node addresses, etcd peers), firewall sources and Cloudflare's
ranges stay addresses: they are identities or filters, not something anyone points at.

### Consequences

- Good, because a replaced or added node gets its names, its pool entries and its reverse DNS from
  the next applies, without a typed address.
- Good, because the kubeconfig names all servers, so `kubectl` tries the next when one is down.
- Good, because the mail work finds every node with matching forward and reverse DNS.
- Bad, because one module more, with two tokens of its own, and an exception to
  [0065](0065-independent-tofu-modules.md) to remember.
- Bad, because the node names publish which address is which node, the worker's included; the
  ingress nodes' addresses were public through the DNS-only pool already, and `cloudflare-only`
  still refuses anyone but Cloudflare on proxied routes
  ([0015](0015-cloudflare-only-and-upload-scan.md)).
- Bad, because every service record, the cluster apexes and Traefik's reported ingress address
  change their target once, when the pool moves.
- Bad, because the order of a change matters: a node leaves DNS before its Traefik stops, and
  joins it after Traefik runs.

## Pros and Cons of the Options

### A glue module `tofu/cluster-dns`

- Good, because a Hetzner outage blocks only this module, not every DNS change, and a Cloudflare
  outage not the servers.
- Bad, because the exception to one provider per module.

### The servers read by a data source inside `tofu/cloudflare`

- Good, because no new module.
- Bad, because a Hetzner outage or token problem would fail every Cloudflare plan - what
  [0065](0065-independent-tofu-modules.md) was written against.

### The Cloudflare provider inside `tofu/hcloud`

- Good, because the names sit beside the servers that create them.
- Bad, because a Cloudflare problem would block resizing or replacing a node.

### A `nodes.` subzone at Hetzner DNS

- Good, because everything would stay in `tofu/hcloud`.
- Bad, because Hetzner DNS does not support subzones; it would need a separate domain.

### external-dns in the cluster (researched 2026-12-04)

- Good, because it follows the nodes as Kubernetes sees them.
- Bad, because the nodes have no external address in Kubernetes, so each would need one set first;
  it needs a zone-editing token inside the cluster, and a wrong filter can delete every pool
  record.

## More Information

- Not yet tested: whether k3s issues its serving certificate with the new names on a restart, and
  Ansible's host from the inventory by name; both are checked before the kubeconfig and the
  inventory switch over.
- Tested on 2026-12-08, before the service records moved to the pool: Cloudflare, when one
  address does not answer, still tries another when the addresses come from a DNS-only CNAME
  target rather than the proxied name's own records. A temporary pool whose first address was
  the worker (which runs no Traefik and refuses port 443) answered every one of 150 requests
  through a proxied CNAME, as the same addresses as proxied records did, while the worker logged a
  refused connection for nearly every request. Per Cloudflare location the first address is
  preferred; across locations the live traffic is spread over all ingress nodes.
- Customers pointing their domains at the cluster: [0092](0092-customer-domain-aliases.md).
