---
status: proposed
date: 2026-11-19
decision-makers: [D3strukt0r]
---

# Mail aliases: a self-hosted SimpleLogin, forwarding to any verified address

## Context and Problem Statement

The admin's alias domains (`d3st.dev`, `d3st.org` and others) give every service its own address,
forwarded to a real mailbox, with replies sent back through the alias. On 2026-11-30 a hosted
alias service does this, for around 900 aliases. Replacing it is part of the mail plan
([0029](0029-mail-split-by-concern.md), [0007](0007-self-sufficient-open-source.md)).

Which alias service runs on the cluster, and where does alias mail go?

## Decision Drivers

- No further volume, and a Zitadel login: "i don't want to need another volume, and i want
  zitadel login" (admin, 2026-11-19).
- Nobody is forced onto the new mailboxes: "i don't want to force people to use my stalwart
  mailbox" (admin, 2026-11-14).
- Replies and sends from an alias, PGP, and Bitwarden's alias generator keep working.

## Considered Options

- SimpleLogin, self-hosted
- addy.io, self-hosted
- An alias service of our own in Rust
- Stalwart's masked email addresses
- Catch-all addresses only

## Decision Outcome

Chosen option: "SimpleLogin", decided 2026-11-19. Stalwart receives for the alias domains and
relays to SimpleLogin's email handler, which itself speaks SMTP, so no Postfix of its own; it
sends back out through Stalwart. PGP keys live in its PostgreSQL, so it needs no volume, and it
has a generic OpenID Connect login.

- **Forward to any verified address** (2026-11-14): each alias picks its destination, the hosted
  mailboxes people already use included. Stalwart mailboxes come once Stalwart runs, per person,
  by choice.
- **One SimpleLogin user owns the aliases**, the family's destination addresses its mailboxes;
  family members need no account of their own.
- **Migration by CSV** of the own-domain aliases; addy-style content rules become one Stalwart
  system Sieve script.
- An own Rust alias service (design of 2026-11-14) stays the rebuild if SimpleLogin does not
  satisfy.

Before building: SimpleLogin's real memory, the relay from Stalwart to its handler, whether it
accepts Rspamd's verdict ([0075](0075-rspamd-with-ai.md)), and its image, which starts as root.

### Consequences

- Good, because no volume, Zitadel login, replies and PGP kept, the alias domains' MX on our own
  server.
- Bad, because self-hosted SimpleLogin keeps its plan logic: every new user is a free user (5
  aliases, no custom domains or PGP) until marked premium in the database, with fixed caps per
  domain.
- Bad, because its image starts as root and is amd64 only - an own image or an exemption to test.
- Bad, because forwards to outside mailboxes carry our IP's reputation: a "report spam" there
  hurts our sending, so recognised spam is not forwarded, forwards are ARC-signed and the PTR,
  SPF, DKIM and DMARC are needed from day one.
- Bad, because reverse aliases of old reply threads, statistics and blocked senders do not
  migrate.

## Pros and Cons of the Options

### addy.io self-hosted

- Good, because no plan logic, content rules, PGP per recipient.
- Bad, because no OIDC (only proxy authentication), its image needs root, and its own Postfix
  needs a volume for its queue, keyring and DKIM key; it requires its own Rspamd.

### An own alias service in Rust

- Good, because exactly what is needed: LMTP behind Stalwart, stateless, several replicas, no
  plan logic.
- Bad, because weeks of work for a first version - kept as the rebuild if SimpleLogin
  does not satisfy.

### Stalwart's masked email

- Good, because built in (open source since 1.1.1).
- Bad, because receive-only into the owner's Stalwart mailbox: no outside forwarding, no reply
  from the alias, not Bitwarden-compatible, existing aliases cannot be imported.

### Catch-all only

- Bad, because no one-click disable and no overview per alias.

## More Information

Moves into the component's README once the component exists.

- SimpleLogin: <https://github.com/simple-login/app> (AGPL-3.0; v4.83.7, 2026-11-24)
- addy.io: <https://github.com/anonaddy/anonaddy> (AGPL-3.0; v1.7.4)
- Stalwart masked email: <https://stalw.art/docs/>
- ARC (RFC 8617): <https://www.rfc-editor.org/rfc/rfc8617>
