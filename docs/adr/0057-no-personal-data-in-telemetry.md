---
status: accepted
date: 2026-11-12
decision-makers: [D3strukt0r]
---

# Personal data in logs and traces: redacted before storage

## Context and Problem Statement

Every request through Traefik is traced and every container's log is kept for weeks
([0054](0054-monitoring-stack.md)). Left as they come, those hold visitors' IP addresses and user
agents, query strings with tokens and e-mail addresses, the text of database queries and errors.
Finding a fault needs path, status and timings, rarely who sent the request.

What personal data may logs and traces keep, and where is the rest removed?

Traces have been redacted since 2026-11-12. On 2026-11-23 the logs were reviewed, and on
2026-11-24 the changes to them were decided.

## Decision Drivers

- Keep what finding faults and slow requests needs; drop what identifies a visitor.
- Fail closed: a redaction that breaks must not let data through.
- The rate-limits check still needs to group requests per visitor
  ([0015](0015-cloudflare-only-and-upload-scan.md)).

## Considered Options

- Redact in Alloy and in the senders before storage; keep the retention
- Keep everything, rely on access control and the retention
- A shorter retention for logs that hold personal data
- An allowlist of trace attributes instead of a list of what to remove

## Decision Outcome

Chosen option: "redact before storage, keep the retention" - the one of logs and traces alike
([0054](0054-monitoring-stack.md) links where it is set).

- **Traces** (live since 2026-11-12): Alloy deletes the visitor's address and user agent, and
  replaces values that can be anyone's data - query and fragment values, user names, e-mail
  addresses, the whole text of database queries and error messages - keeping operation, table,
  status and error type. Traefik itself writes query values as `REDACTED`. A redaction statement
  that fails refuses the sender's batch instead of passing it unredacted. What is removed is a
  list; everything else is kept (user decision 2026-12-01: everything is recorded, with
  exceptions, so no detail a fault needs is missing).
- **Logs** (decided 2026-11-24, as one change): Traefik's access log keeps a hash of the visitor's
  address instead of the address, so per-visitor grouping still works; the WordPress sites'
  nginx logs lose address and user agent (Traefik has them) and query values are redacted, as in
  traces; Matomo's tracking requests are dropped from its nginx log, since their query strings
  are visitor data. The retention stays as it is.

- **The Kubernetes API's audit log is the exception** (2027-01-01): names and addresses are what it
  is for, and the people in it are the cluster's admins, not visitors
  ([0095](0095-kubernetes-api-audit-log.md)).

- **A log line cannot be removed early** (2027-01-01): the logs' bucket is locked for everyone, and
  what Loki deletes at the end of the retention stays hidden a few days longer
  ([`tofu/objectstorage/loki.tf`](../../tofu/objectstorage/loki.tf)). One more reason to redact before
  storage.

### Consequences

- Good, because the traces hold no visitor address, and a broken rule stops traces rather than
  leaking.
- Good, because a log line or a trace still shows where time went and what failed.
- Bad, because a deny list lets through a name nobody listed; every new trace sender needs a look
  at its spans before it goes live.
- Bad, because until the log change is built, logs keep personal data for the whole retention:
  Traefik's log keeps addresses and user agents of failed and slow requests (query values already
  dropped); nginx's logs keep addresses, user agents and query values.

### Confirmation

`AlloySpansDropped` fires when a redaction statement refuses spans. The trace rules were tested in
Docker with crafted spans for each rule (2026-11-12).

## Pros and Cons of the Options

### Keep everything

- Good, because nothing is missing when a fault needs an unusual detail.
- Bad, because weeks of visitors' addresses, tokens in URLs and e-mail addresses in a store
  whose purpose is finding faults.

### A shorter retention for some logs

Considered on 2026-11-23 and declined (30 days then); the retention stays as it is.

- Good, because personal data goes sooner.
- Bad, because faults found late lose their logs, and the data is still stored meanwhile.

### An allowlist of trace attributes

Declined on 2026-12-01.

- Good, because an unknown attribute name is dropped rather than passed.
- Bad, because every attribute nobody listed is dropped too, so a fault can lack the detail that
  would explain it, and a new sender's spans say little until its attributes are listed.

## More Information

- Next stage (decided 2026-11-24, not built): the log changes above, together with Argo CD's
  components at log level `warn`. Grafana's outgoing reporting, news feed and external snapshots
  are off since 2026-12-03
  ([`kubernetes/components/kube-prometheus-stack/README.md`, "Grafana"](../../kubernetes/components/kube-prometheus-stack/README.md#grafana)).
- [`kubernetes/components/alloy/README.md`](../../kubernetes/components/alloy/README.md) - the
  redaction rules and their tests.
- [`kubernetes/components/tempo/README.md`,
  "Design"](../../kubernetes/components/tempo/README.md#design) - what a trace holds.
- [`kubernetes/components/loki/README.md`](../../kubernetes/components/loki/README.md),
  [`kubernetes/components/traefik/README.md`](../../kubernetes/components/traefik/README.md).
- [OpenTelemetry: handling sensitive data](https://opentelemetry.io/docs/security/handling-sensitive-data/)
- [Alloy `otelcol.processor.transform`](https://grafana.com/docs/alloy/latest/reference/components/otelcol/otelcol.processor.transform/),
  [`loki.process` `stage.replace`](https://grafana.com/docs/alloy/latest/reference/components/loki/loki.process/)
- [OpenTelemetry Collector redaction processor](https://github.com/open-telemetry/opentelemetry-collector-contrib/tree/main/processor/redactionprocessor)
  (researched 2026-11-30 for this record: an allowlist of attribute keys with value patterns)
