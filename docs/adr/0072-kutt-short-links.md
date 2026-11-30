---
status: proposed
date: 2026-10-30
decision-makers: [D3strukt0r]
---

# Short links: Kutt on d3st.dev

## Context and Problem Statement

Short links are wanted on the short domain `d3st.dev`, for the admin and the admin's family, with
a web UI to create them and an API (a WordPress "Get shortlink" hook is an idea). Hosted
shorteners are third-party services ([0007](0007-self-sufficient-open-source.md)).

Which shortener runs on the cluster?

## Decision Drivers

- Login through Zitadel ([0014](0014-zitadel-single-sign-on.md)), no extra login gate.
- No volume ([0017](0017-hetzner-volumes-retain.md)); the shared PostgreSQL
  ([0016](0016-central-shared-databases.md)) with verified TLS.
- Self-hosted, not tied to one provider's platform.

## Considered Options

- Kutt
- Shlink
- YOURLS
- Chhoto URL
- Zipline
- Dub, Sink

## Decision Outcome

Chosen option: "Kutt", planned 2026-10-30, because it is the one with a working OpenID Connect
login that runs on PostgreSQL without a volume.

- Everything on `d3st.dev`: UI, login and links (a Kutt custom domain belongs to one user, so
  everyone allowed creates links on the default domain).
- Login only through Zitadel (form login off), with a Zitadel role for access; mail off.
- PostgreSQL with verify-full; no Redis (Kutt's cannot use an ACL user); one replica.

The build waits for the admin's upstream pull request to Kutt to be released
([AGENTS.md, "Conventions"](../../AGENTS.md#conventions)); the build plan restarts from its first
step then.

### Consequences

- Good, because no volume and no second login.
- Good, because an API exists for other apps to create links.
- Bad, because Kutt's image runs as root and runs its migrations in its start command; both are
  overridden (non-root UID, read-only root) - untested.
- Bad, because the pod crashes at start when Zitadel's discovery cannot be reached.
- Bad, because the first admin can be created only while the user table is empty, through a
  port-forward before the Ingress exists.

## Pros and Cons of the Options

### Shlink

- Good, because mature, MIT, active (5.1.9, 2026-11-21), PostgreSQL.
- Bad, because no OIDC: its web client would need oauth2-proxy in front, and its PostgreSQL TLS
  goes only to `require`, not verify-full.

### YOURLS

- Good, because long-lived and widely used.
- Bad, because no working OIDC login.

### Chhoto URL

- Good, because tiny (Rust).
- Bad, because SQLite, which needs a volume.

### Zipline

- Bad, because a file host with shortening only as a side feature.

### Dub, Sink

- Bad, because tied to hosted services: Dub's self-hosting relies on hosted databases and
  analytics, Sink runs on Cloudflare Workers.

## More Information

Moves into the component's README once the component exists.

- Kutt: <https://github.com/thedevs-network/kutt> (MIT; v3.2.6, 2026-07-05)
- Shlink: <https://shlink.io/>
- YOURLS: <https://yourls.org/>
- Chhoto URL: <https://github.com/SinTan1729/chhoto-url>
- Zipline: <https://zipline.diced.sh/>
- Dub self-hosting: <https://dub.co/docs/self-hosting>
- Sink: <https://github.com/ccbikai/Sink>
