---
status: proposed
date: 2026-10-06
decision-makers: [D3strukt0r]
---

# Mail delivery reports: DMARC and TLS reports to Alertmanager, not to a mailbox

## Context and Problem Statement

Receiving servers send DMARC aggregate reports (`rua`) and TLS reports (TLS-RPT) to an address
the domain names. They tell whether the domain's mail passes SPF and DKIM and whether TLS worked -
or whether someone sends in its name. Read by hand, they are XML attachments nobody opens.

Where do the reports go, and who reads them?

## Decision Drivers

- No reports in the inbox (admin, 2026-10-06).
- Alerts only from exact numbers ([0055](0055-alerts-from-exact-numbers.md)) through the existing
  monitoring ([0054](0054-monitoring-stack.md)).
- No third-party report service ([0007](0007-self-sufficient-open-source.md)).

## Considered Options

- Reports to Stalwart, which analyses them; alerts from its metrics and log events
- A report mailbox read by an exporter (dmarc-metrics-exporter) or parsedmarc (parsedmarc
  researched 2026-11-30 for this record)
- A hosted DMARC report service (researched 2026-11-30 for this record)
- No reports (researched 2026-11-30 for this record)

## Decision Outcome

Chosen option: "reports to Stalwart, alerts from its metrics", planned 2026-10-06. Until Stalwart
runs, no domain carries a `rua` address. Then the DMARC and TLS-RPT records name an address on
Stalwart; Stalwart parses incoming DMARC, TLS and ARF reports itself and exposes counts of
reports with warnings and parse failures as Prometheus metrics and log events, and alert rules
fire on increases. dmarc-metrics-exporter is the fallback if per-source detail is needed.

### Consequences

- Good, because a failing sender or a spoofing attempt shows as an alert, without anyone reading
  XML.
- Good, because nothing new to run beyond Stalwart.
- Bad, because until Stalwart runs, the domains get no reports at all.
- Bad, because Stalwart's metrics count reports with warnings, not which source failed; the
  detail is in the logs or needs the exporter.

## Pros and Cons of the Options

### Exporter or parsedmarc on a report mailbox

- Good, because metrics per reporter, sending domain, DKIM and SPF result (dmarc-metrics-exporter,
  MIT) or dashboards (parsedmarc, Apache-2.0, active).
- Bad, because a mailbox and a poller to run; parsedmarc wants Elasticsearch or OpenSearch for its
  dashboards (researched 2026-11-30 for this record).

### A hosted report service

- Bad, because a third party reads every report ([0007](0007-self-sufficient-open-source.md)).

### No reports (researched 2026-11-30 for this record)

- Bad, because a broken DKIM key or a spoofing campaign would go unseen.

## More Information

Moves into Stalwart's component README once the component exists.

- DMARC (RFC 7489): <https://www.rfc-editor.org/rfc/rfc7489>
- SMTP TLS reporting (RFC 8460): <https://www.rfc-editor.org/rfc/rfc8460>
- Stalwart report analysis: <https://stalw.art/docs/mta/reports/analysis>
- dmarc-metrics-exporter: <https://github.com/jgosmann/dmarc-metrics-exporter>
- parsedmarc: <https://github.com/domainaware/parsedmarc>
