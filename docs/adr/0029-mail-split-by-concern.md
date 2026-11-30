---
status: proposed
date: 2026-10-05
decision-makers: [D3strukt0r]
---

# Building the mail system: one tool per concern instead of an all-in-one suite

## Context and Problem Statement

The cluster will host mail for the admin's own domains: mailboxes, aliases, a spam filter, a
webmail, mail sent by the apps, and the reports that tell whether mail arrives. On 2026-11-30
mailboxes and aliases are hosted services, and app mail goes through mailomat, a hosted bridge
([0007](0007-self-sufficient-open-source.md)). An all-in-one suite would do all of it in one
place, but none fits the cluster's limits. The admin also intends to offer mailboxes to customers
(2026-10-05), whose domains already receive mail at their own providers.

How is the mail system put together, and when is it opened to customers?

## Decision Drivers

- No further paid volumes (admin, 2026-10-05) and no Pod Security exemptions
  ([0017](0017-hetzner-volumes-retain.md), [0012](0012-pod-security-restricted.md)).
- Small memory on small nodes ([0011](0011-memory-sizing.md)).
- Reuse what the cluster already runs: the shared databases, Object Storage, the central clamd
  ([0016](0016-central-shared-databases.md)).
- Self-hosted, replacing the hosted services ([0007](0007-self-sufficient-open-source.md)).
- For customer mailboxes: one abusing or compromised account can put the shared sending IPs on
  blocklists for everyone; hosting someone else's mail brings legal duties (a data processing
  agreement under Swiss and EU data protection law, retention and deletion, restore promises);
  and customers expect support and availability from a cluster run by one admin
  ([0008](0008-as-little-manual-care-as-possible.md)).

## Considered Options

- A mail server at the centre, each further concern a tool of its own, each decided on its own
- An all-in-one mail suite (mailcow, Mailu, docker-mailserver, Mail-in-a-Box)
- The classic stack, Postfix and Dovecot (with Rspamd)
- For customers: mailboxes from the start, or only after the own setup has run stably for a few
  months

## Decision Outcome

Chosen option: "split by concern", with customer mailboxes only after the own setup has run
stably for a few months (both decided 2026-10-05). Splitting as a principle is separation of
concerns, as for file sharing ([0027](0027-gokapi-file-sharing.md)) (the admin, 2026-11-30): a
mail server covers mailboxes and transport, and the admin chose the other concerns' tools for
reasons of their own, each in its record.

| Concern | Where it is decided |
|---|---|
| Mail server, mailboxes | [0074](0074-stalwart-alone.md) |
| Spam filter with AI | [0075](0075-rspamd-with-ai.md) |
| Aliases | [0076](0076-simplelogin-aliases.md) |
| Mail ports into the cluster | [0077](0077-mail-ports-via-traefik.md) |
| Webmail | [0078](0078-bulwark-webmail.md) |
| Logging in from mail clients | [0079](0079-mail-login-per-device.md) |
| Calendars and contacts | [0031](0031-nextcloud.md) |
| App mail | [0080](0080-postal-for-app-mail.md) |
| Delivery reports | [0081](0081-mail-reports-to-alertmanager.md) |

**Customer mailboxes come last.** Until then a customer's domain keeps its MX at its provider;
the mail server routes mail for such domains to that provider rather than delivering it locally,
and Postal sends the domain's app mail with a DKIM selector of its own beside the provider's.
Memory does not decide it - a mail server's memory grows with concurrent connections and
throughput, not with stored mailboxes; reputation, the legal duties and support expectations do.

### Consequences

- Good, because each piece can be replaced on its own (the alias service, for example, may later
  be rebuilt as an own Rust service).
- Good, because each tool is chosen for its job, and one decision changes one record.
- Good, because the setup is proven on the admin's own mail before anyone else depends on it.
- Bad, because more components to run, connect and upgrade than one suite, and their seams
  (the mail server relaying to the alias service, the spam filter's verdict reaching the Junk
  folder, Junk moves training the filter) are ours to build.
- Bad, because offering customer mailboxes needs per-account rate limits, monitoring and an abuse
  process first.

## Pros and Cons of the Options

### Split by concern around one mail server

- Good, because no piece needs a volume, and each can be built in its own phase.
- Bad, because the integration work above.

### All-in-one suite

- Good, because one install, the pieces already wired together.
- Bad, because mailcow needs several GiB of memory; Mailu and docker-mailserver are Postfix and
  Dovecot stacks (below); Mail-in-a-Box wants a whole machine - rejected (2026-10-05).

### Postfix and Dovecot

- Good, because the most proven stack there is.
- Bad, because open-source Dovecot has no S3 storage (that is Dovecot Pro) and dropped
  replication in 2.4, Postfix's queue needs a volume to be safe, and Postfix's master runs as
  root - rejected for volumes and Pod Security (2026-10-05, re-researched 2026-11-13).

### Customer mailboxes from the start

- Good, because customers would not wait.
- Bad, because the risks above meet an unproven setup.

## More Information

**When customer mailboxes come up again:** multi-tenancy (in Stalwart's free edition only the
admin manages accounts; per-customer admins, isolation and branding are Enterprise-only), sending
reputation (rate limits, monitoring, abuse process), the legal agreement, support expectations,
and scaling. A customer's own Zitadel on their domain is a separate item.

- mailcow: <https://docs.mailcow.email/>; Mailu: <https://mailu.io/>;
  docker-mailserver: <https://docker-mailserver.github.io/docker-mailserver/latest/>;
  Mail-in-a-Box: <https://mailinabox.email/>
- Dovecot 2.4 storage: <https://doc.dovecot.org/>
- Stalwart editions: <https://stalw.art/pricing/>, multi-tenancy:
  <https://stalw.art/docs/auth/multi-tenancy>
- Swiss data protection (FADP / nDSG): <https://www.edoeb.admin.ch/en/the-new-fadp>
