# Log storage for the prod cluster's Loki, the Kubernetes API's audit log included. Every upload is
# locked for 30 days, for everyone: whoever takes over the cluster or the admin's machine cannot
# remove their traces (docs/adr/0095). COMPLIANCE, unlike the snapshots' buckets, since the admin key
# that could lift GOVERNANCE lies on that machine. So no object and not the bucket itself can be
# deleted early, by nobody.
resource "minio_s3_bucket" "prod_loki" {
  bucket = "d3strukt0r-prod-loki"

  # Only possible at creation, and it switches versioning on permanently.
  object_locking = true
}

resource "minio_s3_bucket_object_lock_configuration" "prod_loki" {
  bucket              = minio_s3_bucket.prod_loki.bucket
  object_lock_enabled = "Enabled"

  rule {
    default_retention {
      mode = "COMPLIANCE"
      days = 30
    }
  }
}

# Loki's compactor deletes what is older than its retention, which on a versioned bucket only hides
# it. This removes the hidden version 7 days later - until then a deletion can be undone, also of
# audit entries whose lock has ended - and then the orphaned marker.
resource "minio_s3_bucket_lifecycle" "prod_loki" {
  bucket = minio_s3_bucket.prod_loki.bucket

  rule {
    id = "expire-deleted-logs"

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

# Only Loki's own key and the admin key reach this bucket. It was the proving ground for a
# NotPrincipal naming two keys, before the etcd policy used the same form: the admin key kept
# full access, and the etcd key got AccessDenied here.
resource "minio_s3_bucket_policy" "prod_loki" {
  bucket = minio_s3_bucket.prod_loki.bucket
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid          = "OnlyLokiAndTheAdminKey"
        Effect       = "Deny"
        NotPrincipal = { AWS = [local.admin_principal, local.loki_principal] }
        Action       = ["s3:*"]
        Resource = [
          "arn:aws:s3:::${minio_s3_bucket.prod_loki.bucket}",
          "arn:aws:s3:::${minio_s3_bucket.prod_loki.bucket}/*",
        ]
      },
      {
        Sid          = "OnlyTheAdminKeyMayChangeTheBucket"
        Effect       = "Deny"
        NotPrincipal = { AWS = [local.admin_principal] }
        Action = [
          "s3:DeleteObjectVersion",
          "s3:BypassGovernanceRetention",
          "s3:PutBucketObjectLockConfiguration",
          "s3:PutLifecycleConfiguration",
          "s3:PutBucketVersioning",
          "s3:PutBucketPolicy",
          "s3:DeleteBucketPolicy",
          "s3:DeleteBucket",
        ]
        Resource = [
          "arn:aws:s3:::${minio_s3_bucket.prod_loki.bucket}",
          "arn:aws:s3:::${minio_s3_bucket.prod_loki.bucket}/*",
        ]
      },
    ]
  })
}
