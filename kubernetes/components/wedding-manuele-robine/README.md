# wedding-manuele-robine

## Purpose

The wedding website at `https://manuele-robine.wedding` (`kubernetes/clusters/prod/wedding-manuele-robine.yaml`,
plain manifests in this directory, namespace `wedding-manuele-robine`). Moved from prod-old, where it
ran under Docker Compose. How the cluster's manifests fit together is in
[`kubernetes/README.md`](../../README.md).

**Frozen** (decision 2026-11-19): the app is not developed further - no image rebuilds, no CI, no
fixes to the points below. Its successor, a multi-tenant wedding app with this wedding as its
first tenant, replaces it; this component is removed then. Until then its images stay as they
are.

## Design

- **Floating tags, rolled out by Keel**; both Deployments carry Keel's annotations,
  `imagePullPolicy: Always` and the image without `docker.io/`
  ([`../keel/README.md`](../keel/README.md)). Watchtower did this on prod-old.
- **Secrets from OpenBao** (`external-secrets.yaml`): `secret/wedding-manuele-robine` (APP_SECRET,
  the JWT passphrase and key pair, the Google Maps key), `secret/mariadb-apps/wedding-manuele-robine`
  (the database password, letters and digits - it sits in `DATABASE_URL`) and
  `secret/wedding-manuele-robine-s3` (the bucket's key). The JWT keys are mounted as files at
  `config/jwt/`.
- **One API replica, `Recreate`**: it runs Doctrine's migrations at start, and its sessions are
  files on an emptyDir - a restart logs admins out, nothing else is lost.
- **One container does everything** - supervisord runs nginx, php-fpm, the Messenger worker and
  cron, and the start script runs the migrations. Splitting it by kind of process was planned and
  is not done while frozen (the successor is built that way):
  - **web** - nginx and php-fpm as two containers of one Deployment (nginx's image a build target
    holding `public/`); several replicas once sessions live in Valkey (`valkey-state`) instead of
    files;
  - **Messenger worker** - a second Deployment, same image, command `messenger:consume`;
  - **scheduled tasks** - a CronJob per task, same image, the console command as its command
    (`concurrencyPolicy: Forbid`, each run a Job with its own logs, a failed run alerts like any
    Job); in Compose a `cron` service from the same image running supercronic (a cron for
    containers, non-root, logging to stdout) with a crontab of the same commands - the schedule
    is kept in both places;
  - **migrations** - a Job as an Argo CD `PreSync` hook; in Compose a one-shot service the others
    wait for (`depends_on: condition: service_completed_successfully`).

  Then the single replica and `Recreate` can go.
- **Media at the bucket's root** (`S3_STORAGE_PREFIX` empty): the bucket is the app's own. On
  DigitalOcean they were under `prod/wedding-manuele-robine` in a shared bucket. The app signs for
  region `eu-west-1` (hard-coded), which Hetzner accepts.
- **php-fpm's pool figures in Prometheus** (job `wedding-manuele-robine/php-fpm`,
  `pod-monitor.yaml`; alerts and the dashboard "php-fpm" are kube-prometheus-stack's), without
  touching the image: two files from the ConfigMap `api-config` go into the image's own include
  folders. `config/php-fpm-metrics.conf` becomes `/etc/php/8.3/fpm/pool.d/zz-metrics.conf` - a
  status pool of its own (`pm.status_listen`), which answers while every worker is busy, a
  slow log (requests over 2 s write their PHP backtrace into the container log) and the
  PHP2Shell settings (under "Risks");
  `pm.status_path` is already in the image's `www.conf`. `config/nginx-metrics.conf` is copied
  by the init container `nginx-config` into `/etc/nginx/conf.d/php-fpm-metrics.conf` (an
  emptyDir; the image's conf.d is otherwise empty) - not mounted, because the image's start
  script runs envsubst on every file under `/etc/nginx` and writes it back, and a ConfigMap mount
  is read-only (mounted, the API did not start, 2026-10-18). It is a server on port 9253 that
  passes php-fpm's own Prometheus output (`openmetrics`) on as `/metrics` - the same block as
  in the WordPress sites, see [`../../charts/wordpress/README.md`](../../charts/wordpress/README.md).
  **The pool path carries the image's PHP version (8.3)**: on a new PHP version the file is no
  longer read and `PhpFpmStatusDown` fires - then change the version in `api.yaml`.
- **Our own Content-Security-Policy for the website** (`config/csp-header.conf`, ConfigMap
  `pwa-config`), again without touching the image: the image's policy lets the website load images
  only from the API's former names, not from `api.manuele-robine.wedding`. The init container
  `nginx-snippets` copies the image's `/etc/nginx/snippets` into an emptyDir and puts our file over
  its `csp-header.conf` - copied, not mounted, for the same reason as the API's nginx config: the
  start script rewrites every file under `/etc/nginx`. Our file is the image's with the hosts no
  deployment uses dropped (`.test`, `-dev`, `eleunam-enibor`, and the former
  `api-wedding-manuele-robine.d3strukt0r.dev`, gone since 2026-12-09). The same step writes a
  copy of the image's `nginx.conf` with `worker_processes 2` (an emptyDir file mounted over the
  original): with `auto` nginx starts one worker per CPU of the node, each reserving ~30 MiB for
  its 65535 connections, and on an 8-CPU node that came to ~256 MiB of the 320Mi limit
  (2026-12-09).
- **Memory** by the cluster's rule
  ([`../kyverno/README.md`](../kyverno/README.md#default-resources)), each value and its
  measurement in [`api.yaml`](api.yaml) and [`pwa.yaml`](pwa.yaml); the API's limit is also what
  stops a runaway request, since PHP has no per-request memory limit (PHP2Shell, under "Risks").
- **A higher per-visitor rate limit** (in [`kustomization.yaml`](kustomization.yaml), above the
  default in [`middleware.yaml`](../../charts/cloudflare-only/files/middleware.yaml)): the gallery requests every thumbnail at once, one API call each behind the
  guests' login, so Cloudflare caches none - a load is ~675 requests over ~20 s (php-fpm's five
  workers set the pace), up to 265 in one second; the default refused 559 per load on 2026-11-18
  ([`../../charts/cloudflare-only/README.md`, "Raising
  the limit for one app"](../../charts/cloudflare-only/README.md#raising-the-limit-for-one-app)).
  Lazy-loading the thumbnails would let the limit come back down; not done while frozen.
- Dropped from prod-old: the app's own MariaDB (now the shared one, backed up by the operator),
  phpMyAdmin (the shared one at `phpmyadmin.d3strukt0r.dev`) and tiredofit/db-backup.

### What runs

| Part | Image | Reached at |
|---|---|---|
| `pwa` - the website (nginx) | `d3strukt0r/wedding-manuele-robine:pwa-latest` | `manuele-robine.wedding`, `www.manuele-robine.wedding` |
| `api` - Symfony (nginx, php-fpm, a Messenger worker, cron) | `d3strukt0r/wedding-manuele-robine:api-latest` | `api.manuele-robine.wedding`, and `http://api` from the PWA |
| Database `wedding_manuele_robine` | the shared MariaDB | `mariadb-primary.mariadb.svc` (`database.yaml`) |
| Media (uploads) | Hetzner Object Storage | bucket `d3strukt0r-prod-wedding-manuele-robine`, private, served by the API |

## Decisions

- [0012](../../../docs/adr/0012-pod-security-restricted.md) What a pod may do: the restricted Pod
  Security Standard, enforced by the API server

**Frozen until its successor replaces it** (decided 2026-11-19). Its images were last built in
2024-12, so its PHP has missed security releases since. Effort goes into the successor, not into
code that will be thrown away (the admin, 2026-11-19). The risk of an old PHP on a public,
Pod-Security-exempt namespace is **accepted** until the successor serves this wedding and the
component is removed, its data migrated: a vulnerability in the old PHP or Symfony is not fixed,
and code execution there would run as root with the pod's Secrets and the cluster network;
Cloudflare's free managed WAF rules in front are a stopgap at most. The guests' site stays
available. Rejected, and not proposed again:

- **Rebuilding the old images** on a current PHP, rootless, with database TLS: the old
  repository's CI is broken, and the work would be thrown away with the app.
- **Taking it offline** (scale to zero) until the successor exists: it stays online by the
  admin's choice, the risk accepted (the admin, 2026-11-19 and 2026-11-30).

## Risks

- **Root images, exempt from restricted Pod Security** - the one app on
  `k3s_psa_exempt_namespaces` (`ansible/roles/k3s/defaults/main.yml`). Both images run
  supervisord, nginx and php-fpm as root on port 80. Not changed while frozen; the exemption goes
  with the component.
- **The database without TLS**: Doctrine's PDO would need TLS options in the app's `doctrine.yaml`,
  which a frozen image does not get. The connection is plain inside the cluster; between nodes
  WireGuard encrypts it.
- **PHP2Shell** (CVE-2026-109618, CVE-2026-109619, and CVE-2026-129481 in PHP-FPM;
  unauthenticated code execution, exploited): the API's PHP 8.3.15 has them, the fix is 8.3.37.
  Until the successor replaces the component, the interim settings of the PHP project and the
  advisories are set in the pool (`config/php-fpm-metrics.conf`, `php_admin_*` so the app cannot
  undo them): no per-request `memory_limit` (the container's limit stops a runaway request
  instead), `session.upload_progress.enabled` off, `post_max_size` 32M and `upload_max_filesize`
  12M (the app accepts files up to 10 MB), `pm.max_requests = 1` (a fresh worker per request),
  and nginx refuses bodies over 32M (`NGINX_CLIENT_MAX_BODY_SIZE` in `api.yaml`). They narrow
  the hole; they do not close it. Multipart requests cannot be blocked: the gallery uploads use
  them. The fork per request makes a gallery load slower: ~25 s instead of ~20 s (Traefik's
  average per request during a load 6.9 s against 4.4-6.1 s before, 2026-12-09) - accepted, not
  offset with more php-fpm workers (the admin, 2026-12-09).
- **NGINX2Shell** (CVE-2026-123007, CVE-2026-123633) is in nginx's HTTP/2 code; neither image
  enables HTTP/2 (nginx 1.26.2 in the API, 1.22.1 in the website, both `listen 80` only, and
  Traefik speaks HTTP/1.1 to them), so neither is exposed. Checked 2026-12-09 with `nginx -T`.

## Runbooks

### How it moved from prod-old (2026-10-02)

1. **Secrets** into 1Password and OpenBao - the values from prod-old's `.env` and `jwt/`, read
   over SSH into `op` and `bao kv put` without ever printing them.
2. **Deploy**; the API's migrations created the schema in the empty database.
3. **Tested before DNS moved**, against a node's own IP (not `prod.d3strukt0r.dev`, which is
   proxied and so reaches whatever the name's DNS points at):
   `curl --resolve manuele-robine.wedding:443:<node IP> https://manuele-robine.wedding/`.
4. **Database from the last full backup.** prod-old's live database had been empty since
   2026-04-29 (its data directory was no longer mounted), so the data came from the last full
   tiredofit dump, `db-backup-d3strukt0r/prod/wedding-manuele-robine/mariadb_db_db_20260429-092658.sql.gz`
   on DigitalOcean, checked against its `.sha1` and imported into `wedding_manuele_robine` on the
   primary. The dump has no `CREATE DATABASE`/`USE` and drops each table before creating it.
5. **Media**: `aws s3 sync` of `s3://eu-prod-d3strukt0r/prod/wedding-manuele-robine/` from
   DigitalOcean to a local directory, then to the bucket's root - 2248 objects, 8.95 GB. Six rows
   of `file` (two uploads in three sizes each) had no object on DigitalOcean either.
6. **DNS** in `tofu/cloudflare`: the apex of `manuele-robine.wedding` and the two
   `d3strukt0r.dev` names to `prod.d3strukt0r.dev`.

### Checking it

```shell
kubectl --context d3strukt0r-prod-admin -n wedding-manuele-robine get pods,externalsecrets,certificates,ingress
kubectl --context d3strukt0r-prod-admin -n wedding-manuele-robine logs deploy/api
kubectl --context d3strukt0r-prod-admin -n mariadb get databases.k8s.mariadb.com,users.k8s.mariadb.com,grants.k8s.mariadb.com wedding-manuele-robine
```

Gatus checks the website and the API's `/ping` (group Apps).
