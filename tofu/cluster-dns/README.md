# cluster-dns

## Purpose

The names of the `prod` cluster's nodes, generated from the servers themselves
([0091](../../docs/adr/0091-names-instead-of-addresses.md)), in the zone `d3strukt0r.dev`:

| Name | Holds | For |
|---|---|---|
| `<node>.nodes.d3strukt0r.dev` | the node's IPv4 and IPv6 address | SSH, Ansible, the node's reverse DNS ([`tofu/hcloud`](../hcloud/README.md)) |
| `api.prod.d3strukt0r.dev` | the addresses of every k3s server (label `role=server`) | the kubeconfig, the API certificate's names |
| `prod.nodes.d3strukt0r.dev` | the addresses of every ingress node (label `ingress=true`) | the pool every web name points at |
| `<two random words>.customers.d3strukt0r.dev` | a CNAME to a cluster's pool, one per customer application in `local.customers` ([`customers.tf`](customers.tf)) | what every hostname of that application points at ([0092](../../docs/adr/0092-customer-domain-aliases.md)) |

All DNS-only: SSH and the Kubernetes API cannot pass Cloudflare's proxy, and the pool and the
aliases are CNAME targets - a proxied name is proxied by its own record, not by its target. Every
record carries a comment in Cloudflare naming this module; an alias's also names its application,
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
- **Not here**: the web names themselves stay in [`tofu/cloudflare`](../cloudflare/README.md),
  each proxied by its own record: a customer application's names CNAME to its alias, the admin's
  own names straight to `prod.nodes.d3strukt0r.dev`. Cloudflare still tries another address
  through such a DNS-only target when one does not answer (tested 2026-12-08,
  [0091](../../docs/adr/0091-names-instead-of-addresses.md), "More Information").
- **An alias per customer application** ([`customers.tf`](customers.tf), the admin, 2026-12-09):
  each entry in `local.customers` - its key the application's full name, `alias` its two words,
  `cluster` the cluster it runs on, `hostnames` the names that point at it - gets a DNS-only CNAME
  to `<cluster>.nodes.d3strukt0r.dev`. So **each application moves to another cluster on its
  own**, by its `cluster`, without touching any zone ("Moving an application to another cluster").
  It holds wherever the hostnames' zone is: ours, the customer's own Cloudflare account, or their
  provider. The admin's own applications have none and move with the cluster. **The words are
  drawn once and written into the entry**, never kept only in the state (the admin, 2026-12-09): a
  customer's DNS may point at them and only the customer could follow a new name, so a lost state
  or a renamed key must not change them. The record has `prevent_destroy`, and a check refuses two
  entries with the same words. An application that must stay private gets the same shape in the
  private repository. A customer on their own Cloudflare account points a proxied record at the
  alias - a proxied CNAME to a DNS-only name in another account works, where one to a proxied name
  gets error 1014 (tested 2026-12-04). The record's comment names the application only: a comment
  holds at most 100 characters on the free plan.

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

2. An entry in `local.customers` (`customers.tf`): the application's full name as key, the words
   as `alias`, `cluster`, its hostnames. Neither key nor `alias` is ever renamed afterwards.
3. `tofu apply` here: the plan adds one record. `tofu output customer_aliases` names the alias.
4. The application's Ingress and certificate on the cluster as for any name - the certificate
   first, then the records ([`tofu/cloudflare/README.md`, "Design"](../cloudflare/README.md#design)).
5. Its names point at the alias. In our account (`tofu/cloudflare`): the apex a proxied CNAME to
   the alias, `www` and the application's other names a proxied CNAME to the apex. In the
   customer's: `www` a CNAME, the apex an ALIAS/flattened CNAME (or `www` only, with a redirect at
   their provider); a customer on Cloudflare proxies it.

### Moving an application to another cluster

Its names follow its alias; what it keeps on the cluster moves by hand. A customer application
keeps nothing on a volume (no PersistentVolumeClaim in arepazo, wedding-manuele-robine,
robines-portfolio, wundexpertinplus or haxotron, checked 2026-12-09): it has its database in the
shared MariaDB, its secrets in OpenBao, and its files in its own bucket in Hetzner Object Storage,
which belongs to no cluster and stays where it is. Visitors see the application down from step 4
to step 6, a few minutes. `<app>` is the application, `<target>` the target cluster's kubectl
context; haxotron's files are in the private repository.

1. **Its secrets into the target's OpenBao.** The paths it reads are the keys of its
   ExternalSecrets:

   ```sh
   kubectl --context d3strukt0r-prod-admin -n <app> get externalsecret -o json | jq -r '.items[].spec.data[].remoteRef.key' | sort -u
   ```

   Copy each path value for value, with a token for each OpenBao
   ([`tofu/openbao/README.md`, "Putting secret values in"](../openbao/README.md#putting-secret-values-in)):

   ```sh
   BAO_ADDR=<old> bao kv get -format=json secret/<path> | jq '.data.data' | BAO_ADDR=<target> bao kv put secret/<path> -
   ```

   `mariadb-apps/<app>` is the database password: the target's MariaDB creates the app's user with
   it, so the app logs in there unchanged.
2. **Deploy it on the target**: its Application file in `kubernetes/clusters/<target>/` (a copy of
   the one in `clusters/prod/`), push. Its database starts empty; nobody reaches it yet. Wait until
   its certificates are Ready (`kubectl --context <target> -n <app> get certificate`) -
   cert-manager issues over DNS-01, which does not depend on where the names point.
3. **A fresh dump now**, while it still runs on `prod`, to know the dump and import work
   ([`kubernetes/components/mariadb/README.md`, "Dumping and importing one
   database"](../../kubernetes/components/mariadb/README.md#dumping-and-importing-one-database));
   import it on the target the same way, with `--context <target>`.
4. **Stop it on `prod`**: delete `kubernetes/clusters/prod/<app>.yaml`, push. Its pods and
   namespace go; its database and user in prod's MariaDB stay (`cleanupPolicy: Skip`, the file's
   comment says so). From here its names answer 404.
5. **The final dump and import**, as in step 3: nothing writes to the database any more.
6. **Switch**: its `cluster` in `customers.tf` to the target, apply here - the plan changes one
   record. Within one TTL (5 minutes) Cloudflare reaches the target.
7. **Check**: `tofu/cloudflare/scripts/origin-certs.sh`, the site itself, its Gatus check. Until
   then the way back is step 6 in reverse and the file restored in `clusters/prod/`. Its database
   and user in prod's MariaDB stay as the fallback until they are dropped by hand (phpMyAdmin).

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
