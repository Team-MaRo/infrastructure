# Locked snapshot buckets, named d3strukt0r-prod-<name>: one writer uploads snapshots with its own
# key, delivered through OpenBao, and prunes old ones itself. Every version is locked for 7 days,
# so a stolen key can add delete markers but cannot destroy a snapshot.
#
# The names carry the account prefix because bucket names are unique across all Hetzner
# customers, and they can never be changed.
locals {
  prod_snapshot_buckets = {
    # Off-node copies of the prod cluster's etcd snapshots. k3s takes them twice a day onto
    # each server's own disk - the disk they are meant to protect - and uploads each one here
    # with the cluster's own key, and prunes old snapshots itself.
    etcd = {
      access_key_id = var.etcd_access_key_id
    }
    # OpenBao's Raft snapshots - every secret, policy and auth method, off its one Hetzner volume,
    # which Hetzner does not back up. The chart's snapshot agent takes one every 6 hours, uploads
    # it here, and deletes snapshots older than 30 days itself (on a versioned bucket Hetzner's
    # lifecycle does not expire current objects - README). The snapshots are encrypted with
    # OpenBao's barrier: without the static seal key (1Password) they are unreadable.
    openbao-snapshots = {
      access_key_id = var.openbao_snapshots_access_key_id
    }
  }

  # Built from the name rather than the bucket's computed arn, so the whole policy -
  # principals included - is visible in the plan before the first apply.
  prod_snapshot_resources = {
    for name in keys(local.prod_snapshot_buckets) : name => [
      "arn:aws:s3:::d3strukt0r-prod-${name}",
      "arn:aws:s3:::d3strukt0r-prod-${name}/*",
    ]
  }
}

resource "minio_s3_bucket" "prod_snapshots" {
  for_each = local.prod_snapshot_buckets

  bucket = "d3strukt0r-prod-${each.key}"

  # Only possible at creation, and it switches versioning on permanently.
  object_locking = true

  lifecycle {
    prevent_destroy = true
  }
}

# Every new version is locked for 7 days. GOVERNANCE rather than COMPLIANCE so that the
# admin key can still delete early; the policy below denies that bypass to every other
# key, which a Hetzner key would otherwise hold like every other permission.
resource "minio_s3_bucket_object_lock_configuration" "prod_snapshots" {
  for_each = minio_s3_bucket.prod_snapshots

  bucket              = each.value.bucket
  object_lock_enabled = "Enabled"

  rule {
    default_retention {
      mode = "GOVERNANCE"
      days = 7
    }
  }
}

# The writer's own pruning only adds a delete marker on a versioned bucket. This removes the
# hidden version 7 days later - never earlier than its lock allows - and then the orphaned
# marker, so storage stays bounded. Parts of an upload that never completed go after 7 days,
# as on every bucket.
resource "minio_s3_bucket_lifecycle" "prod_snapshots" {
  for_each = minio_s3_bucket.prod_snapshots

  bucket = each.value.bucket

  rule {
    id = "expire-pruned-snapshots"

    noncurrent_version_expiration {
      noncurrent_days = 7
    }

    expiration {
      expired_object_delete_marker = true
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}

# Two layers. No key but the admin's and the bucket's snapshot key reaches the bucket at
# all - any other key the cluster holds, Loki's for one, is shut out. The snapshot key may
# upload, read and delete, which on this bucket only adds a delete marker, so the writer's
# own pruning works. What stays with the admin key alone is everything that could destroy a
# locked version or loosen the rules protecting it.
resource "minio_s3_bucket_policy" "prod_snapshots" {
  for_each = local.prod_snapshot_buckets

  bucket = minio_s3_bucket.prod_snapshots[each.key].bucket
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "OnlyTheSnapshotAndAdminKeys"
        Effect = "Deny"
        NotPrincipal = { AWS = [
          local.admin_principal,
          "arn:aws:iam:::user/p${var.project_id}:${each.value.access_key_id}",
        ] }
        Action   = ["s3:*"]
        Resource = local.prod_snapshot_resources[each.key]
      },
      {
        Sid          = "OnlyTheAdminKeyMayLoosenProtection"
        Effect       = "Deny"
        NotPrincipal = { AWS = [local.admin_principal] }
        Action = [
          "s3:BypassGovernanceRetention",
          "s3:PutBucketObjectLockConfiguration",
          "s3:PutLifecycleConfiguration",
          "s3:PutBucketPolicy",
          "s3:DeleteBucketPolicy",
          "s3:DeleteBucket",
        ]
        Resource = local.prod_snapshot_resources[each.key]
      },
    ]
  })
}
