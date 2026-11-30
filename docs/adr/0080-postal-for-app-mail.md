---
status: proposed
date: 2026-10-18
decision-makers: [D3strukt0r]
---

# Apps' outgoing mail without a hosted relay's limits: Postal, mailomat only as a bridge

## Context and Problem Statement

The apps send mail: the WordPress sites (orders, forms), Zitadel and Matomo, and once built the
wedding app and others. Since 2026-10-18 they send through mailomat, a hosted Swiss relay,
because outgoing port 25 was blocked at first and no own sending setup existed. Its free plan has a small limit
for all senders together and refuses more without warning
([`kubernetes/components/mailomat-watch/README.md`,
"Why"](../../kubernetes/components/mailomat-watch/README.md#why)).

What sends the apps' mail in the long run?

## Decision Drivers

- No staying on other companies' services: "i don't want to stay on other companies services"
  (admin, 2026-10-18; [0007](0007-self-sufficient-open-source.md)).
- One credential per app, per-message status, bounces and suppression, signed webhooks the apps
  can consume.
- Stalwart stays the only server receiving on port 25 ([0074](0074-stalwart-alone.md)).

## Considered Options

- Postal
- Stalwart sending the apps' mail too (researched 2026-11-30 for this record)
- Keep mailomat
- Hyvor Relay (researched 2026-11-30 for this record)

## Decision Outcome

Chosen option: "Postal", decided 2026-10-18. Apps send through SMTP on 587 or Postal's HTTP API,
each with its own credential; Postal tracks every message, handles bounces (Stalwart relays the
bounces for Postal's return-path domain to it) and calls signed webhooks. mailomat stays a bridge
until Postal sends directly; then it is cancelled and its DNS records and SPF includes removed.

Order: reverse DNS on every sending address ([0077](0077-mail-ports-via-traefik.md)) and a
blocklist check, then Postal with the apps switched over, then direct sending. Postal scans with
the central clamd
([`kubernetes/components/clamav/README.md`](../../kubernetes/components/clamav/README.md)); its
scan fails open, so a mail sent during a signature reload may pass unscanned.

### Consequences

- Good, because no hosted relay, no quota of someone else's.
- Good, because the apps get delivery status and bounce handling per message.
- Bad, because Postal stores raw messages in MariaDB (one database per mail server, large
  InnoDB log), which grows backups and binary logs - the shared MariaDB or an own instance is
  decided at the build.
- Bad, because its docs ask for 4 GB and 2 CPUs; the real need on the cluster is to be measured.
- Bad, because known open bugs at the time of writing (MessageDB "Lost connection", a retention
  crash with two workers, encoding errors) are accepted or waited out at the build.
- Bad, because Postal and Stalwart share the sending IPs and their reputation: rate limits per
  app and account.

## Pros and Cons of the Options

### Stalwart sends the apps' mail too (not weighed by the admin; researched 2026-11-30 for this record)

- Good, because one component fewer.
- Bad, because no per-app credentials with message tracking, suppression lists or webhooks - not
  a transactional mail platform.

### Keep mailomat

- Good, because nothing to run.
- Bad, because a hosted service with a small shared quota - only a bridge
  ([0007](0007-self-sufficient-open-source.md)). Its events are watched in the meantime
  ([0058](0058-watching-external-providers.md)).

### Hyvor Relay (not weighed by the admin; researched 2026-11-30 for this record)

- Good, because a self-hosted email API on PostgreSQL alone, AGPL-3.0.
- Bad, because about a year old with a small community, against Postal's nine years.

## More Information

- Postal: <https://docs.postalserver.io/> (MIT; 3.5.0, 2026-11-20)
- Postal issues: <https://github.com/postalserver/postal/issues>
- Hyvor Relay: <https://github.com/hyvor/relay>
- mailomat-watch: [`kubernetes/components/mailomat-watch/README.md`](../../kubernetes/components/mailomat-watch/README.md)
