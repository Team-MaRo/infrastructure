---
status: proposed
date: 2026-11-20
decision-makers: [D3strukt0r]
---

# Sharing files with people: Gokapi as an app of its own

## Context and Problem Statement

The admin wants to hand files to people and receive files from them through a link, without a
hosted service. Short links are planned separately (Kutt on `d3st.dev`,
[0072](0072-kutt-short-links.md)); some tools offer both in one.

Which tool shares files, and does it also do short links?

## Decision Drivers

- Separation of concerns (admin): one tool per job.
- Requirements (2026-10-30): Single Sign-On ([0014](0014-zitadel-single-sign-on.md)), no extra
  volume ([0017](0017-hetzner-volumes-retain.md)), files kept at most 14 days, everyone the admin
  allows can upload.
- Self-hosted, open source preferred, source access the minimum
  ([0007](0007-self-sufficient-open-source.md)).

## Considered Options

- Gokapi
- Zipline
- PsiTransfer
- Pingvin Share (researched 2026-11-30 for this record)

## Decision Outcome

Chosen option: "Gokapi, as a separate app", because of separation of concerns: file sharing is
one app, short links another. It keeps its files in Object Storage and its state in Valkey, so it
needs no volume, logs in through OpenID Connect with a group restriction, and has real file
requests (someone uploads to the admin through a link).

It waits for a Gokapi release that contains the admin's upstream PR #440 and the fix for #433
(non-admins could not create their first file request). No Zipline in the meantime - no second
app and no migration later (2026-11-20).

### Consequences

- Good, because nothing on a volume: files in a bucket, state in
  [valkey-state](0020-valkey-cache-and-state.md).
- Good, because uploads pass Traefik's upload scan like everything else
  ([0015](0015-cloudflare-only-and-upload-scan.md)).
- Bad, because Gokapi has no maximum lifetime of its own; a bucket lifecycle rule deletes files
  after 14 days, and Gokapi's hourly cleanup drops entries whose object is gone (verified).
- Bad, because the build waits on an upstream release; the last one is v2.2.4 of 2026-03-10.

## Pros and Cons of the Options

### Gokapi

- Good, because AGPL-3.0, Go, S3 and Valkey, OIDC with groups, file requests.
- Bad, because releases are infrequent.

### Zipline

- Good, because MIT, PostgreSQL and S3, an expiry enforced for everyone, and active (v4.8.4 of
  2026-11-20).
- Bad, because it combines file sharing with a URL shortener - against the separation of
  concerns.
- Bad, because chunked uploads use temporary node disk about the size of the file, and it runs as
  one replica.

### PsiTransfer

- Good, because simple, BSD-2-Clause, active (v2.4.6 of 2026-11-10).
- Bad, because it stores only on local disk - rejected.

### Pingvin Share (researched 2026-11-30 for this record)

- Bad, because its repository was archived in 2026; no longer an option.
- Not weighed by the admin.

## More Information

Moves into the component's README once the component exists.

- Gokapi: <https://github.com/Forceu/Gokapi>, docs: <https://gokapi.readthedocs.io/>
- Zipline: <https://github.com/diced/zipline>
- PsiTransfer: <https://github.com/psi-4ward/psitransfer>
- Pingvin Share: <https://github.com/stonith404/pingvin-share>
- Scanning files inside Gokapi as well (beyond the upload scan) is an open idea, not decided.
