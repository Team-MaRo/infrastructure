---
status: proposed
date: 2026-11-24
decision-makers: [D3strukt0r]
---

# Sharing one consumer GPU: LXC containers on the Proxmox host, outside k3s

## Context and Problem Statement

The compute server in the home lab has one consumer GPU. Two kinds of workloads need it: game
streaming (Wolf, from Games on Whales) and AI services - Ollama and a Whisper server, whose
models are loaded on demand and unloaded when idle. The home cluster's apps should be able to
use the AI services ([0082](0082-home-lab-cluster.md)).

How do several workloads share the one GPU, and does k3s get it?

On 2026-11-20 the plan was a bare-metal Linux with these workloads in Docker and no GPU for k3s;
on 2026-11-24 the host became Proxmox VE ([0006](0006-home-lab-on-proxmox.md)), and the
workloads moved into LXC containers.

## Decision Drivers

- Several workloads use the GPU at the same time.
- One GPU only: no second GPU (admin).
- A hypervisor in between, never bare metal ([0006](0006-home-lab-on-proxmox.md)).

## Considered Options

- LXC containers on the Proxmox host sharing the GPU, outside k3s; k3s apps call the AI
  services over HTTP
- The GPU passed through to the k3s node's VM, shared in Kubernetes by NVIDIA's device plugin
  (time-slicing) (researched 2026-11-30 for this record)
- Passthrough switched between VMs as needed
- vGPU, splitting the GPU between VMs
- A second GPU

## Decision Outcome

Chosen option: "LXC containers sharing the GPU from the Proxmox host, outside k3s". The admin
ruled out vGPU (the card is a consumer GeForce), a second GPU and switching passthrough between
VMs; no further reason is recorded for keeping the GPU out of k3s.

- The NVIDIA driver is installed on the Proxmox host; each LXC container gets the device nodes
  and the matching user-space driver, with nesting on, so it can run its own containers.
- Wolf and the AI services each run in their own LXC container.
- Apps in the home cluster reach Ollama and Whisper over HTTP, like any other service.
- The LXC containers are kept up to date by `ansible-pull` timers and `podman auto-update`
  ([0082](0082-home-lab-cluster.md)).

### Consequences

- Good, because every container can use the whole GPU at once, without IOMMU passthrough.
- Good, because k3s needs no GPU drivers, device plugin or GPU-aware scheduling.
- Bad, because the host's driver and each container's user-space driver must be the same
  version: a driver update touches the host and every GPU container together.
- Bad, because the workloads share GPU memory with no limit between them; unloading idle models
  is what leaves room for the rest.
- Bad, because the GPU workloads live outside Argo CD, managed by Ansible instead.

## Pros and Cons of the Options

### Passthrough to the k3s VM with time-slicing (researched 2026-11-30 for this record)

- Good, because the GPU workloads would be ordinary Kubernetes workloads under Argo CD.
- Bad, because the GPU then belongs to one VM; game streaming needs host devices (input,
  display) that fit a container on the host better than a pod.
- Bad, because time-slicing gives no memory isolation either.

### Passthrough switched between VMs

- Good, because each VM gets the GPU exclusively.
- Bad, because only one VM at a time; ruled out (admin).

### vGPU

- Good, because the GPU's memory is split between VMs.
- Bad, because NVIDIA's vGPU is for data-centre cards and licensed; not on a GeForce (admin).

### A second GPU

- Bad, because of its cost and power use (the admin, 2026-11-30).

## More Information

- Proxmox VE containers: https://pve.proxmox.com/wiki/Linux_Container
- Sharing an NVIDIA GPU with unprivileged LXC containers (community guide, Proxmox forum):
  https://forum.proxmox.com/threads/seeking-help-with-nvidia-gpu-passthrough-to-unprivileged-lxc-containers-on-proxmox-9-0-6.171365/
- NVIDIA device plugin, time-slicing: https://github.com/NVIDIA/k8s-device-plugin
- Wolf: https://games-on-whales.github.io/wolf/stable/
- Ollama: https://ollama.com/
