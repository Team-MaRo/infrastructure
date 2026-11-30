---
status: proposed
date: 2026-11-19
decision-makers: [D3strukt0r]
---

# Calendars, contacts, tasks and files: Nextcloud instead of Google and instead of the mail server

## Context and Problem Statement

The admin's phone syncs calendars, contacts and tasks with Google (through DAVx5 and open-source
calendar and task apps), and files over WebDAV. Google is a hosted service
([0007](0007-self-sufficient-open-source.md)). The planned mail server, Stalwart
([0074](0074-stalwart-alone.md)), serves CalDAV and CardDAV as well as mail; two servers for the
same calendars would split people's data.

What should be the server behind those apps, and which server holds calendars and contacts?

## Decision Drivers

- Self-hosted, open source preferred, source access the minimum
  ([0007](0007-self-sufficient-open-source.md)).
- Standard protocols the phone's apps already speak: CalDAV, CardDAV, WebDAV; push for instant
  sync (WebDAV-Push for DAVx5).
- A web interface for calendars and contacts, and sharing within the family.
- Calendars and contacts for the planned mailboxes as well.
- Single Sign-On for the admin and the family ([0014](0014-zitadel-single-sign-on.md)); no volume
  ([0017](0017-hetzner-volumes-retain.md)); the shared database
  ([0016](0016-central-shared-databases.md)).

## Considered Options

- Nextcloud
- Stalwart's built-in CalDAV and CardDAV
- OpenCloud or ownCloud Infinite Scale with Radicale (researched 2026-11-30 for this record)
- A DAV-only server (Radicale, Baïkal, Davis) (researched 2026-11-30 for this record)

The admin compared Nextcloud with Stalwart's DAV (2026-11-19); the other options were researched
for this record and not weighed by the admin.

## Decision Outcome

Chosen option: "Nextcloud", decided 2026-11-19 as the replacement for Google and as the one
server for calendars and contacts. In the admin's comparison Nextcloud has the web UI, family
sharing and `dav_push` for DAVx5; Stalwart's DAV would win only on processing invitations on the
server. Nextcloud serves CalDAV, CardDAV and WebDAV with web apps for calendar, contacts and
tasks.

Stalwart's CalDAV and CardDAV stay unused - they have no off switch, so the DAV endpoints are
blocked or their permissions dropped when Stalwart is built (JMAP calendars stay as they are).

### Consequences

- Good, because one server for calendars, contacts, tasks and files, with web apps and sharing.
- Good, because the official desktop client gets instant sync through `notify_push`.
- Good, because the mail server stays only a mail server.
- Bad, because running it without a volume does not work with the official image's entrypoint or
  Helm chart: on an empty directory every start looks like a fresh install and upgrades never
  run. It needs our own image and start script, which generate `config.php` at every start and
  run `occ upgrade` when the image is newer ([0022](0022-images-on-docker-hub.md)).
- Bad, because it is PHP and large; its memory is to be measured once it runs.
- Bad, because with Object Storage as primary storage the bucket is not browsable without
  Nextcloud, and orphaned objects are not cleaned up - a bucket-size alert watches it.
- Bad, because invitations that arrive by mail are not entered into calendars on the server; the
  mail or calendar app handles them.
- Bad, because Stalwart's DAV endpoints must be closed deliberately, or people may find and use a
  second, empty calendar.

## Pros and Cons of the Options

### Nextcloud

- Good, because AGPL-3.0, very widely used, actively released; MariaDB and Object Storage
  supported; Zitadel login through `user_oidc`.
- Bad, because large and PHP; upgrades only one major at a time.

### Stalwart's CalDAV and CardDAV

- Good, because nothing more to run, and server-side invitation processing.
- Bad, because the web interface, family sharing and WebDAV-Push were Nextcloud's in the admin's
  comparison (2026-11-19).

### OpenCloud or ownCloud Infinite Scale (researched 2026-11-30 for this record)

- Good, because Go, Apache-2.0, no database; OpenCloud (a fork of oCIS) is active.
- Bad, because neither has calendars or contacts of its own: OpenCloud forwards CalDAV and
  CardDAV to a separate Radicale container, supported "best effort", with no UI for them.

### A DAV-only server (researched 2026-11-30 for this record)

- Good, because very small (Radicale, Baïkal; Davis, MIT, active).
- Bad, because no files and no web apps, a third component beside the mail server and Nextcloud
  for calendars alone, and Radicale stores on disk (a volume).
- The admin did not know about them and may reconsider (the admin, 2026-11-30) - the question
  stays open to revisit.

## More Information

Design decided before the build (2026-11-19, researched further 2026-11-20 and 2026-11-24), to be
written into its component README when built:

- Database: the shared MariaDB (Nextcloud sets READ COMMITTED per session, so the server keeps its
  default).
- Files: Object Storage as primary storage, no volume; `config.php` generated from OpenBao values
  and a ConfigMap at every start; the used apps (`user_oidc`, `notify_push`, `dav_push`, calendar,
  contacts, tasks) baked into the image.
- Users: the admin and the family, each with a Zitadel account and a role in Nextcloud's own
  Zitadel project.
- Public behind Cloudflare and the `cloudflare-only` chain
  ([0015](0015-cloudflare-only-and-upload-scan.md)) and Nextcloud's Zitadel login; no VPN.
- Backups within Hetzner until the home lab holds the off-site copy (bucket versioning and the
  MariaDB backups), the bucket and the database together
  ([0018](0018-backups-versioned-crosswise.md)).
- Migration from Google (export, import, switching the DAVx5 account) is a step of its own.

Links:

- Nextcloud admin manual: <https://docs.nextcloud.com/server/latest/admin_manual/>
- Nextcloud Calendar: <https://apps.nextcloud.com/apps/calendar>
- `dav_push`: <https://github.com/bitfireAT/nc_ext_dav_push>
- `notify_push`: <https://github.com/nextcloud/notify_push>
- Stalwart CalDAV and CardDAV: <https://stalw.art/docs/collaboration/overview>
- OpenCloud Radicale integration:
  <https://docs.opencloud.eu/docs/admin/configuration/radicale-integration>
- ownCloud Infinite Scale: <https://github.com/owncloud/ocis>
- Radicale: <https://radicale.org/>; Baïkal: <https://sabre.io/baikal/>;
  Davis: <https://github.com/tchapi/davis>
