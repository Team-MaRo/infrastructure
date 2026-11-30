---
status: accepted
date: 2026-09-28
decision-makers: [D3strukt0r]
---

# Alert delivery that works when the cluster does not: ntfy, priority by severity

## Context and Problem Statement

Alertmanager, Gatus and the provider watches ([0058](0058-watching-external-providers.md)) must
reach the admin's phone. The channel must work when the cluster does not, and the tools must be
self-hostable ([0007](0007-self-sufficient-open-source.md)).

Through which channel do alerts arrive, and how is urgent told from the rest?

## Decision Drivers

- Alerts must not depend on the cluster they report on.
- Self-hostable, open source; notifications go to ntfy, email or Matrix - not Telegram, Discord
  or Slack ([AGENTS.md, "Design principles"](../../AGENTS.md#design-principles)).
- A critical alert must stand out from a warning on the phone.

## Considered Options

- ntfy, hosted at ntfy.sh until ntfy runs self-hosted outside the cluster, one topic, priority by
  severity
- Email
- Matrix
- Telegram, Discord or Slack
- Gotify, Pushover (researched 2026-11-30 for this record)

## Decision Outcome

Chosen option: "ntfy on ntfy.sh, one topic, priority by severity". The hosted ntfy.sh is an accepted
exception to self-hosting, because alerts must not depend on the cluster; it is a bridge that
moves to a self-hosted ntfy outside the cluster with the home lab
([0006](0006-home-lab-on-proxmox.md)).

- The priority says how loud: `critical` is the loudest, warnings quieter, `info` goes nowhere
  (it stays in Grafana). Alertmanager's webhook cannot set ntfy's priority header, so there is
  one receiver per severity with the priority in the topic URL; ntfy's built-in Alertmanager
  template formats the message. Senders that post directly set their own priority (Gatus' sits
  between the two), so the phone sees more than two levels - each sender's value is in its own
  configuration.
- On the free plan a topic cannot be reserved, so its unguessable name is the secret: it lives in
  OpenBao and never in git.
- Gatus, hetzner-watch and Keel's update messages go to the same topic directly; everything else
  goes through Alertmanager. Moving or renaming the topic means changing all of them.

### Consequences

- Good, because one app on the phone shows everything, with critical alerts loud.
- Good, because the channel itself does not depend on the cluster.
- Bad, because every sender - Gatus, Alertmanager, hetzner-watch, Keel - runs inside the
  cluster: a complete outage sends no alert until Gatus moves home
  ([`kubernetes/components/gatus/README.md`](../../kubernetes/components/gatus/README.md)).
- Bad, because it is one channel: if ntfy.sh is down or refuses messages, nothing arrives, and
  the alert about failed deliveries goes the same way (found 2026-11-20).
- Bad, because a firing warning is repeated only at the route's long repeat interval (the
  chart's default, not set by us), so a warning can fire for long unnoticed.

## Pros and Cons of the Options

### Email

Declined on 2026-11-24 ("no emails") as a second channel.

- Good, because independent of ntfy.
- Bad, because the admin does not want more emails ("i don't want more emails", the admin,
  2026-11-30).

### Matrix

- Good, because self-hostable and on the list of acceptable channels.
- Bad, because no Matrix server existed on 2026-11-30 ([0030](0030-matrix-synapse-mas.md)), and one inside
  the cluster would share its outages.

### Telegram, Discord, Slack

- Bad, because SaaS-only - ruled out by the design principles.

### Gotify, Pushover (researched 2026-11-30 for this record)

- Gotify: Good, because self-hosted and MIT-licensed. Bad, because its phone app is Android-only
  and it needs its own server from day one.
- Pushover: Good, because reliable delivery and priorities with escalation. Bad, because
  closed-source SaaS.

## More Information

- Next stage (decided 2026-11-24, not built): no email channel; a warning that keeps firing
  escalates to critical after a set time, the delay going into the Alertmanager config when
  built. After that: ntfy self-hosted outside the cluster, Gatus with its own
  token ([`kubernetes/components/gatus/README.md`](../../kubernetes/components/gatus/README.md)).
- [`kubernetes/components/kube-prometheus-stack/README.md`,
  "Alerts"](../../kubernetes/components/kube-prometheus-stack/README.md#alerts) - receivers, inhibit
  rules, the heartbeat.
- [`kubernetes/components/gatus/README.md`,
  "Before the first sync"](../../kubernetes/components/gatus/README.md#before-the-first-sync) -
  creating the topic and token.
- [ntfy](https://docs.ntfy.sh/), [publishing and templates](https://docs.ntfy.sh/publish/),
  [repository](https://github.com/binwiederhier/ntfy)
- [Alertmanager configuration](https://prometheus.io/docs/alerting/latest/configuration/)
- [Gotify](https://gotify.net/), [Pushover](https://pushover.net/)
- [matrix-alertmanager-receiver](https://github.com/metio/matrix-alertmanager-receiver)
