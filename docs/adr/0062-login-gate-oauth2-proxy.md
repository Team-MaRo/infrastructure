---
status: accepted
date: 2026-09-30
decision-makers: [D3strukt0r]
---

# UIs without their own Zitadel login: an oauth2-proxy gate

## Context and Problem Statement

Some UIs on the cluster have no login of their own, or none that speaks OpenID Connect: the
Traefik dashboard, Prometheus, Alertmanager, Goldilocks. The database UIs have a login, but only
against the database. Exposing any of them under a public name means anyone can reach them;
keeping them behind a port-forward means every look needs kubectl. Everything else logs in
through Zitadel ([0014](0014-zitadel-single-sign-on.md)).

How are UIs without a Zitadel login of their own made reachable, and what reaches the databases?

## Decision Drivers

- One login for everything: Zitadel, with the role `infra-admin`.
- A database UI is never public without a Zitadel login in front.
- Self-hostable software, open source preferred, source access the minimum
  ([0007](0007-self-sufficient-open-source.md)).

## Considered Options

- oauth2-proxy as a Traefik `forwardAuth` gate
- Port-forwards only
- Adminer as the database UI
- Authelia or Pomerium as the gate - not evaluated by the admin; researched 2026-11-30 for this
  record

## Decision Outcome

Chosen option: "oauth2-proxy as a `forwardAuth` gate". Reasons beyond the drivers above are not
recorded.

- Traefik asks oauth2-proxy about every request to a guarded route; it never proxies a request
  itself. Logged in with `infra-admin`, the request passes; otherwise the browser goes to
  Zitadel, or the request is refused. One cookie for the whole domain, so one login covers every
  guarded UI.
- With oauth2-proxy down, the guarded UIs are unreachable (fail closed); nothing else stops.
- **phpMyAdmin** sits behind the gate and then asks for a MariaDB login, so a stolen gate session
  alone reaches no data and MariaDB's grants decide what each login may do.
- **pgAdmin** has its own Zitadel login and no gate in front (user decision): its login page faces
  the internet, so keeping its image current matters more than for the other UIs: pgAdmin
  publishes security fixes nearly every month, several of them for flaws reachable before a login.
- **Adminer was rejected** (reasons under its option below) and is not to be proposed again.

How to put a new UI behind the gate is in
[`kubernetes/components/oauth2-proxy/README.md`](../../kubernetes/components/oauth2-proxy/README.md).

### Consequences

- Good, because a UI without a login gets Zitadel's login, two-factor included, with one
  annotation and a Middleware copy in its namespace.
- Good, because removing `infra-admin` in Zitadel closes every guarded UI at once.
- Bad, because oauth2-proxy is a confidential client (it refuses to run without a secret); the
  secret lives in 1Password and OpenBao and is rotated by hand.
- Bad, because the gate decides only "in or out": a guarded UI cannot tell who is logged in or
  give different people different rights.

## Pros and Cons of the Options

### Port-forwards only

- Good, because nothing is public.
- Bad, because every look at a dashboard needs kubectl and the admin kubeconfig. They remain the
  break-glass way in ([0061](0061-two-kubeconfigs-break-glass.md)).

### Adminer

- Good, because one PHP file for MariaDB and PostgreSQL alike, actively maintained (v6.3.1,
  2026-11; licence Apache-2.0 or GPL-2.0).
- Bad, because it looks ugly; also a single PHP file with no OIDC login, from a small team (the
  admin, 2026-11-30).

### Authelia (researched 2026-11-30 for this record)

- Good, because Apache-2.0, actively maintained (v4.39.28 on 2026-11-30), a forward-auth server for Traefik
  with per-route rules.
- Bad, because it is an identity provider of its own (users, two-factor, sessions); as a gate in
  front of Zitadel it duplicates what Zitadel already does.

### Pomerium (researched 2026-11-30 for this record)

- Good, because Apache-2.0, actively maintained (v0.34.2, 2026-11-25), identity-aware with
  per-route policies.
- Bad, because it is a reverse proxy itself - requests would pass through it rather than through
  Traefik alone.

## More Information

- [`kubernetes/components/oauth2-proxy/README.md`](../../kubernetes/components/oauth2-proxy/README.md)
- [`kubernetes/components/phpmyadmin/README.md`](../../kubernetes/components/phpmyadmin/README.md),
  [`kubernetes/components/pgadmin/README.md`](../../kubernetes/components/pgadmin/README.md)
- oauth2-proxy (MIT, v7.15.6 released 2026-11-05): https://oauth2-proxy.github.io/oauth2-proxy/
- Traefik ForwardAuth: https://doc.traefik.io/traefik/middlewares/http/forwardauth/
- Authelia: https://www.authelia.com/, Pomerium: https://www.pomerium.com/docs
- Adminer: https://www.adminer.org/
