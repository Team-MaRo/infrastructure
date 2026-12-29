# arepazo

## Purpose

The WooCommerce shop at `https://www.arepazo.ch` (`arepazo.ch` redirects there;
`kubernetes/clusters/prod/arepazo.yaml`, namespace `arepazo`). Moved from prod-old, where it ran
under Docker Compose from images of its own (`d3strukt0r/arepazo`, 2024), with every later
WordPress and plugin update living only in the container. Its shop data - orders, customers,
invoices - is personal data.

It is the WordPress chart ([`../../charts/wordpress/README.md`](../../charts/wordpress/README.md):
what runs, the design, the runbooks) with the values in `values.yaml`. The database is `arepazo`
in the shared MariaDB, the uploads are in the bucket `d3strukt0r-prod-arepazo`
(`tofu/objectstorage`); WP-Cron runs WooCommerce's Action Scheduler.

## Design

### What is particular to it

- **Private files never reach the proxy.** WooCommerce and its plugins keep files under uploads
  that must not be public: the invoice PDFs (`wpo_wcpdf_*`), protected downloads
  (`woocommerce_uploads`), Contact Form 7's temporary uploads (`wpcf7_uploads`) and WPForms'
  cache (`wpforms/cache`). WooCommerce's logs no longer go there ([chart README,
  "WooCommerce"](../../charts/wordpress/README.md#woocommerce)), and the old server's leftovers
  (Facebook's catalog exports from 2017, a removed file manager's folder, old logs and GeoIP files)
  were deleted from the bucket on 2026-11-05. Their `.htaccess` files work only under Apache -
  prod-old's nginx ignored them; here nginx refuses them (403) before the proxy sees the request.
  WordPress reads them itself through S3-Uploads. A plugin that adds such a directory needs it added
  to `nginx.deniedUploadPaths` in `values.yaml`.
- **More memory.** prod-old's php-fpm was OOM-killed at 280M. The php-fpm container's limit is
  the one its pool is sized against (next bullet): under real traffic all workers
  (`pm.max_children`) run at once - 512Mi was OOM-killed twice with five right after the switch
  (2026-10-04). wp-cli in the init container loads WooCommerce's admin code and crashes at 128M,
  so it runs with a far higher `memory_limit` (`wpCli.memoryLimit`) in a container that exits once
  the site is assembled. It sets a request: without one the limit would count as one, and a pod
  keeps its largest init container's request booked on the node for its whole life. The values,
  their measurements and the request rule
  ([`../kyverno/README.md`](../kyverno/README.md#default-resources)) are in
  [`values.yaml`](values.yaml).
- **Six workers, sized from the memory limit** (`phpFpm` in [`values.yaml`](values.yaml), the
  arithmetic in its comment): `(limit - opcache - master - headroom) / memory per worker`, one
  fewer so a heavy request (an export, up to `memory_limit`) still fits beside the others; two
  heavy requests at once would not. The memory per worker is its own, not the RSS `ps` shows:
  every worker's RSS includes the opcache (shared once), which made them look 225 MB each with
  the former 128M opcache. The image's five were taken by a single `/wp-admin/`
  load (2026-10-18): Jetpack, Yoast and admin-ajax fire ~17 requests at once, each 1.5-9 s and
  mostly waiting on wordpress.com and the database - five busy workers used 1.65 of the node's 4
  cores. `pm` stays `dynamic` (2-4 idle), so an idle count of 0 still means a full pool; a worker
  restarts after 500 requests (`pm.max_requests`) against plugins' memory leaks. To recompute,
  read the workers' own memory and the pool's peak:
  `kubectl --context d3strukt0r-prod-admin -n arepazo exec deploy/web -c php-fpm -- sh -c 'grep RssAnon /proc/[0-9]*/status'`
  and `phpfpm_memory_peak{namespace="arepazo"}` in Prometheus; raise the limit before the count.
  rubynnn-portfolio keeps the image's five - it has never filled them.
- **A 64 MB interned strings buffer** (`phpIni` in `values.yaml`), twice the chart's: the shop's
  plugins filled 32 MB to 94 % within a day of the 256 MB opcache, still rising (2026-10-23). It is
  part of the opcache's 256 MB, of which the site used 183, so the pod needs no more memory.
- **Slow requests.** Every page PHP renders takes about 3 s, on prod-old as here (WooCommerce,
  Jetpack, Yoast and a dozen more plugins) - the reason for the chart's patient probes ([chart
  README, "Runtime"](../../charts/wordpress/README.md#runtime)). Anonymous visitors would get
  most pages from the chart's page cache (Varnish); cart, checkout and logged-in visitors still
  wait for PHP. The page cache is off since 2026-11-05 while PHP's own cost is measured
  (`pageCache.enabled`).
- **Plugins**: what the shop uses. prod-old's others were removed on 2026-10-22: the inactive
  ones, plugins closed on wordpress.org (Timber - no theme calls it -, the WooCommerce blocks
  plugin, YITH Advanced Reviews), LiteSpeed Cache (needs a LiteSpeed server), Loginizer (Jetpack's
  protect module blocks login attacks; Loginizer's own page rewrote its statistics once per old
  hour and took the shop down for minutes on 2026-10-22), Duplicator, Disqus (no comments),
  Homepage Control (Storefront only), EditorsKit (abandoned), Coupon Shortcodes, YITH's installer
  kit, PayPal Payments (Braintree takes PayPal), Request a Quote and EU VAT Compliance (the shop
  sells only in Switzerland). Jetpack Protect and Boost stay, as on every site ([chart
  README](../../charts/wordpress/README.md#design)).
- **The slow spell of 2026-10-11**: from 03:30 to 06:00 every request took 6-9 s while the pod,
  the node and MariaDB were idle; the liveness probe, then through WordPress, restarted nginx 19
  times and turned a slow shop into a dead one (503), until PHP recovered by itself. Since then
  liveness asks nginx alone, and the cause still unknown, php-fpm keeps a slow log (both the
  chart's: [README, "Runtime"](../../charts/wordpress/README.md#runtime) and
  ["A slow log"](../../charts/wordpress/README.md#design)) -
  `{namespace="arepazo", container="php-fpm"} |= "slow"` in Grafana's Explore.
- **Object cache in valkey-cache, database 2** (since 2026-10-20; the chart's "An object cache in
  valkey-cache"): before it, loading WordPress alone took 834 database queries, and every page
  1.5-2 s.
- **Counted in Matomo** (site 1, since 2026-10-23; [the chart's "Web
  analytics"](../../charts/wordpress/README.md#web-analytics), the consent banner included); orders
  reported from the server with the token of Matomo's user `arepazo-tracking`. It replaced Google
  Analytics the same day:
  MonsterInsights and Google Analytics for WooCommerce were deactivated, their options, table and
  scheduled tasks deleted by hand (their own uninstall fails outside wp-admin), and they left the
  plugin list. Matomo's orders and revenue are checked against WooCommerce's own reports; the
  history is in Matomo too ([Matomo's README, "Google Analytics
  history"](../matomo/README.md#google-analytics-history)), Matomo's own visits from tracking and
  the nginx log for the first days; Matomo drops the URL
  parameter `key` here, the order key in WooCommerce's thank-you URLs. **Reports in wp-admin** from
  Connect Matomo, with Matomo's user `arepazo-reports` (1Password
  [`Matomo | Prod | arepazo-reports`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=6swvhnxx6ohlzfsrnvi7nfbbz4&h=my.1password.com)).
- **Login through Zitadel** (since 2026-10-21; the chart's "Login through Zitadel" and
  "Registration in Zitadel"): the project "Arepazo" in `tofu/zitadel`, granted to the
  organisation `Arepazo`, where the shop's people are - its owner, who owns the shop and that
  organisation and gives his staff their roles there (`arepazo:administrator`,
  `arepazo:shop_manager`), and the customers. **Customers register in Zitadel** ("Create an
  account" on the login page and on My account; WooCommerce's own registration is off) and get
  `arepazo:customer` from the registration webhook ([`components/zitadel`
  README](../zitadel/README.md#design), "Registration"); their first login creates their WordPress
  account. Logging out returns to the login page (from wp-admin) or to My account, `/mein-konto/`
  (WooCommerce's logout); the app lists both, since Zitadel refuses any other address - a translated
  My account page needs its address added to `extra_post_logout_paths` of arepazo's entry in
  `project_wordpress_sites.tf`. The user's own account `D3strukt0r` is linked to his Zitadel user
  by hand. **Break-glass: the local `admin`**
  (`info@arepazo.ch`, an address no Zitadel user has), its password in 1Password
  [`Arepazo CMS | Prod | Admin`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=5aankgyeyucb7h6wrqk4qegxoa&h=my.1password.com).
- **Content through Claude** (since 2026-10-22; the chart's "Content through Claude"): pages,
  posts and products, as one's own WordPress user - a customer can write nothing. The app
  `arepazo-claude` in `tofu/zitadel`. claude.ai / Claude Desktop: Add custom connector, URL
  `https://www.arepazo.ch/wp-json/mcp/mcp-adapter-default-server`, "Use your own OAuth client"
  with client ID `396201383935607172`, no secret. Claude Code:

  ```shell
  claude mcp add --transport http --scope user --client-id 396201383935607172 --callback-port 33418 arepazo https://www.arepazo.ch/wp-json/mcp/mcp-adapter-default-server
  ```
- **Three languages.** wp-admin runs in `de_CH`, the shop in German, English and Spanish
  (Polylang); the init container installs `de_CH`, `de_DE` and `es_ES` for core, plugins and
  themes.
- **No Content-Security-Policy**: checkout embeds the payment providers' frames (Braintree,
  PayPal).
- **Mail through mailomat** (since 2026-10-18; from 2024-06 until then nothing went out - the old
  SMTP account's login was refused). The website's mail - order confirmations, password resets,
  contact forms, whatever it sends - leaves through mailomat's SMTP user
  `web@mailomat.arepazo.ch` (`smtp.mailomat.cloud:587`, STARTTLS), set by WP Mail SMTP's
  `WPMS_*` constants in `WORDPRESS_CONFIG_EXTRA`, so wp-admin shows the connection greyed out;
  the sender stays wp-admin's (`Arepazo <info@arepazo.ch>`). The domain's own mail stays at
  Microsoft 365; mailomat signs as `mailomat.arepazo.ch`, which DMARC's relaxed alignment counts
  for `arepazo.ch` ([`../../../tofu/cloudflare/README.md`,
  "Sending through mailomat"](../../../tofu/cloudflare/README.md#sending-through-mailomat)). Its
  SMTP user's guard and the shared sending limit are the chart's ["Mail through
  mailomat"](../../charts/wordpress/README.md#design).
  - **An order sends about three mails** (to the customer, to the shop, on completion).
  - **The invoice PDF goes along as an attachment**: mailomat allows attachments on FREE (to
    test every feature, support ticket #1972, 2026-10) but not on LITE - only from PRO. If they
    are ever refused, switch the invoice plugin (WooCommerce → PDF Invoices) from attaching to a
    download link. Which emails carry it is the plugin's setting in wp-admin ("Attach to").
    Until 2026-12-10 it was silently dropped, since the PDF was written to the bucket (chart
    README, "Invoice PDFs are attached from the pod").
- **Not migrated**: the `arepazo.d3strukt0r.dev` name (a redirect) and prod-old's public
  phpMyAdmin - the shared one is behind Zitadel.

### Secrets

| OpenBao | Fields | From |
|---|---|---|
| `secret/arepazo` | `auth-key`, `secure-auth-key`, `logged-in-key`, `nonce-key`, `auth-salt`, `secure-auth-salt`, `logged-in-salt`, `nonce-salt` (prod-old's, so logins survived the move) | 1Password [`Arepazo CMS \| Prod \| App`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=m5jimwowtt7z3zzkbldyzwpxsi&h=my.1password.com) |
| `secret/mariadb-apps/arepazo` | `password` | 1Password [`MariaDB \| Prod \| arepazo`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=373ezgwhdppj4dsxghr3aqcxpa&h=my.1password.com) |
| `secret/arepazo-s3` | `access-key`, `secret-key` (read and write) | 1Password [`Hetzner \| S3 \| prod arepazo`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=t6onf7inzynbh6oqvdggcrdzoy&h=my.1password.com) |
| `secret/arepazo-uploads-proxy-s3` | `access-key`, `secret-key` (read only) | 1Password [`Hetzner \| S3 \| prod arepazo uploads-proxy`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=gs5mn5w3sfbqsljokq3ukhjtjy&h=my.1password.com) |
| `secret/valkey-apps/arepazo` | `password` (its user in valkey-cache) | 1Password [`Valkey \| Prod \| arepazo`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=liu2kovgpq7s6kuyhkpfrytnhm&h=my.1password.com) |
| `secret/arepazo-oidc` | `client-secret` (its app in Zitadel) | 1Password [`Zitadel \| Prod \| arepazo`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=f2tzxffbdlwbr2ya5v7t45oid4&h=my.1password.com) |
| `secret/arepazo-mailomat` | `username`, `password` (the SMTP user at mailomat), `api-token` (its domain's API token, for mailomat-watch) | 1Password [`Mailomat \| Prod \| arepazo`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=6ietzpx5jygsojtd5fiflvdlee&h=my.1password.com) (an E-Mail item, SMTP section; the token in its API section) |
| `secret/arepazo-matomo` | `token` (the Matomo user that may only write to site 1, for the orders) | 1Password [`Matomo \| Prod \| arepazo-tracking`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=ft6waub64jf4u7mlxpvdegwo3q&h=my.1password.com) |

A changed value arrives by External Secrets' refresh, or at once with force-sync ("Using it" in
[`../external-secrets/README.md`](../external-secrets/README.md#using-it)); Reloader then restarts
the pod (`components/reloader`).

## Decisions

- [0024](../../../docs/adr/0024-own-charts-official-images.md) Charts and images: own chart for
  repeated apps, the project's official images over rebundles
- [0069](../../../docs/adr/0069-wordpress-logins-via-sso.md) Linking identity-provider users to
  app accounts: by user ID, never by email
- [0070](../../../docs/adr/0070-matomo-replaces-google-analytics.md) Counting visitors without
  Google: one Matomo instance for every site
- [0071](../../../docs/adr/0071-claude-edits-sites-over-mcp.md) An AI agent editing the WordPress
  sites: Claude over MCP, logged in through Single Sign-On
- [0080](../../../docs/adr/0080-postal-for-app-mail.md) Apps' outgoing mail without a hosted
  relay's limits: Postal, mailomat only as a bridge

**No second factor required in the Zitadel organisation Arepazo** (user decision, 2026-11-20):
the shop's customers log in there; for the owner a second factor is voluntary.

**DMARC `p=none` for `arepazo.ch`, with reports for a while** (user decision 2026-12-09; before,
no record at all, decided by 2026-11-20). Without a record Gmail called the shop's mail "DMARC:
FAIL" and hid its images. The domain's own mail leaves through Microsoft 365, which signs no DKIM
for it yet (the `selector1`/`selector2` CNAMEs are missing), so that mail aligns by SPF alone
(`include:spf.protection.outlook.com`); mailomat's aligns through its DKIM (`mailomat.arepazo.ch`).
`p=none` asks receivers to act on nothing, so a mail that fails is treated as before. Nobody here
can see Microsoft 365's side, so the record asks for aggregate reports (`rua`) to
`dmarc-arepazo@d3strukt0r.dev` (`tofu/cloudflare/records_arepazo_ch.tf`): they show which servers
send as `arepazo.ch` and whether they pass. Temporary - once two weeks of reports show every
legitimate sender passing, `rua` and its record in `d3strukt0r.dev` go and `p=none` stays.
`p=quarantine` only once the owner turns on DKIM in Microsoft 365 and agrees.

## Runbooks

### Checking it

```shell
helm template arepazo kubernetes/charts/wordpress -n arepazo -f kubernetes/components/arepazo/values.yaml
kubectl --context d3strukt0r-prod-admin -n arepazo get pods,cronjobs,jobs,externalsecrets,certificates,ingress
kubectl --context d3strukt0r-prod-admin -n mariadb get databases.k8s.mariadb.com,users.k8s.mariadb.com,grants.k8s.mariadb.com arepazo
kubectl --context d3strukt0r-prod-admin -n arepazo logs deploy/web -c plugins
```
