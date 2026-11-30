---
status: accepted
date: 2026-09-23
decision-makers: [D3strukt0r]
---

# Bringing changes onto the cluster: GitOps with Argo CD instead of manual or Ansible deployments

## Context and Problem Statement

Everything that runs on the cluster ([0002](0002-k3s-on-hetzner-cloud.md)) has to get there and
stay as intended. The alternative to a GitOps tool was deploying by hand or through Ansible.

How are manifests, charts and their changes brought onto the cluster?

## Decision Drivers

- Deploying by hand or through Ansible is annoying and needs direct access to the servers.
- A git push is more comfortable and less error-prone.
- As little manual care as necessary ([0008](0008-as-little-manual-care-as-possible.md)).

## Considered Options

- GitOps with Argo CD
- Manual or Ansible deployments
- Flux (not evaluated by the admin; researched 2026-11-30 for this record)

## Decision Outcome

Chosen option: "GitOps with Argo CD", because a push to git is more comfortable and less
error-prone than deploying by hand or from Ansible, and it needs no direct access to the servers.

- Argo CD deploys `kubernetes/` from `master`, pruning included: **pushing to `master` is
  deploying**, and branch protection is a security control
  ([`kubernetes/components/argocd/README.md`](../../kubernetes/components/argocd/README.md)).
- Ansible bootstraps Argo CD once; from then on Argo CD manages itself from git
  ([`ansible/roles/argocd/README.md`](../../ansible/roles/argocd/README.md)).
- Self-heal is on: nothing in `kubernetes/` is applied by hand or from Ansible while Argo CD
  runs, since a working copy that differs from `master` fights it.

How Argo CD itself is set up (one per cluster, non-HA, webhook and polling) is in
[`kubernetes/components/argocd/README.md`,
"Decisions"](../../kubernetes/components/argocd/README.md#decisions); what deleting an app from git
deletes has its own record ([0060](0060-argo-cd-finalizer.md)).

### Consequences

- Good, because git is the record of what runs and when it changed; a revert is a push.
- Good, because drift is undone by itself.
- Good, because upstream Helm charts follow their patch releases through a version range in the
  Application, without commits ([0009](0009-versions-update-themselves.md)).
- Bad, because a mistake pushed to `master` is deployed within seconds, deletions included -
  hence the finalizer rules in ["Pruning and the
  finalizer"](../../kubernetes/components/argocd/README.md#pruning-and-the-finalizer).
- Bad, because Argo CD is one more component with CRDs, memory and upgrades of its own.

## Pros and Cons of the Options

### Manual or Ansible deployments

- Good, because no extra component on the cluster.
- Bad, because annoying, error-prone and dependent on direct server access; nothing notices or
  undoes drift.

### Flux (not evaluated by the admin; researched 2026-11-30 for this record)

- Good, because, like Argo CD, a CNCF graduated GitOps tool (Apache-2.0), lighter in its default
  install (no UI), with built-in image update automation.
- Good, because maintained after Weaveworks closed in 2024: ControlPlane employs core
  maintainers, Flux 2.9 was released in 2026.
- Bad, because it has no built-in UI; seeing an application's state and diff needs the CLI or a
  separate UI.

## More Information

- [`kubernetes/components/argocd/README.md`](../../kubernetes/components/argocd/README.md)
- [`kubernetes/README.md`](../../kubernetes/README.md) - layout and how a push arrives
- Argo CD: https://argo-cd.readthedocs.io/ (Apache-2.0; Argo graduated in the CNCF in 2022:
  https://www.cncf.io/announcements/2022/12/06/the-cloud-native-computing-foundation-announces-argo-has-graduated/;
  release history: https://endoflife.date/argo-cd)
- Flux: https://fluxcd.io/, Flux 2.9: https://fluxcd.io/blog/2026/06/flux-v2.9.0/
