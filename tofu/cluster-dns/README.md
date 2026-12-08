# cluster-dns

## Purpose

The names of the `prod` cluster's nodes, generated from the servers themselves
([0091](../../docs/adr/0091-names-instead-of-addresses.md)), in the zone `d3strukt0r.dev`:

| Name | Holds | For |
|---|---|---|
| `<node>.nodes.d3strukt0r.dev` | the node's IPv4 and IPv6 address | SSH, Ansible, the node's reverse DNS ([`tofu/hcloud`](../hcloud/README.md)) |
| `api.prod.d3strukt0r.dev` | the addresses of every k3s server (label `role=server`) | the kubeconfig, the API certificate's names |
| `prod.nodes.d3strukt0r.dev` | the addresses of every ingress node (label `ingress=true`) | the pool every web name points at |

All DNS-only: SSH and the Kubernetes API cannot pass Cloudflare's proxy, and the pool is a CNAME
target - a proxied service name is proxied by its own record, not by the pool. Every record
carries the comment `tofu/cluster-dns` in Cloudflare.

## Design

- **Read, never typed**: the servers come from the Hetzner API (`data "hcloud_servers"`, selector
  `cluster=prod`); which names a node gets follows from its labels `role` and `ingress`, set in
  [`tofu/hcloud/locals.tf`](../hcloud/locals.tf). A new or replaced node gets its names from the
  next apply.
- **Two providers, one exception**: the only module that reads one provider and writes another -
  a deliberate exception to [0065](../../docs/adr/0065-independent-tofu-modules.md), so neither
  `tofu/hcloud` nor `tofu/cloudflare` depends on the other's API. It needs its own two tokens: a
  read-only Hetzner token, and a Cloudflare token limited to `d3strukt0r.dev` ("Credentials").
  A failure here blocks only these names.
- **Short TTL** (`ttl` in [`records.tf`](records.tf)): a node leaving a name is gone from clients'
  caches within minutes. Taking a node out of the pool: set `ingress = false` in `tofu/hcloud`,
  apply there, apply here, wait one TTL, then stop its Traefik. Adding one: Traefik first, then the
  label and both applies.
- **An empty pool is refused**: the plan fails if no server carries `ingress=true`.
- **Not here**: the web names themselves stay in [`tofu/cloudflare`](../cloudflare/README.md). On
  2026-12-08 they still point at the typed pools `prod.d3strukt0r.dev` and
  `direct.prod.d3strukt0r.dev`; they move to `prod.nodes.d3strukt0r.dev` once a night test shows
  that Cloudflare still retries another address through a DNS-only CNAME target
  ([0091](../../docs/adr/0091-names-instead-of-addresses.md), "More Information").

## Credentials

[`terraform.tfvars.example`](terraform.tfvars.example) lists both tokens and where they are kept;
copy it to `terraform.tfvars` ([`tofu/README.md`, "Credentials"](../README.md#credentials)).

- `hcloud_token`: Hetzner Cloud console, the project, Security, API tokens, permission **Read**.
- `cloudflare_token`: Cloudflare, My Profile, API Tokens, a custom token with Zone / Zone Read
  and Zone / DNS Edit, zone resources **Include - Specific zone - d3strukt0r.dev**.

## Runbooks

### Running it

Apply it right after `tofu/hcloud` whenever a node or its labels change: it reads the servers and
their `role` and `ingress` labels from there. Until then a new node's reverse DNS points at a name
that does not exist yet.

```sh
cd tofu/cluster-dns
tofu init
tofu plan
```

### Checking it

```sh
dig +short prod-01.nodes.d3strukt0r.dev A
dig +short prod-01.nodes.d3strukt0r.dev AAAA
dig +short prod.nodes.d3strukt0r.dev A
dig +short -x <an address from above>
```
