---
status: proposed
date: 2026-11-19
decision-makers: [D3strukt0r]
---

# Password manager: self-hosted Vaultwarden instead of 1Password

## Context and Problem Statement

Passwords, the admin's and the family's, live in 1Password, a hosted service the admin has only
because of work. This repository leans on it too: the bootstrap Secrets come from 1Password
(`ansible/secrets.yml`), and every reference to an item carries its title and link (AGENTS.md).
Shared vaults with family members are a must.

What should hold the passwords instead?

## Decision Drivers

- Self-hosted, open source preferred, source access the minimum
  ([0007](0007-self-sufficient-open-source.md)).
- A service with apps on mobile and desktop, usable by less tech-savvy members of the admin's
  family (admin).
- Family sharing: shared collections with members per collection, a personal vault per person.
- Login through Single Sign-On ([0014](0014-zitadel-single-sign-on.md)), little memory, no
  volume ([0017](0017-hetzner-volumes-retain.md)).

## Considered Options

- Vaultwarden (Bitwarden-compatible server, Rust)
- KeePass (KeePassXC and compatible apps)
- Bitwarden's own server, self-hosted (researched 2026-11-30 for this record)
- Passbolt (researched 2026-11-30 for this record)

## Decision Outcome

Chosen option: "Vaultwarden", because it is a service with Bitwarden's apps on every phone and
computer, simple enough for the family, and written in Rust. KeePass was rejected because it
means syncing a file.

Decided 2026-11-19; on 2026-11-24 the admin made it the next app to build.

### Consequences

- Good, because the official Bitwarden apps, browser extensions and CLI work against it.
- Good, because organisations and collections, which Bitwarden's own server sells, are free.
- Good, because it is small (estimated 64 MiB request, 192 MiB limit - to be measured) and
  stores in the shared PostgreSQL ([0016](0016-central-shared-databases.md)).
- Bad, because it is an unofficial reimplementation, not affiliated with Bitwarden; a client
  release can need a Vaultwarden release first.
- Bad, because the official image has no S3 support: we build and publish our own
  ([0022](0022-images-on-docker-hub.md)) and follow every release.
- Bad, because the master password stays mandatory even with SSO; a forgotten one loses that
  member's vault unless account recovery was enrolled before.
- Bad, because 1Password attachments do not migrate through Bitwarden's importer.
- After it runs, this repository's 1Password wiring (the Ansible lookups, the "title + link"
  convention, `op` runbooks) moves to it or to OpenBao - a change of its own.

## Pros and Cons of the Options

### Vaultwarden

- Good, because AGPL-3.0, actively released (1.37.5 of 2026-11-01), SSO through OpenID Connect
  since 1.35.0.
- Bad, because file Sends to specific people with email verification are not supported
  (password-protected Sends are, and are enough - admin, 2026-11-20).

### KeePass

- Good, because it needs no server at all.
- Bad, because the database is a file to sync between devices - rejected by the admin for that.

### Bitwarden's own server (researched 2026-11-30 for this record)

- Good, because it is the vendor's own code, which the vendor has audited by third parties.
- Bad, because the standard deployment is many containers; "Bitwarden lite" is one image but its
  docs call it "intended for personal use and home-labs"; parts of the server are under the
  Bitwarden License, not an open-source one.
- Not weighed by the admin.

### Passbolt (researched 2026-11-30 for this record)

- Good, because AGPL-3.0 and built for team sharing.
- Bad, because it is aimed at teams, with its own clients and a PGP key per user - a harder start
  for family members than a familiar password-manager app.
- Not weighed by the admin.

## More Information

Design decided before the build (2026-11-19 to 2026-11-24), to be written into its component
README when built:

- Attachments (used heavily) and file Sends in Object Storage through our own image built with
  the `s3` feature, no volume; attachments capped at what Cloudflare's proxy accepts in one
  request ([`tofu/cloudflare/README.md`](../../tofu/cloudflare/README.md#context)) and the upload
  scan takes ([0015](0015-cloudflare-only-and-upload-scan.md)).
- Push notifications through Bitwarden's EU relay.
- One organisation for the family with a collection per shared 1Password vault; each private
  vault into its owner's account; members invited by email (needs SMTP); the organisation's
  account-recovery policy with automatic enrolment on before anyone is invited.
- Attachments migrated by a script against a real 1Password export, written and tested at build
  time.
- Hostname `vaultwarden.d3strukt0r.dev`, not `vault.` (mistaken for HashiCorp Vault).

Links:

- Vaultwarden: <https://github.com/dani-garcia/vaultwarden>, wiki:
  <https://github.com/dani-garcia/vaultwarden/wiki>
- Bitwarden lite: <https://bitwarden.com/help/install-and-deploy-lite/>
- KeePassXC: <https://keepassxc.org/>
- Passbolt: <https://www.passbolt.com/>
