---
status: accepted
date: 2026-11-18
decision-makers: [D3strukt0r]
---

# Alerting where no metric exists: only the source's exact figure, otherwise no alert

## Context and Problem Statement

Some things worth an alert have no metric of their own. Twice, a stand-in was proposed: a
counter built from the uploads proxy's log lines, which would also have fired for a file a page
links to but that never existed; and, on 2026-11-18, a count of the mail WordPress sends, to warn
before mailomat's 200-mail limit - which would have missed the mail Zitadel and Matomo send.

When there is no exact figure for something, is an approximation good enough to alert on?

## Decision Drivers

- "I do NOT want an inaccurate warning/error ... either we can get the number or not"
  (2026-11-18).

## Considered Options

- Alert only on the source's own exact figure; without one, no alert
- Alert on the best available approximation

## Decision Outcome

Chosen option: "only the source's own exact figure", decided 2026-11-18.

- Before an alert is built, its source is named: an API, an exporter, the tool's own metric or
  its own record of an event.
- If no such figure exists, there is no alert; the gap is written down where it applies (as the
  mailomat limit in [`kubernetes/components/mailomat-watch/README.md`](../../kubernetes/components/mailomat-watch/README.md))
  and kept as open work, not filled with a partial count.
- **An exception: a counter built from log lines** is allowed only where each line is the tool's
  own report of exactly that event, so the count is exact - the upload scan's verdicts counted by
  Alloy, a Valkey user line refused ([0054](0054-monitoring-stack.md)). The admin decided this on
  2026-11-30: "log counters are fine when exact, as an exception". Partial counters and estimates
  stay excluded, and so do lines that only hint at an event.

### Consequences

- Good, because a firing alert means what it says.
- Bad, because some risks stay without an alert: going over mailomat's limit shows up only as a
  refused mail (`MailomatMailLost`), never in advance.

## Pros and Cons of the Options

### The best available approximation

- Good, because something warns, even if not always rightly.
- Bad, because it fires on the wrong events or misses part of the right ones - both seen in the
  two proposals above.

## More Information

- [`kubernetes/components/mailomat-watch/README.md`,
  "Metrics and alerts"](../../kubernetes/components/mailomat-watch/README.md#metrics-and-alerts) -
  lost mail from mailomat's own events, no limit alert.
- [`kubernetes/components/kube-prometheus-stack/README.md`,
  "Alerts"](../../kubernetes/components/kube-prometheus-stack/README.md#alerts).
- [Prometheus alerting best practices](https://prometheus.io/docs/practices/alerting/)
- [Google SRE book, "Monitoring Distributed Systems"](https://sre.google/sre-book/monitoring-distributed-systems/)
