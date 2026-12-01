# wundexpertinplus

## Purpose

The old WordPress site of Wund Expertin Plus, public at `https://old.wundexpertinplus.com`
(`kubernetes/clusters/prod/wundexpertinplus.yaml`, namespace `wundexpertinplus`).
`wundexpertinplus.com` and `www.wundexpertinplus.com` are a Cloudflare Worker - the live site, a
rebuild in its own repository - and have nothing to do with this. It ran on prod-old under Docker
Compose until 2026-05-19 and came back from that day's database backup and the uploads kept in
`server-config`.

## Context

It is the WordPress chart ([`../../charts/wordpress/README.md`](../../charts/wordpress/README.md):
what runs, the design, the runbooks) with the values in `values.yaml`.

The database is `wundexpertinplus` in the shared MariaDB, the uploads are in the bucket
`d3strukt0r-prod-wundexpertinplus` (`tofu/objectstorage`).

## Design

### As it was

- **Its own address, `old.wundexpertinplus.com`.** The content's URLs were rewritten from
  `www.wundexpertinplus.com` at the import ("Bringing it back" under "Runbooks"), and those still
  naming `www.wundexpertinplus.ch` - the profile picture on Home, the privacy policy's address,
  Yoast's and Jetpack's logo URLs, `admin`'s e-mail - on 2026-11-24, once that domain had become a
  redirect; the posts' GUIDs keep it, as WordPress wants. On prod-old the site also answered on
  `wundexpertinplus.ch` and `wundexpertin-bl.ch`, and on `wundexpertinplus.d3strukt0r.dev` (now
  GitHub Pages); the two `.ch` domains redirect to the live site since 2026-11-23
  (`kubernetes/components/domain-redirects`, their history in `tofu/cloudflare/README.md`). The
  admin address, `cms@wundexpertinplus.com`, receives no mail (the domain has no MX), like the
  contact form's recipient; a change to `cms@wundexpertinplus.ch` that was left waiting for its
  confirmation was cancelled on 2026-11-23.
- **The theme prod-old had active** (Customify), at the latest release from wordpress.org, language
  `de_CH`; Polylang's languages (only German) are in the database.
- **Plugins**: what the site uses - Polylang, Yoast SEO, WPForms Lite, WP Mail SMTP, Jetpack -
  at their latest releases (prod-old's were from 2024, Jetpack 13.7). prod-old's others were removed
  on 2026-11-23, each deactivated and its data deleted first ([chart README,
  "Plugins"](../../charts/wordpress/README.md#plugins)): Bulk Delete, Duplicator and WordPress
  Importer (tools; backups are MariaDB's and the bucket's), MonsterInsights (Google Analytics, which
  is gone; Matomo to come) and Loginizer (Jetpack's Protect guards the login). What their uninstall
  routines left - MonsterInsights' options, cache table and cron hooks - went by hand, together with
  the 211 options and two tables LiteSpeed Cache had left years before (among them an old Cloudflare
  token, revoked long since).
- **Keys and salts are prod-old's**, so its stored sessions and password hashes stay valid. Its
  three administrators: `admin` is the local break-glass account and gets a new password from
  1Password at the import (step 5 of "Bringing it back" under "Runbooks"); `D3strukt0r` is linked to
  Zitadel with the site's Zitadel login ("Login through Zitadel" below); `stephan.buergi`, the
  owner's, keeps its own password.
- **The content is the owner's** (2026-11-23): every page, upload and menu item prod-old had under
  `admin` belongs to `stephan.buergi`, so the break-glass account appears nowhere public. Its
  public name is not its login: slug `inhaber`, display name "Stephan" - the user list
  (`/wp-json/wp/v2/users`) and author pages would otherwise hand out the login of an account that
  logs in with a password.
- **Jetpack's modules as on the other sites** (2026-11-23): Protect (brute force, firewall,
  account protection), Monitor, Activity Log, Backup, Blocks, Notifications, JSON API, Site
  Verification stay; Secure Sign On (a way in past Zitadel), Stats, Blaze, AI, Newsletter, the
  image and asset CDNs (visitors would load from WordPress.com), comments and the blog extras
  were switched off. The CDNs' switches did not save in wp-admin; `Jetpack::deactivate_module()`
  through `php -r` did. Jetpack is connected to WordPress.com afresh, as
  `old.wundexpertinplus.com` (not as prod-old's site of `www.`).
- **Counted in Matomo** (site 4, since 2026-11-23; the chart's "Web analytics"): cookieless for
  everyone, with cookies for whoever allows statistics in the WPConsent banner
  (`wpconsent-cookies-banner-privacy-suite` with `wp-consent-api`), set up as rubynnn-portfolio's
  (2026-11-23: its German texts, the categories Notwendig/Statistik/Marketing, the service Matomo
  with its three cookies, the WordPress cookies, the page "Cookie-Richtlinie" - all in the database;
  rubynnn-portfolio's X/Twitter service left out). Site 4 is the one Google Analytics' history went into
  ([Matomo's README, "Google Analytics history"](../matomo/README.md#google-analytics-history)); it
  keeps `https://wundexpertinplus.com` as its address, with `https://old.wundexpertinplus.com` added
  as a second one, and e-commerce switched off (no shop). **Reports in wp-admin** come from Connect
  Matomo, set up as the chart's "Web analytics" describes, with site 4 and the token of Matomo's
  user `wundexpertinplus-reports` (**view** on site 4 only, 1Password
  [`Matomo | Prod | wundexpertinplus-reports`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=435kagemljc7i3fazb227vpou4&h=my.1password.com)).
- **Jetpack Protect and Boost**, as on every site
  ([chart README, "Design"](../../charts/wordpress/README.md#design)).
- **Every table in `utf8mb4_unicode_520_ci`** since 2026-11-23, as on every site (chart README,
  the database's collation): 14 tables were still three-byte `utf8mb3`, from the original install
  at the old hosting (the core tables, WordPress converts them only on upgrades across 4.2) and
  from Yoast.
- **Mail leaves through mailomat** (`web@mailomat.wundexpertinplus.com`): the chart's constants
  override WP Mail SMTP's stored settings, which still name prod-old's provider.
- **Login through Zitadel** (the project "Wund Expertin Plus" in `tofu/zitadel`,
  `project_wundexpertinplus.tf`), with the button first on `wp-login.php`; `D3strukt0r` is linked
  to its Zitadel user and has only a random password nobody knows ([chart README, "Linking an
  existing account"](../../charts/wordpress/README.md#linking-an-existing-account)). The break-glass
  `admin` and `stephan.buergi` keep the form; the owner's account stays a local one with its own
  password (decided 2026-11-23).
- **No object cache** (decided 2026-11-23): seven pages gain little from one, and the site shows
  how a WordPress site runs without it. It can get one later like the other sites (the chart's
  `objectCache`).
- **Content through Claude** (since 2026-11-23; the chart's "Content through Claude"): the app
  `wundexpertinplus-claude` in `tofu/zitadel`. claude.ai / Claude Desktop: Add custom connector, URL
  `https://old.wundexpertinplus.com/wp-json/mcp/mcp-adapter-default-server`, "Use your own OAuth
  client" with client ID `400934183486161647`, no secret. Only a Zitadel user linked to a WordPress
  account gets in, so `stephan.buergi` cannot. A page Claude creates is authored by whoever
  connected it (on 2026-12-01 `D3strukt0r`) and puts that account back into the public user list:
  set its author to Stephan afterwards (wp-admin → the page → Autor); edits keep the author. Claude
  Code:

  ```shell
  claude mcp add --transport http --scope user --client-id 400934183486161647 --callback-port 33418 wundexpertinplus https://old.wundexpertinplus.com/wp-json/mcp/mcp-adapter-default-server
  ```

### Secrets

| OpenBao | Fields | From |
|---|---|---|
| `secret/wundexpertinplus` | `auth-key`, `secure-auth-key`, `logged-in-key`, `nonce-key`, `auth-salt`, `secure-auth-salt`, `logged-in-salt`, `nonce-salt` (prod-old's) | 1Password [`Wund Expertin Plus CMS \| Prod \| App`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=6uuspv364f2hs7apwlmevbcujy&h=my.1password.com) |
| `secret/mariadb-apps/wundexpertinplus` | `password` | 1Password [`MariaDB \| Prod \| wundexpertinplus`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=iuehqp5c4rhsnawqp5zhvjwgty&h=my.1password.com) |
| `secret/wundexpertinplus-s3` | `access-key`, `secret-key` (read and write) | 1Password [`Hetzner \| S3 \| prod wundexpertinplus`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=zyx2nlhgljreoo2fsjin3asxde&h=my.1password.com) |
| `secret/wundexpertinplus-uploads-proxy-s3` | `access-key`, `secret-key` (read only) | 1Password [`Hetzner \| S3 \| prod wundexpertinplus uploads-proxy`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=efxryvkeefiviz5rcpdtufguye&h=my.1password.com) |
| `secret/wundexpertinplus-oidc` | `client-secret` (its app in Zitadel) | 1Password [`Zitadel \| Prod \| wundexpertinplus`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=2kjoqiwcmo6dtdyuseajil6ymm&h=my.1password.com) |
| `secret/wundexpertinplus-mailomat` | `username`, `password` (the SMTP user at mailomat), `api-token` (its domain's API token, for mailomat-watch) | 1Password [`Mailomat \| Prod \| wundexpertinplus`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=2nr3n556yfo6aejcrmfqdzgaom&h=my.1password.com) (an E-Mail item, SMTP section; the token in its API section) |

## Decisions

- [0024](../../../docs/adr/0024-own-charts-official-images.md) Charts and images: own chart for
  repeated apps, the project's official images over rebundles
- [0069](../../../docs/adr/0069-wordpress-logins-via-sso.md) Linking identity-provider users to app
  accounts: by user ID, never by email
- [0070](../../../docs/adr/0070-matomo-replaces-google-analytics.md) Counting visitors without
  Google: one Matomo instance for every site
- [0071](../../../docs/adr/0071-claude-edits-sites-over-mcp.md) An AI agent editing the WordPress
  sites: Claude over MCP, logged in through Single Sign-On
- [0080](../../../docs/adr/0080-postal-for-app-mail.md) Apps' outgoing mail without a hosted relay's
  limits: Postal, mailomat only as a bridge

## Runbooks

### Bringing it back (done once, 2026-11-23)

From the gitignored data in `~/Projects/server-config`. The site was deployed first; WordPress
answers with its installer until the database is in.

1. **The database**, checked and imported into the primary, with the address rewritten on the
   way. `www.` and `old.` are the same length, so a plain replacement keeps WordPress's
   serialized options valid (their stored lengths do not change) - with a different length it
   would need WP-CLI's `search-replace`:

   ```sh
   cd ~/Projects/server-config/spaces/db-backup-d3strukt0r/prod/wundexpertinplus
   shasum -a 1 -c mariadb_db_db_20260519-181254.sql.gz.sha1
   primary=$(kubectl --context d3strukt0r-prod-admin -n mariadb get mariadb mariadb -o jsonpath='{.status.currentPrimary}')
   gunzip -c mariadb_db_db_20260519-181254.sql.gz | sed 's/www\.wundexpertinplus\.com/old.wundexpertinplus.com/g' \
     | kubectl --context d3strukt0r-prod-admin -n mariadb exec -i "$primary" -c mariadb -- sh -c 'mariadb -uroot -p"$MARIADB_ROOT_PASSWORD" wundexpertinplus'
   ```

2. **The uploads** into the bucket, without WPForms' cache (not earlier than 15 minutes after the
   bucket's apply, `tofu/objectstorage/README.md`):

   ```sh
   aws --profile d3strukt0r-hetzner --endpoint-url https://nbg1.your-objectstorage.com s3 sync \
     ~/Projects/server-config/digitalocean/prod/wundexpertinplus/uploads/ s3://d3strukt0r-prod-wundexpertinplus/uploads/ \
     --exclude 'wpforms/cache/*'
   ```

3. **A restart**, so the init containers update the database to the current WordPress
   (`wp core update-db`) and load the language packs:
   `kubectl --context d3strukt0r-prod-admin -n wundexpertinplus rollout restart deployment web`.

4. **In wp-admin**: Einstellungen → Lesen → "Suchmaschinen davon abhalten, diese Website zu
   indexieren" on - an archive under a second name must not compete with the live site in search
   engines.

5. **A new password for the break-glass `admin`**, generated in its existing 1Password item
   (which also gets the new address) and piped into WordPress (never on a command line); it also
   ends every open session of `admin`:

   ```sh
   op item edit 'Wund Expertin Plus CMS | Prod | Admin' --account my.1password.com --generate-password='letters,digits,symbols,20' --url https://old.wundexpertinplus.com/wp-login.php >/dev/null
   op item get 'Wund Expertin Plus CMS | Prod | Admin' --account my.1password.com --fields password --reveal \
     | kubectl --context d3strukt0r-prod-admin -n wundexpertinplus exec -i deploy/web -c php-fpm -- php -r 'require "/var/www/html/wp-load.php"; $u = get_user_by("login", "admin"); wp_set_password(trim(stream_get_contents(STDIN)), $u->ID); echo "ok\n";'
   ```
