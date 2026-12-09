# cluster-dns

## Purpose

The names of the `prod` cluster's nodes, generated from the servers themselves
([0091](../../docs/adr/0091-names-instead-of-addresses.md)), in the zone `d3strukt0r.dev`:

| Name | Holds | For |
|---|---|---|
| `<node>.nodes.d3strukt0r.dev` | the node's IPv4 and IPv6 address | SSH, Ansible, the node's reverse DNS ([`tofu/hcloud`](../hcloud/README.md)) |
| `api.prod.d3strukt0r.dev` | the addresses of every k3s server (label `role=server`) | the kubeconfig, the API certificate's names |
| `prod.nodes.d3strukt0r.dev` | the addresses of every ingress node (label `ingress=true`) | the pool every web name points at |
| `<two random words>.customers.d3strukt0r.dev` | a CNAME to the pool, one per customer in `local.customers` ([`customers.tf`](customers.tf)) | what a customer whose DNS stays elsewhere points at ([0092](../../docs/adr/0092-customer-domain-aliases.md)) |

All DNS-only: SSH and the Kubernetes API cannot pass Cloudflare's proxy, and the pool and the
aliases are CNAME targets - a proxied name is proxied by its own record, not by its target. Every
record carries a comment in Cloudflare naming this module; an alias's also names its customer,
which only the account sees.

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
- **Not here**: the web names themselves stay in [`tofu/cloudflare`](../cloudflare/README.md); since
  2026-12-09 each is a CNAME to `prod.nodes.d3strukt0r.dev`, proxied by its own record. Cloudflare
  still tries another address through such a DNS-only target when one does not answer (tested
  2026-12-08, [0091](../../docs/adr/0091-names-instead-of-addresses.md), "More Information").
- **Customer aliases** ([`customers.tf`](customers.tf)): each entry in `local.customers` - its key
  the customer, `alias` its two words, its hostnames for the record's comment - gets a DNS-only
  CNAME to the pool. **The words are drawn once and written into the entry**, never kept only in
  the state (the admin, 2026-12-09): a customer's DNS points at them and only the customer could
  follow a new name, so a lost state or a renamed key must not change them. The record has
  `prevent_destroy`, and a check refuses two customers with the same words. (arepazo's words were
  drawn by `random_pet` on 2026-12-09, then written in.) Only for customers whose DNS stays
  outside our account; one
  that must stay private gets the same shape in the private repository. A customer on their own
  Cloudflare account points a proxied record at the alias - a proxied CNAME to a DNS-only name in
  another account works, where one to a proxied name gets error 1014 (tested 2026-12-04).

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
tofu output customer_aliases
```

### Adding a customer alias

1. Draw two words once with `random_pet` (an adjective and a name, like `cuddly-boar`), in a
   throwaway directory whose state is thrown away with it - the words then live in the entry
   below, never only in a state - and check that no other entry has them:

   ```sh
   cd "$(mktemp -d)" && printf 'resource "random_pet" "x" {\n  length = 2\n}\noutput "words" {\n  value = random_pet.x.id\n}\n' > main.tf && tofu init >/dev/null && tofu apply -auto-approve >/dev/null && tofu output -raw words; echo
   ```

2. An entry in `local.customers` (`customers.tf`): the customer's full app name as key, the words
   as `alias`, its hostnames. Neither key nor `alias` is ever renamed afterwards.
3. `tofu apply` here: the plan adds one record. `tofu output customer_aliases` names the alias.
4. The customer points their names at it: `www` a CNAME, the apex an ALIAS/flattened CNAME (or
   `www` only, with a redirect at their provider). A customer on Cloudflare proxies it.
5. Their site's Ingress and certificate on the cluster as for any name - the certificate first,
   then their record ([`tofu/cloudflare/README.md`, "Design"](../cloudflare/README.md#design)).

### What a customer is told

Sent to the customer with their alias (`<alias>` below); in their language.

> Your website is reachable under a name we give you, `<alias>.customers.d3strukt0r.dev`. Please
> never enter IP addresses: we move servers from time to time, and with a name that needs nothing
> from you. At your DNS provider, create `www` as a **CNAME** to that name, and for the domain
> without `www` an **ALIAS** (also called ANAME or CNAME flattening) to the same name. Your mail
> records (MX, SPF, DKIM) stay as they are. If your provider has no ALIAS, use `www` as your main
> address and set a redirect from the domain without `www` to `https://www.<your domain>` there.
> If you use CAA records, allow `letsencrypt.org`. If your DNS is on Cloudflare, switch the
> records to proxied (orange cloud).

Providers with an apex ALIAS, checked 2026-12-04 on their own documentation: Cloudflare (CNAME
flattening), DNSimple, INWX and Gandi (both break DNSSEC on the apex), Namecheap. Without one,
checked 2026-12-04 and 2026-12-09: Hetzner DNS, Infomaniak (its documented workaround is the
redirect to `www`), Hostpoint, cyon (has a domain redirect to `www`), Metanet, Swizzonic. Whether
a provider's redirect also works over HTTPS is for the customer's provider to confirm before we
promise it.
