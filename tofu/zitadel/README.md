# zitadel

## Purpose

What is inside Zitadel - everything the Helm values in `kubernetes/components/zitadel/` do not
cover: the instance's default login and domain policies, token lifetimes and the organisation
`D3strukt0r`'s domains, adopted in `imports.tf`; the groups webhook's action; and the project
`Infrastructure` with its role and the apps of every admin UI and of kubectl; and a project
per WordPress site ("WordPress sites"); and the project "Matomo" ("Matomo"). It reaches Zitadel at
`https://auth.d3strukt0r.dev` directly, no port-forward. How Zitadel itself runs on the cluster is
in [`kubernetes/components/zitadel/README.md`](../../kubernetes/components/zitadel/README.md).

## Context

Shared rules, credentials and the state backend are in [`../README.md`](../README.md).

## Design

### What the module configures

- **What is inside Zitadel is `tofu/zitadel`** (provider `zitadel/zitadel`, at least 3.8.7 - the
  first release that imports the default login policy): the instance's login and domain
  policies and the organisation's domains, adopted with import blocks after they had been set
  in the console, and the instance's token lifetimes (ID and access tokens 1 hour instead of
  12, since Kubernetes cannot revoke a token before it expires; refresh tokens at Zitadel's
  defaults). The lifetimes are instance-wide, so the admin UIs' sessions also renew hourly,
  usually unnoticed through a silent re-login. The project `Infrastructure` holds the admin
  UIs' and kubectl's applications (Argo CD, Grafana, pgAdmin, OpenBao, RabbitMQ, oauth2-proxy, zot -
  all but RabbitMQ, kubectl and Argo CD's CLI have a client secret, regenerated in the console after
  creation and kept in 1Password and OpenBao only; those three run in the browser or on the admin's
  machine and cannot keep one, so they rely on PKCE alone) and the role `infra-admin` (role keys carry their project's prefix, since the `groups` claim mixes all
  projects' roles); role assertion puts roles into tokens and role check makes Zitadel itself
  refuse users without a role. A project and its roles carry display names for the console and
  the login page ("Rubynnn Portfolio", "Administrator"); only the role keys are technical, since
  apps and the `groups` claim read those. Role assignments are here too - the personal user is
  looked up by username. The personal user `D3strukt0r` also administers Zitadel itself
  (`IAM_OWNER` on the instance, since 2026-12-10): the instance's settings and every
  organisation, so nobody logs in as `auth-admin` for daily work. It has a second factor; an
  owner with a password alone would be the weakest login of the cluster. The module logs in as
  the machine user `iam-admin` with the key its setup job wrote (`zitadel_jwt_profile` in the
  gitignored tfvars; the key expires 2029-01-01). Human users stay in the console - their passwords and second factors are theirs.
  Kubernetes runs one `components/zitadel` however many organisations or instances exist; they
  are data in Zitadel, so per-tenant files belong in `tofu/zitadel`.
- **Nobody can register an organisation** (`zitadel_instance_restrictions` in `policies.tf`, since
  2026-12-28): Zitadel's form for it at `/ui/login/register/org` was open to everyone, whatever
  the login policies say about registering users. The owner of an organisation can add apps, which
  is what the account takeover fixed in 4.23.2 (GHSA-96c5-qgp8-vc5r) needs. Zitadel 4.23.1 closes
  the form on new instances only. Organisations are created here or in the console.
- **Every project with an app sets `project_role_check = true`.** Since Arepazo lets strangers
  register, a Zitadel account no longer means someone known; the role check is what keeps them
  out of every app but the shop - Zitadel refuses the login before the app sees a token. An app
  in a project without it admits every account of the instance.
- **The `groups` claim comes from a webhook** (`components/zitadel/groups-webhook.yaml`, targets
  and executions in `tofu/zitadel/groups_claim.tf`). Zitadel sends roles only as a nested map,
  `urn:zitadel:iam:org:project:roles`, which Argo CD, OpenBao and oauth2-proxy cannot read; an
  Actions v2 target (`REST_CALL`) on the functions `preuserinfo` and `preaccesstoken` calls a
  short Python script (stock `python` image, the script in a ConfigMap - the repo builds no
  images) that answers the role keys as a list. Actions v1, a script inside Zitadel, would need
  no service, but is deprecated and goes with Zitadel v5 (user decision). Roles only arrive for
  projects with role assertion on. `interrupt_on_error = false`: with the webhook down, tokens
  lack `groups`, Zitadel logins still work and the UIs refuse (fail closed). The request
  signature is not checked - the answer only matters to Zitadel, and a NetworkPolicy admits
  only Zitadel's pods. Zitadel only calls the webhook because its deny list leaves out the
  webhook Service's address, and it checks a target against that list when the target is
  created - see "Zitadel refuses to call private addresses" in
  [`kubernetes/components/zitadel/README.md`](../../kubernetes/components/zitadel/README.md#design).
- **The provider speaks native gRPC**, which Cloudflare's proxy refuses with `403` unless the
  zone's gRPC switch (dashboard → Network → gRPC) is on - turned on for `d3strukt0r.dev` on
  2026-09-30. No provider manages that switch, so it is set by hand; the symptom of it being
  off is `server closed the stream without sending trailers`. It opens nothing new: the same
  API is public over REST and gRPC-web.
- **Email through mailomat** (`email.tf`, since 2026-10-18; before, Zitadel had no email
  provider and sent nothing). Invitations, email verification, password resets and OTP codes
  leave from `d3strukt0r Login <auth@d3strukt0r.dev>` through mailomat's SMTP user
  `zitadel@mailomat.d3strukt0r.dev` (`smtp.mailomat.cloud:587`): mailomat signs as
  `mailomat.d3strukt0r.dev`, which `d3strukt0r.dev`'s relaxed DMARC counts for the domain
  ([`../cloudflare/README.md`, "Sending through
  mailomat"](../cloudflare/README.md#sending-through-mailomat)); replies go to addy. `tls = true` is
  right for 587: Zitadel tries TLS from the first byte and falls back to STARTTLS when the server
  answers in plain text (its `channels/smtp/channel.go`); `false` would never encrypt.
  `zitadel_email_provider_smtp`, not the deprecated `zitadel_smtp_config`. **The password is
  write-only** (`smtp_password`, an ephemeral variable from the gitignored tfvars, 1Password
  [`Mailomat | Prod | zitadel`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=7vpv7gubslfi4qfcvhqaod42zy&h=my.1password.com),
  an E-Mail item): the state keeps only `password_hash`, so a plan shows when it changed. Zitadel
  stores it encrypted in its own database; nothing on the cluster needs it. To rotate: "Eigenes
  Passwort setzen" in mailomat with a new 1Password value, the new line into the tfvars (the command
  in `terraform.tfvars.example`, which escapes what HCL reads specially), apply. Zitadel shares
  mailomat's sending limit with every app
  ([`kubernetes/components/mailomat-watch/README.md`](../../kubernetes/components/mailomat-watch/README.md#why)).

### WordPress sites

Every WordPress site is one entry of the map `local.wordpress_sites` in
`project_wordpress_sites.tf` - its key the site's name, with the project's display name, the
site's host, its roles and, where it has any, extra post-logout paths. From that map each site
gets the same set, so who may log in to it is decided per site; the site logs in through the
WordPress chart's OIDC support ([`../../kubernetes/charts/wordpress/README.md`,
"Login through Zitadel"](../../kubernetes/charts/wordpress/README.md#login-through-zitadel)).

- **A project of its own**, with role assertion, role check and project check on: Zitadel
  refuses anyone without a role in the project, or whose organisation neither owns nor was
  granted it, before WordPress is reached.
- **A role per entry of `roles`**, keyed `<site>:<wordpress-role>`
  (`rubynnn-portfolio:administrator`): the site sets that role at every login and creates the
  WordPress user at the first. Changing someone's role is changing their grant here (or in the
  console for people of another organisation); it applies at their next login.
- **A confidential app** `<site>` (`OIDC_AUTH_METHOD_TYPE_BASIC`): the plugin has no PKCE. Its
  secret is regenerated after creation and kept in 1Password and OpenBao only, like
  oauth2-proxy's. Its client ID is in the output `wordpress_client_ids`.
- **A second app for Claude**, `<site>-claude` ([`charts/wordpress` README, "Content through
  Claude"](../../kubernetes/charts/wordpress/README.md#content-through-claude)): native, public
  (`NONE`, PKCE - the connector holds no secret). In the site's project, so the role check
  applies; the site checks its tokens with the first app's credentials (introspection). Its
  client ID is in the output `wordpress_claude_client_ids` and goes into the site's
  `mcp.clientId`.
- **The personal user as `<site>:administrator`, and everyone in the entry's `admins`.** Another
  person is one more username there, once their user exists (human users are created in the
  console). They are looked up in our organisation, or in the site's own one where it has one -
  arepazo's people in `Arepazo`, granted through the project grant (`local.wordpress_site_own_orgs`
  in `project_arepazo.tf`). A name the organisation does not have stops the plan.
- **A site with its own people** (`project_arepazo.tf`): the shop arepazo's staff and customers
  are in the organisation `Arepazo`, which the shop's owner runs. The project stays in ours and
  is granted to Arepazo with all its roles (`zitadel_project_grant`), so Arepazo's owner gives
  his people roles in the console (Granted projects) and none of them needs anything here.
  Only the owner himself is here (`local.arepazo_owner`, since 2026-12-10): `ORG_OWNER` of
  Arepazo and administrator of the shop, his user created in the console. The registration
  webhook had already given him `arepazo:customer` when his user was added, and Zitadel keeps
  one grant per user and project, so creating a second one fails with "User grant already
  exists": his grant is adopted with an `import` block (`imports.tf`) and turned into
  administrator. Anyone of Arepazo granted here goes the same way.
  - **Customers register themselves**: Arepazo's own login policy allows it - and requires no
    second factor and never prompts for one, so a shopper needs no authenticator app. A policy
    applies to the whole organisation, so staff are not forced either and should set one up
    themselves. The site's "Create an account" button sends the shopper there ([`charts/wordpress`
    README, "Registration in
    Zitadel"](../../kubernetes/charts/wordpress/README.md#registration-in-zitadel)). An address
    on a domain our own organisation has verified (`domains.tf`: d3strukt0r.dev, d3st.dev) cannot
    register there: login names carry no organisation suffix, so Zitadel keeps those domains for
    our organisation and the page says only "Benutzer konnte nicht erstellt werden"
    (`COMMAND-SFd21` "Domain is already reserved" in Zitadel's log).
  - **A mail link opened in another browser ends at the shop's account page**
    (`default_redirect_uri`): since 4.23.2 Zitadel returns to the shop's login only in the browser
    that asked for the mail, within an hour. A shopper who confirms the address on the phone would
    otherwise end on Zitadel's own "signed in" page.
  - **Their first role**: the organisation's metadata `registration-roles`
    (`{"project": ..., "roles": ["arepazo:customer"]}`) tells the registration webhook what every
    new member gets; `registration.tf` has Zitadel call it when a user is created. Its machine
    user `registration` is an `ORG_USER_MANAGER` of Arepazo and nothing else; its token is made
    in the console ("Adding a WordPress site", step 5), never here.

### Matomo

Matomo, the web analytics of every site (`project_matomo.tf`, kubernetes/components/matomo), logs
in through Zitadel with its RebelOIDC plugin: the project "Matomo" and its app `matomo`. Tried
first on a local Matomo (2026-10-22/23): users are created at their first login, their site
rights follow these roles at every login, and Zitadel refuses anyone without a role.

- **A role is a right on a Matomo site**: `matomo:<siteID>:<view|write|admin>`. The groups
  webhook turns these keys into the claim `matomo-permission-path`
  (`/matomo/<siteID>/<access>`), which Matomo's RebelOIDC plugin ("fine-grained permissions")
  reads at every login and makes the user's site rights exactly match - a role removed here is a
  right gone at the next login, and rights given inside Matomo vanish at the next login too. Role
  check on: without any Matomo role Zitadel refuses the login, so the plugin's own role gate
  stays off. A site's roles are added here when the site is added to Matomo.
- **A site with its own people gets its own rights only**: arepazo's (site 1) are granted to the
  organisation `Arepazo` (`zitadel_project_grant.matomo_arepazo`), whose owner holds
  `matomo:1:admin` from here (since 2026-12-10) and hands `view` or `write` to his staff in the
  console. Without that grant the project's `has_project_check` refuses everyone from Arepazo.
- **The admin of all of Matomo** holds `matomo:superuser`. The webhook makes no site right of
  it; RebelOIDC finds it in the `groups` claim and sets Matomo's superuser flag at every login,
  which covers every site, future ones too. Taking the role away blocks the login, and the flag
  goes at the next one - except for Matomo's last superuser.
- **The access token is a JWT**: RebelOIDC reads the claims by decoding the access and ID
  tokens it receives from the token endpoint, and trusts them only when their signature checks
  out against the keys Zitadel publishes (found through the discovery URL).
- **The client secret** is regenerated in the console after creation, like the WordPress sites'
  (the one Zitadel returns at creation is in the state), and entered in Matomo's plugin settings.
- **Logging out** ends the Zitadel session too and returns to `https://matomo.d3strukt0r.dev/`
  (`post_logout_redirect_uris`, Matomo's `login_logout_url`); without that address Zitadel ends
  on a page our login does not serve.

## Decisions

- [0014](../../docs/adr/0014-zitadel-single-sign-on.md) One login for every tool: Zitadel instead
  of Keycloak, Authentik or Authelia
- [0061](../../docs/adr/0061-two-kubeconfigs-break-glass.md) Access when the identity provider is
  down: Zitadel daily, a local break-glass login per system
- [0062](../../docs/adr/0062-login-gate-oauth2-proxy.md) UIs without their own Zitadel login: an
  oauth2-proxy gate
- [0069](../../docs/adr/0069-wordpress-logins-via-sso.md) Linking identity-provider users to app
  accounts: by user ID, never by email
- [0070](../../docs/adr/0070-matomo-replaces-google-analytics.md) Counting visitors without
  Google: one Matomo instance for every site

## Runbooks

### Running it

`zitadel/terraform.tfvars` holds `zitadel_jwt_profile`: the whole JSON of the machine user
`iam-admin`'s key, pasted between the heredoc markers from

```sh
op document get 'Zitadel | Prod | iam-admin key' --account my.1password.com --vault Private | jq .
```

and `smtp_password`, the mailomat password (`email.tf`), as a line this prints escaped:

```sh
op item get 'Mailomat | Prod | zitadel' --account my.1password.com --vault Private --fields smtp_password --reveal \
  | python3 -c 'import json,sys; print("smtp_password = " + json.dumps(sys.stdin.read().strip()).replace("${", "$${").replace("%{", "%%{"))'
```

```sh
cd tofu/zitadel
tofu init
tofu plan
```

Adopting something set by hand: an `import` block, then `tofu plan -generate-config-out=generated.tf`
writes its live values; move them into
the module, delete `generated.tf`, and plan again until only the import remains. Human users are
not managed here.

### An admin UI's client secret

For a new app with `OIDC_AUTH_METHOD_TYPE_BASIC`, for one switched to it, and to renew a secret.
Logins to that app fail from the moment its secret changes in Zitadel until the app has the new
one; sessions continue.

1. Console → Projects → Infrastructure → `<app>` → Regenerate Secret (shown only for an app that
   uses one). It is shown once; copy it and run step 2 straight away, which takes it from the
   clipboard.
2. Into 1Password, then OpenBao (logged in with `bao login -method=oidc -no-print` against
   `BAO_ADDR=https://openbao.d3strukt0r.dev`). To renew: `op item edit '<title>'` with the same
   options instead of `create`.

   ```shell
   op item create --account my.1password.com --vault Private --category password \
     --title 'Zitadel | Prod | <app>' "password=$(pbpaste)" >/dev/null
   jq -n --arg c "$(op item get 'Zitadel | Prod | <app>' --account my.1password.com --vault Private --fields password --reveal)" \
     'if ($c|length)==0 then error("empty value - 1Password lookup failed") else {"client-secret":$c} end' \
   | bao kv put secret/<app>-oidc -
   ```
3. The app reads it through its ExternalSecret (its README).

If logins fail afterwards: `OIDC_AUTH_METHOD_TYPE_NONE` and apply. Zitadel then ignores the secret
the app sends, and PKCE alone carries the login.

### Adding a WordPress site

1. An entry in `local.wordpress_sites` (`project_wordpress_sites.tf`): name, host, roles. The
   project, roles, both apps and the personal user's grant follow from it; other administrators
   go into its `admins`. Plan (only additions), apply.
2. Regenerate the app's secret - the one from creation is in the tofu state: console → Projects
   → `<site>` → the app → Regenerate Secret. It is shown once; copy it and run step 3 straight
   away, which takes it from the clipboard.
3. Into 1Password, then OpenBao (logged in with `bao login -method=oidc -no-print` against
   `BAO_ADDR=https://openbao.d3strukt0r.dev`):

   ```shell
   op item create --account my.1password.com --vault Private --category password \
     --title 'Zitadel | Prod | <site>' "password=$(pbpaste)" \
     "client-id[text]=$(cd ~/Projects/infrastructure/tofu/zitadel && tofu output -json wordpress_client_ids | jq -r '."<site>"')" >/dev/null
   jq -n --arg c "$(op item get 'Zitadel | Prod | <site>' --account my.1password.com --vault Private --fields password --reveal)" \
     'if ($c|length)==0 then error("empty value - 1Password lookup failed") else {"client-secret":$c} end' \
   | bao kv put secret/<site>-oidc -
   ```
4. The site's values: `oidc.clientId` and the `secrets` block for `OIDC_CLIENT_SECRET` (chart
   README).
5. Only for a site whose people register themselves, as arepazo: its organisation, login
   policy, `registration-roles` and machine user as in `project_arepazo.tf`, and the site's
   `oidc.registerOrganisation` (`tofu output -raw <site>_org_id`). The registration webhook has
   one token, of the machine user in Arepazo; a second such organisation gives that user
   `ORG_USER_MANAGER` there too (`zitadel_org_member`) instead of a user of its own. The token
   was made once - console → Organization (`Arepazo`) → Users → Service Users → `registration`
   → Personal Access Tokens → New, no expiry; shown once, copied, then from the clipboard:

   ```shell
   op item create --account my.1password.com --vault Private --category password \
     --title 'Zitadel | Prod | registration token' "password=$(pbpaste)" >/dev/null
   jq -n --arg t "$(op item get 'Zitadel | Prod | registration token' --account my.1password.com --vault Private --fields password --reveal)" \
     'if ($t|length)==0 then error("empty value - 1Password lookup failed") else {"token":$t} end' \
   | bao kv put secret/zitadel-registration -
   ```

   The ExternalSecret `zitadel-registration` (kubernetes/components/zitadel) brings it to the
   webhook, which reads it at every call.
