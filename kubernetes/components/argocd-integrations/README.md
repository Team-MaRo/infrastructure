# Argo CD integrations

## Purpose

What Argo CD needs from other components' CRDs - cert-manager, External Secrets, the
Prometheus operator - deployed by its own Application, `argocd-integrations`
(`kubernetes/clusters/prod/argocd-integrations.yaml`, with the finalizer), into the `argocd`
namespace. Argo CD itself is [`../argocd/`](../argocd/README.md).

## Design

### Why it is separate

Argo CD's own component may need no other component's CRDs, since the bootstrap applies it before
they exist - "The installation" in
[`../argocd/README.md`](../argocd/README.md#the-installation). Argo CD's webhook secret and its
ServiceMonitors are therefore here, an Application of their own (with the finalizer). Its
certificate sat in `components/argocd/` until 2026-09-30, which would have broken a rebuild, then
here (a `Certificate` needs cert-manager's CRD); since 2026-10-20 cert-manager creates it from the
annotation on Argo CD's own Ingress (`components/argocd/ingress.yaml`) - an annotation needs no
CRD, so a fresh cluster applies it before cert-manager exists, and the certificate follows once
cert-manager runs.

### What it holds

- `external-secrets.yaml` - the client secret of the UI's login through Zitadel, from OpenBao
  `secret/argocd-oidc` (1Password
  [`Zitadel | Prod | Argo CD`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=galnmojboqapzv2ta2ltayq6ra&h=my.1password.com), made and renewed as in ["An admin UI's client
  secret"](../../../tofu/zitadel/README.md#an-admin-uis-client-secret)), and the GitHub webhook
  secret, from OpenBao `secret/argocd-webhook`
  (1Password [`GitHub | infrastructure | Argo CD webhook`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=gknq7z4job2lgkcpzszvucaxay&h=my.1password.com)).
  How the webhook and this Secret work is "How quickly a push arrives" in
  [`../argocd/README.md`](../argocd/README.md#how-quickly-a-push-arrives).
- `repository-infrastructure-private.yaml` - read access to `Team-MaRo/infrastructure-private`,
  which the Application `private` (`clusters/prod/private.yaml`) syncs: a fine-grained token of
  the bot account `MaRose-Bot` (resource owner Team-MaRo, only that repository, "Contents:
  Read-only"), from OpenBao `secret/argocd-repo-infrastructure-private` (field `token`; 1Password
  [`GitHub | MaRose-Bot | ArgoCD Infrastructure Private`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=xvqlbbv22gfv3grsa35sindt2e&h=my.1password.com)).
  The label `argocd.argoproj.io/secret-type: repository` makes Argo CD use it. **It expires on
  the first Tuesday of December, at midnight, and is renewed the Monday before** (Team-MaRo allows
  at most a year; next: expires 2027-12-07, renew 2027-12-06); missed, every Application
  from that repository goes to sync status `Unknown` and `ArgoCDApplicationOutOfSync` alerts -
  what runs keeps running, only new commits stop arriving.
- `service-monitor.yaml` - Argo CD is scraped through one ServiceMonitor (every Argo CD
  metrics Service has the `part-of: argocd` label and a `metrics` port).
- `rules.yaml` - the alerts `ArgoCDApplicationOutOfSync` (an Application not in sync with git)
  and `ArgoCDApplicationUnhealthy` (any health but Healthy or Suspended).

Each monitor and rule gets `SkipDryRunOnMissingResource=true` from the shared Component
`shared/monitoring-sync-options`, since the CRD belongs to another Application.

## Decisions

- [0067](../../../docs/adr/0067-public-and-private-repo.md) Keeping private things out of a public
  GitOps repository: a private sibling synced by the same Argo CD

## Runbooks

### Renewing the private repository's token

On GitHub as `MaRose-Bot`: Settings → Developer settings → Personal access tokens → Fine-grained
tokens → `ArgoCD Infrastructure Private` → **Regenerate token**, expiration the first Tuesday of
next December. It keeps its repository and permissions ("What it holds") and needed no approval by
an org owner (2026-12-29). The old token stops working at once, so go straight on: what runs keeps
running, Argo CD only cannot read the repository until the new one is in the cluster.

Put the new token and its expiry date into the 1Password item, then, logged in to OpenBao:

```shell
jq -n --arg t "$(op item get 'GitHub | MaRose-Bot | ArgoCD Infrastructure Private' --account my.1password.com --vault Private --fields token --reveal)" \
  'if ($t|length)==0 then error("empty token - 1Password lookup failed") else {"token":$t} end' \
| bao kv put secret/argocd-repo-infrastructure-private -
kubectl --context d3strukt0r-prod-admin -n argocd annotate externalsecret repository-infrastructure-private force-sync=$(date +%s) --overwrite
```

Then check the expiry GitHub reports, and that the Applications from that repository are `Synced`
with a reconcile time after the change; update the dates in "What it holds":

```shell
bao kv get -format=json secret/argocd-repo-infrastructure-private \
| jq -r '"header = \"Authorization: Bearer "+.data.data.token+"\""' \
| curl -sS -K - -o /dev/null -D - https://api.github.com/user | grep -i token-expiration
kubectl --context d3strukt0r-prod-admin -n argocd get application private \
  -o jsonpath='{.status.sync.status} {.status.reconciledAt}{"\n"}'
```
