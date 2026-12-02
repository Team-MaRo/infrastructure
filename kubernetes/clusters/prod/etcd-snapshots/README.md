# etcd snapshots

## Purpose

k3s takes its scheduled snapshots (k3s's default schedule, in the `k3s_config` comment in
[`ansible/roles/k3s/defaults/main.yml`](../../../../ansible/roles/k3s/defaults/main.yml); the
night's one opens "The night's maintenance order" in
[`AGENTS.md`](../../../../AGENTS.md#the-nights-maintenance-order)) onto each server's disk and uploads
each to `d3strukt0r-prod-etcd` with the cluster's own S3 key. The ExternalSecret in this
directory (`external-secret.yaml`, Application `etcd-snapshots`, in the cluster directory
rather than `components/` because the bucket is prod's) builds Secret
`kube-system/k3s-etcd-snapshot-s3-config` from it: endpoint, region `nbg1` and bucket in git,
the key from OpenBao `secret/etcd-snapshot-s3` (`access-key`, `secret-key`). `k3s_config` in
Ansible points k3s at that Secret. k3s's retention and its settings for the upload (`etcd-s3`,
`etcd-s3-config-secret` and the Secret it names) are in
[`ansible/roles/k3s/README.md`](../../../../ansible/roles/k3s/README.md); what the bucket keeps
after k3s prunes is in [`tofu/objectstorage/snapshots.tf`](../../../../tofu/objectstorage/snapshots.tf).

## Design

### The bucket

- **k3s's pruning only adds delete markers** on this versioned bucket; each version stays locked for
  the bucket's lock period and the lifecycle rule removes it afterwards
  ([`tofu/objectstorage/snapshots.tf`](../../../../tofu/objectstorage/snapshots.tf)). The cluster key cannot
  bypass the lock or touch any other bucket, and no other cluster key can touch this one (the bucket
  policies, see [`tofu/objectstorage/README.md`](../../../../tofu/objectstorage/README.md)).
- **A restore cannot use the Secret** - the apiserver is not running then. It takes the S3
  settings as CLI flags (`--etcd-s3-endpoint`, `--etcd-s3-region`, `--etcd-s3-bucket`,
  keys from the `d3strukt0r-hetzner` profile) **and the original server token**, which
  decrypts the bootstrap data inside the snapshot. The token is in 1Password,
  [`k3s | Prod | Server token`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=2eic3puykugnvm6tsdh2jf4nvy&h=my.1password.com), copied from `/var/lib/rancher/k3s/server/token`.

## Decisions

- [0018](../../../../docs/adr/0018-backups-versioned-crosswise.md) Backups against losing the
  provider: versioned, always deletable, crosswise between Hetzner and home
- [0047](../../../../docs/adr/0047-object-storage-buckets.md) S3 keys valid for every bucket: one
  bucket per purpose, each key confined by bucket policy

**etcd snapshots go to Object Storage through k3s's own S3 upload, into a locked bucket of their
own.** A snapshot must survive the loss of every node, a leaked cluster key must not be able to
destroy one, and k3s's own mechanism comes before another tool. Nothing runs beside k3s to take
or upload them. The schedule is k3s's default, and the lock period a choice of the admin (the
admin, 2026-11-30). The price: the snapshots sit at the same provider as the cluster until the
off-site copy exists ([backups](../../../../docs/adr/0018-backups-versioned-crosswise.md)); three
servers prune the same names in one bucket, so older snapshots are noncurrent versions fetched
by version ID; and a restore needs the server token - without it a snapshot is useless. The
alerts `EtcdSnapshotUploadMissing` and `EtcdSnapshotUploadFailed` fire when a server's uploads
stop or one fails. Rejected:

- **Snapshots on the servers' disks only** (k3s's default): nothing to configure, but a lost
  server takes its snapshots with it.
- **Velero** (researched 2026-11-30): backs up Kubernetes objects per namespace, but not etcd
  itself, needs its own controller, and everything Argo CD deploys is rebuilt from git anyway -
  the snapshot covers what git does not hold.

## Runbooks

### Setting up or replacing the key

1. Create an S3 key in the Hetzner console, labelled `prod etcd snapshots`, and store it in
   1Password as [`Hetzner | S3 | prod etcd snapshots`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=w2po7jqmxren7y7eruj73p5w4a&h=my.1password.com) (access key as username, secret key as
   credential).
2. With the port-forward to OpenBao open and `BAO_TOKEN` set (see `tofu/openbao/README.md`),
   copy it over - the values never appear in shell history:

   ```shell
   bao kv put secret/etcd-snapshot-s3 \
     access-key="$(op item get 'Hetzner | S3 | prod etcd snapshots' --account my.1password.com --vault Private --fields username)" \
     secret-key="$(op item get 'Hetzner | S3 | prod etcd snapshots' --account my.1password.com --vault Private --fields credential --reveal)"
   ```
3. External Secrets refreshes the Secret within its interval; k3s reads it at the next
   snapshot.

### Taking and listing snapshots

```shell
ssh prod-01 sudo k3s etcd-snapshot save
ssh prod-01 sudo k3s etcd-snapshot ls
kubectl --context d3strukt0r-prod-admin get etcdsnapshotfiles
```

The bucket lists only the newest 5 snapshots of all nodes together - about a day. Older ones, while
the bucket's lock and lifecycle keep them, are noncurrent versions; fetch one with the admin key and
restore from the file instead of from S3 (`--cluster-reset-restore-path=<local file>`, without the
`--etcd-s3*` flags):

```shell
aws --profile d3strukt0r-hetzner s3api list-object-versions --bucket d3strukt0r-prod-etcd --prefix etcd-snapshot-prod-01
aws --profile d3strukt0r-hetzner s3api get-object --bucket d3strukt0r-prod-etcd --key <key> --version-id <id> <local file>
```

### Restoring

**A restore cannot read the Secret**, since the apiserver is down. It needs the S3 settings
as flags and the server token from 1Password ([`k3s | Prod | Server token`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=2eic3puykugnvm6tsdh2jf4nvy&h=my.1password.com)); see the
[k3s docs](https://docs.k3s.io/cli/etcd-snapshot) for the full procedure:

```shell
k3s server --cluster-reset --cluster-reset-restore-path=<snapshot name> \
  --token=<server token> --etcd-s3 --etcd-s3-endpoint=nbg1.your-objectstorage.com \
  --etcd-s3-region=nbg1 --etcd-s3-bucket=d3strukt0r-prod-etcd \
  --etcd-s3-access-key=<admin key> --etcd-s3-secret-key=<admin secret>
```
