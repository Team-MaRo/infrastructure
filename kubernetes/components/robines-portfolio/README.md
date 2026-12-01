# robines-portfolio

## Purpose

The old WordPress portfolio, public at `https://old.robines.space`
(`kubernetes/clusters/prod/robines-portfolio.yaml`, namespace `robines-portfolio`). `robines.space`
and `www.robines.space` are a Cloudflare Worker - the live site - and have nothing to do with
this. Moved from prod-old, where it ran under Docker Compose with the whole web root on a bind
mount and plugins installed through wp-admin.

## Context

It is the WordPress chart ([`../../charts/wordpress/README.md`](../../charts/wordpress/README.md):
what runs, the design, the runbooks) with the values in `values.yaml`.

The database is `robines_portfolio` in the shared MariaDB, the uploads are in the bucket
`d3strukt0r-prod-robines-portfolio` (`tofu/objectstorage`).

## Design

### What is particular to it

- **Its own address, `old.robines.space`.** The URLs in the content were rewritten from
  `robines.space` at the move.
- **Plugins**: what the site uses. prod-old's others were removed on 2026-10-22: the inactive ones
  (Greenshift, UserFeedback, phpinfo), Duplicator (backups are MariaDB's and the bucket's),
  Cloudflare (Cloudflare does not cache the pages), Font Awesome and Use Any Font (no icon or font
  of theirs in use; fonts come from WordPress' Font Library) and Block for Mailchimp (no form of
  it on any page). Not carried over: the premium theme `mintraro-pro`, inactive and not on
  wordpress.org. Jetpack stays; Protect and Boost as on every site
  ([chart README, "Design"](../../charts/wordpress/README.md#design)). Jetpack works only once
  the site is connected to WordPress.com in wp-admin. Yoast SEO took over from All in One SEO on
  2026-10-22, as on the other sites (comparison 2026-10-22: AIOSEO calls its vendor daily with
  the site's address and no switch to stop it, had two unauthenticated vulnerabilities in October
  2026 and has no Polylang support); its settings came over with Yoast's import (no page had
  fields of its own, only templates); the page description template became `%%excerpt%%`, since
  the imported `%%post_content%%` is not shortened by Yoast.
- **`de_CH`**: the site runs in Swiss German; its language packs are installed at every start.
- **Object cache in valkey-cache, database 1** (since 2026-10-20; the chart's "An object cache in
  valkey-cache").
- **Login through Zitadel** (since 2026-10-20; the chart's "Login through Zitadel"): the project
  `robines-portfolio` in `tofu/zitadel`, its roles `robines-portfolio:administrator` (the user and
  the site's owner) and `robines-portfolio:editor`. The owner's account `ruby` is linked to her Zitadel
  user by hand. **Break-glass: the local `admin`** (`info@robines.space`, an address no Zitadel
  user has), its password in 1Password
  [`Robines Portfolio CMS | Prod | Admin`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=amt2kkr67jxqe5uajaz5ine34i&h=my.1password.com).
- **Content through Claude** (since 2026-10-22; the chart's "Content through Claude"): the app
  `robines-portfolio-claude` in `tofu/zitadel`. claude.ai / Claude Desktop: Add custom connector,
  URL `https://old.robines.space/wp-json/mcp/mcp-adapter-default-server`, "Use your own OAuth
  client" with client ID `396201383902118276`, no secret. Claude Code:

  ```shell
  claude mcp add --transport http --scope user --client-id 396201383902118276 --callback-port 33418 robines-portfolio https://old.robines.space/wp-json/mcp/mcp-adapter-default-server
  ```
- **A permissive Content-Security-Policy** like prod-old's, with the frames the site embeds
  (YouTube, Twitter) and Matomo's for its page overlay.
- **The chart's pool** (the image's five workers): its calculation is in
  [`values.yaml`](values.yaml); the
  five have never all been busy. To recompute, see ["Sizing the pool" in the chart's
  README](../../charts/wordpress/README.md#sizing-the-pool).
- **Watched by Gatus** ("Robines Portfolio (old)" on the status page, `components/gatus`): the
  login page - the page cache never keeps it, so a dead PHP shows at once.
- **Not for search engines.** The live site is the Worker at robines.space; this archive tells
  search engines `noindex, nofollow` (wp-admin → Settings → Reading → "Discourage search engines",
  set 2026-10-04 - in the database, not in git). Before the move its pages named robines.space as
  their address, so the rewrite to old.robines.space made them a site of their own.
- **Mail through mailomat** (since 2026-10-18; before, WP Mail SMTP was on PHP's `mail()`, which
  needs a local `sendmail` the image does not have, so nothing went out - on prod-old neither).
  Password resets and form notifications (WPForms, Gutena Forms) leave through mailomat's SMTP
  user `web@mailomat.robines.space`; the sender stays wp-admin's (`info@robines.space`). The
  domain's own mail stays at addy; mailomat signs as `mailomat.robines.space`, which counts for
  `robines.space` since its DMARC record is relaxed
  ([`../../../tofu/cloudflare/README.md`, "Sending through
  mailomat"](../../../tofu/cloudflare/README.md#sending-through-mailomat)). No IP restriction on the
  SMTP user: the password is its only guard. The mailomat plan's 200 mails a month are shared with
  the other sites ([`../arepazo/README.md`](../arepazo/README.md)).
- **Counted in Matomo** (site 2, since 2026-10-23; [the chart's "Web
  analytics"](../../charts/wordpress/README.md#web-analytics)): cookieless for everyone, with
  cookies for whoever allows statistics in the WPConsent banner
  (`wpconsent-cookies-banner-privacy-suite` with `wp-consent-api`). It replaced Google Analytics the
  same day: MonsterInsights was deactivated, its data deleted through "Daten löschen" (the chart's
  runbook "Plugins") and what its routine leaves by hand, and it left the plugin list; Jetpack's
  Stats, Blaze, AI and Subscriptions modules were switched off. The history is in Matomo too: Google
  Analytics' from 2025-10-14 to 2026-10-20 ([Matomo's README, "Google Analytics
  history"](../matomo/README.md#google-analytics-history)), Matomo's own visits from 2026-10-21 on.
  **Reports in wp-admin** come from Connect Matomo, set up as the chart's "Web analytics"
  describes, with site 2 and the token of Matomo's user `robines-portfolio-reports` (**view** on
  site 2 only, 1Password
  [`Matomo | Prod | robines-portfolio-reports`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=2bvamnjfc432k5yuuuzidzu3re&h=my.1password.com)).
- **Not migrated**: prod-old's Duplicator package (`wp-content/backups-dup-lite`, 222 MB, from
  2025-10-14) and the `robines-portfolio.d3strukt0r.dev` name.

### Secrets

| OpenBao | Fields | From |
|---|---|---|
| `secret/robines-portfolio` | `auth-key`, `secure-auth-key`, `logged-in-key`, `nonce-key`, `auth-salt`, `secure-auth-salt`, `logged-in-salt`, `nonce-salt` (prod-old's) | 1Password [`Robines Portfolio CMS | Prod | App`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=fkyq7sgplhkvasmf3aiwh2acge&h=my.1password.com) |
| `secret/mariadb-apps/robines-portfolio` | `password` (20 characters) | 1Password [`MariaDB | Prod | robines-portfolio`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=swneckmu7nc3tkxv5c2njudv2q&h=my.1password.com) |
| `secret/robines-portfolio-s3` | `access-key`, `secret-key` (read and write) | 1Password [`Hetzner | S3 | prod robines-portfolio`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=j3phtimnb5zbwonzf655meqrb4&h=my.1password.com) |
| `secret/robines-portfolio-uploads-proxy-s3` | `access-key`, `secret-key` (read only) | 1Password [`Hetzner | S3 | prod robines-portfolio uploads-proxy`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=3icb7ypn2ub7bk7x2yzbwhkrfm&h=my.1password.com) |
| `secret/valkey-apps/robines-portfolio` | `password` (20 characters; its user in valkey-cache) | 1Password [`Valkey | Prod | robines-portfolio`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=27cbbdterppy35hbjvjoivmmn4&h=my.1password.com) |
| `secret/robines-portfolio-oidc` | `client-secret` (its app in Zitadel) | 1Password [`Zitadel | Prod | robines-portfolio`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=p5zrexzctw27dvxg2y7e4czvla&h=my.1password.com) |
| `secret/robines-portfolio-mailomat` | `username`, `password` (the SMTP user at mailomat), `api-token` (its domain's API token, for mailomat-watch) | 1Password [`Mailomat | Prod | robines-portfolio`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=u747dsojova7eol3x2ikl3qxm4&h=my.1password.com) (an E-Mail item, SMTP section; the token in its API section) |

A changed value in OpenBao arrives by External Secrets' refresh, or at once with `force-sync`
("Using it" in [`../external-secrets/README.md`](../external-secrets/README.md#using-it)); Reloader
then restarts the pod (`components/reloader`).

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

## Runbooks

### Checking it

```shell
helm template robines-portfolio kubernetes/charts/wordpress -n robines-portfolio -f kubernetes/components/robines-portfolio/values.yaml
kubectl --context d3strukt0r-prod-admin -n robines-portfolio get pods,cronjobs,jobs,externalsecrets,certificates,ingress
kubectl --context d3strukt0r-prod-admin -n mariadb get databases.k8s.mariadb.com,users.k8s.mariadb.com,grants.k8s.mariadb.com robines-portfolio
kubectl --context d3strukt0r-prod-admin -n robines-portfolio logs deploy/web -c plugins
```
