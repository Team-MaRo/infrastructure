---
status: proposed
date: 2026-11-20
decision-makers: [D3strukt0r]
---

# Running the home services: a separate three-node k3s cluster deployed from this repository

## Context and Problem Statement

A home lab is planned on three machines: a small PC for the house network, a compute server
with a GPU for heavy work, and the storage server (TrueNAS). They run Proxmox VE, except the
storage server, where TrueNAS stays the host ([0006](0006-home-lab-on-proxmox.md)).

The small PC had already been set up as a Debian VM running Podman Quadlets through Ansible.
The home lab is also meant to take over what must
not run on `prod`: the status page that reports a dead cluster
([Gatus](../../kubernetes/components/gatus/README.md)), the off-site copy of the backups
([0018](0018-backups-versioned-crosswise.md)), the CI's throwaway VMs
([0088](0088-ci-in-throwaway-vms.md)).

What runs the home services, and how do they relate to `prod`?

## Decision Drivers

- The same tooling as `prod` (Argo CD, cert-manager, External Secrets, Zitadel) and GitOps
  ([0004](0004-gitops-with-argo-cd.md)), instead of a second way of working.
- Survive one machine being down: the compute server reboots more often than the others (driver
  updates, its other uses).
- Devices on USB (radio sticks for the house) and host networking must keep working.
- As little manual care as necessary ([0008](0008-as-little-manual-care-as-possible.md)).
- A home connection must not affect `prod` (the admin, 2026-11-30).

## Considered Options

- One k3s cluster of three nodes, a control-plane VM on each machine, fully separate from `prod`
- Rootless Podman with Quadlets, deployed by Ansible (the existing setup on the small PC)
- A split: house networking on Podman, everything else on k3s
- A single-node k3s
- The home machines as extra nodes of `prod`
- Talos Linux instead of k3s in the VMs (researched 2026-11-30 for this record)

## Decision Outcome

Chosen option: "one k3s cluster of three nodes, fully separate from `prod`", decided
2026-11-20. Of the trade-off weighed before (2026-10-01): k3s brings the same tooling as `prod`
and GitOps; Podman is lighter and simpler with devices and host networking, but has no GitOps
and different tooling. The cluster is kept fully separate from `prod`, never connected to it,
because a home connection must not affect `prod` (the admin, 2026-11-30). Separate clusters, but
one repository: the home cluster lives in this repository under `kubernetes/clusters/home/`,
since the per-cluster layout is there for more than one cluster
([0068](0068-per-cluster-layout.md)) (the admin, 2026-11-30); an earlier plan had a repository
of its own.

- **Three control-plane nodes**, one VM per machine; on the storage server a small VM, since
  TrueNAS does not run k3s on its host. etcd of three survives one machine down
  ([0003](0003-three-etcd-servers-plus-agents.md) for the same reasoning on `prod`).
- **Roles by node labels**: the small PC's node takes the house network
  ([0085](0085-house-dns-blocky.md)), the storage server's node is etcd's third member
  and takes pods that belong close to the storage ([0083](0083-home-lab-storage.md)), the compute
  server's node takes the heavy services. The GPU stays outside k3s
  ([0084](0084-gpu-outside-k3s.md)).
- **GitOps from this repository**: Argo CD in the home cluster, an instance of its own, syncs
  `kubernetes/clusters/home/` of this repository, sharing `kubernetes/components/` with `prod`.
  The rest sits beside `prod`'s in the same layers: OpenTofu for the Proxmox VMs and LXC
  containers (the `bpg/proxmox` provider), Ansible, and `kubernetes/` - all in this repository
  (the admin, 2026-11-30).
  The LXC containers' own containers update through `ansible-pull` timers and
  `podman auto-update`; TrueNAS is managed mostly through its UI and API.

### Consequences

- Good, because the home lab is run with the same tools, patterns and runbooks as `prod`.
- Good, because losing any one machine leaves a working cluster.
- Good, because `prod` and home cannot break each other's running services: separate clusters,
  separate Argo CD instances, separate credentials.
- Good, because a component written for one cluster is available to the other, and one
  repository's conventions, skills and runbooks cover both.
- Bad, because k3s is heavier than Podman (about 500 MB and more per node) and awkward with USB
  devices and host networking - the small PC's VM needs its USB radios passed through.
- Bad, because two clusters to keep up to date, and a change to a shared component reaches both
  once pushed.
- Bad, because the parts of this repository that are single-cluster on 2026-11-30 - the Ansible
  inventory and the playbooks naming `prod-01` - need the changes listed in [AGENTS.md, "What a
  second cluster would need"](../../AGENTS.md#what-a-second-cluster-would-need).
- Bad, because the Podman Quadlets already written for the small PC are superseded; they remain a
  reference for the move.

## Pros and Cons of the Options

### Rootless Podman with Quadlets

- Good, because light, and good with devices and host networking; `podman auto-update` follows
  floating tags without Keel.
- Bad, because no GitOps (Ansible deploys the units) and tooling unlike `prod`; ports below 1024
  and some house services need rootful containers anyway.

### A split: Podman for the house network, k3s for the rest

- Good, because each part uses what suits it.
- Bad, because two ways of working at home, on top of `prod`'s.

### A single-node k3s

- Good, because less overhead than three control-plane VMs.
- Bad, because the reboots of the machine it runs on would take the cluster down.

### Joining the home machines to `prod`

- Bad, because a home connection would affect `prod` (the admin, 2026-11-30).
- Researched 2026-11-30 for this record: good, because one cluster to manage; bad, because `prod`
  would also depend on home hardware, and the home lab could no longer watch or back up `prod`
  from outside it.

### Talos Linux (researched 2026-11-30 for this record)

- Good, because an immutable OS managed only through its API, built to run Kubernetes; open
  source (MPL-2.0).
- Bad, because a different distribution from `prod`'s k3s, and no shell on the node - harder
  with USB passthrough and host-level debugging.

## More Information

- The empty `home` group in this repository's Ansible inventory
  ([`ansible/README.md`, "The selection model"](../../ansible/README.md#the-selection-model)) is
  where the home cluster's nodes go (the admin, 2026-11-30).
- Moves planned with the home lab: Gatus ([its README](../../kubernetes/components/gatus/README.md)), a
  self-hosted ntfy ([0056](0056-alert-delivery-ntfy.md)), PatchMon
  ([`ansible/roles/node_metrics/README.md`](../../ansible/roles/node_metrics/README.md)), the
  off-site backups ([0018](0018-backups-versioned-crosswise.md)).
- k3s: https://docs.k3s.io/ - high availability with embedded etcd:
  https://docs.k3s.io/datastore/ha-embedded
- Podman Quadlet: https://docs.podman.io/en/latest/markdown/podman-systemd.unit.5.html
- OpenTofu/Terraform provider for Proxmox VE (`bpg/proxmox`):
  https://registry.terraform.io/providers/bpg/proxmox/latest/docs
- Talos Linux: https://www.talos.dev/
