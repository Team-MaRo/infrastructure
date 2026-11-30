---
status: proposed
date: 2026-11-24
decision-makers: [D3strukt0r]
---

# Home lab hardware: Proxmox VE under every workload instead of bare-metal Linux

## Context and Problem Statement

A home lab is planned next to the `prod` cluster: a small PC for the house network, a compute
server for heavy work (including a GPU) and a storage server running TrueNAS. A three-node home
k3s cluster, separate from `prod`, runs across them ([0082](0082-home-lab-cluster.md)).

What runs directly on the hardware of the two non-storage machines: a hypervisor, or the
workloads on a bare-metal Linux?

On 2026-11-20 the plan for the compute server was a bare-metal Linux (Debian or Fedora) with the
GPU workloads in Docker. On 2026-11-24 the admin reversed that.

## Decision Drivers

- Always something in between: every workload manageable from a UI - shut it down, copy it,
  start it again.

## Considered Options

- Proxmox VE on the hardware, workloads in VMs and LXC containers
- Bare-metal Linux with the workloads directly on the host (the 2026-11-20 plan)
- Incus, XCP-ng, Harvester (researched 2026-11-30 for this record)

## Decision Outcome

Chosen option: "Proxmox VE on the hardware", because the admin wants no bare metal - always
something in between that can be managed in a UI: shut down, copied, started.

- The home k3s nodes run as Proxmox VMs; on the storage server, TrueNAS stays the host and the
  k3s node is one of its VMs ([0082](0082-home-lab-cluster.md),
  [0083](0083-home-lab-storage.md)).
- Workloads that need the GPU run as LXC containers on the Proxmox host, outside k3s
  ([0084](0084-gpu-outside-k3s.md)); CI jobs run in throwaway Proxmox VMs
  ([0088](0088-ci-in-throwaway-vms.md)).

### Consequences

- Good, because a VM can be stopped, snapshotted, copied or moved without touching the others.
- Good, because the GPU can be shared by several LXC containers from the host.
- Bad, because one more layer to update, and a little overhead on every VM.
- Bad, because the bare-metal plan's host setup (drivers, CPU split) has to be done inside
  Proxmox.

## Pros and Cons of the Options

### Bare-metal Linux

- Good, because no hypervisor overhead and the simplest GPU access.
- Bad, because nothing in between: a workload cannot be shut down, copied and started as a unit
  from a UI.

### Incus (researched 2026-11-30 for this record)

- Good, because containers and VMs in one tool, open source (Apache-2.0), on any distribution,
  with clustering built in.
- Bad, because its web UI is younger and less complete than Proxmox's; fewer home-lab guides.

### XCP-ng (researched 2026-11-30 for this record)

- Good, because an open-source Xen appliance with Xen Orchestra as its UI.
- Bad, because no system containers (LXC), so GPU sharing between containers on the host is not
  possible the same way.

### Harvester (researched 2026-11-30 for this record)

- Good, because Kubernetes-native virtualisation from the k3s/RKE2 vendor.
- Bad, because heavy (it is itself a Kubernetes cluster) for small machines.

## More Information

- Proxmox VE: https://www.proxmox.com/en/proxmox-virtual-environment/overview - AGPLv3; the
  enterprise repository needs a subscription, the no-subscription repository is free. Proxmox
  VE 9.0: https://www.proxmox.com/en/about/company-details/press-releases/proxmox-virtual-environment-9-0
- TrueNAS: https://www.truenas.com/
- Incus: https://linuxcontainers.org/incus/
- XCP-ng: https://xcp-ng.org/
- Harvester: https://harvesterhci.io/
