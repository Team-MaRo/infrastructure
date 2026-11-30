---
status: proposed
date: 2026-11-20
decision-makers: [D3strukt0r]
---

# Scanned documents: paperless-ngx, on prod first

## Context and Problem Statement

A document management system is wanted: scanned and mailed documents with OCR, tags and search.
It could run on prod or wait for the home lab
([0006](0006-home-lab-on-proxmox.md)), where storage is cheap and documents stay at home.

Which system, and where does it run?

## Decision Drivers

- Login through Zitadel ([0014](0014-zitadel-single-sign-on.md)).
- The shared PostgreSQL and Valkey ([0016](0016-central-shared-databases.md),
  [0020](0020-valkey-cache-and-state.md)).
- Storage: prod avoids volumes ([0017](0017-hetzner-volumes-retain.md)); the home lab did not
  exist on 2026-11-20.
- Prod's memory is tight ([0011](0011-memory-sizing.md)).

## Considered Options

- paperless-ngx on prod with one Hetzner Volume, movable home once the home lab runs
- paperless-ngx in the home lab
- Papra

## Decision Outcome

Chosen option: "paperless-ngx on prod with one Hetzner Volume", decided 2026-11-20, so it can be
used without waiting for the home lab; moving it home stays possible through its own exporter
and importer (documents, metadata, users and permissions; logins through Zitadel keep matching). It is built after the
cluster's memory is checked.

paperless-ngx has no S3 storage for documents (its maintainers declined it in core), so one
volume of about 10 GB holds its media and data - an exception to [0017](0017-hetzner-volumes-retain.md)'s
preference, stated here. Its backups go encrypted and versioned to Object Storage.

### Consequences

- Good, because the system is usable before the home lab exists.
- Good, because Zitadel login with group sync, PostgreSQL with verify-full, Valkey, IMAP
  ingestion and German and English OCR all fit without changes to the image.
- Bad, because one more paid volume, and the pod is tied to the volume's node while it runs.
- Bad, because sensitive documents sit on rented servers; paperless-ngx has no encryption at
  rest since v3.0.
- Bad, because roughly 0.8 GiB idle and 2 GiB during OCR on a tight cluster.

## Pros and Cons of the Options

### paperless-ngx in the home lab

- Good, because storage from the storage server with snapshots, a scanner folder on the home
  network, documents at home.
- Bad, because it waits for the home lab and needs a way in from outside.

### Papra

- Good, because files in S3 with its own encryption.
- Bad, because its database is SQLite or libSQL only (storage again), no IMAP ingestion, fewer
  features, one maintainer - rejected.

### Docspell, Mayan EDMS (researched 2026-11-30 for this record)

- Docspell (GPL-3.0, Scala) and Mayan EDMS (enterprise-oriented, heavier) are the other
  established self-hosted systems; neither was weighed by the admin.

## More Information

Moves into the component's README once the component exists.

S3 mounted as a filesystem for its documents (Mountpoint-S3, csi-s3, GeeseFS) was rejected: no
rename or locks, or not atomic on Hetzner's Object Storage. JuiceFS was rejected separately: large
default requests, mount-pod OOM bugs, I/O errors on failover and a complex disaster recovery
(researched 2026-10-31; the admin, 2026-11-24: "i doubt i'll use it").

- paperless-ngx: <https://docs.paperless-ngx.com/> (GPL-3.0; v3.5.1, 2026-11-18)
- Exporter and importer: <https://docs.paperless-ngx.com/administration/#exporter>
- Papra: <https://github.com/papra-hq/papra>
- Docspell: <https://docspell.org/>
- Mayan EDMS: <https://www.mayan-edms.com/>
