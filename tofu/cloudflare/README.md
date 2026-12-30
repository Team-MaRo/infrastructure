# cloudflare

## Purpose

DNS for every zone lives in Cloudflare, across **two separate accounts** under two
separate logins.

| Account | Nameservers | Zones |
|---|---|---|
| personal | `brenda` / `wesley`.ns.cloudflare.com | the nine Infomaniak domains, plus `wundexpertinplus.com`, `wundexpertinplus.ch` and `wundexpertin-bl.ch` (registered at GoDaddy and managed by their owner) |
| arepazo | `abdullah` / `fish`.ns.cloudflare.com | `arepazo.ch` (registered and managed by its owner) |

It manages the zones, every DNS record, and six security and TLS zone settings
(`ssl_automatic_mode`, `always_use_https`, `min_tls_version`, `automatic_https_rewrites`,
`tls_1_3`, `security_level`). Page rules, WAF, Workers and the remaining ~54 zone settings
stay in the dashboard.

## Context

Shared rules, credentials and the state backend are in [`../README.md`](../README.md).

**`wundexpertinplus.ch` and `wundexpertin-bl.ch` redirect to `www.wundexpertinplus.com`** (since
2026-11-23, `kubernetes/components/domain-redirects`). Like `wundexpertinplus.com`, both are the
owner's, at GoDaddy since 2020-06-01, with the personal account's pair as nameservers. They used to
be further names of the old WordPress site on prod-old (`kubernetes/components/wundexpertinplus`),
and `.ch` also carried its mail (the site's old admin address `cms@wundexpertinplus.ch`); both
now refuse mail in either direction (null MX, SPF `-all`, DMARC `p=reject`). On
2024-06-09 their nameservers were unset at the registry (the domains lapsed or were suspended),
and Cloudflare deleted both zones on 2024-06-16 as it announces; later the delegation came back,
presumably with a renewal at GoDaddy, but without zones - the account's nameservers answered
REFUSED until both zones were added again by hand on 2026-11-23 and adopted here. A delegation
must never point at this account without a zone: if the owner gives a domain up, its zone goes
only after the nameservers at the registry have moved away.

The WAF is the Free plan's managed ruleset, which Cloudflare deploys on every zone by default:
Security → Security rules shows "Cloudflare Managed Response Firewall Default", action Execute,
for all incoming requests (checked on d3st.dev, 2026-11-19). It includes the rules Cloudflare
added against PHP2Shell on 2026-10-21. **There are no IP access rules**: ten account-wide
"Allow" rules for old hosting addresses and `127.0.0.1`, without notes, were deleted on
2026-11-19 - an Allow rule lets its address past the WAF on every zone of the account. A new
one belongs in this module (`cloudflare_access_rule`), not the dashboard.

**Cloudflare's proxy takes at most 100 MB in one request** on the Free plan: a larger body to a
proxied name never reaches the cluster. Upload limits behind the proxy stop there, and a name
that needs more (the registry) is DNS-only.

### Sending through mailomat

[mailomat.swiss](https://mailomat.swiss) is the smarthost for mail sent from the cluster
(Hetzner blocks outgoing 25 and 465; it is reached on 587). A sending domain receives mail
elsewhere or may one day - `arepazo.ch` at Microsoft 365, `d3strukt0r.dev` and `robines.space`
at addy, `wundexpertinplus.com` not yet - so mailomat gets a **subdomain per domain**, `mailomat.<domain>`,
with three records, keeping the apex's MX free: SPF (`include:mailomat.cloud`) and MX
(`mx.mailomat.cloud`) for bounces, which return to that subdomain, and the DKIM key under `mom1._domainkey.mailomat.<domain>`. Mail can still be sent as
`@<domain>`: DMARC's relaxed alignment counts the subdomain's SPF and DKIM for the domain, so the
**apex SPF records stay untouched**. That needs DKIM alignment left relaxed: `d3strukt0r.dev`'s
and `robines.space`'s DMARC records had `adkim=s`, under which mailomat's signature
(`d=mailomat.<domain>`) does not count and its mail passes on SPF alone - which breaks whenever a
mail is forwarded; both are relaxed now (2026-10-06, 2026-10-18), and `wundexpertinplus.com`, which
had no DMARC record, got the same relaxed `p=quarantine` (2026-11-24). `d3st.dev`
and `d3st.org` keep `adkim=s`; only addy sends for them, signing as exactly those domains. Only
`arepazo.ch` asks for reports (`rua`), temporarily: since 2026-12-09 to an alias at
`d3strukt0r.dev`, allowed by `arepazo.ch._report._dmarc.d3strukt0r.dev`, until they show that
Microsoft 365's mail for the domain passes (its README "Decisions"); then both go. Where reports
will go for good is [ADR 0081](../../docs/adr/0081-mail-reports-to-alertmanager.md).

mailomat has no OpenTofu provider and its API manages no domains, so the account side is set by
hand. Per domain, in mailomat's "Domains": the subdomain as domain, a public description of what
is sent, DKIM selector empty (default `mom1`), key length 2048 bit, **tracking off** (it rewrites
links and adds a pixel - personal data, no use here). mailomat then shows the three records; here
they are one entry in `local.mailomat_domains` (`records_mailomat.tf`, ["Adding a domain to a
shared record set"](#adding-a-domain-to-a-shared-record-set)), and a domain counts as verified
once they resolve. SMTP credentials are created per use in
mailomat and reach the cluster through OpenBao.

## Design

The SSL mode itself (`ssl`: flexible, full, strict) is **not** managed. Every zone uses
Automatic SSL/TLS: Cloudflare scans the origin and picks the strictest mode that works, so
`ssl` is only the latest scan's result. Writing it would switch the zone to manual mode;
managing `ssl_automatic_mode = "auto"` instead makes such a switch visible as drift. Every
zone requires TLS 1.2 from visitors.

What the scanner has chosen is still visible, read-only, through the `ssl_modes` output:

```sh
tofu output ssl_modes
```

**What moves a zone to strict is only partly known** (measured 2026-12-08 to 2026-12-29).
Cloudflare shows no scan result, neither in the dashboard nor the API; only the scanner's
requests are visible in the zone's analytics (user agent `SSLDetector`, query a window of a few
days: a month is sampled so coarsely that they vanish).

- **Valid origin certificates are needed, but not enough.** On 2026-12-08 every proxied name got
  one. At their next scan `wundexpertin-bl.ch` (2026-12-21) and `manuele-vaccari.ch`
  (2026-12-23) moved to strict; `d3strukt0r.dev` (2026-12-27) and `robines.space` (2026-12-28)
  stayed on `full`.
- **How the scanner decides** ([Encryption modes](https://developers.cloudflare.com/ssl/origin-configuration/ssl-modes/#automatic-ssltls-default),
  rewritten by Cloudflare on 2026-12-15): it checks the proxied A, AAAA and CNAME names, takes the
  lowest result among them for the whole zone, and an inconclusive result for one name can stop
  the upgrade.
- **Suspected: the Workers on the apex and `www`.** They are Custom Domains, whose records point
  at `100::`, where nothing answers, so a check of their origin could only be inconclusive. Both
  zones that stayed have them, neither zone that moved does. Not proven: Cloudflare does not say
  how it treats Workers, and `arepazo.ch` stayed on `full` until 2026-12 without one.
- **Ruled out:** different content over HTTP and HTTPS on the cluster's WordPress sites (the same
  on both), Page Rules (none), requests to names that no longer exist (`manuele-vaccari.ch` had
  thousands and moved), and the 504 answers in the analytics (`earlyHintsCache`, internal to
  Cloudflare).

`full` still encrypts the way to the origin; it only does not check the certificate. So:

- every proxied name on the cluster is either served by an Ingress with its certificate, or
  covered by Traefik's default certificate (`kubernetes/components/traefik`, "Default
  certificate") - add a new proxied name nothing serves to that list;
- a proxied name to an outside host only where that host serves a certificate for the name
  (Workers need none). `wundexpertinplus.d3strukt0r.dev` (GitHub Pages) was deleted on
  2026-12-08 for that reason;
- **no wildcards** (the admin, 2026-12-08): every proxied name is its own record. Cloudflare
  would take a proxied wildcard, and a wildcard certificate would satisfy it; but a catch-all
  name is one more name with nothing behind it. The wildcards of `d3st.dev`, `d3st.org`,
  `d3strukt0r.me` and `manuele-vaccari.ch` (Traefik's 404) and `robines.space` (522: it led to
  the Worker's `100::`, which serves only the apex and `www`) were deleted that day;
  `www.manuele-robine.wedding`, which came through its zone's wildcard, got its own record;
- **certificate first, then the record**: in a zone on strict, a proxied name whose origin shows
  no valid certificate gets Cloudflare's error 526 instead of the site. So the Ingress goes live
  first and its certificate is Ready (`kubectl get certificate -n <namespace>`; DNS-01 needs no
  record of the name), and only then is the record applied. A failed renewal is caught earlier
  by cert-manager's alerts ([`kubernetes/components/cert-manager/README.md`](../../kubernetes/components/cert-manager/README.md));
- after adding a proxied name, check every zone - read-only, both accounts, each proxied name
  against the address its records lead to:

  ```sh
  scripts/origin-certs.sh
  ```

  It prints `ok` or `FAIL` per name and exits non-zero on a failure; a wildcard is checked with
  a random label.

`rubyn.li` and `sponte.me` have no proxied names, so they stay on `full` for good - harmless,
nothing goes through the proxy there.

### Where the records are

A record set that repeats across zones with the same shape is **one `for_each` resource over a
map of domains**, in a file of its own; the per-domain values (a DKIM key, a verification token,
a comment) are the map's attributes. Everything else is written out per zone in
`records_<zone>.tf`.

| File | Resource | What, per domain | Domains |
|---|---|---|---|
| `records_caa.tf` | `caa_personal`, `caa_arepazo` | CAA `issue` and `issuewild` for Let's Encrypt | every zone (`local.zones`) |
| `records_mailomat.tf` | `mailomat_personal`, `mailomat_arepazo` | SPF, DKIM (`mom1`) and MX on `mailomat.<domain>` | `arepazo.ch`, `d3strukt0r.dev`, `robines.space`, `wundexpertinplus.com` |
| `records_addy.tf` | `addy` | addy's two MX, SPF, two DKIM CNAMEs and verification TXT | `d3st.dev`, `d3st.org`, `d3strukt0r.dev`, `manuele-robine.wedding`, `robines.space`, `rubyn.li`, `sponte.me` |
| `records_no_mail.tf` | `no_mail` | null MX, SPF `-all`, DMARC `p=reject` | `wundexpertinplus.ch`, `wundexpertin-bl.ch`, `manuele-vaccari.ch` |
| `records_cluster_apex.tf` | `cluster_apex` | the apex as a proxied CNAME to its application's alias (customers) or `prod.nodes.d3strukt0r.dev`, and where something serves `www` a proxied CNAME from it to the apex | `d3st.dev`, `d3st.org`, `d3strukt0r.me`, `manuele-robine.wedding`, `wundexpertinplus.ch`, `wundexpertin-bl.ch` |

Instances are keyed `"<domain> <record>"` (`cloudflare_dns_record.addy["rubyn.li mx2"]`). A
set split by account (CAA, mailomat) has one resource per provider and picks its domains by
`local.zones[...].account`; the others write with `cloudflare.personal` only, and a
`precondition` fails the plan if a domain of the arepazo account is added to them.

What stays per zone, and why: each DMARC record (the policy differs per domain - `adkim=s` where
only addy signs, relaxed where mailomat does), and the records of one zone only. The addy set keeps one old difference as an
attribute rather than rewriting the records: `comments` (`rubyn.li`'s records carry no comment).

**Every TXT record's `content` is wrapped in double quotes** (`"\"v=spf1 -all\""`), which the
dashboard otherwise warns about. A value longer than 255 characters (a DKIM key) is split into
quoted chunks of at most 255, separated by a space - what Cloudflare does itself with an unquoted
long value, so the DNS answer stays the same:
`join(" ", [for chunk in regexall(".{1,255}", value) : "\"${chunk}\""])`.

`moved.tf` holds the `moved` blocks from the move into these sets (2026-12-02); they stay
after the apply, so any older copy of the state migrates the same way.

### Two accounts, no default provider

There are **two Cloudflare accounts under two different logins**, which is why
`providers.tf` declares `cloudflare.personal` and `cloudflare.arepazo` as aliases and
**no default provider** - every resource must name its account, so a mistake fails to
resolve instead of writing to the wrong place. Tokens must be scoped to
`All zones from an account`; with `All zones` either token reaches both accounts and the
split is decorative.

Things that will bite:

- **`ssl` is not managed; `ssl_automatic_mode = "auto"` is.** Every zone uses Automatic
  SSL/TLS, so `ssl` is the scanner's current result and changes on its own; a plan writing it
  would switch the zone to manual mode. `d3st.dev`, `d3st.org` and `d3strukt0r.me` are on
  `flexible` by the scanner's choice (Cloudflare talks plain HTTP to the origin). That works
  with the cluster's Traefik, which does not redirect HTTP to HTTPS. Since 2026-11-06 their
  apexes are served with a cert-manager certificate (`kubernetes/components/domain-redirects`),
  so the scanner should pick `full` or `strict` by itself at its next run (about monthly).
- **Destroying a `cloudflare_zone_setting` only removes it from state** - the provider's
  Delete is a no-op and it says so in the plan. Dropping a setting from `local.zone_settings`
  therefore shows as destroys that change nothing in Cloudflare (the switch from `ssl` to
  `ssl_automatic_mode` did exactly that). A `removed` block cannot do it instead: it cannot
  address single `for_each` instances.
- The provider is **v5**, which was regenerated from Cloudflare's OpenAPI spec. The
  resource is `cloudflare_dns_record`; the v4 name `cloudflare_record` is gone, so most
  examples found online do not apply.
- Import IDs: `cloudflare_zone` is `<zone_id>`, `cloudflare_dns_record` is
  `<zone_id>/<dns_record_id>`, `cloudflare_zone_setting` is `<zone_id>/<setting_id>`.
- `cloudflare_zone` has almost no writable surface - `account.id`, `name`, `paused`,
  `type`, `vanity_name_servers`, and everything else is read-only. It is kept anyway
  because it records which account owns which zone.
- Every A/AAAA record is proxied, and `proxied = true` forces `ttl = 1`. A generated
  record with any other TTL will fight the API.
- A record writes only what differs from the provider's defaults. Generated HCL restates
  `tags = []`, `settings = {}` (or `flatten_cname = false`) and `proxied = false`; they are
  dropped when the record moves into the module, and the plan stays empty. `ttl` stays even at
  `1` (automatic): the provider requires it.
- cf-terraforming can *generate* HCL for zones, records and settings, but only lists
  `cloudflare_dns_record` as import-capable for v5. The zone and zone-setting import
  blocks come from `local.zones`/`local.setting_pairs` via `for_each`, not from the
  tool. Also, `--resource-type cloudflare_zone` ignores `--zone` and dumps every zone
  the token can see, so its output needs deduplicating.

### Web names point at the cluster

Every web name points at the prod cluster; the old DigitalOcean server (`prod-old`) and its
records are gone (2026-10-04).

- **A service gets its own record**, a CNAME to its application's alias if it is a customer's
  (or to its zone's apex where that already points there), otherwise to
  `prod.nodes.d3strukt0r.dev`. No zone has a wildcard
  (since 2026-12-08, "Design"), so a name without a record does not resolve.
- **The apexes of `d3st.dev`, `d3st.org` and `d3strukt0r.me`** point at the cluster too and
  redirect to `d3strukt0r.dev` (`kubernetes/components/domain-redirects`).
- **`manuele-vaccari.ch` runs out** (the admin, 2026-12-10: their full name should not be an
  obvious domain; cancelled at Infomaniak on 2026-12-11, usable until 2027-02-12): no apex, no
  mail (`records_no_mail.tf`), only the old name `webcenter-text-export.manuele-vaccari.ch`
  redirects until then. Afterwards the zone goes from here and from `tofu/infomaniak`, with the
  redirect.
- **Every name of a customer application points at the application's alias**, in whichever
  account its zone is - the apex directly, `www` and other names of the same application through
  the apex, so each application moves to another cluster on its own: the alias's words
  are written here, [`tofu/cluster-dns`](../cluster-dns/README.md) points them at the cluster
  ([0092](../../docs/adr/0092-customer-domain-aliases.md); since 2026-12-09). `arepazo.ch`, in the
  arepazo account, is a proxied CNAME (flattened at the apex) to
  `cuddly-boar.customers.d3strukt0r.dev`, as a customer whose DNS is not ours would. Cloudflare
  refuses a proxied CNAME to a proxied name in another account (error 1014), not to a DNS-only one
  (tested 2026-12-04 and 2026-12-09). Until 2026-12-09 it had one A and AAAA record per node,
  typed by hand.
- **`prod.nodes.d3strukt0r.dev` is the cluster**: a DNS-only A and AAAA record per ingress node,
  generated from the servers by [`tofu/cluster-dns`](../cluster-dns/README.md)
  ([0091](../../docs/adr/0091-names-instead-of-addresses.md)); since 2026-12-09 every web name
  here points at it, a customer application's through its alias. A proxied name is proxied by
  its own record, and Cloudflare still tries another address when one does not answer (tested
  2026-12-08: a pool whose first address refused every connection answered every request). IPv6 reaches the cluster only through
  Traefik on the nodes' host network ([ADR 0036](../../docs/adr/0036-ipv4-only-cluster.md)).
  The former typed pools `prod.d3strukt0r.dev` and `direct.prod.d3strukt0r.dev` and their map
  of node addresses went the same day: no address is typed in this module any more.

### Names and what serves them

Every web name in these zones, and what answers it (2026-10-18). Mail records (MX, SPF, DKIM,
DMARC) are not listed; the private repository keeps its own names. **A new web record or a new
Ingress host updates this table in the same change.** "Login" is what stands before the page:
the app's own Zitadel login, or the oauth2-proxy gate
([`kubernetes/components/oauth2-proxy/README.md`](../../kubernetes/components/oauth2-proxy/README.md)).
"HTTPS" is the zone's `always_use_https` (`settings.tf`): off means a plain `http://` request
reaches the origin. It is to be off everywhere once Traefik redirects HTTP to HTTPS itself
(decided, not built on 2026-11-30; the order of the steps is in
[`kubernetes/components/traefik/README.md`,
"Decisions"](../../kubernetes/components/traefik/README.md#decisions)).

**On the cluster** (each a CNAME to `prod.nodes.d3strukt0r.dev`, proxied unless marked DNS-only;
a customer application's names through its alias - arepazo, wedding-manuele-robine,
rubynnn-portfolio, wundexpertinplus):

| Name | Serves | Login | HTTPS |
|---|---|---|---|
| `arepazo.ch`, `www.arepazo.ch` | arepazo (WooCommerce shop) - arepazo account | - | on |
| `old.robines.space` | rubynnn-portfolio (archive of the old WordPress site) | - | on |
| `old.wundexpertinplus.com` | wundexpertinplus (the old WordPress site) - personal account | - | on |
| `old.d3strukt0r.dev` | d3strukt0r-portfolio (the WordPress portfolio) | - | on |
| `weleda-webcenter-text-export.d3strukt0r.dev` | weleda-webcenter-text-export (the Web Center text converter; a Cloudflare Worker until 2026-11-24) | - | on |
| `webcenter-text-export.manuele-vaccari.ch` | weleda-webcenter-text-export: 302 to `https://weleda-webcenter-text-export.d3strukt0r.dev`, path kept (GitHub Pages until 2026-11-24) | - | **off** |
| `manuele-robine.wedding`, `www.manuele-robine.wedding` | wedding-manuele-robine, the website (pwa) | - | on |
| `api.manuele-robine.wedding` | wedding-manuele-robine, its API | - | on |
| `status.d3strukt0r.dev` | Gatus status page | - | on |
| `auth.d3strukt0r.dev` | Zitadel and its login page | - | on |
| `argocd.d3strukt0r.dev` | Argo CD | Zitadel | on |
| `grafana.d3strukt0r.dev` | Grafana | Zitadel | on |
| `openbao.d3strukt0r.dev` | OpenBao | Zitadel | on |
| `matomo.d3strukt0r.dev` | Matomo (web analytics; the tracking script is public) | Zitadel | on |
| `cap.d3strukt0r.dev` | Cap, the captcha service: a site key's three calls and the MCP server (own OAuth) are public, the dashboard not | oauth2-proxy | on |
| `pgadmin.d3strukt0r.dev` | pgAdmin | Zitadel | on |
| `rabbitmq.d3strukt0r.dev` | RabbitMQ's management UI | Zitadel | on |
| `prometheus.d3strukt0r.dev` | Prometheus | oauth2-proxy | on |
| `alertmanager.d3strukt0r.dev` | Alertmanager | oauth2-proxy | on |
| `phpmyadmin.d3strukt0r.dev` | phpMyAdmin | oauth2-proxy | on |
| `goldilocks.d3strukt0r.dev` | Goldilocks (VPA's recommended requests) | oauth2-proxy | on |
| `traefik.d3strukt0r.dev` | Traefik's dashboard (IngressRoute) | oauth2-proxy | on |
| `oauth2-proxy.d3strukt0r.dev` | oauth2-proxy's own callback | - | on |
| `prod.nodes.d3strukt0r.dev` | the ingress nodes themselves, **DNS-only** (A/AAAA per node, from `tofu/cluster-dns`): what every name here points at; publishes the nodes' addresses, so every proxied route admits only Cloudflare (`kubernetes/charts/cloudflare-only`) | - | - |
| `registry.d3strukt0r.dev` | zot, the container registry - **DNS-only**: a push sends each layer in one request, larger than the proxy takes ("Context") | zot's own | - |
| `d3st.dev`, `d3st.org` | domain-redirects: 302 to `https://d3strukt0r.dev`, path kept | - | on |
| `d3strukt0r.me` | domain-redirects: 302 to `https://d3strukt0r.dev`, path kept | - | **off** |
| `wundexpertinplus.ch`, `www.wundexpertinplus.ch`, `wundexpertin-bl.ch`, `www.wundexpertin-bl.ch` | domain-redirects: 302 to `https://www.wundexpertinplus.com`, path kept | - | on |

**Not on the cluster** (proxied, never reach Traefik):

| Name | Serves | HTTPS |
|---|---|---|
| `d3strukt0r.dev`, `www.d3strukt0r.dev` | Cloudflare Worker (`100::`) | on |
| `robines.space`, `www.robines.space` | Cloudflare Worker (`100::`) - the live portfolio | on |
| `wundexpertinplus.com`, `www.wundexpertinplus.com` | Cloudflare Worker (`100::`) | on |

`rubyn.li` and `sponte.me` have no web records (mail only). Checked against the live cluster
with:

```sh
kubectl --context d3strukt0r-prod-admin get ingress -A -o json | jq -r '.items[] | .metadata.namespace as $n | .spec.rules[].host + " " + $n' | sort
kubectl --context d3strukt0r-prod-admin get ingressroute -A -o json | jq -r '.items[] | .metadata.namespace + " " + ([.spec.routes[].match] | join(" | "))'
```

### CAA: only Let's Encrypt

Every zone has `0 issue "letsencrypt.org"` and `0 issuewild "letsencrypt.org"`
(`records_caa.tf`), since every certificate issued for these names comes from Let's Encrypt
- GitHub Pages and cert-manager. Cloudflare's edge certificates
come from Google Trust Services and SSL.com (crt.sh showed nothing else in use when this was
set); **Cloudflare adds CAA records for its own CAs automatically** once a zone has any, and
hides them from the dashboard and API, so they never appear as drift - after the apply that
was `comodoca.com`, `digicert.com`, `pki.goog` and `ssl.com`, `issue` and `issuewild` each.
`dig CAA <zone> @1.1.1.1` shows the full set. A new certificate source using another CA needs that CA added here first.

### Records Cloudflare owns but OpenTofu now tracks

Six AAAA records point at `100::` with `meta.origin_worker_id` set and
`meta.read_only = true` - `d3strukt0r.dev` apex and www,
`robines.space` apex and www, `wundexpertinplus.com` apex and www. Cloudflare creates
and maintains these for Workers routes. They imported cleanly, but if a Worker route
changes Cloudflare rewrites them and a plan will report drift that nothing in this repo
caused. Do not "fix" that drift blindly - check the Workers config first.

**`_acme-challenge` records are never imported.** They are DNS-01 challenge tokens: an ACME
client creates one, Let's Encrypt reads it once, and the client should delete it again. Two
leftovers for `portainer.d3strukt0r.dev` (from 2024-05-17 and 2026-08-31) had been imported
to keep the plan clean and were then deleted on purpose. cert-manager now creates and removes
these records itself (see [`kubernetes/components/cert-manager/README.md`](../../kubernetes/components/cert-manager/README.md));
OpenTofu must not track them.

## Decisions

- [0033](../../docs/adr/0033-own-dns-eventually.md) Authoritative DNS: Cloudflare while its proxy
  is used, own DNS once it goes
- [0036](../../docs/adr/0036-ipv4-only-cluster.md) IPv6 on a k3s cluster in a Hetzner private
  network: single-stack IPv4, IPv6 accepted at Traefik
- [0042](../../docs/adr/0042-ingress-on-host-network.md) Getting IPv4 and IPv6 traffic to
  Traefik: host network on ingress nodes, DNS across them
- [0043](../../docs/adr/0043-certificates-dns-01.md) TLS certificates including internal names and
  wildcards: Let's Encrypt over DNS-01, CAA limited to it
- [0044](../../docs/adr/0044-domains-registrar-and-dns.md) Domains and DNS as code across a
  registrar without a readable API: registrar checked, zones in OpenTofu per account
- [0080](../../docs/adr/0080-postal-for-app-mail.md) Apps' outgoing mail without a hosted relay's
  limits: Postal, mailomat only as a bridge

## Runbooks

### Running it

Two API tokens, one per account, from <https://dash.cloudflare.com/profile/api-tokens>.
Each needs Zone/Zone **Read**, Zone/DNS **Edit**, Zone/Zone Settings **Edit**, and its
zone resources scoped to `All zones from an account` - not `All zones`, which would
reach both accounts and make the split meaningless. The personal token also has
Zone/Analytics **Read**, for reading zone analytics through the GraphQL API (for example
which names Cloudflare's SSL/TLS crawler, user agent `SSLDetector`, reached); OpenTofu
does not need it.

Both go in `cloudflare/terraform.tfvars`.

```sh
cd tofu/cloudflare
tofu init
tofu plan
```

The provider's own `CLOUDFLARE_API_TOKEN` variable is intentionally unused - with two
accounts, one implicit token would authenticate against whichever it happens to belong
to.

### Adding a domain to a shared record set

A domain that gets mailomat, addy, no mail or its apex on the cluster is one map entry in the
set's file ("Where the records are"); no resource block is written:

- **mailomat**: an entry in `local.mailomat_domains` with `dkim` = the `p=` value of the key
  mailomat shows (after setting the domain up there, "Sending through mailomat"). An arepazo-account
  zone lands in `mailomat_arepazo` by itself.
- **addy**: an entry in `local.addy_domains` with `verify` = the `aa-verify=` token addy shows,
  `comments = true`; its DMARC record goes into the zone's own file.
- **no mail**: the domain in `local.no_mail_domains`.
- **apex on the cluster**: an entry in `local.cluster_apexes` with `www = true` where something
  serves `www.` too, and a row in "Names and what serves them".

The plan then shows only the new records being added. A record that already exists in Cloudflare
is adopted with an `import` block in `imports.tf` whose `to` is the new instance
(`cloudflare_dns_record.addy["<domain> dk1"]`).

### Regenerating from Cloudflare

`scripts/generate.sh` dumps HCL and import blocks for every zone in both accounts into
`generated/`, using [cf-terraforming](https://github.com/cloudflare/cf-terraforming)
(`brew install cf-terraforming`). Useful when adopting a new zone.

That output is raw material, not something to use directly: it names every resource
`terraform_managed_resource_<id>`, omits the `provider` attribute this module requires,
and Cloudflare themselves note that generated resources do not always pass
`terraform validate`. `generated/` is gitignored and is a subdirectory, so OpenTofu
never parses it.
