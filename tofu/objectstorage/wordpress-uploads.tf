# The uploads of the WordPress sites, one bucket per site, named d3strukt0r-prod-<site>. WordPress
# writes them through S3-Uploads with the site's own key; the site's uploads proxy reads them with a
# second, read-only key and serves them, so the bucket is never public. Versioned: a deleted or
# overwritten upload stays recoverable for 30 days.
#
# A new site is one entry here, plus its two access key ID variables in variables.tf.
locals {
  wordpress_sites = {
    # The WooCommerce shop (kubernetes/components/arepazo); its bucket also holds invoice PDFs.
    arepazo = {
      access_key_id               = var.arepazo_access_key_id
      uploads_proxy_access_key_id = var.arepazo_uploads_proxy_access_key_id
    }
    # kubernetes/components/rubynnn-portfolio, being renamed to rubynnn-portfolio: the same two keys
    # for both buckets, until the old one is emptied and removed.
    rubynnn-portfolio = {
      access_key_id               = var.rubynnn_portfolio_access_key_id
      uploads_proxy_access_key_id = var.rubynnn_portfolio_uploads_proxy_access_key_id
    }
    rubynnn-portfolio = {
      access_key_id               = var.rubynnn_portfolio_access_key_id
      uploads_proxy_access_key_id = var.rubynnn_portfolio_uploads_proxy_access_key_id
    }
    # kubernetes/components/wundexpertinplus
    wundexpertinplus = {
      access_key_id               = var.wundexpertinplus_access_key_id
      uploads_proxy_access_key_id = var.wundexpertinplus_uploads_proxy_access_key_id
    }
    # kubernetes/components/d3strukt0r-portfolio
    d3strukt0r-portfolio = {
      access_key_id               = var.d3strukt0r_portfolio_access_key_id
      uploads_proxy_access_key_id = var.d3strukt0r_portfolio_uploads_proxy_access_key_id
    }
  }

  # From the name rather than the computed arn, so the whole policy shows in the first plan.
  prod_wordpress_uploads_resources = {
    for site in keys(local.wordpress_sites) : site => [
      "arn:aws:s3:::d3strukt0r-prod-${site}",
      "arn:aws:s3:::d3strukt0r-prod-${site}/*",
    ]
  }
}

resource "minio_s3_bucket" "prod_wordpress_uploads" {
  for_each = local.wordpress_sites

  bucket = "d3strukt0r-prod-${each.key}"

  lifecycle {
    prevent_destroy = true
  }
}

resource "minio_s3_bucket_versioning" "prod_wordpress_uploads" {
  for_each = minio_s3_bucket.prod_wordpress_uploads

  bucket = each.value.bucket

  versioning_configuration {
    status = "Enabled"
  }
}

resource "minio_s3_bucket_lifecycle" "prod_wordpress_uploads" {
  for_each = minio_s3_bucket.prod_wordpress_uploads

  bucket = each.value.bucket

  rule {
    id = "expire-old-versions"

    noncurrent_version_expiration {
      noncurrent_days = 30
    }

    expiration {
      expired_object_delete_marker = true
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}

resource "minio_s3_bucket_policy" "prod_wordpress_uploads" {
  for_each = local.wordpress_sites

  bucket = minio_s3_bucket.prod_wordpress_uploads[each.key].bucket
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "OnlyTheAppProxyAndAdminKeys"
        Effect = "Deny"
        NotPrincipal = { AWS = [
          local.admin_principal,
          "arn:aws:iam:::user/p${var.project_id}:${each.value.access_key_id}",
          "arn:aws:iam:::user/p${var.project_id}:${each.value.uploads_proxy_access_key_id}",
        ] }
        Action   = ["s3:*"]
        Resource = local.prod_wordpress_uploads_resources[each.key]
      },
      {
        # The proxy key only reads.
        Sid    = "OnlyTheAppAndAdminKeysMayWrite"
        Effect = "Deny"
        NotPrincipal = { AWS = [
          local.admin_principal,
          "arn:aws:iam:::user/p${var.project_id}:${each.value.access_key_id}",
        ] }
        Action = [
          "s3:PutObject",
          "s3:DeleteObject",
          "s3:PutObjectAcl",
          "s3:AbortMultipartUpload",
        ]
        Resource = local.prod_wordpress_uploads_resources[each.key]
      },
      {
        Sid          = "OnlyTheAdminKeyMayChangeTheBucketOrDeleteVersions"
        Effect       = "Deny"
        NotPrincipal = { AWS = [local.admin_principal] }
        Action = [
          "s3:DeleteObjectVersion",
          "s3:PutLifecycleConfiguration",
          "s3:PutBucketVersioning",
          "s3:PutBucketPolicy",
          "s3:DeleteBucketPolicy",
          "s3:DeleteBucket",
        ]
        Resource = local.prod_wordpress_uploads_resources[each.key]
      },
    ]
  })
}

# What Gatus fetches through the site's uploads proxy (kubernetes/components/gatus): proves that
# signing, the read-only key and the bucket answer. WordPress does not know it, so nothing there
# deletes it.
resource "minio_s3_object" "prod_wordpress_uploads_healthcheck" {
  for_each = minio_s3_bucket.prod_wordpress_uploads

  bucket_name  = each.value.bucket
  object_name  = "uploads/healthcheck.txt"
  content      = "ok"
  content_type = "text/plain"
}
