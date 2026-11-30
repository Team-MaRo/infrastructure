---
status: proposed
date: 2026-11-19
decision-makers: [D3strukt0r]
---

# Webmail: Bulwark

## Context and Problem Statement

Stalwart ([0074](0074-stalwart-alone.md)) has no webmail of its own. The webmail is the main
entrance for the family's mailboxes, logging in through Zitadel
([0079](0079-mail-login-per-device.md)).

Which webmail runs in front of Stalwart?

## Decision Drivers

- A modern interface: Roundcube "looks so old" (admin, 2026-11-19).
- Login through Zitadel ([0014](0014-zitadel-single-sign-on.md)).
- No volume, non-root ([0017](0017-hetzner-volumes-retain.md),
  [0012](0012-pod-security-restricted.md)).
- Own Sieve rules for those who want them, as hosted mail providers offer (2026-11-19).

## Considered Options

- Bulwark
- Roundcube
- SnappyMail (researched 2026-11-30 for this record)

## Decision Outcome

Chosen option: "Bulwark", decided 2026-11-19: a JMAP webmail made for Stalwart, with a generic
OpenID Connect login (PKCE) that passes Zitadel's token on to Stalwart, a visual and raw Sieve
editor and vacation replies. It runs as a non-root user with a read-only root; its state goes to
valkey-state ([0020](0020-valkey-cache-and-state.md)), so its pods need no volume and can run
several.

Before building: its maintenance, its login with Zitadel against Stalwart, and its open bugs
(SSO from an iOS home-screen app, sent mail missing from Sent).

### Consequences

- Good, because a modern interface on JMAP, made for this server.
- Good, because no volume and several replicas.
- Bad, because effectively one maintainer, and the project is young (a fork from 2026-03).
- Bad, because its Zitadel login requires Stalwart to use Zitadel as its directory, which decides
  how phones log in ([0079](0079-mail-login-per-device.md)).

## Pros and Cons of the Options

### Roundcube

- Good, because the most widely used open-source webmail, GPL-3.0, active (1.7.7, 2026-11-23),
  plugins for OIDC and managing Stalwart accounts exist.
- Bad, because its interface looks old (admin); IMAP, not JMAP.

### SnappyMail (not weighed by the admin; researched 2026-11-30 for this record)

- Good, because light and modern-looking, AGPL-3.0, active.
- Bad, because IMAP only, and no documented OIDC login of its own.

## More Information

Moves into the component's README once the component exists.

- Bulwark: <https://github.com/bulwarkmail/webmail> (AGPL-3.0; 1.22.1, 2026-11-29)
- Roundcube: <https://roundcube.net/>
- SnappyMail: <https://snappymail.eu/>
- JMAP: <https://jmap.io/>
