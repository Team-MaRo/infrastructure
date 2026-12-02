# Resource addresses moved when the per-site WordPress buckets and the locked snapshot buckets
# became one for_each definition each (wordpress-uploads.tf, snapshots.tf). These move entries
# in the state only; no API call is made for them.
#
# Kept rather than deleted after the apply, so any state copy still holding the old
# addresses migrates the same way.

moved {
  from = minio_s3_bucket.prod_arepazo
  to   = minio_s3_bucket.prod_wordpress_uploads["arepazo"]
}

moved {
  from = minio_s3_bucket_versioning.prod_arepazo
  to   = minio_s3_bucket_versioning.prod_wordpress_uploads["arepazo"]
}

moved {
  from = minio_s3_bucket_lifecycle.prod_arepazo
  to   = minio_s3_bucket_lifecycle.prod_wordpress_uploads["arepazo"]
}

moved {
  from = minio_s3_bucket_policy.prod_arepazo
  to   = minio_s3_bucket_policy.prod_wordpress_uploads["arepazo"]
}

moved {
  from = minio_s3_object.prod_arepazo_healthcheck
  to   = minio_s3_object.prod_wordpress_uploads_healthcheck["arepazo"]
}

moved {
  from = minio_s3_bucket.prod_robines_portfolio
  to   = minio_s3_bucket.prod_wordpress_uploads["robines-portfolio"]
}

moved {
  from = minio_s3_bucket_versioning.prod_robines_portfolio
  to   = minio_s3_bucket_versioning.prod_wordpress_uploads["robines-portfolio"]
}

moved {
  from = minio_s3_bucket_lifecycle.prod_robines_portfolio
  to   = minio_s3_bucket_lifecycle.prod_wordpress_uploads["robines-portfolio"]
}

moved {
  from = minio_s3_bucket_policy.prod_robines_portfolio
  to   = minio_s3_bucket_policy.prod_wordpress_uploads["robines-portfolio"]
}

moved {
  from = minio_s3_object.prod_robines_portfolio_healthcheck
  to   = minio_s3_object.prod_wordpress_uploads_healthcheck["robines-portfolio"]
}

moved {
  from = minio_s3_bucket.prod_wundexpertinplus
  to   = minio_s3_bucket.prod_wordpress_uploads["wundexpertinplus"]
}

moved {
  from = minio_s3_bucket_versioning.prod_wundexpertinplus
  to   = minio_s3_bucket_versioning.prod_wordpress_uploads["wundexpertinplus"]
}

moved {
  from = minio_s3_bucket_lifecycle.prod_wundexpertinplus
  to   = minio_s3_bucket_lifecycle.prod_wordpress_uploads["wundexpertinplus"]
}

moved {
  from = minio_s3_bucket_policy.prod_wundexpertinplus
  to   = minio_s3_bucket_policy.prod_wordpress_uploads["wundexpertinplus"]
}

moved {
  from = minio_s3_object.prod_wundexpertinplus_healthcheck
  to   = minio_s3_object.prod_wordpress_uploads_healthcheck["wundexpertinplus"]
}

moved {
  from = minio_s3_bucket.prod_d3strukt0r_portfolio
  to   = minio_s3_bucket.prod_wordpress_uploads["d3strukt0r-portfolio"]
}

moved {
  from = minio_s3_bucket_versioning.prod_d3strukt0r_portfolio
  to   = minio_s3_bucket_versioning.prod_wordpress_uploads["d3strukt0r-portfolio"]
}

moved {
  from = minio_s3_bucket_lifecycle.prod_d3strukt0r_portfolio
  to   = minio_s3_bucket_lifecycle.prod_wordpress_uploads["d3strukt0r-portfolio"]
}

moved {
  from = minio_s3_bucket_policy.prod_d3strukt0r_portfolio
  to   = minio_s3_bucket_policy.prod_wordpress_uploads["d3strukt0r-portfolio"]
}

moved {
  from = minio_s3_object.prod_d3strukt0r_portfolio_healthcheck
  to   = minio_s3_object.prod_wordpress_uploads_healthcheck["d3strukt0r-portfolio"]
}

moved {
  from = minio_s3_bucket.prod_etcd
  to   = minio_s3_bucket.prod_snapshots["etcd"]
}

moved {
  from = minio_s3_bucket_object_lock_configuration.prod_etcd
  to   = minio_s3_bucket_object_lock_configuration.prod_snapshots["etcd"]
}

moved {
  from = minio_s3_bucket_lifecycle.prod_etcd
  to   = minio_s3_bucket_lifecycle.prod_snapshots["etcd"]
}

moved {
  from = minio_s3_bucket_policy.prod_etcd
  to   = minio_s3_bucket_policy.prod_snapshots["etcd"]
}

moved {
  from = minio_s3_bucket.prod_openbao_snapshots
  to   = minio_s3_bucket.prod_snapshots["openbao-snapshots"]
}

moved {
  from = minio_s3_bucket_object_lock_configuration.prod_openbao_snapshots
  to   = minio_s3_bucket_object_lock_configuration.prod_snapshots["openbao-snapshots"]
}

moved {
  from = minio_s3_bucket_lifecycle.prod_openbao_snapshots
  to   = minio_s3_bucket_lifecycle.prod_snapshots["openbao-snapshots"]
}

moved {
  from = minio_s3_bucket_policy.prod_openbao_snapshots
  to   = minio_s3_bucket_policy.prod_snapshots["openbao-snapshots"]
}
