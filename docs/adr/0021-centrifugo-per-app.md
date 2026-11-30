---
status: proposed
date: 2026-11-19
decision-makers: [D3strukt0r]
---

# Pushing events to browsers: Centrifugo, one instance per app

## Context and Problem Statement

Apps to come need to push events to browsers as they happen: a download that is ready, a gallery
that got new pictures, who is online. The first is a planned multi-tenant wedding app, one tenant
per wedding. A real-time server holds the browsers' connections; the app's backend publishes to
it, and it decides who may subscribe to which channel.

Which real-time server, and is it shared like the databases or run per app?

## Decision Drivers

- More than one replica must be possible without a paid edition.
- Authorisation checked live by the app, not only by a token issued earlier.
- Shared only where the tool can separate its tenants
  ([0016](0016-central-shared-databases.md)): one app must never publish to, read or disconnect
  another app's channels.
- Self-hosted, open source preferred, source access the minimum
  ([0007](0007-self-sufficient-open-source.md)).

## Considered Options

- Centrifugo, one instance per app
- Centrifugo, one central instance for all apps
- Mercure (FrankenPHP's built-in hub, or standalone)

## Decision Outcome

Chosen option: "Centrifugo, one instance per app". Centrifugo over Mercure was decided on
2026-11-19; one instance per app was confirmed on 2026-11-30, after its documentation showed that
one open-source instance cannot separate apps.

- **Over Mercure**: replicas share state through Valkey in the open-source edition (Mercure's
  high availability is paid); a subscribe proxy lets the app authorise each subscription live;
  and Mercure 1.x's authentication has limits (below).
- **Per app**, because one instance cannot separate apps:
  - The server API's key (`http_api.key`) is one per instance: any app's backend holding it could
    publish, read history and presence, or disconnect users in every app's channels. Not even
    Centrifugo PRO scopes it - a server API token "can call any server API method".
  - There is one set of token keys per instance. Per-app keys are possible only through a
    templated JWKS URL over a fixed list of issuers or audiences (asymmetric keys only), and user
    IDs are not scoped to an app.
  - The connect proxy is one per instance; subscribe and publish proxies can be set per namespace.
- **Tenancy within an app** (the wedding app's weddings): a channel namespace per tenant, and the
  app's subscribe proxy checks every subscription.
- Each instance uses its app's database in `valkey-state` for replicas and history
  ([0020](0020-valkey-cache-and-state.md)).

### Consequences

- Good, because an app's credentials reach only its own channels.
- Good, because an instance can be upgraded, scaled or restarted with one app.
- Bad, because one more Deployment per app that needs real time, each with its own memory.
- Bad, because no automatic publishing from API Platform (which supports Mercure): the backend
  publishes through Centrifugo's HTTP API itself.

## Pros and Cons of the Options

### Centrifugo, one instance per app

- Good, because Apache-2.0, actively released (v6.10.3 on 2026-11-08), WebSocket and SSE, a
  JavaScript client that reconnects and refreshes tokens, presence.
- Good, because its image runs as a non-root user.
- Bad, because some features are only in PRO (single sign-on for the admin UI, token revocation,
  per-operation rate limits) - not planned around: the admin UI stays off or behind the login
  gate ([0062](0062-login-gate-oauth2-proxy.md)), access tokens are short-lived, and Traefik's
  rate limit applies ([0015](0015-cloudflare-only-and-upload-scan.md)).
- Bad, because it exits when Valkey is unreachable at start - it crash-loops until Valkey is up,
  then heals itself (centrifugo issue #1327, researched 2026-11-19).

### Centrifugo, one central instance

- Good, because one Deployment for all apps, like the databases.
- Bad, because of the instance-wide API key, token keys and connect proxy above: apps would not be
  separated.

### Mercure

- Good, because built into FrankenPHP, and API Platform publishes to it by itself.
- Bad, because the open-source hub is single-node only; clustering is in the paid editions.
- Bad, because in Mercure 1.x a key is bound to its issuer, not to topics - any trusted issuer's
  token can grant itself another app's topics - so a central hub could not separate apps either.
- Bad, because browsers can send its token only in the `Authorization` header or a cookie on the
  same registrable domain - the query-parameter token is gone - which rules out a plain
  `EventSource` for sites on their own domains.

## More Information

- Built with the first app that needs it; this record becomes `accepted` then.
- [Centrifugo](https://centrifugal.dev/docs/getting-started/introduction):
  [authentication](https://centrifugal.dev/docs/server/authentication),
  [channels and namespaces](https://centrifugal.dev/docs/server/channels),
  [proxy](https://centrifugal.dev/docs/server/proxy),
  [server API](https://centrifugal.dev/docs/server/server_api),
  [engines (Redis/Valkey)](https://centrifugal.dev/docs/server/engines);
  PRO: [overview](https://centrifugal.dev/docs/pro/overview),
  [client authentication](https://centrifugal.dev/docs/pro/client_authentication),
  [server API enhancements](https://centrifugal.dev/docs/pro/server_api_enhancements) - re-checked
  2026-11-30.
- [Mercure](https://mercure.rocks/), [clustering](https://mercure.rocks/docs/hub/cluster)
