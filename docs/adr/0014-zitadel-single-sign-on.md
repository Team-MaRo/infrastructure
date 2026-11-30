---
status: accepted
date: 2026-09-29
decision-makers: [D3strukt0r]
---

# One login for every tool: Zitadel instead of Keycloak, Authentik or Authelia

## Context and Problem Statement

The cluster's UIs (Argo CD, Grafana, OpenBao, pgAdmin, Matomo, the registry), `kubectl`, the
WordPress sites and the apps to come each have a login. Separate accounts per tool mean separate
passwords, separate 2FA and no single place to revoke someone. Some apps will also serve several
customers or tenants, each with their own users.

Which identity provider gives every tool one login?

What a login button says is a naming convention in [AGENTS.md,
"Conventions"](../../AGENTS.md#conventions).

## Decision Drivers

- One account and one place to grant and revoke access, across tools.
- Light on resources: the nodes are small ([0002](0002-k3s-on-hetzner-cloud.md)).
- Tenancy: separate organisations with their own users and domains, for apps with tenants and
  for customer domains to come (the admin's recollection; the recorded driver is the footprint).
- Self-hosted, open source preferred, source access the minimum
  ([0007](0007-self-sufficient-open-source.md)).

## Considered Options

- Zitadel
- Keycloak
- Authentik
- Authelia
- Kanidm (researched 2026-11-30 for this record)

## Decision Outcome

Chosen option: "Zitadel", because of its footprint, over Keycloak: a Go server that keeps all its
data in the shared PostgreSQL ([0016](0016-central-shared-databases.md)). Organisations, each with
its own users, domains and branding, are its tenancy model.

### Consequences

- Good, because one account, one 2FA and one role grant cover every tool; rights come from
  Zitadel's roles, not from each tool's own user list.
- Good, because Zitadel's configuration (projects, roles, apps, policies) is in OpenTofu, so it is
  reviewed like everything else.
- Bad, because Zitadel is on the path of every login; a UI that needs to stay reachable while
  it is down needs a break-glass login of its own.
- Bad, because every tool needs its OIDC wiring, and a few need workarounds (a groups claim
  action, an app in development mode for a CLI callback).

## Pros and Cons of the Options

### Zitadel

- Good, because light (Go) and stores everything in PostgreSQL, no extra cache.
- Good, because organisations are built in, with per-organisation domains and branding.
- Bad, because AGPL-3.0 since v3 - fine for running it, a constraint only for modifying it
  (researched 2026-11-30 for this record).
- Bad, because security releases have run ahead of the Helm chart; the image is pinned above the
  chart's for that
  ([`kubernetes/components/zitadel/README.md`](../../kubernetes/components/zitadel/README.md)).

### Keycloak

- Good, because the most widely used, Apache-2.0, with every protocol and extension.
- Bad, because Java, and more resources.

### Authentik

- Bad, because of tenancy: its "tenants" became "brands", a soft multi-tenancy only (the admin,
  2026-11-30). Per its docs the rename came in 2024.2, applications and providers stay global, and
  full tenancy was an enterprise preview.
- Researched 2026-11-30 for this record: Python with a Go outpost, MIT core plus an enterprise
  part.

### Authelia

- Bad, because of tenancy: it has no organisations (the admin, 2026-11-30).
- Researched 2026-11-30 for this record: very light (Go, Apache-2.0), but users come from a file
  or LDAP, with no user self-service - an authentication portal more than an identity provider
  for tenants.

### Kanidm (researched 2026-11-30 for this record)

- Good, because Rust, MPL-2.0, light, with OIDC and LDAP.
- Bad, because no organisations or tenants, and a smaller ecosystem of integration guides.

## More Information

- [`kubernetes/components/zitadel/README.md`](../../kubernetes/components/zitadel/README.md) -
  how it runs, its database and keys; [`tofu/zitadel/README.md`](../../tofu/zitadel/README.md) -
  what is configured inside it.
- Related: the login gate for UIs without their own login
  ([0062](0062-login-gate-oauth2-proxy.md)), the WordPress logins
  ([0069](0069-wordpress-logins-via-sso.md)), the two kubeconfigs
  ([0061](0061-two-kubeconfigs-break-glass.md)).
- [Zitadel](https://zitadel.com/docs), [organisations](https://zitadel.com/docs/concepts/structure/organizations),
  [repository](https://github.com/zitadel/zitadel)
- [Keycloak](https://www.keycloak.org/)
- [Authentik](https://goauthentik.io/), [release 2024.2 (tenants become brands)](https://docs.goauthentik.io/releases/2024.2/)
- [Authelia](https://www.authelia.com/)
- [Kanidm](https://kanidm.com/)
