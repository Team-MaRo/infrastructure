---
status: proposed
date: 2026-12-08
decision-makers: [D3strukt0r]
---

# Customer applications: one random alias each, pointing at a cluster's pool

## Context and Problem Statement

Most customer zones sit in a Cloudflare account the admin holds, so he edits both ends of every
record. A customer whose DNS stays with their own provider is different: on 2026-12-04
`arepazo.ch`, in a Cloudflare account of its own, pointed at the nodes with typed address
records, because Cloudflare refused a proxied CNAME to a name in another account (error 1014). A
customer outside Cloudflare who points at a proxied name gets error 1001 instead. With typed
addresses, every server move needs every such customer to change their records.

How does a customer whose DNS stays elsewhere point at the cluster once, so that the admin can move
servers without them, without publicly tying them to the admin and without weakening the
`cloudflare-only` chain ([0015](0015-cloudflare-only-and-upload-scan.md))? And, added on
2026-12-09, how does each customer application move to another cluster on its own, whoever holds
its zone?

## Decision Drivers

- A customer enters a name once and never an address (the admin, 2026-12-04: "so i can control
  where a customer points to in the end without needing their intervention when i e.g. move
  servers").
- The alias does not say whose it is (2026-12-04: "a random english word so the alias doesn't know
  who it's user is from"); customers that must stay private are handled the same way, from the
  private repository ([0067](0067-public-and-private-repo.md)).
- Only Cloudflare reaches a proxied site ([0015](0015-cloudflare-only-and-upload-scan.md)).
- Every proxied name in the admin's zones shows a valid origin certificate, so Cloudflare's
  automatic SSL/TLS can reach strict ([`tofu/cloudflare/README.md`,
  "Design"](../../tofu/cloudflare/README.md#design)); no wildcards (the admin, 2026-12-08).
- Names over addresses everywhere ([0091](0091-names-instead-of-addresses.md)).
- Each customer application moves from one cluster to another on its own (the admin, 2026-12-09:
  "for EACH APPLICATION of a customer i can migrate from one server to another one by one").

## Considered Options

- A random two-word alias per customer under `customers.d3strukt0r.dev`, a DNS-only CNAME to the
  cluster's pool
- The same alias named after the customer
- Typed address records at the customer, as `arepazo.ch` on 2026-12-04
- The customer moves their zone into the admin's account

## Decision Outcome

Chosen option: "a random two-word alias per customer application", because the customer points at
it once, the admin re-points it, and it names nobody (two words decided by the admin on
2026-12-08; one per application rather than per customer on 2026-12-09).

- **The alias** `<two random words>.customers.d3strukt0r.dev` is a DNS-only CNAME to the DNS-only
  pool of the cluster the application runs on, `<cluster>.nodes.d3strukt0r.dev`
  ([0091](0091-names-instead-of-addresses.md)). Being DNS-only, it needs no certificate of its own
  and appears in no certificate log.
- **One alias per customer application, wherever its zone is** (the admin, 2026-12-09): every
  hostname of the application points at its alias - in the admin's account, in the customer's own
  Cloudflare account or at their provider; where the zone is ours, the apex points at the alias
  and `www` and the application's other names at the apex. Moving the application is a change to
  its alias's target alone, once its database and secrets are on the target
  ([`tofu/cluster-dns/README.md`](../../tofu/cluster-dns/README.md), "Moving an application to
  another cluster"). The admin's own applications have none and move with their cluster.
- **The application's definition defines its alias** (the admin, 2026-12-08): one entry per
  application holds its name, its cluster and its hostnames; its random words and its alias record
  follow from that entry. The record's Cloudflare comment names the application - a comment stays
  in the account and is never served in DNS. A private customer's entry, words and record live in
  the private repository, in the same shape.
- **A customer on their own Cloudflare account** proxies their own record and CNAMEs it to the
  alias. A proxied CNAME across accounts to a DNS-only name does not get error 1014 (tested on a
  subdomain of `arepazo.ch`, 2026-12-04), and the request still arrives from Cloudflare, so the
  chain holds.
- **A customer outside Cloudflare** reaches the proxy only through Cloudflare for SaaS on the
  admin's zone. It is built for the first such customer; its target is one named proxied record,
  covered by Traefik's default certificate, never a wildcard.
- **The customer's apex** needs their provider's ALIAS, ANAME or CNAME flattening; without it, `www`
  is their main name with an apex redirect at their provider. Which they choose is theirs
  (2026-12-04: "whatever the customer wants").
- A customer who wants the admin to run their DNS moves the zone into his account as before; its
  names still point at the application's alias.

### Consequences

- Good, because moving the cluster changes the pool or the alias's target, and no customer acts.
- Good, because one application moves to another cluster without the others, by its alias alone.
- Good, because nothing in public DNS says which alias is whose.
- Good, because leaving Cloudflare ([0033](0033-own-dns-eventually.md)) moves the aliases with the
  zone; customers keep pointing at the same names.
- Bad, because a customer's own CNAME is public, so anyone can see that a customer domain points
  into `d3strukt0r.dev`; hiding even that would need a neutral domain for the aliases, to be decided
  before the first customer who needs it.
- Bad, because customers depend on their provider's apex flattening, or live with `www`.

## Pros and Cons of the Options

### A random two-word alias, DNS-only, to the cluster's pool

- Good, because re-pointable, anonymous, and without a certificate of its own.
- Bad, because the admin needs the mapping from alias to customer, which the record's comment and
  the customer's entry hold.

### The same alias named after the customer

- Good, because readable.
- Bad, because guessing `<customer>.customers.d3strukt0r.dev` confirms who is hosted.

### Typed address records at the customer

- Good, because works with every provider, apex included.
- Bad, because every server move needs every such customer to change records.

### The customer moves their zone into the admin's account

- Good, because the admin edits both ends.
- Bad, because the admin then carries their DNS, mail records included - right for some customers,
  not for those who keep their own.

## More Information

- An apex flattened through the alias works: `arepazo.ch` since 2026-12-09.
- Not yet tested: Cloudflare for SaaS with a customer's flattened apex on a plan without apex
  proxying.
- The customer-facing text (which providers offer flattening, what to enter) and the runbooks are
  in [`tofu/cluster-dns/README.md`](../../tofu/cluster-dns/README.md).
