# pgAdmin

## Purpose

The web UI for the shared PostgreSQL at `https://pgadmin.d3strukt0r.dev`
(`kubernetes/clusters/prod/pgadmin.yaml`, plain manifests in this directory, the image's 9.x
line kept current by Keel, namespace `pgadmin`). How the cluster's manifests fit together is in
[`kubernetes/README.md`](../../README.md); the database itself is in
[`../postgres/README.md`](../postgres/README.md).

## Design

- **Two logins, two purposes.** pgAdmin has user accounts of its own (each with its saved
  servers, preferences and query history), and logging in to them is **Zitadel only**
  (`AUTHENTICATION_SOURCES = ['oauth2']`): pgAdmin creates the account on the first login, and
  only for a token whose `groups` contain `infra-admin` (`OAUTH2_ADDITIONAL_CLAIMS`, the groups
  webhook's claim). Opening a server inside pgAdmin is a PostgreSQL login, with a role and its
  password - PostgreSQL knows nothing about Zitadel. For full access that is the role `admin`
  ("The role `admin`" in [`../postgres/README.md`](../postgres/README.md#the-role-admin)).
- **A confidential Zitadel client** (`tofu/zitadel/apps_pgadmin.tf`): authorization code with PKCE
  and a client secret, so a stolen code is useless and nobody else can pose as pgAdmin. The secret
  is in OpenBao `secret/pgadmin-oidc` (1Password
  [`Zitadel | Prod | pgAdmin`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=gixvs37zthzdqflu45cggxbltm&h=my.1password.com)); the client ID, not secret, is in `config_system.py`. Logging
  out of pgAdmin ends the Zitadel session too (`OAUTH2_LOGOUT_URL`).
- **The configuration database is in the shared PostgreSQL**, `pgadmin` with the role `pgadmin`
  (`database.yaml`, the pattern every PostgreSQL app follows), reached with `verify-full` against
  CloudNativePG's CA (ConfigMap `postgres-ca` from trust-manager). The CA is mounted where libpq looks by default,
  `~/.postgresql/root.crt`, rather than named with `sslrootcert`: pgAdmin drops file paths such
  as `sslrootcert` from the copy of a shared server it makes for each user (so one user cannot
  point at another's files), and the default location applies to every connection anyway.
  pgAdmin migrates the database at start. So the pod needs no volume: `/var/lib/pgadmin` is an
  emptyDir holding only sessions and the file manager's storage - a restart logs everyone out
  and empties the file manager, nothing else. The URI is
  passed as `PGADMIN_CONFIG_CONFIG_DATABASE_URI_FILE`, not in `config_system.py`: the entrypoint
  checks that variable to decide whether this is a first start.
- **An internal user is created anyway** (`PGADMIN_DEFAULT_EMAIL`, password from
  `secret/pgadmin`): pgAdmin's first start requires one. With only the Zitadel login enabled
  nobody can log in with it; it owns the shared server.
- **One shared server, from git**: `servers.json` defines "PostgreSQL"
  (`postgres-rw.postgres.svc`, which follows a failover, `verify-full`, default user `admin`),
  shared with every pgAdmin user and loaded again on every start
  (`PGADMIN_REPLACE_SERVERS_ON_STARTUP`), so the file stays the truth. Servers a user adds
  themselves stay theirs.
- **The image runs as its own user, 5050.** Since 9.16 its entrypoint notices the missing
  privileges (`allowPrivilegeEscalation: false`) and runs without the capability it would need
  for port 80; the port is set to 8080 explicitly. `PGADMIN_DISABLE_POSTFIX`: otherwise the
  entrypoint starts a mail server for password resets through `sudo`, which fails without
  privilege escalation - and Zitadel handles passwords. The root filesystem is not read-only:
  the entrypoint writes its config into the image at start.
- **Settings that differ from pgAdmin's defaults** (`config_system.py`, loaded last):
  `SESSION_COOKIE_SECURE`. `ENHANCED_COOKIE_PROTECTION` is left at its default, on: it ties a
  session to the visitor's IP address, which pgAdmin sees since 2026-12-08
  ([`../traefik/README.md`, "Client address and forwarded
  headers"](../traefik/README.md#client-address-and-forwarded-headers)); before, it saw a
  Cloudflare address that changes between requests and had it off. A visitor whose address
  changes (a phone switching networks) logs in again.
- **One replica, `Recreate`**: the old pod must stop before the new one migrates the database. 8
  Gunicorn threads instead of 25 for a handful of users. Memory (`resources` in
  [`deployment.yaml`](deployment.yaml), the derivation beside it): large result sets are held in
  memory, so an OOM kill on a big query means raising the limit.
- **Restarted by Reloader** when Secret `pgadmin` changes in OpenBao: the entrypoint reads the
  `*_FILE` secrets at start ([`../reloader/README.md`](../reloader/README.md)). The ConfigMap's
  name is hashed, so a change to it rolls the pod anyway.

## Decisions

- [0009](../../../docs/adr/0009-versions-update-themselves.md) Keeping versions current: each tool's
  own update mechanism instead of hand-bumped pins
- [0014](../../../docs/adr/0014-zitadel-single-sign-on.md) One login for every tool: Zitadel instead
  of Keycloak, Authentik or Authelia
- [0050](../../../docs/adr/0050-database-tls-trust-manager.md) Verifying shared services'
  certificates: full verification, CAs distributed by trust-manager
- [0052](../../../docs/adr/0052-app-objects-in-app-component.md) Where an app's objects in shared
  services live: in the app's own component
- [0062](../../../docs/adr/0062-login-gate-oauth2-proxy.md) UIs without their own Zitadel login: an
  oauth2-proxy gate
- **No oauth2-proxy gate in front** ([0062](../../../docs/adr/0062-login-gate-oauth2-proxy.md),
  with the reason); keeping up with pgAdmin's security fixes is "Upgrading" under "Runbooks".
- **pgAdmin saves no database passwords** (`ALLOW_SAVE_PASSWORD = False`, user decision). A role's
  password lives in PostgreSQL (as a hash) and in 1Password; pgAdmin asks for it when a server
  is opened and keeps it for that session only. Saving would mean a second, encrypted copy in
  pgAdmin's database, unlocked with a master password per pgAdmin user (with a Zitadel login
  pgAdmin has no password of the user to derive the key from) - so the master password is off
  too (`MASTER_PASSWORD_REQUIRED = False`).

## Runbooks

### Before the first sync

Three values in 1Password and OpenBao (logging in as in [OpenBao](../openbao/README.md)):

```shell
export BAO_ADDR=https://openbao.d3strukt0r.dev
bao login -method=oidc -no-print
op item create --account my.1password.com --vault Private --category login --title 'PostgreSQL | Prod | admin' \
  --url 'https://pgadmin.d3strukt0r.dev/' --generate-password='letters,digits,symbols,20' 'username=admin' >/dev/null
op item create --account my.1password.com --vault Private --category login --title 'PostgreSQL | Prod | pgadmin' \
  --url 'https://pgadmin.d3strukt0r.dev/' --generate-password='letters,digits,20' 'username=pgadmin' >/dev/null
op item create --account my.1password.com --vault Private --category login --title 'pgAdmin | Prod | Default user' \
  --url 'https://pgadmin.d3strukt0r.dev/' --generate-password='letters,digits,symbols,20' 'username=pgadmin@d3strukt0r.dev' >/dev/null
jq -n --arg p "$(op item get 'PostgreSQL | Prod | admin' --account my.1password.com --vault Private --fields password --reveal)" \
  'if ($p|length)!=20 then error("password must be 20 characters - 1Password lookup failed?") else {"password":$p} end' \
| bao kv put secret/postgres-admin -
jq -n --arg p "$(op item get 'PostgreSQL | Prod | pgadmin' --account my.1password.com --vault Private --fields password --reveal)" \
  'if ($p|length)!=20 then error("password must be 20 characters - 1Password lookup failed?") else {"password":$p} end' \
| bao kv put secret/postgres-apps/pgadmin -
jq -n --arg p "$(op item get 'pgAdmin | Prod | Default user' --account my.1password.com --vault Private --fields password --reveal)" \
  'if ($p|length)!=20 then error("password must be 20 characters - 1Password lookup failed?") else {"default-password":$p} end' \
| bao kv put secret/pgadmin -
```

The configuration database's password has letters and digits only, since it sits inside a URL.

1Password: [`PostgreSQL | Prod | admin`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=4apn53q53ypoi2ruryq6voicz4&h=my.1password.com), [`PostgreSQL | Prod | pgadmin`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=57fj3tlsl6rvegv46lio457qnq&h=my.1password.com),
[`pgAdmin | Prod | Default user`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=d3272yhi4gncweqqpt4jcqm5qi&h=my.1password.com).

Then `tofu/zitadel` (the app; its secret into `secret/pgadmin-oidc`: ["An admin UI's client
secret"](../../../tofu/zitadel/README.md#an-admin-uis-client-secret)) and `tofu/cloudflare` (the record `pgadmin.d3strukt0r.dev`).

The first login: "Login with Single Sign-On", open "PostgreSQL" under "prod" and enter the password of
`admin` from 1Password.

### Checking it

```shell
kubectl --context d3strukt0r-prod-admin -n pgadmin get pods,externalsecrets,certificates
kubectl --context d3strukt0r-prod-admin -n postgres get databaseroles.postgresql.cnpg.io,databases.postgresql.cnpg.io
```

In pgAdmin's query tool, `SELECT ssl, version, cipher FROM pg_stat_ssl WHERE pid = pg_backend_pid();`
shows the connection's TLS.

### Upgrading

Every 9.x release arrives by itself: the image is `dpage/pgadmin4:9`, and Keel rolls it out when a
new image appears under that tag (`../keel/README.md`, since 2026-11-16; before, it was pinned by
tag and digest and fell a release behind). pgAdmin releases about monthly, nearly every release
with security fixes (https://www.pgadmin.org/news/). The configuration database is migrated on
start; `Recreate` stops the old pod first. **If a release breaks it** (its notes warn about
changes to the container, OAuth2 or server mode), pin the last good version in `deployment.yaml`
(`dpage/pgadmin4:9.N`, the Keel annotations left as they are - they follow that tag then) until a
fixed release, then back to `9`. 10.0 is a deliberate change of the tag after reading its notes.

### Break-glass: without pgAdmin

When Zitadel or pgAdmin is down, `psql` inside the PostgreSQL pod works without either; the
runbooks in [`../postgres/README.md`](../postgres/README.md) use it.
