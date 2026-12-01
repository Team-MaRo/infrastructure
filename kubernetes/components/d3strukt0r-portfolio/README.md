# d3strukt0r-portfolio

## Purpose

The WordPress portfolio at `https://old.d3strukt0r.dev`
(`kubernetes/clusters/prod/d3strukt0r-portfolio.yaml`, namespace `d3strukt0r-portfolio`).
`d3strukt0r.dev` and `www.d3strukt0r.dev` are a Cloudflare Worker - the portfolio rebuild, in its
own repository - and have nothing to do with this. Unlike the other WordPress sites it came from
nowhere: a fresh install on 2026-11-24, not a copy from prod-old.

## Context

It is the WordPress chart ([`../../charts/wordpress/README.md`](../../charts/wordpress/README.md):
what runs, the design, the runbooks) with the values in `values.yaml`.

The database is `d3strukt0r_portfolio` in the shared MariaDB, the uploads are in the bucket
`d3strukt0r-prod-d3strukt0r-portfolio` (`tofu/objectstorage`), the login is the Zitadel project
"D3strukt0r Portfolio" (`tofu/zitadel`, `project_d3strukt0r_portfolio.tf`), the name's record is
in `tofu/cloudflare`.

## Design

### What it has

- **German and English** with Polylang: English is WordPress' own language, German comes as
  `de_CH` packs. Which one is the default is set in Polylang's settings (in the database).
- **Login through Zitadel**, the button first on `wp-login.php` ([chart README, "Login through
  Zitadel"](../../charts/wordpress/README.md#login-through-zitadel)). The owner's account was never
  local: its first login through Zitadel created it, as administrator from the project role, so it
  has no password at all. `admin` is the local break-glass account, its password in 1Password
  [`D3strukt0r Portfolio CMS | Prod | Admin`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=razxvuhrdiur32yu7xsi7xtacm&h=my.1password.com),
  and WordPress' admin address `d3strukt0r-portfolio-admin@d3strukt0r.dev`.
- **Content through Claude** (the chart's "Content through Claude"): the app
  `d3strukt0r-portfolio-claude` in `tofu/zitadel`. Claude Code (tested 2026-11-24):

  ```shell
  claude mcp add --transport http --scope user --client-id 401010431017222895 --callback-port 33418 portfolio-d3strukt0r https://old.d3strukt0r.dev/wp-json/mcp/mcp-adapter-default-server
  ```

  Connect only after the permalinks are set (install step 5): Claude Code remembers the OAuth
  discovery of a failed first attempt (without permalinks `/wp-json/` answered HTML, so it fell
  back to `/authorize` on the site itself), and removing and adding the server under the same
  name does not clear that - hence the name `portfolio-d3strukt0r`.
- **Mail leaves through mailomat** as `d3strukt0r-portfolio@mailomat.d3strukt0r.dev`, a login of
  the domain Zitadel and Matomo send through too. The chart wants every mailomat site to bring
  its domain's API token to mailomat-watch, so this one brings the shared domain's token a second
  time; mailomat-watch keys tokens by domain, so the domain is still watched once.
- **Counted in Matomo** (`matomo.siteId` in [`values.yaml`](values.yaml), since 2026-11-24,
  `https://old.d3strukt0r.dev`, site search on; the chart's "Web analytics"), with WPConsent's banner and Connect Matomo's reports as on
  the other sites (Connect Matomo's view-only user `d3strukt0r-portfolio-reports`, 1Password
  [`Matomo | Prod | d3strukt0r-portfolio-reports`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=dk6u5xpx5pmcsscnx3cwbxeymy&h=my.1password.com)).
  The banner, its categories, the Matomo service, the cookies and the page "Cookie-Richtlinie"
  were set up like robines-portfolio's on 2026-11-24, plus Polylang's `pll_language` cookie. WPConsent's free version has one set of
  texts, so English visitors see the German banner too. After changing cookies by script,
  WPConsent's transients (`wpconsent_preference_cookies` and the like) need clearing, or the
  cookie table shows the old list. The banner and the cookie page link to
  `/datenschutzerklaerung/`, WordPress' privacy page renamed and filled on 2026-11-24 from
  robines-portfolio's (the same hosting, Jetpack, Matomo and login), without its embeds, with
  `D3strukt0r` and `d3strukt0r-portfolio-admin@d3strukt0r.dev` as responsible and contact - no
  surname, no postal address. Its English translation is `/en/privacy-policy/`, linked to it in
  Polylang (made through Claude, 2026-11-24); the cookie page and the banner stay German. Content the site embeds later (videos, posts
  from other platforms) needs its section added there.
- **No object cache, no page cache**, like wundexpertinplus: a small site gains little from them.
- **Hidden from search engines** (Einstellungen → Lesen) while it is being built.

### Secrets

| OpenBao | Fields | From |
|---|---|---|
| `secret/d3strukt0r-portfolio` | `auth-key`, `secure-auth-key`, `logged-in-key`, `nonce-key`, `auth-salt`, `secure-auth-salt`, `logged-in-salt`, `nonce-salt` | 1Password [`D3strukt0r Portfolio CMS \| Prod \| App`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=32xvupsw7o63vz5esnvnouf7tq&h=my.1password.com) |
| `secret/mariadb-apps/d3strukt0r-portfolio` | `password` | 1Password [`MariaDB \| Prod \| d3strukt0r-portfolio`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=ynbq6adr5vij4uow4oq25olnr4&h=my.1password.com) |
| `secret/d3strukt0r-portfolio-s3` | `access-key`, `secret-key` (read and write) | 1Password [`Hetzner \| S3 \| prod d3strukt0r-portfolio`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=wyr7zalw5eg53ne2a7onksizr4&h=my.1password.com) |
| `secret/d3strukt0r-portfolio-uploads-proxy-s3` | `access-key`, `secret-key` (read only) | 1Password [`Hetzner \| S3 \| prod d3strukt0r-portfolio uploads-proxy`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=46pr4rdzkhd5cwevum44y74lui&h=my.1password.com) |
| `secret/d3strukt0r-portfolio-oidc` | `client-secret` (its app in Zitadel) | 1Password [`Zitadel \| Prod \| d3strukt0r-portfolio`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=qu73xjkska72yjinngqeion22e&h=my.1password.com) |
| `secret/d3strukt0r-portfolio-mailomat` | `username`, `password` (the SMTP user at mailomat), `api-token` (the shared domain's API token, for mailomat-watch) | 1Password [`Mailomat \| Prod \| d3strukt0r-portfolio`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=mokr7pmg3u45vjqjrnbeyu5dou&h=my.1password.com) (an E-Mail item, SMTP section); the token from [`Mailomat \| API \| mailomat.d3strukt0r.dev`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=3h3sz5lq3fi2n647in6k73iham&h=my.1password.com) |

## Decisions

- [0024](../../../docs/adr/0024-own-charts-official-images.md) Charts and images: own chart for
  repeated apps, the project's official images over rebundles
- [0069](../../../docs/adr/0069-wordpress-logins-via-sso.md) Linking identity-provider users to
  app accounts: by user ID, never by email
- [0070](../../../docs/adr/0070-matomo-replaces-google-analytics.md) Counting visitors without
  Google: one Matomo instance for every site
- [0071](../../../docs/adr/0071-claude-edits-sites-over-mcp.md) An AI agent editing the WordPress
  sites: Claude over MCP, logged in through Single Sign-On

## Runbooks

### Installing it (done once, 2026-11-24)

The chart serves WordPress' installer until the database holds a site, and the installer is
public: whoever reaches it first could claim the site. So the site is installed by command
right after its first pod is Ready, never in the browser.

1. **The break-glass account's password**, generated in 1Password:

   ```sh
   op item create --category Login --account my.1password.com --vault Personal --title 'D3strukt0r Portfolio CMS | Prod | Admin' --generate-password='letters,digits,symbols,20' --url https://old.d3strukt0r.dev/wp-login.php username=admin 'Profil.E-Mail[email]=d3strukt0r-portfolio-admin@d3strukt0r.dev' >/dev/null
   ```

2. **The install**, the password piped in (never on a command line), search engines kept out:

   ```sh
   op item get 'D3strukt0r Portfolio CMS | Prod | Admin' --account my.1password.com --fields password --reveal \
     | kubectl --context d3strukt0r-prod-admin -n d3strukt0r-portfolio exec -i deploy/web -c php-fpm -- php -r 'define("WP_INSTALLING", true); require "/var/www/html/wp-load.php"; require ABSPATH . "wp-admin/includes/upgrade.php"; if (is_blog_installed()) { exit("already installed\n"); } $r = wp_install("D3strukt0r", "admin", "d3strukt0r-portfolio-admin@d3strukt0r.dev", false, "", trim(stream_get_contents(STDIN))); echo "installed, user ", $r["user_id"], "\n";'
   ```

3. **A restart**, so the init containers activate the plugins and load the language packs
   ([chart README, "Plugins"](../../charts/wordpress/README.md#plugins); once the rollout race
   deactivates one, a second restart):
   `kubectl --context d3strukt0r-prod-admin -n d3strukt0r-portfolio rollout restart deployment web`.

4. **The site's plugins activated**: the chart activates only its own (the login, MCP, S3
   uploads); which of the site's are active is the database's, and a fresh one has none
   (`activate_plugin()` for each of `values.yaml`'s, through `php -r` as above; Query Monitor
   stays off).

5. **Permalinks `/%postname%/`**, like every other site (`update_option("permalink_structure",
   "/%postname%/"); flush_rewrite_rules();`): a fresh install has plain `?p=` addresses, under which
   `/wp-json/` - the MCP route, the REST API - Polylang's `/en/` and every page path fall through
   to the front page.

6. **The owner's account**: log in through "OpenID Connect" once.