# objectstorage

## Purpose

Buckets and bucket policies, through the `aminueza/minio` provider - the one Hetzner's
own docs use.

| Bucket | Managed here | Policy |
|---|---|---|
| `d3strukt0r-tfstate` | bucket (created by hand, adopted through `imports.tf`) and policy | every action denied to every other key |
| `d3strukt0r-prod-etcd` | bucket, object lock, lifecycle, policy | only the snapshot key and the admin key; the snapshot key may upload, read and delete, but not bypass the lock or change the bucket's rules |
| `d3strukt0r-prod-loki` | bucket, object lock (nobody can lift it), lifecycle, policy | only Loki's key and the admin key; only the admin key may change the bucket or delete an old version, and not even that one within the lock |
| `d3strukt0r-prod-tempo` | bucket, lifecycle, policy | only Tempo's key and the admin key; only the admin key may change the bucket |
| `d3strukt0r-prod-mariadb-backups` | bucket, lifecycle (expiry), policy | only the MariaDB backup key and the admin key; only the admin key may change the bucket |
| `d3strukt0r-prod-postgres-backups` | bucket, lifecycle, policy | only the PostgreSQL backup key and the admin key; only the admin key may change the bucket |
| `d3strukt0r-prod-openbao-snapshots` | bucket, object lock, lifecycle, policy | only OpenBao's snapshot key and the admin key; like the etcd bucket, the key cannot bypass the lock or change the bucket's rules |
| `d3strukt0r-prod-wedding-manuele-robine` | bucket, versioning, lifecycle, policy | only the app's key and the admin key; only the admin key may change the bucket or delete an old version |
| `d3strukt0r-prod-rubynnn-portfolio` | bucket, versioning, lifecycle, policy, `uploads/healthcheck.txt` | only the app's key, its uploads proxy's key (read only) and the admin key; only the admin key may change the bucket or delete an old version |
| `d3strukt0r-prod-arepazo` | bucket, versioning, lifecycle, policy, `uploads/healthcheck.txt` | as rubynnn-portfolio's: the app's key, its uploads proxy's key (read only), the admin key |
| `d3strukt0r-prod-wundexpertinplus` | bucket, versioning, lifecycle, policy, `uploads/healthcheck.txt` | as rubynnn-portfolio's: the app's key, its uploads proxy's key (read only), the admin key |
| `d3strukt0r-prod-d3strukt0r-portfolio` | bucket, versioning, lifecycle, policy, `uploads/healthcheck.txt` | as rubynnn-portfolio's: the app's key, its uploads proxy's key (read only), the admin key |
| `d3strukt0r-prod-matomo` | bucket, versioning, lifecycle, policy | only Matomo's key and the admin key; only the admin key may change the bucket or delete an old version |
| `d3strukt0r-prod-clamav` | bucket, lifecycle, policy | only clamd's key and the admin key; only the admin key may change the bucket. The last good virus signatures, so clamd starts without ClamAV's mirror ([`kubernetes/components/clamav`](../../kubernetes/components/clamav/README.md)) |
| `d3strukt0r-prod-zot` | bucket, versioning (old versions kept, `noncurrent_days` in [`zot.tf`](zot.tf)), lifecycle, policy | only the registry zot's key and the admin key; only the admin key may change the bucket or delete an old version. Versioned so a layer deleted by zot's garbage collection, a bug or a mistake can be restored: a rebuilt image gets a new digest |

## Context

Shared rules, credentials and the state backend are in [`../README.md`](../README.md).

### Not managed here

The Object Storage keys - no provider has a resource for them, so they and their console
labels live only in the Hetzner console.

## Design

### Layout

One file per bucket, except for two kinds that repeat: each is one `for_each` definition over
a `locals` map, and its buckets are named `d3strukt0r-prod-<key>`.

- [`wordpress-uploads.tf`](wordpress-uploads.tf) - `local.wordpress_sites`, one entry per
  WordPress site with the access key IDs of the app's key and of its uploads proxy's key:
  bucket, versioning, lifecycle, policy and `uploads/healthcheck.txt`
  (`minio_s3_bucket.prod_wordpress_uploads["<site>"]` and so on).
- [`snapshots.tf`](snapshots.tf) - `local.prod_snapshot_buckets`, one entry per locked
  snapshot bucket with its writer's access key ID: bucket, object lock, lifecycle, policy
  (`minio_s3_bucket.prod_snapshots["<name>"]`; today `etcd` and `openbao-snapshots`).

[`moved.tf`](moved.tf) maps the addresses the buckets had while each was written out in a
file of its own (2026-12-02). It stays after the apply, so any older copy of the state migrates
the same way.

### Every key reaches every bucket

Hetzner S3 keys are valid for every bucket in the project, with every permission. The only
way to scope one is a bucket policy, so `tofu/objectstorage` writes every policy as
`Deny` + `NotPrincipal` naming the admin key, `arn:aws:iam:::user/p<project_id>:<access_key>`
(`local.admin_principal`), plus at most the one cluster key that bucket is for
(the `local.<bucket>_principal` values in [`locals.tf`](locals.tf); for the WordPress sites'
and the snapshot buckets, built from the key IDs in their map entries, see
[Layout](#layout)); the WordPress sites' buckets also name their uploads proxy's read-only key.
That covers keys that do not exist yet, so
**each key the cluster holds reaches only its own bucket**. The cluster keys' access key IDs
(not their secrets) are `etcd_access_key_id`, `loki_access_key_id`,
`mariadb_backups_access_key_id` and `postgres_backups_access_key_id` in the module's tfvars; a
mistyped one shuts only that key out of its bucket. A `NotPrincipal` naming two keys was proven
on the Loki bucket first (2026-09-28): the admin key kept full access, and the etcd key got
`AccessDenied` there.

**A new bucket's policy takes about 15 minutes to hold everywhere.** Hetzner's gateways learn a
new bucket and its policy one by one; until all have, each request lands on one that may not
know them yet. Measured on 2026-10-03 with a key the policy shuts out: in the first ~13 minutes
after the apply it could read and write in the bucket on some requests, others answered 404 for
the bucket itself; from then on, an hour of tests every 5 minutes denied it every time. A bucket
that existed before showed no such gap. So **nothing goes into a new bucket within 15 minutes of
its apply**, and a policy test run right after the apply proves nothing - repeat it after that.

**A bucket's own key cannot change its bucket or erase its history** (since 2026-11-19). Every
policy also denies every key but the admin key `s3:PutLifecycleConfiguration`,
`s3:PutBucketVersioning`, `s3:PutBucketPolicy`, `s3:DeleteBucketPolicy` and `s3:DeleteBucket`
(`OnlyTheAdminKeyMayChangeTheBucket`); in every versioned bucket the same statement also
denies `s3:DeleteObjectVersion` (`OnlyTheAdminKeyMayChangeTheBucketOrDeleteVersions`). Whoever takes over an app
holds its key; without these rules they could switch versioning off, shorten the lifecycle,
replace the policy or purge the old versions - the very history that versioning keeps for such a
case. Plain `DeleteObject` stays allowed: in a versioned bucket it only sets a delete marker,
the old version stays until the lifecycle rule expires it (Hetzner's own process, not a key),
and no app here deletes versions itself. The etcd and OpenBao buckets go further with their own
rule (`OnlyTheAdminKeyMayLoosenProtection`, below). Checking it with the app's key:

```sh
# the app's own key, here rubynnn-portfolio's from OpenBao
rp() { AWS_ACCESS_KEY_ID=$(bao kv get -field=access-key secret/rubynnn-portfolio-s3) AWS_SECRET_ACCESS_KEY=$(bao kv get -field=secret-key secret/rubynnn-portfolio-s3) aws --no-cli-pager --endpoint-url https://nbg1.your-objectstorage.com --region nbg1 s3api "$@" --bucket d3strukt0r-prod-rubynnn-portfolio; }
echo test > /tmp/probe
rp put-object --key probe --body /tmp/probe --output text
rp delete-object --key probe --output text                    # allowed: only a delete marker
v=$(rp list-object-versions --prefix probe --query 'Versions[0].VersionId' --output text)
m=$(rp list-object-versions --prefix probe --query 'DeleteMarkers[0].VersionId' --output text)
rp delete-object --key probe --version-id="$v" --debug 2>&1 | grep -m1 '<Code>'                         # AccessDenied
rp put-bucket-versioning --versioning-configuration Status=Suspended --debug 2>&1 | grep -m1 '<Code>'   # AccessDenied
# the admin key cleans up
aws --no-cli-pager --profile d3strukt0r-hetzner s3api delete-object --bucket d3strukt0r-prod-rubynnn-portfolio --key probe --version-id="$v"
aws --no-cli-pager --profile d3strukt0r-hetzner s3api delete-object --bucket d3strukt0r-prod-rubynnn-portfolio --key probe --version-id="$m"
```

`--debug ... | grep '<Code>'` because Hetzner answers a denial with an empty `<Message>`, and the
aws CLI then fails with `argument of type 'NoneType' is not a container or iterable` instead of
printing `AccessDenied`. `--no-cli-pager` keeps every answer out of `less`. Tested 2026-11-19 on
rubynnn-portfolio: upload and delete marker allowed, version delete and suspending versioning
`403 AccessDenied` from two different gateways about eight minutes after the apply.

**Every bucket has a lifecycle rule** that aborts multipart uploads not completed within 7
days: a broken large upload leaves its parts behind, invisible in a listing but stored and
billed. **A versioned bucket's rule also expires noncurrent versions** and then orphaned
delete markers - versioning never forgets on its own. An unversioned bucket's rule does no
more than the abort: its writer deletes old data itself (Loki's compactor, a backup tool's
retention), and a second deleter could remove objects the tool still expects. The one
exception is `d3strukt0r-prod-mariadb-backups`, whose writer does not prune everything (see
below). **Whether Hetzner expires current objects depends on versioning**, both tested:

- **Unversioned: yes.** An object in a test bucket with a one-day `Expiration` rule was gone the
  next day (uploaded 2026-10-02, checked 2026-10-04) - so the 35-day rule of the unversioned
  `d3strukt0r-prod-mariadb-backups` does delete old backups and binlogs. Confirmed at scale on
  2026-11-03: the binlogs archived on 2026-09-28 were gone, the oldest left was from 2026-09-29
  00:05 UTC.
- **Versioned: no.** On a versioned bucket the current objects stayed (2026-09-25 to 28),
  although uploads answer with an `Expiration` header that suggests otherwise; there the rule
  only removes noncurrent versions and, with `expired_object_delete_marker`, orphaned markers.

- **`d3strukt0r-tfstate`: every action denied to every other key** - the Hetzner web
  console included, which reads buckets under its own identity and so shows "Ressource ist
  blockiert" and no files. Browse it with the admin key (aws CLI, or an S3 client such as
  Cyberduck on `nbg1.your-objectstorage.com`). The bucket predates the
  repo and is adopted through `tofu/objectstorage/imports.tf`, with `prevent_destroy`. It
  holds this module's own state too, so it must never leave the config. On import the
  provider reads the custom policy as `acl = "private"`, the default, so there is no ACL
  diff - an ACL change would clear the policy. The allowed
  key must be the one in the `[d3strukt0r-hetzner]` profile, since the backends use it and
  this module must stay able to change the policy. The provider cannot read AWS profiles
  (only its own attributes or `MINIO_*` variables), so `locals.tf` parses that section of
  `~/.aws/credentials` with `file()` + `regex()` - no second copy that could drift, and no
  secret in state, since locals and provider configuration are not stored. The regex
  expects `aws_access_key_id` before `aws_secret_access_key`.
- **A wrong principal is a lockout** - see [below](#a-wrong-principal-is-a-lockout) for the
  staged procedure any change to how the principal is built goes through.
- **`d3strukt0r-prod-etcd`: object lock in GOVERNANCE mode, plus a lifecycle rule** that
  removes noncurrent versions, and orphaned delete markers after that ([`snapshots.tf`](snapshots.tf);
  why GOVERNANCE: [ADR 0018](../../docs/adr/0018-backups-versioned-crosswise.md)). Since a
  Hetzner key holds the governance bypass like any permission, the policy denies
  `s3:BypassGovernanceRetention` and all lock, lifecycle and policy changes to every key but
  the admin's - the snapshot key included. A first statement shuts out every key but those
  two entirely. Object lock was only possible at creation and made versioning permanent. A
  leaked cluster key can therefore add delete markers but cannot destroy a locked snapshot.
- **`d3strukt0r-prod-loki`: object lock in COMPLIANCE mode**, the only bucket with it
  ([`loki.tf`](loki.tf); why: [ADR 0095](../../docs/adr/0095-kubernetes-api-audit-log.md)). Nobody can
  delete a log, shorten the lock or delete the bucket before the time is up, Hetzner's console
  and the admin key included. Loki's compactor deletes old logs, which only hides them until the
  lifecycle rule removes the hidden version, so a deletion can be undone ("If logs were deleted" in
  [`kubernetes/components/loki/README.md`](../../kubernetes/components/loki/README.md#if-logs-were-deleted)). Only the admin key and Loki's key (console label
  `prod loki`, 1Password [`Hetzner | S3 | prod loki`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=obsu3brgoh5l3yxawnbbvq4wi4&h=my.1password.com), OpenBao `secret/loki-s3`) reach it.
- **`d3strukt0r-prod-tempo`: unversioned, no lock**, like Loki's: lifecycle rule only for
  incomplete uploads; Tempo's compactor deletes traces past their retention (`retention` in
  [`values.yaml`](../../kubernetes/components/tempo/values.yaml)). Only the admin key and
  Tempo's key (console label `prod tempo`, 1Password [`Hetzner | S3 | prod tempo`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=ndah5ezo3ycg2iah7zxbw2isfe&h=my.1password.com), OpenBao
  `secret/tempo-s3`) reach it.
- **`d3strukt0r-prod-mariadb-backups`: unversioned, objects expire**
  ([`mariadb-backups.tf`](mariadb-backups.tf)). It holds the MariaDB operator's physical backups
  and archived binary logs. The operator deletes backups past their retention itself but never
  the binary logs, so the lifecycle rule expires everything a few days after that retention -
  long enough that every kept backup still has its binary logs.
  Only the admin key and the backup key (console label `prod mariadb backups`, 1Password
  [`Hetzner | S3 | prod mariadb backups`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=qttplkz3cky6llsjgw7zhww5bu&h=my.1password.com), OpenBao `secret/mariadb-backups-s3`) reach it.
- **`d3strukt0r-prod-postgres-backups`: unversioned, lifecycle rule only for incomplete
  uploads.** It holds CloudNativePG's base backups and archived WAL (Barman Cloud plugin) of
  the shared PostgreSQL. The plugin deletes base backups past their retention together with the
  WAL they no longer need, so nothing else expires here. Only the admin key and the backup key
  (console label `prod postgres backups`, 1Password [`Hetzner | S3 | prod postgres backups`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=xwoxypf5ibmqtcfl7gwjuxx4re&h=my.1password.com),
  OpenBao `secret/postgres-backups-s3`) reach it.
- **`d3strukt0r-prod-openbao-snapshots`: object lock, GOVERNANCE, like the etcd bucket**
  (same lifecycle rule and two-statement policy, `prevent_destroy`;
  [`snapshots.tf`](snapshots.tf)). OpenBao's snapshot agent deletes snapshots
  past its retention itself - only delete markers here, the versions stay locked and the
  lifecycle rule removes them later - so a stolen snapshot key cannot destroy a backup.
  Only the admin key and the snapshot key (console label `prod openbao snapshots`, 1Password
  [`Hetzner | S3 | prod openbao snapshots`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=7wzbdy35bhtgqn6ahbqyoaiuum&h=my.1password.com), OpenBao `secret/openbao-snapshot-s3`) reach it.
- **`d3strukt0r-prod-wedding-manuele-robine`: versioned, no lock.** The media of
  wedding-manuele-robine (uploads through the API's flysystem, private - the API serves them).
  The only copy of the guests' uploads, so a deleted or overwritten file stays recoverable for a while
  (`noncurrent_version_expiration` in [`wedding-manuele-robine.tf`](wedding-manuele-robine.tf)), then the orphaned delete markers go;
  `prevent_destroy`. Only the admin key and the app's key (console label
  `prod wedding-manuele-robine`, 1Password
  [`Hetzner | S3 | prod wedding-manuele-robine`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=ytvt5yczmlghqtf7ki6orppn6e&h=my.1password.com), OpenBao
  `secret/wedding-manuele-robine-s3`) reach it. The app signs with region `eu-west-1`
  (hard-coded in its code), which Hetzner accepts.
- **`d3strukt0r-prod-rubynnn-portfolio`: versioned, no lock, two keys.** The uploads of the
  WordPress site rubynnn-portfolio: WordPress writes them through S3-Uploads with the app's key
  (console label `prod rubynnn-portfolio`, 1Password
  [`Hetzner | S3 | prod rubynnn-portfolio`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=j3phtimnb5zbwonzf655meqrb4&h=my.1password.com), OpenBao `secret/rubynnn-portfolio-s3`), and
  the site's uploads proxy reads them with a key of its own (console label
  `prod rubynnn-portfolio uploads-proxy`, 1Password
  [`Hetzner | S3 | prod rubynnn-portfolio uploads-proxy`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=3icb7ypn2ub7bk7x2yzbwhkrfm&h=my.1password.com), OpenBao
  `secret/rubynnn-portfolio-uploads-proxy-s3`), so the bucket is never public. The policy has
  three statements, each `Deny` + `NotPrincipal`: everything for all but the three keys; every
  write (`PutObject`, the deletes, `PutObjectAcl`, `AbortMultipartUpload`) for all but the app's
  and the admin key, so the proxy key only reads; bucket changes (lifecycle, versioning, policy,
  deletion) for all but the admin key. Versions and lifecycle as for wedding-manuele-robine.
- **`d3strukt0r-prod-arepazo`: the same for the shop arepazo** - keys `prod arepazo` (1Password
  [`Hetzner | S3 | prod arepazo`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=t6onf7inzynbh6oqvdggcrdzoy&h=my.1password.com), OpenBao `secret/arepazo-s3`) and
  `prod arepazo uploads-proxy` (1Password [`Hetzner | S3 | prod arepazo uploads-proxy`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=gs5mn5w3sfbqsljokq3ukhjtjy&h=my.1password.com),
  OpenBao `secret/arepazo-uploads-proxy-s3`). It also holds invoice PDFs with customer data, which
  the site's nginx never hands to the proxy.
- **`d3strukt0r-prod-wundexpertinplus`: the same for the old Wund Expertin Plus site** - keys
  `prod wundexpertinplus` (1Password [`Hetzner | S3 | prod wundexpertinplus`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=zyx2nlhgljreoo2fsjin3asxde&h=my.1password.com),
  OpenBao `secret/wundexpertinplus-s3`) and `prod wundexpertinplus uploads-proxy` (1Password
  [`Hetzner | S3 | prod wundexpertinplus uploads-proxy`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=efxryvkeefiviz5rcpdtufguye&h=my.1password.com),
  OpenBao `secret/wundexpertinplus-uploads-proxy-s3`).
- **`d3strukt0r-prod-d3strukt0r-portfolio`: the same for the WordPress portfolio at
  `old.d3strukt0r.dev`** - keys `prod d3strukt0r-portfolio` (1Password
  [`Hetzner | S3 | prod d3strukt0r-portfolio`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=wyr7zalw5eg53ne2a7onksizr4&h=my.1password.com),
  OpenBao `secret/d3strukt0r-portfolio-s3`) and `prod d3strukt0r-portfolio uploads-proxy` (1Password
  [`Hetzner | S3 | prod d3strukt0r-portfolio uploads-proxy`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=46pr4rdzkhd5cwevum44y74lui&h=my.1password.com),
  OpenBao `secret/d3strukt0r-portfolio-uploads-proxy-s3`).
- **The WordPress buckets hold `uploads/healthcheck.txt`** (`ok`, a `minio_s3_object` next to
  the bucket): Gatus fetches it through the site's uploads proxy every 5 minutes
  ([`../../kubernetes/components/gatus/README.md`](../../kubernetes/components/gatus/README.md)).
  WordPress does not know it; deleting it turns the site's uploads check red.
- **`d3strukt0r-prod-matomo`: Matomo's files that outlive its pod** - the DB-IP city
  database, which Matomo's monthly GeoIP job uploads and every pod start copies into Matomo
  (kubernetes/components/matomo). One key, `prod matomo` (1Password
  [`Hetzner | S3 | prod matomo`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=4vhpkhsjy4meb3pqhgvhu2zsge&h=my.1password.com), OpenBao `secret/matomo-s3`), reads and writes; only the admin key changes the
  bucket. Versions and lifecycle as for wedding-manuele-robine.
- **Provider `aminueza/minio`, `s3_compat_mode` off.** The `aws` provider cannot refresh a
  bucket here (it reads Accelerate, Website, Logging, Replication and Tagging, all
  unimplemented). Compat mode would swallow "not implemented" errors, object lock and
  lifecycle included, so an unsupported setting would look applied while doing nothing.
  Off, anything Hetzner rejects fails loudly. Tagging and the provider's MinIO edition probe
  already degrade gracefully without it. `minio_ssl` defaults to `false` and must stay set.
- **A plan can briefly show `minio_s3_bucket_object_lock_configuration` as "will be
  created".** The provider drops it from state when a read says the bucket or its lock
  configuration does not exist, and Hetzner's gateways answered that once for a moment
  during the first stage-B apply, while the setting was intact. Check with
  `aws s3api get-object-lock-configuration` before anything else; re-applying is harmless,
  since it writes the identical default retention.
- **The bucket's `acl` (default `private`) clears the bucket policy** when the bucket is
  created or its `acl` changes. Never set `acl` on these buckets - the policy resource owns
  the policy.

## Decisions

- [0018](../../docs/adr/0018-backups-versioned-crosswise.md) Backups against losing the provider:
  versioned, always deletable, crosswise between Hetzner and home
- [0047](../../docs/adr/0047-object-storage-buckets.md) S3 keys valid for every bucket: one bucket
  per purpose, each key confined by bucket policy

## Runbooks

### Running it

Needs `project_id`, `etcd_access_key_id`, `loki_access_key_id`, `tempo_access_key_id`,
`mariadb_backups_access_key_id`, `postgres_backups_access_key_id`,
`openbao_snapshots_access_key_id`, `wedding_manuele_robine_access_key_id`,
`rubynnn_portfolio_access_key_id`, `rubynnn_portfolio_uploads_proxy_access_key_id`,
`arepazo_access_key_id`, `arepazo_uploads_proxy_access_key_id`,
`wundexpertinplus_access_key_id`, `wundexpertinplus_uploads_proxy_access_key_id`,
`d3strukt0r_portfolio_access_key_id`, `d3strukt0r_portfolio_uploads_proxy_access_key_id`, `matomo_access_key_id`,
`zot_access_key_id` and `clamav_access_key_id` in
`objectstorage/terraform.tfvars` - the key IDs are the username fields of the keys'
1Password items, never the secrets. The provider cannot read
AWS profiles, so `locals.tf` parses the `[d3strukt0r-hetzner]` section of
`~/.aws/credentials` itself (access key line first, then the secret). That is deliberate
beyond convenience: the tfstate policy allows exactly one key, and taking it from the file
the backends use means the policy cannot name a different one.

```sh
cd tofu/objectstorage
tofu init
tofu plan
```

### Adding a WordPress site

1. Two variables in [`variables.tf`](variables.tf), `<site>_access_key_id` and
   `<site>_uploads_proxy_access_key_id`, with their 1Password titles and links like the others,
   and the same two lines in `terraform.tfvars.example` and `terraform.tfvars`.
2. One entry in `local.wordpress_sites` in [`wordpress-uploads.tf`](wordpress-uploads.tf),
   keyed by the site's full name, pointing at those two variables.
3. `tofu plan` shows `5 to add` (bucket, versioning, lifecycle, policy, healthcheck object);
   the admin applies. Nothing goes into the bucket within 15 minutes of the apply
   ([above](#every-key-reaches-every-bucket)).
4. A line for the bucket in the table under [Purpose](#purpose) and a paragraph with its keys
   under [Design](#design).

### A wrong principal is a lockout

A policy that denies `s3:*` to everyone but `arn:aws:iam:::user/p<project_id>:<access_key>`
also denies it to the admin key if that string is off by one character - including
`PutBucketPolicy`, so OpenTofu cannot take the policy back. On `d3strukt0r-tfstate` that
stops every module's backend, and only Hetzner support can remove the policy. So any
change to how the principal is built is proven on a bucket that does not matter first:

1. **Stage A** - the etcd bucket with a policy denying `s3:*` to all but the admin key:
   the same statement as the tfstate policy, on an empty bucket.
2. **Prove it** with the admin key: an upload, a download, and a permanent delete of a
   locked version (see below). If any of them is denied, stop - the principal is wrong.
3. **Stage B** - narrow the etcd policy to what only the admin key may do, and add the
   tfstate policy.
4. `tofu plan` in every module, which proves the backends still reach their state.

The proof, with the aws CLI (independent of the provider):

```sh
echo test > /tmp/probe && aws --profile d3strukt0r-hetzner s3api put-object --bucket d3strukt0r-prod-etcd --key probe --body /tmp/probe
aws --profile d3strukt0r-hetzner s3api get-object --bucket d3strukt0r-prod-etcd --key probe /dev/stdout
aws --profile d3strukt0r-hetzner s3api list-object-versions --bucket d3strukt0r-prod-etcd --prefix probe
# refused - the version is locked:
aws --profile d3strukt0r-hetzner s3api delete-object --bucket d3strukt0r-prod-etcd --key probe --version-id=<id>
# succeeds - the admin key may bypass:
aws --profile d3strukt0r-hetzner s3api delete-object --bucket d3strukt0r-prod-etcd --key probe --version-id=<id> --bypass-governance-retention
```

`--version-id=<id>` with the `=`, because version IDs can start with `-`.
