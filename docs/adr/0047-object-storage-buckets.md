---
status: accepted
date: 2026-09-24
decision-makers: [D3strukt0r]
---

# S3 keys valid for every bucket: one bucket per purpose, each key confined by bucket policy

## Context and Problem Statement

Much of what the cluster keeps outside its volumes lives in Hetzner Object Storage: OpenTofu's
state, etcd and OpenBao snapshots, the database backups, Loki's logs, Tempo's traces, and the
apps' files. Every writer needs an S3 key, and a Hetzner S3 key is valid for every bucket in the
project with every permission - Hetzner has no per-key permissions. A key the cluster holds can
leak, and whoever takes over an app holds that app's key.

How are buckets laid out, and how is a key kept from reaching data that is not its own?

The state bucket was locked down on 2026-09-24, each bucket was limited to its own key on
2026-09-28, and the rule that only the admin key may change a bucket or delete an old version
was added on 2026-11-19.

## Decision Drivers

- A leaked key must not reach anything but its own data, and must not be able to erase its own
  history.
- Hetzner offers no per-key permissions; the bucket policy is the only place to scope a key.
- Every rule reviewable in git ([0004](0004-gitops-with-argo-cd.md),
  [0065](0065-independent-tofu-modules.md)).
- Nothing deletable that backups depend on, except by the admin
  ([0018](0018-backups-versioned-crosswise.md)).

## Considered Options

- A bucket per purpose, each with a policy that denies every key but the admin key and its own
- One shared bucket with a prefix per purpose
- Another S3 provider, or a self-hosted S3, with real per-key permissions (researched 2026-11-30
  for this record)

## Decision Outcome

Chosen option: "a bucket per purpose, scoped by policy", because the bucket policy is the only
way to scope a Hetzner key, and a policy applies to a whole bucket.

- **One bucket per purpose and per app**, named `d3strukt0r-<cluster>-<purpose>`, each written by
  a key of its own.
- **Every policy is `Deny` + `NotPrincipal`**: everything is denied to every key except the admin
  key and the keys the bucket is for (its writer, plus a read-only key for a WordPress site's
  uploads proxy). That also covers keys created later.
- **Only the admin key may change a bucket**: lifecycle, versioning, policy and deletion are
  denied to the bucket's own key, and in a versioned bucket so is deleting an old version.
  Whoever holds an app's key can add a delete marker, not purge history.
- **Snapshots that a cluster key writes (etcd, OpenBao) carry object lock in GOVERNANCE mode**,
  and the policy denies the governance bypass to every key but the admin's (why never COMPLIANCE:
  [0018](0018-backups-versioned-crosswise.md)).
- **The logs carry object lock in COMPLIANCE mode** (2027-01-01), the one exception to that: the
  admin key that could lift GOVERNANCE lies on the machine whose theft the log should survive
  ([0095](0095-kubernetes-api-audit-log.md)).
- App buckets are versioned; buckets whose writer prunes its own data (Tempo, the backup
  tools) are not, and their lifecycle rule only aborts unfinished uploads. Which bucket has what
  is the table in [`tofu/objectstorage/README.md`](../../tofu/objectstorage/README.md).

### Consequences

- Good, because a stolen cluster key reaches one bucket, and cannot destroy a locked snapshot or
  an app's old versions.
- Good, because the policies are in OpenTofu, reviewed like any change.
- Bad, because a wrong principal in a policy locks out the admin key too - on the state bucket
  only Hetzner support could undo it. Any change to how the principal is built goes through a
  staged procedure (["A wrong principal is a
  lockout"](../../tofu/objectstorage/README.md#a-wrong-principal-is-a-lockout) in the README).
- Bad, because a new bucket's policy takes a while to hold on every Hetzner gateway; nothing
  goes into a new bucket before that
  ([`tofu/objectstorage/README.md`](../../tofu/objectstorage/README.md#every-key-reaches-every-bucket)).
- Bad, because every new app means a bucket, a key created by hand in the console (no provider
  manages keys) and a policy.

### Confirmation

The policy pattern was tested with keys it shuts out (Loki bucket 2026-09-28, rubynnn-portfolio
2026-11-19; the README holds the commands and results). The
staged procedure in the README guards every change to the principal.

## Pros and Cons of the Options

### A bucket per purpose, scoped by policy

- Good, because it uses what Hetzner offers, with no extra service.
- Bad, because the policies are verbose, and a mistake in one can lock the admin out.

### One shared bucket with prefixes

Not recorded as weighed; listed for completeness.

- Good, because fewer buckets to create.
- Bad, because a Hetzner key cannot be scoped to a prefix in practice: every key would reach
  every prefix, which is what the decision avoids.

### Another provider or a self-hosted S3 with per-key permissions (researched 2026-11-30 for this record)

- Good, because providers with IAM (or a self-hosted Garage or MinIO) scope a key per bucket or
  prefix without deny policies.
- Bad, because another provider to depend on, or a storage service to run and back up inside the
  cluster it is meant to back up.

## More Information

- [`tofu/objectstorage/README.md`](../../tofu/objectstorage/README.md) - every bucket, its policy,
  lifecycle and lock, the lockout procedure.
- [`tofu/README.md`](../../tofu/README.md) - the state bucket and the credentials model.
- Related: [etcd snapshots](../../kubernetes/clusters/prod/etcd-snapshots/README.md),
  [0018](0018-backups-versioned-crosswise.md), [0013](0013-secrets-in-openbao.md) (where the keys
  live).
- [Hetzner Object Storage](https://docs.hetzner.com/storage/object-storage/overview),
  [Hetzner Object Storage FAQ: buckets and objects](https://docs.hetzner.com/storage/object-storage/faq/buckets-objects)
- [S3 bucket policies](https://docs.aws.amazon.com/AmazonS3/latest/userguide/bucket-policies.html),
  [`NotPrincipal`](https://docs.aws.amazon.com/IAM/latest/UserGuide/reference_policies_elements_notprincipal.html)
- [S3 Object Lock (GOVERNANCE, COMPLIANCE)](https://docs.aws.amazon.com/AmazonS3/latest/userguide/object-lock.html)
- [`aminueza/minio` OpenTofu provider](https://registry.terraform.io/providers/aminueza/minio/latest/docs)
- [Garage](https://garagehq.deuxfleurs.fr/)
