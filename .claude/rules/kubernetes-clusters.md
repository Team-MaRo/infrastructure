---
paths:
  - "kubernetes/clusters/**"
---

# Kubernetes cluster directories

Editing here: read [`kubernetes/README.md`](../../kubernetes/README.md) first; a subdirectory
with its own `README.md` (such as `etcd-snapshots/`) is updated in the same change. A new
component also gets its line in the component table of `kubernetes/README.md`.

These rules apply:

- Pushing to `master` is deploying -> "Pushing to `master` is deploying" in
  [`kubernetes/components/argocd/README.md`](../../kubernetes/components/argocd/README.md#pushing-to-master-is-deploying)
- What runs where here, how in `components/`, overlays instead of copies -> "Clusters and
  components" in
  [`kubernetes/components/argocd/README.md`](../../kubernetes/components/argocd/README.md#clusters-and-components)
- The finalizer and `namespace.yaml` -> "Pruning and the finalizer" in
  [`kubernetes/components/argocd/README.md`](../../kubernetes/components/argocd/README.md#pruning-and-the-finalizer)
- Chart ranges, raising a minor or major -> "Chart versions" in
  [`kubernetes/components/argocd/README.md`](../../kubernetes/components/argocd/README.md#chart-versions);
  versions update themselves -> [ADR 0009](../../docs/adr/0009-versions-update-themselves.md)
- `ServerSideApply`, `ServerSideDiff`, `SkipDryRunOnMissingResource` -> "Sync options an
  Application needs" in
  [`kubernetes/components/argocd/README.md`](../../kubernetes/components/argocd/README.md#sync-options-an-application-needs)
- A chart of our own, from `master` -> [`kubernetes/charts/wordpress/README.md`](../../kubernetes/charts/wordpress/README.md)
- `kubectl` contexts and 1Password references -> "Conventions" in
  [`AGENTS.md`](../../AGENTS.md#conventions)
