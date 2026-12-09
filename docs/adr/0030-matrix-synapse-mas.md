---
status: proposed
date: 2026-11-20
decision-makers: [D3strukt0r]
---

# Chat, bridges and alerts: Matrix with Synapse and the Matrix Authentication Service

## Context and Problem Statement

The admin wants one place for chat with family and friends, for the messengers the admin and the
admin's family already use (Signal, WhatsApp), for alerts, and for public community rooms. The messengers in use
are closed and hosted; notifications must go through self-hostable services, never Telegram,
Discord or Slack ([0007](0007-self-sufficient-open-source.md)).

Which chat system, and which server for it?

## Decision Drivers

- Federation: talk to people on other Matrix servers (admin).
- Bridges for the admin's and the family's existing messenger accounts: Signal and WhatsApp a
  must.
- Login through Single Sign-On ([0014](0014-zitadel-single-sign-on.md)), including in the
  current Element X apps.
- Calls; Element as the client on phones and computers.
- No volume where avoidable ([0017](0017-hetzner-volumes-retain.md)); the shared PostgreSQL
  ([0016](0016-central-shared-databases.md)).

## Considered Options

- Matrix with Synapse and the Matrix Authentication Service (MAS)
- Matrix with a lighter server (Tuwunel, continuwuity)
- Matrix with Dendrite

Other chat systems were not compared. The servers above were weighed in Claude's recommendation
of 2026-11-20; the admin did not evaluate other servers.

## Decision Outcome

Chosen option: "Matrix with Synapse and MAS", because Matrix federates - it talks to other Matrix
servers (admin). Synapse with MAS was Claude's recommendation, which the admin took: Synapse is
the reference server with the most bridges and client features, and MAS is what lets Element X
log in through Zitadel (Synapse's older SSO login does not count for Element X).

Decided 2026-11-20 for all four uses: family chat, bridges, alerts, communities.

### Consequences

- Good, because one client for family chat, bridged messengers and alerts, and rooms on other
  servers reachable.
- Good, because mautrix bridges are multi-user: one instance per network, each person logs in
  their own account, nothing runs twice.
- Bad, because bridged chats are decrypted on our server (encryption only up to the bridge).
- Bad, because Synapse writes media to local disk first; keeping media in Object Storage needs our
  own Synapse image with the S3 storage provider ([0022](0022-images-on-docker-hub.md)) and a
  small cache volume, since the chart always mounts one.
- Bad, because unofficial clients risk bans on WhatsApp (and warnings on Telegram and Discord).
- Bad, because the whole stack is estimated at 1.5-2.5 GB of memory - to be measured against the
  nodes.
- Bad, because calls need public UDP on the nodes and DNS-only names - Cloudflare proxies only
  HTTP.
- Bad, because costly to reverse: the Matrix server name, and with it every user ID, cannot
  change once federation starts; a new name means new accounts and rooms for everyone.

## Pros and Cons of the Options

### Synapse with MAS

- Good, because AGPL-3.0, the reference implementation, actively released (Synapse 1.166.0 and
  MAS 1.30.0 of 2026-11-24); Element's ESS Community chart bundles Synapse, MAS, Element Web,
  calls and `.well-known`.
- Bad, because Python and heavier than the alternatives.

### Tuwunel, continuwuity

- Good, because lighter (Rust), Apache-2.0, both active (Tuwunel v2.1.0, continuwuity v26.9.4,
  both 2026-11-26).
- Bad, because they store in RocksDB on a volume, and their Element X and MAS support was
  unverified (2026-11-20).

### Dendrite

- Bad, because it is in maintenance mode: "only security fixes are being applied" (its README,
  read 2026-11-30) - out.

## More Information

Design decided before the build (2026-11-20), to be written into its component README when built:

- Server name `d3strukt0r.dev`, Synapse at `matrix.d3strukt0r.dev`, delegated through
  `.well-known` on the apex. The server name is permanent.
- The ESS Community chart, our own Synapse image with `synapse-s3-storage-provider`, a 1-2 Gi
  cache volume cleaned regularly. Upstream: issue element-hq/ess-helm#1830 and PR #1831 make that
  volume optional (emptyDir); switch once released.
- Bridges (Signal and WhatsApp first; Threema has no maintained bridge for personal accounts)
  outside the chart, each on the shared PostgreSQL.
- Bridges decided 2026-12-09 (admin: "yes all bridges"): all six - Signal, WhatsApp, Telegram,
  Discord, Meta (Messenger and Instagram) and Google Messages - added one at a time, each measured
  for 14 days before the next ([0011](0011-memory-sizing.md)). WhatsApp is tried with a test
  account first; the ban risk is accepted (WhatsApp on 2026-12-03, Meta with the bridges).
- Database connections: at their defaults Synapse, MAS and six bridges would hold most of the
  shared PostgreSQL's 100 connections (3 reserved for superusers), so their pools are set smaller
  at the build. Chosen 2026-12-09: the bridgev2 bridges 3 open and 1 idle, mautrix-discord 5, MAS
  5, Synapse at the chart's 10 (defaults read 2026-12-09: bridgev2 5/1, mautrix-discord 20/2,
  MAS 10).
- Login by QR code (MSC4108) is wanted (admin, 2026-12-09): ESS turns it on by default and it
  needs MAS; at the build its rendezvous paths must pass our route through `cloudflare-only`.
- Calls through LiveKit and lk-jwt-service with LiveKit's built-in TURN.
- Alerts: Alertmanager had no Matrix receiver on 2026-11-20; a webhook bridge (Hookshot or
  matrix-alertmanager-receiver). Matrix runs on the cluster it would report on; alert delivery
  that must not depend on the cluster is [0056](0056-alert-delivery-ntfy.md). Decided
  2026-12-03: matrix-alertmanager-receiver posts into an unencrypted room that is not federated -
  nothing that posts alerts could encrypt without a volume and experimental Synapse settings.
- Bridge images come from `dock.mau.dev`, added to Kyverno's allowed registries at the build
  (decided 2026-12-03; limited to the Matrix namespace if Kyverno allows it).
- Build order: Synapse, MAS and Element first, then bridges one by one, then calls, then alerts.

Links:

- Synapse: <https://element-hq.github.io/synapse/latest/>
- MAS: <https://element-hq.github.io/matrix-authentication-service/>
- ESS Community: <https://github.com/element-hq/ess-helm>
- Tuwunel: <https://github.com/matrix-construct/tuwunel>; continuwuity:
  <https://github.com/continuwuity/continuwuity>
- Dendrite: <https://github.com/element-hq/dendrite>
- mautrix bridges: <https://docs.mau.fi/bridges/>
