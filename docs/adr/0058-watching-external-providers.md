---
status: accepted
date: 2026-11-01
decision-makers: [D3strukt0r]
---

# Changes at providers that push nothing: small own watchers reporting changes only

## Context and Problem Statement

Some things that matter happen at providers, outside anything the cluster measures: whether
Hetzner can create a server type at a given hour, a deprecation announced for a server type or image,
an address blocked for abuse, rescue mode switched on, outgoing traffic near the included amount.
And mailomat, which sends the cluster's mail, refuses mail over its free plan's limit without
telling anyone, and keeps its event log only briefly. Neither provider pushes these signals to
us; each has an API.

How does the cluster learn about changes at its providers?

hetzner-watch went live on 2026-11-01, mailomat-watch on 2026-11-19.

## Decision Drivers

- Signals no other part of the cluster sees.
- A message when something changes, not a reminder every few hours while it stays the same.
- Alerts only from the provider's own figures ([0055](0055-alerts-from-exact-numbers.md)).

## Considered Options

- A small watcher per provider in the cluster: stdlib Python, its state in a ConfigMap, messages
  only on change (or alerts from the provider's own events)
- Prometheus alerts on an exporter of the provider's API
- Checking the provider's console and e-mails by hand
- A general change-detection tool such as changedetection.io (researched 2026-11-30 for this
  record)

## Decision Outcome

Chosen option: "a small watcher per provider", because only changes are worth a message:
Alertmanager would repeat a firing alert every few hours instead.

- **hetzner-watch** (a CronJob, read-only API token): collects the values as `key: value` lines,
  compares them with the last run's and sends one ntfy message with what changed
  ([0056](0056-alert-delivery-ntfy.md)). The message goes out before the state is saved, so a
  failed notification is retried, not lost. It looks often because a server type sold out 20
  minutes after it became orderable (2026-11-05); on 2026-11-19 its interval went from 15 to 5
  minutes, since 15 left too little time to act
  ([`kubernetes/components/hetzner-watch/README.md`,
  "How it works"](../../kubernetes/components/hetzner-watch/README.md#how-it-works)).
- **mailomat-watch** (a Deployment, so Prometheus can scrape it): copies every event mailomat
  records into Loki, kept for Loki's retention, and counts them; `MailomatMailLost` fires from
  mailomat's own events.
- **State in a ConfigMap the watcher creates itself, not in git**, because Argo CD's self-heal
  would reset it to the git version every few minutes. Each watcher may read and replace only
  its own ConfigMap.

### Consequences

- Good, because a resize waiting on a server type, an abuse block or a lost mail is known within
  minutes.
- Good, because a quiet provider produces no messages.
- Bad, because each watcher is code of our own to keep working; a failed run raises
  `KubeJobFailed` (hetzner-watch) or `MailomatWatchStale` (mailomat-watch).
- Bad, because what the APIs do not offer stays unwatched: Hetzner's maintenance notices and
  limits, mailomat's usage figure.

## Pros and Cons of the Options

### An exporter and Prometheus alerts

- Good, because the standard path, with history in Prometheus.
- Bad, because a firing alert repeats while the state lasts, and states such as "deprecation
  announced" are news once, not a condition to page about.

### By hand

- Bad, because server types sell out within minutes, and nobody watches a console all day.

### changedetection.io (researched 2026-11-30 for this record)

- Good, because a general tool (Apache-2.0) that diffs web pages or JSON and notifies on change.
- Bad, because another service with its own UI and storage, and the Hetzner and mailomat calls
  need tokens and pagination it would have to be configured for.

## More Information

- [`kubernetes/components/hetzner-watch/README.md`](../../kubernetes/components/hetzner-watch/README.md) -
  what it watches and why, the state, the token.
- [`kubernetes/components/mailomat-watch/README.md`](../../kubernetes/components/mailomat-watch/README.md) -
  events in Loki, the lost-mail alert, a token per domain.
- mailomat is a bridge until mail is self-hosted ([0029](0029-mail-split-by-concern.md),
  [0080](0080-postal-for-app-mail.md)).
- [Hetzner Cloud API](https://docs.hetzner.cloud/), [mailomat](https://www.mailomat.swiss/),
  [changedetection.io](https://github.com/dgtlmoon/changedetection.io)
