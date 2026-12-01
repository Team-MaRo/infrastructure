---
status: accepted
date: 2026-09-23
decision-makers: [D3strukt0r]
---

# Preparing for a second cluster: per-cluster layout only where Argo CD paths are live

## Context and Problem Statement

There is one cluster, `prod`. The planned second one is the home cluster
([0082](0082-home-lab-cluster.md)), which is to live in this repository under
`kubernetes/clusters/home/` (the admin, 2026-11-30). Argo CD deploys from paths in git
([0004](0004-gitops-with-argo-cd.md)); once it runs, moving a path changes what an Application
syncs, and Argo CD prunes what it no longer finds. Other parts of the repository (OpenTofu's
single network and firewall, the playbooks naming `prod-01`) are single-cluster too, but nothing
live depends on their shape.

How much of the repository is laid out for several clusters before a second one exists?

## Decision Drivers

- Paths Argo CD syncs are live: moving them later risks pruning.
- No structure built for a cluster that does not exist, where it can be added safely when one
  comes.
- A shared component (`components/<app>/`) should serve any cluster without being copied.
- A second cluster must not be able to change the first.

## Considered Options

- `kubernetes/` per cluster from the start; tofu, Ansible and the playbooks restructured when a
  second cluster comes
- Everything multi-cluster from the start
- Everything single-cluster until a second one comes
- An ApplicationSet generating Applications per cluster - not weighed by the admin; researched
  2026-11-30 for this record

## Decision Outcome

Chosen option: "`kubernetes/` per cluster from the start, the rest when a second cluster comes",
because once Argo CD is bootstrapped its paths are live and moving them risks pruning, while the
rest is deliberately left until a second cluster is actually coming, since nothing live depends
on it.

- **`kubernetes/clusters/<name>/` decides what runs where; `kubernetes/components/<app>/` holds
  how**, shared by clusters. A cluster that needs something different gets a Kustomize overlay in
  its own directory, not a copy of the component.
- **One Argo CD per cluster**, each syncing only its own directory
  ([`kubernetes/components/argocd/README.md`,
  "Decisions"](../../kubernetes/components/argocd/README.md#decisions)).
- **Names are per cluster already**: servers, network, placement group, firewall, Hetzner label,
  Ansible group and kubeconfig all say `prod`, so a second cluster's nodes cannot leak into it.
- **Single-cluster until a second cluster comes.** What that one would need:
  - **Inventory**: `inventories/hcloud.yml` selects `cluster=prod` into the `prod` group. A second
    cluster is a second source file selecting `cluster=<name>` into its own group, with its own
    `group_vars/<name>.yml` (`cluster_name`, `k3s_init_node`, `admin_kubeconfig`); its nodes
    cannot leak into `prod`, because the label differs
    ([`ansible/README.md`, "The selection model"](../../ansible/README.md#the-selection-model)).
  - **Playbooks**: `prod.yml`, `kubeconfig.yml` and `argocd.yml` name `prod-01` literally in their
    host patterns, so each cluster needs its own copies or the plays need restructuring.
  - **`tofu/hcloud/`** has one network, placement group and firewall, all for `prod`, as single
    resources. A second cluster in the same project means turning those into per-cluster maps (or
    a local module), with a `moved` block per address.

### Consequences

- Good, because adding a cluster adds a directory; nothing under `prod` moves.
- Good, because the components are written once and stay shared.
- Bad, because the deferred parts are real work later - each documented so it is not
  rediscovered.
- Bad, because a component change reaches every cluster that uses it at once.

## Pros and Cons of the Options

### Everything multi-cluster from the start

- Good, because no restructuring later.
- Bad, because maps, loops and copies for one cluster, designed without knowing what the second
  one needs.

### Everything single-cluster until then

- Good, because the simplest layout for one cluster.
- Bad, because moving Argo CD's paths later risks pruning running apps.

### An ApplicationSet with a cluster or git generator (researched 2026-11-30 for this record)

- Good, because one template creates each cluster's Applications, and a new cluster appears by
  adding a directory or registering it.
- Bad, because it suits one Argo CD managing several clusters; with one Argo CD per cluster and
  an app-of-apps per cluster directory it adds a layer without removing one. It remains an option
  inside a cluster directory.

## More Information

- [`kubernetes/README.md`, "Layout"](../../kubernetes/README.md#layout)
- Argo CD cluster bootstrapping (app of apps):
  https://argo-cd.readthedocs.io/en/stable/operator-manual/cluster-bootstrapping/
- ApplicationSet generators:
  https://argo-cd.readthedocs.io/en/stable/operator-manual/applicationset/Generators/
- Flux's guide to repository structure (`clusters/` and `apps/`, the same split):
  https://fluxcd.io/flux/guides/repository-structure/
