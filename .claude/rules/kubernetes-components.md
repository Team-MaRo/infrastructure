---
paths:
  - "kubernetes/components/**"
  - "kubernetes/charts/**"
  - "kubernetes/shared/**"
---

# Kubernetes components

Editing here: read the `README.md` of the component, chart or shared Component you touch first,
and update it in the same change. The overview is [`kubernetes/README.md`](../../kubernetes/README.md).

These rules apply:

- Pushing to `master` is deploying, never applying by hand -> "Pushing to `master` is deploying"
  in [`kubernetes/components/argocd/README.md`](../../kubernetes/components/argocd/README.md#pushing-to-master-is-deploying)
- Restricted Pod Security, exemptions -> "Pod Security admission" in
  [`ansible/roles/k3s/README.md`](../../ansible/roles/k3s/README.md#pod-security-admission); in a
  manifest -> "What an app pod must look like" in
  [`kubernetes/README.md`](../../kubernetes/README.md#what-an-app-pod-must-look-like)
- Allowed registries -> "Allowed registries" in
  [`kubernetes/components/kyverno/README.md`](../../kubernetes/components/kyverno/README.md#allowed-registries)
- Memory and CPU, no CPU limits, the sizing rule -> "Default resources" in
  [`kubernetes/components/kyverno/README.md`](../../kubernetes/components/kyverno/README.md#default-resources);
  the `resources` skill computes it
- Routes of proxied names -> [`kubernetes/charts/cloudflare-only/README.md`](../../kubernetes/charts/cloudflare-only/README.md)
- Redirects live with the app they lead to ->
  [`kubernetes/components/domain-redirects/README.md`](../../kubernetes/components/domain-redirects/README.md)
- The finalizer and `namespace.yaml` -> "Pruning and the finalizer" in
  [`kubernetes/components/argocd/README.md`](../../kubernetes/components/argocd/README.md#pruning-and-the-finalizer)
- Sync options (monitors and rules, large CRDs, operators) -> "Sync options an Application needs"
  in [`kubernetes/components/argocd/README.md`](../../kubernetes/components/argocd/README.md#sync-options-an-application-needs)
- Secrets through OpenBao and ExternalSecrets -> "Using it" in
  [`kubernetes/components/external-secrets/README.md`](../../kubernetes/components/external-secrets/README.md#using-it)
  and [`kubernetes/shared/external-secret-defaults/README.md`](../../kubernetes/shared/external-secret-defaults/README.md)
- An app's database objects and CA -> [`kubernetes/components/postgres/README.md`](../../kubernetes/components/postgres/README.md),
  [`kubernetes/components/mariadb/README.md`](../../kubernetes/components/mariadb/README.md),
  [`kubernetes/components/trust-manager/README.md`](../../kubernetes/components/trust-manager/README.md)
- Restart on a changed Secret or ConfigMap -> "Which workloads opt in" in
  [`kubernetes/components/reloader/README.md`](../../kubernetes/components/reloader/README.md#which-workloads-opt-in)
- Floating tags -> "Opting an app in" in
  [`kubernetes/components/keel/README.md`](../../kubernetes/components/keel/README.md#opting-an-app-in)
- `kubectl` contexts and 1Password references -> "Conventions" in
  [`AGENTS.md`](../../AGENTS.md#conventions)
- No pod co-location -> [0010](../../docs/adr/0010-no-pod-co-location.md); persistent data on
  Hetzner Volumes -> [`kubernetes/components/hcloud-csi/README.md`](../../kubernetes/components/hcloud-csi/README.md)
