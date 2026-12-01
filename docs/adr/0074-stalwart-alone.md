---
status: proposed
date: 2026-10-05
decision-makers: [D3strukt0r]
---

# Mail server without volumes or root: Stalwart alone, on PostgreSQL and Object Storage

## Context and Problem Statement

The mail system is split by concern ([0029](0029-mail-split-by-concern.md)); at its centre sits
the mail server: it receives on port 25, holds mailboxes, speaks IMAP, JMAP and submission, and
sends. The cluster runs restricted Pod Security ([0012](0012-pod-security-restricted.md)) and
avoids volumes ([0017](0017-hetzner-volumes-retain.md)).

Which mail server, and does anything sit beside it (Postfix in front, Dovecot behind)?

## Decision Drivers

- No further paid volumes (admin, 2026-10-05).
- No root and no Pod Security exemption.
- Small memory ([0011](0011-memory-sizing.md)).
- Reuse the shared PostgreSQL ([0016](0016-central-shared-databases.md)), Object Storage and the
  central clamd ([`kubernetes/components/clamav/README.md`](../../kubernetes/components/clamav/README.md)).

## Considered Options

- Stalwart alone, its store in the shared PostgreSQL and its blobs in Object Storage
- Postfix in front of Stalwart, or Stalwart in front of Dovecot
- Postfix and Dovecot
- mailcow, Mailu, docker-mailserver, Mail-in-a-Box, Maddy, Mox

## Decision Outcome

Chosen option: "Stalwart alone", decided 2026-10-05 (design A) and kept after the separation was
re-researched on 2026-11-13 ("i'm not doing the separation i think"). Stalwart is one Rust binary
that keeps its queue, index and configuration in PostgreSQL and its mail bodies in Object Storage
(blob store S3, decided 2026-11-24), so it needs no volume, runs as a non-root user, and can use
the central clamd through a milter. Nothing paid: no Enterprise licence (2026-11-24).

- Build on Stalwart 1.x (1.0 changed the database layout; no in-place upgrade from 0.16).
- One replica to start, from the official Helm chart.
- Configuration declared as code where possible (a tofu provider or `stalwart-cli apply`), with a
  configuration snapshot as backup.
- Its own spam filter gives way to Rspamd ([0075](0075-rspamd-with-ai.md)).

### Consequences

- Good, because no volume, no root, one component for SMTP, IMAP, JMAP and Sieve.
- Good, because the queue is in PostgreSQL, so a pod restart loses no mail.
- Bad, because majors break (0.16 dropped the REST API, 1.0 the database layout); each upgrade is
  a planned change.
- Bad, because multi-tenancy and its AI classifier are Enterprise-only
  ([0029](0029-mail-split-by-concern.md), [0075](0075-rspamd-with-ai.md)).
- Bad, because caches size themselves from the pod's memory limit and must be lowered by hand.
- Bad, because one company steers the project (AGPL-3.0 with an Enterprise licence beside it).

## Pros and Cons of the Options

### Postfix in front or Dovecot behind

- Good, because Postfix and Dovecot are the most proven parts there are.
- Bad, because splitting saves no Stalwart memory (its queue stays, local delivery goes through
  it); Postfix's file queue needs a volume and its master runs as root; Dovecot CE 2.4 has no S3
  storage and dropped replication (2026-11-13).

### Postfix and Dovecot

- Good, because the most proven stack there is.
- Bad, because open-source Dovecot has no S3 storage (that is Dovecot Pro) and dropped
  replication in 2.4, Postfix's queue needs a volume to be safe, and Postfix's master runs as
  root - rejected for volumes and Pod Security (2026-10-05, re-researched 2026-11-13).

### Suites and others

- The all-in-one suites were rejected with the mail plan
  ([0029](0029-mail-split-by-concern.md)).
- Mox (Go, MIT) stays the fallback: a webmail of its own, but no SSO, no DAV and no Sieve.

## More Information

- Stalwart: <https://stalw.art/docs/> (v1.2.2, 2026-11-30)
- Stalwart memory and caches: <https://stalw.art/docs/performance/memory>
- Mox: <https://www.xmox.nl/>
- Maddy: <https://maddy.email/>
- Dovecot CE 2.4: <https://doc.dovecot.org/>
- Postfix non-root operation: <https://www.postfix.org/SECURITY_README.html>
