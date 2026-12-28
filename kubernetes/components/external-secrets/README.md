# External Secrets

## Purpose

Workloads never talk to OpenBao. External Secrets reads values from it and writes ordinary
Kubernetes Secrets, through one `ClusterSecretStore` named `openbao` - OpenBao's `secret/`
engine, logged into with the operator's own service account (role `external-secrets` in
`tofu/openbao`, see [`tofu/openbao/README.md`](../../../tofu/openbao/README.md)).
[`kubernetes/clusters/prod/external-secrets.yaml`](../../clusters/prod/external-secrets.yaml)
deploys the chart `external-secrets` (its range in the Application's `targetRevision`) plus this
directory: its values (`values.yaml`, memory and the ServiceMonitors), the
store (`cluster-secret-store.yaml`) and the alert (`rules.yaml`).

## Design

### How it is set up

- `ServerSideApply=true` is required - the chart's CRDs exceed client-side apply's annotation
  limit - and the store carries `SkipDryRunOnMissingResource=true` because its CRD arrives in
  the same sync.
- Release name and namespace are both `external-secrets`, which yields exactly the service
  account the OpenBao role is bound to; the store sets no `serviceAccountRef`, so the operator
  logs in with its own token.
- It only sets what differs from the CRD defaults (`version` v2 and `mountPath` kubernetes are
  defaults).
- **Memory** for the controller, the cert controller and the webhook is set in
  [`values.yaml`](values.yaml), each value's measurement in the comment beside it.

### Using it

A value goes into OpenBao by hand (see `tofu/openbao/README.md` for the port-forward and
token), and an `ExternalSecret` next to the workload pulls it in. The store and the refresh
interval come from the Kustomize Component
[`../../shared/external-secret-defaults/`](../../shared/external-secret-defaults/README.md),
which the component's `kustomization.yaml` lists under `components:`; the ExternalSecret itself
holds only what is its own:

```yaml
apiVersion: external-secrets.io/v1
kind: ExternalSecret
metadata:
  name: example
  namespace: example
spec:
  data:
    - secretKey: password    # key in the Kubernetes Secret
      remoteRef:
        key: example         # path under secret/, i.e. secret/example
        property: password   # field of that OpenBao secret
```

The Kubernetes Secret it creates gets the ExternalSecret's name; `target.name` is set only
where the two must differ.

**Each key is listed in `data`** (`secretKey` -> `key`/`property`), never pulled in with
`dataFrom` (user rule, 2026-10-20): git then shows every value a Secret holds and where it comes
from, and a field added to the OpenBao entry later does not land in the Secret - and in the
pods reading it - unnoticed.

**Every ExternalSecret sets a short `refreshInterval`** (user decision, 2026-10-06; the value is
in [`../../shared/external-secret-defaults/kustomization.yaml`](../../shared/external-secret-defaults/kustomization.yaml)),
so a value changed in OpenBao reaches its Secret within minutes - and through Reloader the pods
that read it at start. Without it the CRD's default of one hour applies; External Secrets has no
setting for a cluster-wide default, so the shared Component writes it into each one when
Kustomize renders - Helm-rendered ones (the WordPress chart, chart values) and directories
without a kustomization (`clusters/prod/etcd-snapshots`, the private repository's) still set
it themselves. The cost is negligible: a few reads a minute against OpenBao (about eight on
2026-10-06), and External Secrets rewrites a Secret only when its data changed, so an unchanged
value restarts nothing. For an immediate refresh:
`kubectl --context d3strukt0r-prod-admin -n <namespace> annotate externalsecret --all force-sync=$(date +%s) --overwrite`.

## Runtime

**While OpenBao is unreachable nothing breaks**: a failed refresh leaves the Kubernetes Secret
as it is - neither emptied nor deleted - and only marks the ExternalSecret `Ready=False`
(`SecretSyncedError`); it retries on its own. Pods keep the last values; only new
ExternalSecrets and changed values wait until OpenBao is back.

## Decisions

- [0013](../../../docs/adr/0013-secrets-in-openbao.md) Secrets in a public GitOps repository:
  OpenBao with External Secrets instead of encrypted values in git

## Risks

- The store may read all of `secret/`, so every namespace that references it reaches every
  value ([0013](../../../docs/adr/0013-secrets-in-openbao.md)).

## Runbooks

### Upgrading

**Upgrading is raising the chart's range by hand**: External Secrets ships fixes in a new minor every
few weeks and rarely a patch, and supports only the newest one, so the range alone left 2.11.0
running past three advisories (fixed in 2.13 and 2.15; upgraded 2026-11-16). Read each minor's
release notes for template changes - templates are what a new version refuses (2.12 removed `fail`,
2.15 caps a rendered value at 1 MiB) - and a jump over several minors is fine while the stored CRD
version stays `v1`. 3.0 (2026-12-28) removed `v1beta1`, which was no longer stored here, and took
write access to stores and generators from the Kubernetes `edit` and `admin` roles, which nobody
holds here.

**A major can be rehearsed** in a local kind cluster, as 3.0 was: every live ExternalSecret, a dev
OpenBao filled with made-up values, the store's own login, and the Secrets compared before and after
the upgrade. The provider `fake` is not enough - it reads a dot in a property as nesting, and the
mailomat tokens' properties are domain names.

A refused template shows as `ExternalSecretNotSynced`; its status carries only a generic error
since 2.14, the full one is in
`kubectl --context d3strukt0r-prod-admin -n external-secrets logs deploy/external-secrets`.

### An ExternalSecret does not sync

Prometheus scrapes External Secrets (`serviceMonitor.enabled` in `values.yaml`), and the alert
**`ExternalSecretNotSynced`** ([`rules.yaml`](rules.yaml)) fires when an ExternalSecret has not
been `Ready` for several refreshes in a row, so a short OpenBao restart stays quiet. Its Secret
still holds the last values; what is lost is that changes no longer arrive.

```shell
kubectl --context d3strukt0r-prod-admin get externalsecret -A | grep -v SecretSynced
kubectl --context d3strukt0r-prod-admin -n <namespace> describe externalsecret <name>   # the error
kubectl --context d3strukt0r-prod-admin -n openbao get pods                             # is OpenBao up?
```

Usual causes: OpenBao down or sealed (it unseals itself on start), a path or property in the
ExternalSecret that does not exist in OpenBao (a typo, or the value was never written with
`bao kv put`), or the store's login failing (`kubectl get clustersecretstore openbao`). Once
the cause is fixed, `force-sync` (above) syncs at once.
