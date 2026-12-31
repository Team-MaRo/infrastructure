# Argo CD

## Purpose

Argo CD deploys everything under `kubernetes/` from `master`, itself included. This component
is Kustomize over the pinned upstream `install.yaml` plus patches (`patches/`: `argocd-cm`
with the Zitadel login, RBAC, plain HTTP, Dex removed, memory, the webhook secret, Reloader's
annotations and the drift exception for its restarts) and the
Ingress for UI and API (`ingress.yaml`). What it needs from other components' CRDs is
[`../argocd-integrations/`](../argocd-integrations/README.md).

`ansible/argocd.yml` installs Argo CD **once**, from the admin's machine - the bootstrap is in
[`ansible/roles/argocd/README.md`](../../../ansible/roles/argocd/README.md). After that Argo CD
manages itself and every other component from `kubernetes/` on `master`. Never re-apply those
manifests from Ansible: a working copy that differs from `master` would fight Argo CD's
self-heal.

## Design

### Pushing to `master` is deploying

**Pushing to `master` is deploying**, pruning included. Argo CD watches
`kubernetes/clusters/<name>/` and applies what it finds, pruning anything removed. There is no
separate release step, which makes branch protection on the repository a security control rather
than a formality. The files must also be pushed *before* the first bootstrap, because `root`
syncs from GitHub, not from the working copy.

So a change is tested before the push, not after. A new kind of object, or a new object of a kind
with policies, gets a server-side dry run before the commit - rendering with Helm or Kustomize
runs neither Kyverno nor CRD validation:
`kubectl --context d3strukt0r-prod -n <namespace> apply --dry-run=server -f -` with the
rendered manifest. A change of behaviour measures its "before" with the same test that will prove
the "after", and runs it before the push.

### Pruning and the finalizer

**Pruning cascades only where an Application carries the finalizer**
`resources-finalizer.argocd.argoproj.io`. With it, deleting a file from `clusters/<name>/`
makes Argo CD delete everything that Application deployed; without it, `root` deletes only
the Application object and what it deployed keeps running, orphaned and no longer tracked.
Within one Application pruning works as usual either way: a manifest removed from a
component is deleted.

- **The finalizer is on apps whose data lives elsewhere or does not matter** - traces and
  images in S3, a cache, a mirror that pulls fall through, the sites and the watchers. A Postgres
  app's database and role stay when it goes - CloudNativePG's `databaseReclaimPolicy` and
  `databaseRoleReclaimPolicy` default to `retain`; a MariaDB app's stay because its objects set
  `cleanupPolicy: Skip` (the operator's default is `Delete`).
- **Never on an app that brings CRDs** (deleting a CRD deletes every object of its kind -
  `cloudnative-pg` would take the Postgres `Cluster` with it). **Never on an app with a
  volume**: a mistakenly deleted file must not take its data along. **Never on the
  foundation** (the app-of-apps roots, Argo CD, the volume driver, the ingress, DNS): a
  mistakenly deleted file must not take the cluster's own machinery along. **Never on
  `priority-classes`**: a pod naming a class that does not exist is refused, so the databases
  would fail at their next restart.
- Which apps carry it, and which do not, is in their Application files; each one without it
  says why in a comment:

  ```shell
  grep -l resources-finalizer kubernetes/clusters/prod/*.yaml   # with the finalizer
  grep -L resources-finalizer kubernetes/clusters/prod/*.yaml   # without
  ```

- **An app with the finalizer brings its own `namespace.yaml`** instead of `CreateNamespace`,
  since Argo CD never deletes a namespace it created that way; so the namespace, and
  anything a job left in it outside git, goes with the app. Apps in `kube-system` get no
  `namespace.yaml`, or removing them would delete `kube-system`.
- Helm's `helm.sh/resource-policy: keep` is honoured as `Delete=false`, so such objects
  survive even a cascading deletion. There are no Helm releases: Argo CD only renders charts
  with `helm template`; `helm list -A` shows just k3s's own Traefik.
- **Changing an app's sources and its directory in one commit prunes it once.** The app syncs
  the new commit with its old spec before `root` has updated the Application, so whatever the
  directory no longer renders is pruned - and recreated a moment later from the new sources.
  cert-manager lost and regained 40 objects that way (2026-11-17, from a manifest URL to its
  chart; its CRDs and namespace stayed), kured its DaemonSet. For an app where that hurts, three
  commits: `prune: false` on the Application, then the switch (an object whose selector changed
  is then deleted by hand once, so self-heal creates the new one), then `prune: true` again once
  only the leftovers wait for pruning.

### Clusters and components

**`kubernetes/clusters/<name>/` decides what runs where; `kubernetes/components/<app>/`
holds how**, shared by clusters. Each cluster directory is an app-of-apps: `root` syncs
the directory it lives in, so it manages itself. One Argo CD per cluster, each syncing
only its own directory, so no cluster can change another. A cluster that needs something
different gets a Kustomize overlay in its own directory, not a copy of the component.

### Sync options an Application needs

- **Large CRDs need `ServerSideApply=true`** on the Application: they exceed client-side apply's
  annotation limit.
- **An operator that defaults fields in its objects needs `ServerSideDiff=true`**, or the app
  stays OutOfSync.
- **A ServiceMonitor, PodMonitor, PrometheusRule or ScrapeConfig carries
  `SkipDryRunOnMissingResource=true`**, since its CRD belongs to another Application: in a
  Kustomize directory through the shared Component
  [`../../shared/monitoring-sync-options/`](../../shared/monitoring-sync-options/README.md) (under
  `components:`), in a Helm template itself.

### Order within a sync

- **A sync wave only where an object fails without an earlier one** - a webhook that must answer
  first, a job that gives up. Pods that need a Secret or a database just wait for it, and each
  wave holds everything after it back until it is healthy. In use: `trust-manager` (Bundles after
  the chart's webhook) and `zitadel` (config, init job, setup job, app).
- **No wave for the usual order**: within a wave Argo CD applies namespaces first and custom
  resources last.
- **A database migration is a `Sync` hook in a wave**, with
  `argocd.argoproj.io/hook-delete-policy: BeforeHookCreation`, as in `zitadel`. A `PreSync` hook
  runs before the app's own Secrets exist at the first sync; a plain Job cannot be changed, so
  the next version's sync fails.
- **Waves do not reach across Applications.** Argo CD could order them through `root` (a health
  check for `Application` in `argocd-cm`), but one unhealthy app would then hold back every app
  after it, on ordinary days too.
- **A failed automatic sync is retried 5 times, about 2.5 minutes**, then only at the next commit
  or by hand. An app that may have to wait longer for another one sets `syncPolicy.retry`
  (`reloader`, `coredns`: 10 times, about 17 minutes).

### The installation

- **`kubernetes/components/argocd/` is Kustomize over the pinned upstream `install.yaml`**, the
  approach Argo CD's own docs use for self-management. The base is a raw single-file URL:
  the `github.com/...//manifests` form makes Kustomize shell out to `git`, which the nodes
  do not have. Upgrading is bumping that URL, **one minor at a time** - Argo CD does not
  support skipping minors.
- **Nothing in `components/argocd/` may need another component's CRDs**: the bootstrap applies
  it to a fresh cluster before cert-manager, External Secrets or the Prometheus operator exist.
  What does need one is [`../argocd-integrations/`](../argocd-integrations/README.md), an
  Application of its own; where Argo CD's certificate comes from is there too.
- **Bootstrap and self-management use the same directory**, so the first self-sync is a
  no-op. Both apply server-side; `ServerSideApply=true` is required for a self-managed
  Argo CD because its CRDs are too large for client-side apply's annotation.
- **Dex is removed** by `patches/dex.yaml`; Zitadel is the OIDC provider and Argo CD talks
  to it directly (below). `argocd-server` still mounts an optional `argocd-dex-server-tls`
  secret volume from upstream - harmless, left alone rather than diverging from upstream.
- **Non-HA on purpose.** Even the HA manifest keeps the application controller - the part
  that syncs - at one replica, so HA mostly buys a UI that survives a node failure. That
  controller is a StatefulSet, which Kubernetes will not replace on an unreachable node:
  syncing stays stopped until the node returns or is tainted
  `node.kubernetes.io/out-of-service` (see "When a node dies" below).
- **Memory for every main container** (`patches/resources.yaml`): the LimitRange's defaults fit
  none of them. The application controller, which caches every resource it manages, is the
  cluster's largest user; the repo server peaks while rendering charts. The values and their
  measurements are the comments in [`patches/resources.yaml`](patches/resources.yaml), sized by
  "Default resources" in [`../kyverno/README.md`](../kyverno/README.md#default-resources).

### The UI and the Zitadel login

**The UI is at `https://argocd.d3strukt0r.dev`, logging in through Zitadel** (`oidc.config`
in `argocd-cm`, no Dex): two clients from `tofu/zitadel/apps_argocd.tf`, both with PKCE. The UI's
has a client secret too, so a stolen code is useless and nobody else can pose as Argo CD; its
Secret `argocd-oidc` is in [`../argocd-integrations/`](../argocd-integrations/README.md). The
CLI's (`cliClientID`, redirect to `localhost:8085`) is public: it runs on the admin's machine,
which cannot keep one. Rights come from the `groups` claim: `infra-admin` is
`role:admin` (`argocd-rbac-cm`), everyone else gets nothing, and Zitadel's role check keeps
users without a role out anyway. TLS ends at Traefik; `server.insecure` makes argocd-server
speak plain HTTP behind it (read at start; Reloader restarts argocd-server when
`argocd-cmd-params-cm` changes, `patches/reloader.yaml`). The
CLI logs in with `argocd login argocd.d3strukt0r.dev --sso --grpc-web`: gRPC-web passes as
plain HTTPS, so no h2c route for native gRPC is configured. The local `admin` account and the
port-forward stay as the break-glass way in.

**Traces**: argocd-server, the application controller and the repo server send theirs to the
Alloy on their node (`otlp.address` in `argocd-cmd-params-cm`; `otlp.insecure` is true by
default, plain gRPC), which redacts and forwards them to Tempo
([`../alloy/README.md`](../alloy/README.md)). Argo CD records every trace it starts
(`AlwaysSample`) and has no sampling setting; all three read the address at start, so Reloader
restarts each of them when `argocd-cmd-params-cm` changes.

### Chart versions

Every Helm chart from an upstream repository follows its patch releases by itself: its
`targetRevision` in `kubernetes/clusters/<name>/` is a range, `"~X.Y.Z"` (`>=X.Y.Z <X.(Y+1).0`),
and Argo CD installs the newest chart in it the next time it refreshes the Application - no commit
([0009](../../../docs/adr/0009-versions-update-themselves.md)). Charts of our own
(`kubernetes/charts/`) and Kustomize components come from `master` as before. Upstream manifests
in Kustomize URLs can't follow a range, so they are kept for upstreams without a chart and for
Argo CD's own bootstrap; images we set follow their releases on floating tags through Keel
(`components/keel`), and an exact tag says next to it why it can't float.

- **What runs** is in Argo CD, not git:
  `kubectl --context d3strukt0r-prod -n argocd get application <app> -o jsonpath='{.status.sync.revisions}'`
  (or `.status.sync.revision` for a single source), or the Application in the UI.
- **A chart published only to an OCI registry** (Spegel): `repoURL: oci://<registry>/<path>/<chart>`
  with `path: .` instead of `chart:`, and the same range in `targetRevision`. Argo CD pulls it
  like an image and resolves the range against the registry's tags; a public registry needs no
  repository Secret (one is needed only for credentials). Render it with
  `helm template <app> oci://<registry>/<path>/<chart> --version <version> -f …`.
- **Render a chart with our values before trusting a key** (`helm template` with the version in
  `targetRevision` and `components/<app>/values.yaml`): chart docs and READMEs drift from what the
  templates actually read.
- **A minor or major** is a deliberate change: read the chart's and the app's changelog, render it
  with the component's values (`helm template … --version <new>`, diff against the current one),
  then raise the range in the Application. Charts with CRDs and a separate CRD chart
  (mariadb-operator and mariadb-operator-crds) keep the same range.
- **A patch release that breaks something**: put the last good exact version into
  `targetRevision` and push; back to the range once upstream has fixed it.
- **What reports a problem**: a repository Argo CD cannot reach or a range nothing matches leaves
  the Application Unknown (`ArgoCDApplicationOutOfSync`); a release that does not
  come up leaves it Degraded or Progressing (`ArgoCDApplicationUnhealthy`), both in
  `components/argocd-integrations`.
- **Some charts count app minors as chart patches** - zot's chart `0.1.x` covers zot 2.1.x, so its
  range also brings zot's minor releases.

## Runtime

### How quickly a push arrives

At once: **a push arrives through a GitHub webhook** - GitHub sends every push to
`https://argocd.d3strukt0r.dev/api/webhook`, signed with the secret in 1Password
[`GitHub | infrastructure | Argo CD webhook`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=gknq7z4job2lgkcpzszvucaxay&h=my.1password.com) (OpenBao
`secret/argocd-webhook`), and Argo CD refreshes every Application using this repository.
`argocd-secret` carries only the reference `$argocd-webhook:github-secret`, and the Secret it
names needs the label `app.kubernetes.io/part-of: argocd` (it comes from
[`../argocd-integrations/`](../argocd-integrations/README.md)).
Polling at Argo CD's default (120 s plus up to 60 s of jitter) remains the fallback for a lost
delivery. A sync is done well within 2 minutes, so waiting on one after a push stops there and
reports the state it is in. Multi-source Applications (a chart plus `$repo`) leave
`.status.sync.revision` empty; their revisions are in `.status.sync.revisions[]`. The application controller and the repo server read the polling interval at start;
Reloader restarts both when `argocd-cm` changes (`patches/reloader.yaml`,
[`../reloader/README.md`](../reloader/README.md)). Reloader's own restarts set an annotation that
is not in git; `resource.customizations.ignoreDifferences.all` in `patches/argocd-cm.yaml` keeps
it from showing as drift on any app.

The webhook itself lives in GitHub, not in this repo (repository settings → Webhooks, or
`gh api repos/Team-MaRo/infrastructure/hooks`); its recent deliveries and their answers show
there too. **`Team-MaRo/infrastructure-private` has the same webhook** with the same secret -
Argo CD takes one GitHub secret and matches each push to the Applications by repository URL
("Recreating the GitHub webhooks" under "Runbooks").

## Decisions

- [0004](../../../docs/adr/0004-gitops-with-argo-cd.md) Bringing changes onto the cluster: GitOps
  with Argo CD instead of manual or Ansible deployments
- [0009](../../../docs/adr/0009-versions-update-themselves.md) Keeping versions current: each
  tool's own update mechanism instead of hand-bumped pins
- [0060](../../../docs/adr/0060-argo-cd-finalizer.md) Deleting an app from git: the Argo CD
  finalizer only where its data lives elsewhere
- [0061](../../../docs/adr/0061-two-kubeconfigs-break-glass.md) Access when the identity provider
  is down: Zitadel daily, a local break-glass login per system
- [0067](../../../docs/adr/0067-public-and-private-repo.md) Keeping private things out of a public
  GitOps repository: a private sibling synced by the same Argo CD
- [0068](../../../docs/adr/0068-per-cluster-layout.md) Preparing for a second cluster: per-cluster
  layout only where Argo CD paths are live

**One Argo CD per cluster, non-HA, bootstrapped once by Ansible, then managing itself**
(bootstrap and self-management 2026-09-23, the GitHub webhook 2026-09-30). After the first
install git is the only source, Argo CD included; a rebuilt cluster bootstraps from the same
files; one admin, and memory on the nodes is limited. Each instance syncs only its own
`kubernetes/clusters/<name>/`, so no cluster can change another. Non-HA on purpose: even the HA
manifest keeps the application controller - the part that syncs - at one replica, and running
workloads do not depend on Argo CD; only deploying stops while it is down. A push arrives through
the webhook, polling stays as the fallback. The price: a bad commit to `components/argocd/` can
break the thing that would roll it back ("When Argo CD breaks itself" below), and the application
controller is a StatefulSet, so on a node that disappears, syncing stops until the node returns
or is tainted `out-of-service`. `ArgoCDApplicationOutOfSync` and `ArgoCDApplicationUnhealthy`
watch it ([`../argocd-integrations/rules.yaml`](../argocd-integrations/rules.yaml)). Rejected:

- **Argo CD's HA manifest**: UI, API and repo server survive a node failure, but the application
  controller stays one replica anyway; Redis HA and the extra replicas cost memory for little
  gain.
- **Ansible applying Argo CD on every run**: Ansible would repair a broken Argo CD, but a working
  copy that differs from `master` fights the self-heal.
- **One central Argo CD for several clusters** (hub and spoke; researched 2026-11-30): one UI
  and one installation, but the central instance holds credentials for every cluster and is a
  single point whose failure or compromise reaches all of them.

Where the finalizer goes is a decision of its own, since it decides what every app's deletion
does: [the finalizer record](../../../docs/adr/0060-argo-cd-finalizer.md).

## Runbooks

### Bootstrap

Argo CD cannot deploy itself the first time, so `ansible/argocd.yml` installs it once from
`components/argocd/` and applies `clusters/<cluster_name>/root.yaml`. It runs from your
machine with the break-glass kubeconfig from 1Password, after `kubeconfig.yml`, from an address
where 6443 is open. From then on git is the only source, and the playbook finds Argo CD installed and
does nothing.

The files must be **pushed before the playbook runs**: `root` syncs its directory from
GitHub, not from your working copy.

The bootstrap applies exactly what the `argocd` Application syncs, so Argo CD's first sync
of itself is a no-op.

### Accessing the UI

**Argo CD** is at `https://argocd.d3strukt0r.dev` - "Log in via Single Sign-On" with the personal user
(it needs the role `infra-admin`). The CLI, once; `--grpc-web` is remembered:

```shell
argocd login argocd.d3strukt0r.dev --sso --grpc-web
```

Break-glass, with Zitadel down: the port-forward and the local `admin` (its password is in
1Password), on plain HTTP since TLS ends at Traefik. `kubectl` then needs the break-glass
kubeconfig too ("Using the break-glass kubeconfig" in
[`ansible/README.md`](../../../ansible/README.md#using-the-break-glass-kubeconfig)):

```shell
kubectl --context d3strukt0r-prod-admin -n argocd port-forward svc/argocd-server 8080:80
```

then `http://localhost:8080`.

#### After every fresh install: replace the admin password

Argo CD generates the `admin` password at install and keeps it in plain text in
`argocd-initial-admin-secret`. Replace it, in this order - deleting the secret first would
throw away the only copy before you have logged in:

1. Read the generated password:

   ```shell
   kubectl --context d3strukt0r-prod -n argocd get secret argocd-initial-admin-secret \
     -o jsonpath='{.data.password}' | base64 -d; echo
   ```

2. Port-forward as above, log in as `admin`, and go to **User Info → Update Password**. (With
   the `argocd` CLI instead: `argocd login localhost:8080 --plaintext`, then
   `argocd account update-password`.)
3. Store the new password in 1Password.
4. Only now delete the secret that held the first one:

   ```shell
   kubectl --context d3strukt0r-prod -n argocd delete secret argocd-initial-admin-secret
   ```

   It is not part of `install.yaml`, so Argo CD will not recreate it.

#### Recovering a lost admin password

The local `admin` account is the break-glass login - it keeps working when SSO does not.
If its password is lost, have Argo CD generate a new one: remove the stored hash and
restart the server, which then writes a fresh `argocd-initial-admin-secret`.

```shell
kubectl --context d3strukt0r-prod -n argocd patch secret argocd-secret --type json \
  -p '[{"op":"remove","path":"/data/admin.password"},{"op":"remove","path":"/data/admin.passwordMtime"}]'
kubectl --context d3strukt0r-prod -n argocd rollout restart deployment argocd-server
```

Then continue with step 1 above. Setting a chosen password directly is also possible - put a
bcrypt hash (`argocd account bcrypt --password <password>`) into `admin.password` in
`argocd-secret` - but regenerating needs no extra tools.

`admin` stays enabled next to SSO (no `admin.enabled` in `argocd-cm`). If it is ever disabled
(`admin.enabled: "false"`), re-enable it before logging in - with a commit, not by editing
`argocd-cm` by hand: `argocd-cm` is part of the installation Argo CD manages itself, and
self-heal would revert a manual edit within minutes. Only if Argo CD is too broken to sync is a
manual edit enough, because then nothing reverts it.

### Upgrading Argo CD

Bump the version in the `install.yaml` URL in `components/argocd/kustomization.yaml` and
push. It upgrades every cluster that runs the shared component. **One minor version at a
time** - Argo CD does not support skipping minors, and each one's upgrade notes may require
a step. Patch releases within a minor need nothing special.

**Redis's tag is overridden** (`images:` in the kustomization): upstream's `install.yaml` pins
Redis and lags behind its security releases (3.6.7 ships 8.10.1; 8.10.3 since 2026-11-17, 8.10.5 since 2026-12-10).
Since 3.6, `ServerSideApply=true` also means server-side diff for every Application; one that
diffs wrongly that way opts out with `argocd.argoproj.io/compare-options: ServerSideDiff=false`.
On each upgrade compare the two (`grep redis:` in the new `install.yaml`) and remove the override
once upstream's tag is as new.

### Recreating the GitHub webhooks

Both repositories, with the same secret:

```shell
for repo in infrastructure infrastructure-private; do
  gh api "repos/Team-MaRo/$repo/hooks" --method POST -f name=web -F active=true -f 'events[]=push' \
    -f 'config[url]=https://argocd.d3strukt0r.dev/api/webhook' -f 'config[content_type]=json' -f 'config[insecure_ssl]=0' \
    -f "config[secret]=$(op item get 'GitHub | infrastructure | Argo CD webhook' --account my.1password.com --vault Private --fields password --reveal)" \
    --jq '.id'
done
```

### When Argo CD breaks itself

A bad commit to `components/argocd/` can break Argo CD, which is the thing that would
otherwise roll it back. Fix the commit, then apply the directory by hand from the admin
context:

```shell
kubectl --context d3strukt0r-prod apply --server-side -k kubernetes/components/argocd
```

### When a sync is stuck

- **Automated sync retries a failed sync five times on the same commit**, so a fix pushed in
  between is not picked up until those retries are over. Terminate the running operation in
  the UI (or `argocd app terminate-op <app>`) and sync again.
- **Terminating an operation can leave hook Jobs behind** that still carry the finalizer
  `argocd.argoproj.io/hook-finalizer` and never go away. Remove it by hand:

```shell
kubectl --context d3strukt0r-prod -n <namespace> patch job <job> --type=json -p '[{"op":"remove","path":"/metadata/finalizers"}]'
```

### When a node dies

The install is not HA. If a node disappears, Argo CD's Deployments move after about five
minutes, but the application controller is a StatefulSet, and Kubernetes does not replace
a StatefulSet pod on a node it cannot reach. Syncing stays stopped until the node comes
back, or until you declare it gone:

```shell
kubectl --context d3strukt0r-prod taint node <node> node.kubernetes.io/out-of-service=nodeshutdown:NoExecute
```

Running workloads are unaffected either way; only deploying changes stops.
