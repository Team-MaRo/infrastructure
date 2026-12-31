# Zitadel

## Purpose

The identity provider (`kubernetes/clusters/prod/zitadel.yaml`, chart `zitadel` on a patch
range, values and extra objects in this directory, namespace `zitadel`): the one login
(OIDC/SAML) for the cluster's UIs, kubectl and later the apps, at
**`https://auth.d3strukt0r.dev`** (its own Cloudflare record, a CNAME to `prod`). How the
cluster's manifests fit together is in [`kubernetes/README.md`](../../README.md); what is
configured inside Zitadel - policies, token lifetimes, domains, the project `Infrastructure` with
its role and apps, and the `groups` claim's action - is `tofu/zitadel`, see
[`tofu/zitadel/README.md`](../../../tofu/zitadel/README.md).

## Design

It runs as one replica of Zitadel and one of its separate v4 login page (Next.js, path
`/ui/v2/login`) until prod-03's resize; while it is down, the UIs stay reachable by
port-forward. Memory by the cluster's rule
([`../kyverno/README.md`](../kyverno/README.md#default-resources)): Zitadel and the login page
set theirs in [`values.yaml`](values.yaml), the measurement next to each; the groups and
registration webhooks stay on the namespace's defaults
([`groups-webhook.yaml`](groups-webhook.yaml),
[`registration-webhook.yaml`](registration-webhook.yaml)).

- **The images are pinned above the chart's version** (`image.tag` and `login.image.tag` in
  `values.yaml`, since 2026-11-18): the charts of that day shipped no more than v4.19.2, and
  4.19.5 and 4.20.3 fixed account takeovers and Login V2 holes. Both tags hold Zitadel where it
  is, also against the patch releases the chart range would bring - each patch is a commit here
  (the upgrade-versions inventory shows it as `override`) - so remove them as soon as the
  chart's `appVersion` (`helm show chart zitadel --repo https://charts.zitadel.com`) is at least
  as new.
- **Its database** `zitadel` in the shared PostgreSQL is `database.yaml` (namespace `postgres`, see
  [`../postgres/README.md`](../postgres/README.md));
  the init job runs only `zitadel init zitadel` (`initJob.command`), the schema, so Zitadel never
  needs a database admin. It connects with `sslmode=verify-full` against CloudNativePG's CA, the
  ConfigMap `postgres-ca` that trust-manager puts into `zitadel` (the namespace's label). The
  chart's own option for it, `dbSslCaCrtSecret`, takes only a Secret, so `values.yaml` mounts the
  ConfigMap through `extraVolumes` - into Zitadel and both jobs - and points
  `ZITADEL_DATABASE_POSTGRES_USER_SSL_ROOTCERT` (and `..._ADMIN_...`) at it. On a fresh cluster
  the jobs' pods wait until trust-manager has created it.
- **The masterkey** (OpenBao `secret/zitadel`, 1Password [`Zitadel | Prod | Masterkey`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=cpgucnzccroyrl5zwzdrmcbfau&h=my.1password.com)) encrypts
  secrets in the database; losing it makes them unreadable and it cannot be changed after the
  first start - like OpenBao's seal key. Ours, not the chart's, which would generate one in a Helm
  hook.
- **The chart's Helm hooks are replaced by sync waves.** Its ServiceAccounts, ConfigMaps, Role and
  the init and setup jobs are `pre-install`/`pre-upgrade` hooks, which Argo CD runs as PreSync -
  before this directory's Secrets and certificates exist, so the first sync hung on an init job
  waiting for `postgres-ca`. `values.yaml` nulls the hook annotations and sets Argo CD's order
  instead: this directory's objects in wave -1 (`commonAnnotations` in its kustomization), the
  chart's config, ServiceAccounts and RBAC in 0, the init job in 1 and the setup job in 2 - both
  Sync hooks, recreated on every sync and idempotent - then Zitadel and the login page in 3. Each
  wave waits for the previous one to be healthy. The chart's post-delete cleanup job is off. The
  setup job creates the first instance once - the organisation
  `D3strukt0r`, the human admin `auth-admin@d3strukt0r.dev` (an e-mail as the name, since Zitadel
  appends a domain to one without `@`; its password from `secret/zitadel` stays the login, kept in
  1Password - no forced change, since whoever can read the copies in the cluster is cluster admin
  anyway; the address counts as verified, Zitadel's default - there is no mail server yet;
  since 2026-12-10 it is the break-glass login only, for when the personal user `D3strukt0r`,
  instance admin from `tofu/zitadel`, is locked out) and
  the machine admin `iam-admin`, whose key its kubectl sidecar writes to Secret `iam-admin` (no
  personal access token, `Pat: null`).
- **The login page's key pair is ours** (`certificates.yaml`, a self-signed cert-manager
  Certificate valid ten years): the login page signs its API calls with the key, and Zitadel
  verifies them with the certificate as the system user `login-client`. The chart would generate
  the pair with Helm's `lookup`, which Argo CD's rendering never has - a new pair on every render,
  so the app would be permanently OutOfSync and the pair would keep rotating.
- **`ExternalPort: 443` is required**: without it Zitadel and the login page build every URL with
  the container port (`:8080`). TLS ends at Traefik; the chart's two Ingresses (`/` to Zitadel over
  h2c, `/ui/v2/login` to the login page) share the certificate `auth-tls`, issued by a separate
  Certificate rather than Ingress annotations, which would create two for one Secret. They are the
  cluster's first Ingresses; Traefik is the default IngressClass, so none is named.
- **Restricted Pod Security** through the chart-wide `podSecurityContext`/`securityContext`, which
  every container takes - Zitadel, the login page and its `wait4x` init container, the jobs and the
  setup job's `alpine/k8s` sidecars; the chart's defaults lack seccomp, no-escalation and dropped
  capabilities.
- **The `groups` claim comes from a webhook**, `groups-webhook.yaml`, which Zitadel calls
  through an Actions v2 target that `tofu/zitadel` creates - why and how is in
  [`tofu/zitadel/README.md`](../../../tofu/zitadel/README.md). It also adds
  `matomo-permission-path` for role keys `matomo:<siteID>:<access>` ([README there,
  "Matomo"](../../../tofu/zitadel/README.md#matomo)).
- **Zitadel refuses to call private addresses** (`HTTPClient.DenyList`, for actions, identity
  providers and SMTP alike), which includes every Service. `ZITADEL_HTTPCLIENT_DENYLIST` in the
  values replaces that list with the default entries and `10.0.0.0/8` split into 23 ranges that
  leave out exactly `10.43.255.250` and `10.43.255.251`, the two webhook Services' fixed
  `clusterIP`s - the Kubernetes API and every other Service stay unreachable from Zitadel. A
  target is checked against the list when it is created, so a webhook is deployed before
  `tofu/zitadel` creates its target.
- **Registration**: an organisation that lets people register themselves (a shop's customers;
  its own login policy in `tofu/zitadel`) needs three things Zitadel does not do on its own:
  - **A first role**, from `registration-webhook.yaml`: Zitadel calls it through an Actions v2
    event execution whenever a user is created. It reads the user back with the machine user
    `registration`'s token and assigns the roles named in the metadata `registration-roles` of
    the user's organisation (`{"project": ..., "roles": [...]}`, written by `tofu/zitadel` next
    to its login policy) - to everyone created there, staff included. An organisation without
    that entry gets nothing. The call is asynchronous, so the webhook being down blocks nobody's
    creation - but Zitadel calls a target once and drops the event if that fails
    (`internal/execution/worker.go`, v4.19.2 and v4.20.3). So the webhook also catches up at start and every
    10 minutes: every human user of the organisations its token sees (only its own) who has no
    role in the project gets the roles. Until then a new customer's first login to a site that
    checks roles is refused (alert `ZitadelRegistrationWebhookDown`, `rules.yaml`). Its log has a
    line per user, `caught up:` for the catch-up's. A user of another organisation is "not in an
    organisation of ours" - the token cannot see them.
  - **A confirmed address**: `EMAIL_VERIFICATION=true` on the login page (`login.env`), whose
    default creates self-registered users unconfirmed and sends nothing. The mail goes through
    the instance's SMTP, from the shared mailomat quota.
  - **A tighter rate limit** on `/ui/v2/login/register` (`registration-rate-limit.yaml`: its own
    Ingress with 10 requests a minute per visitor, bursts of 20), since Zitadel has no captcha.
  - The `registration` token's strength is under "Risks"; if it may have leaked, "Revoking the
    registration token" under "Runbooks".
- The license is AGPL-3.0; running it unmodified puts no obligation on the apps that log in
  through it.
- **Traces** (`Instrumentation.Trace.Exporter` in `configmapConfig`): every request, as OTLP gRPC
  to the Alloy on the node, which forwards to Tempo ([`../tempo/README.md`](../tempo/README.md)).
  `TrustRemoteSpans: true` makes the v2 APIs (`/zitadel.*.v2.*`, what the login page calls)
  continue the trace Traefik passes on, so such a request is one trace in Tempo, Traefik above
  Zitadel (tested 2026-11-12). The OIDC endpoints (`/oauth/v2/*`, `/.well-known/*`) still start a
  trace of their own, found next to Traefik's only by time: in v4.19.2 and v4.20.3 the setting reaches only
  the v2 APIs' interceptor (`internal/api/api.go`), and the OIDC handlers' own HTTP tracing never
  continues an incoming trace. The console's v1 API calls continued Traefik's trace even before
  (measured 2026-10-18). Zitadel's default
  guards against a client choosing the trace - but Traefik already continues whatever trace
  context a visitor sends (tested 2026-11-12: a request with its own `traceparent` ended up in
  Tempo under that ID, and with the flag `00` it was not recorded at all, Traefik having no
  setting to ignore it), so trusting Traefik here gives a visitor nothing more. The trace ID is
  never sent back to the visitor, and failed or slow requests stay in Traefik's access log
  either way. The login page (Next.js) sends no traces.
- **Restarted by Reloader** when Secret `zitadel-db` changes in OpenBao (an environment variable
  read at start), and the groups webhook when its ConfigMap changes
  ([`../reloader/README.md`](../reloader/README.md)). Deliberately not for the masterkey, which
  must never change, or the first admin's password, read once by the setup job.

## Runtime

### After a database switchover

Every switchover of the shared PostgreSQL (a minor upgrade, a reboot of the primary's node, a
failover) leaves its Service without a ready primary for a few seconds. Connection attempts
Zitadel opens in that moment get no answer, and the kernel retries the same unanswered attempt
for about two minutes even after the new primary is up; while they fill Zitadel's pool
(10 connections), every query and so every login fails - the login page answers 503.
Measured 2026-11-16 with a socket watcher in the pod: after the 18.7 upgrade logins were down
from 19:01 until a restart at 19:15, after a planned switchover at 19:12 for 1 min 50 s, with the
attempts stuck in `SYN-SENT` while a new connection from the same pod went through at once.

`PGCONNECT_TIMEOUT=5` (`values.yaml`, read by Zitadel's pgx driver) ends such an attempt after five
seconds, and the retry reaches the new primary - tested with a planned switchover the same
evening (19:19): the attempts hung for 10 seconds, `/debug/ready` failed once and the login page
not at all. Also with the primary pod deleted (20:06), where the old pod comes back with a new
address as in an upgrade or a reboot: Zitadel's open connections were closed by the shutdown,
its new attempts hung for 5 seconds, and it worked again 7 seconds after the failover - the login
page never failed. Zitadel's `MaxConnLifetime`/`MaxConnIdleTime` do
not help (they never touch a connection being opened), and `Options` passes only server
parameters. Gatus checks `/debug/ready`, which fails while the database is unreachable, and
alerts by ntfy (its threshold in `components/gatus`).

## Decisions

- [0014](../../../docs/adr/0014-zitadel-single-sign-on.md) One login for every tool: Zitadel instead
  of Keycloak, Authentik or Authelia
- [0050](../../../docs/adr/0050-database-tls-trust-manager.md) Verifying shared services'
  certificates: full verification, CAs distributed by trust-manager
- [0052](../../../docs/adr/0052-app-objects-in-app-component.md) Where an app's objects in shared
  services live: in the app's own component
- [0061](../../../docs/adr/0061-two-kubeconfigs-break-glass.md) Access when the identity provider is
  down: Zitadel daily, a local break-glass login per system
- [0069](../../../docs/adr/0069-wordpress-logins-via-sso.md) Linking identity-provider users to app
  accounts: by user ID, never by email

## Risks

- **The `registration` token is as strong as a shop admin's password**: `ORG_USER_MANAGER` may give
  any role the project grant offers, `arepazo:administrator` included, and a token has no scope of
  its own (accepted 2026-10-21: it sits only where whoever reads it already holds Zitadel's
  masterkey and the shop's database - 1Password, OpenBao, the Secret here). No expiry, since an
  expired token would silently stop the roles.

## Runbooks

### Before the first sync

Its secrets go into OpenBao (port-forward and `BAO_TOKEN` as in [OpenBao](../openbao/README.md));
the database password is set up as in "Adding an app" in
[`../postgres/README.md`](../postgres/README.md#adding-an-app):

1. Two 1Password items: the first admin's login [`Zitadel | Prod | Admin`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=hwednr7k3ycfvmdgtbcylq5nwi&h=my.1password.com) (generated password),
   and [`Zitadel | Prod | Masterkey`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=cpgucnzccroyrl5zwzdrmcbfau&h=my.1password.com), **exactly 32 characters** (letters and digits), written
   once and never edited:

   ```shell
   op item create --account my.1password.com --vault Private --category login --title 'Zitadel | Prod | Admin' \
     --url https://auth.d3strukt0r.dev/ui/console --generate-password='letters,digits,symbols,20' \
     username=auth-admin@d3strukt0r.dev >/dev/null
   op item create --account my.1password.com --vault Private --category password --title 'Zitadel | Prod | Masterkey' \
     "password=$(LC_ALL=C tr -dc 'A-Za-z0-9' </dev/urandom | head -c 32)" >/dev/null
   ```
2. As JSON on stdin, with the empty check:

   ```shell
   jq -n --arg m "$(op item get 'Zitadel | Prod | Masterkey' --account my.1password.com --vault Private --fields password --reveal)" \
         --arg a "$(op item get 'Zitadel | Prod | Admin' --account my.1password.com --vault Private --fields password --reveal)" \
     'if ($m|length)!=32 or ($a|length)==0 then error("masterkey must be 32 characters, admin password non-empty") else {"masterkey":$m,"admin-password":$a} end' \
   | BAO_ADDR=http://127.0.0.1:8200 BAO_TOKEN="$(op item get 'OpenBao | Prod | Recovery keys & root token' --account my.1password.com --vault Private --fields credential --reveal)" \
     bao kv put secret/zitadel -
   ```

3. The login page's session cookie secret, 64 letters and digits (no comma - the login reads a
   comma-separated list; at least 32 characters each, or the login reports not ready), added to
   `secret/zitadel` with `kv patch`, so the masterkey and the admin password stay
   (1Password [`Zitadel | Prod | Login session cookie secret`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=hs6yyrq3ljvi5uufwxlrrstm4i&h=my.1password.com)):

   ```shell
   op item create --account my.1password.com --vault Private --category password \
     --title 'Zitadel | Prod | Login session cookie secret' \
     "password=$(LC_ALL=C tr -dc 'A-Za-z0-9' </dev/urandom | head -c 64)" >/dev/null
   jq -n --arg s "$(op item get 'Zitadel | Prod | Login session cookie secret' --account my.1password.com --vault Private --fields password --reveal)" \
     'if ($s|length)!=64 then error("must be 64 characters - 1Password lookup failed?") else {"login-session-cookie-secret":$s} end' \
   | bao kv patch secret/zitadel -
   ```

**The masterkey must never be lost or changed**: it encrypts the secrets in Zitadel's database.

### Rotating the login cookie secret

The login page signs its session cookie and e-mail verification proofs with it (since
2026-11-17; before, it derived a key from its service key - a deprecated fallback). It accepts a
comma-separated list: the first entry signs, all verify. To rotate without signing anyone out, set
the property to `new,old` (Reloader restarts the login), and after a day to `new` alone. Replacing
it outright only ends the login page's remembered sessions and logins in progress - the apps' own
sessions stay.

### After the first start

The first start creates the organisation `D3strukt0r` with the admin `auth-admin@d3strukt0r.dev`
(the password from [`Zitadel | Prod | Admin`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=hwednr7k3ycfvmdgtbcylq5nwi&h=my.1password.com), kept as the login) at
`https://auth.d3strukt0r.dev/ui/console`, and the machine user `iam-admin`, whose key the setup
job stores as Secret `iam-admin` in `zitadel` - copy it into 1Password too, as the document
[`Zitadel | Prod | iam-admin key`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=jitp4bfd4oirrwza3vpl3fr6oi&h=my.1password.com), without printing it. `kubectl` cannot log
in through Zitadel yet, so it takes the break-glass kubeconfig ("Using the break-glass kubeconfig"
in [`ansible/README.md`](../../../ansible/README.md#using-the-break-glass-kubeconfig)):

```shell
kubectl --context d3strukt0r-prod-admin -n zitadel get secret iam-admin -o jsonpath='{.data.iam-admin\.json}' | base64 -d > /tmp/iam-admin.json \
  && op document create /tmp/iam-admin.json --title 'Zitadel | Prod | iam-admin key' --account my.1password.com --vault Private \
  && rm /tmp/iam-admin.json
```

The instance's login and domain policies and the organisation's domains are in `tofu/zitadel`
(see [`tofu/zitadel/README.md`](../../../tofu/zitadel/README.md)): MFA required for Zitadel
passwords (authenticator app or security key/passkey, no e-mail or SMS codes), organisation
domains only after DNS verification, no login name suffix - so a username is the login name and
must be unique across all organisations (an e-mail address, or a handle nobody else will take,
like `D3strukt0r`). The domains `d3strukt0r.dev` (primary) and `d3st.dev` are verified by the
`_zitadel-challenge.<domain>` TXT records in `tofu/cloudflare`, which stay: Zitadel re-checks
them periodically, and a re-added domain gets a new code for the record's content.

Still by hand:

1. `auth-admin`: Password and Security → Multifactor Authentication → Authenticator App, the QR
   code scanned into [`Zitadel | Prod | Admin`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=hwednr7k3ycfvmdgtbcylq5nwi&h=my.1password.com), tested by logging out and in. On a fresh
   instance this comes **before** the first `tofu apply` of `tofu/zitadel`, which requires MFA.
2. Cloudflare dashboard → `d3strukt0r.dev` → Network → **gRPC on**: `tofu/zitadel`'s provider
   speaks gRPC, which Cloudflare refuses otherwise.

### Restarting after a database switchover

If logins still fail after a switchover, restart Zitadel and its login page. `kubectl` logs in
through Zitadel too, so take the break-glass kubeconfig ("Using the break-glass kubeconfig" in
[`ansible/README.md`](../../../ansible/README.md#using-the-break-glass-kubeconfig)):

```shell
kubectl --context d3strukt0r-prod-admin -n zitadel rollout restart deploy/zitadel deploy/zitadel-login
```

### Users

A new user gets a generated first password and the e-mail marked verified (there is no mail
server yet), and sets up the authenticator app at the first login. **If that first login loops**
with `mfa required (AUTHZ-Kl3p0)` instead of offering the second factor, start a new login
attempt: the first one for `D3strukt0r` (2026-09-30) let the user in without the setup and the
console refused the session over and over, while the next attempt showed the setup - in a
private window and in the normal one alike. The cause is unknown; the login page has several
such loops open upstream.

Losing the admin's second factor is recovered with the `iam-admin` key, which holds the same
instance rights and can remove the factor through the API.

**"Unknown error occurred" after choosing an account** usually means the user has no role in
the app's project - the role check refused them. The login page shows the generic message
because Zitadel sends `Errors.User.GrantRequired` without a text for it (its log:
`missing translation ... Errors.User.GrantRequired`; open upstream as
[zitadel/zitadel#11101](https://github.com/zitadel/zitadel/issues/11101), v4.20.3 still).
Zitadel's log names it:

```shell
kubectl --context d3strukt0r-prod -n zitadel logs deploy/zitadel --since=15m | grep GrantRequired
```

Seen first with an Arepazo customer trying Argo CD (2026-10-21) - refused as intended.

**"Sitzung für Benutzer konnte nicht erstellt werden"** ("could not create session for user")
after entering a password is usually just a wrong password: Zitadel's log says
`Password is invalid (COMMAND-3M0fs)` for it.

### Checking it

```shell
kubectl --context d3strukt0r-prod -n zitadel get pods,jobs,certificates,externalsecrets
```

### Revoking the registration token

**If the `registration` token may have leaked**:
console → Organization `Arepazo` → Users → Service Users → `registration` → Personal
Access Tokens, delete it (ID in 1Password's `token-id` field), make a new one and put it in
with [`tofu/zitadel` README, "Adding a WordPress
site"](../../../tofu/zitadel/README.md#adding-a-wordpress-site), step 5 (with `op item edit`
instead of `op item create`); the webhook reads it at the next call. Then check Arepazo's role
assignments for roles nobody gave.
