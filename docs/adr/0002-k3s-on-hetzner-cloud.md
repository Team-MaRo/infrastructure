---
status: accepted
date: 2026-09-20
decision-makers: [D3strukt0r]
---

# Where sites and tools run: k3s on Hetzner Cloud instead of managed Kubernetes or plain hosting

## Context and Problem Statement

The admin runs websites (WordPress sites, an analytics instance, a wedding website) and a growing
set of self-hosted tools. They need containers - plain web hosting is too little - and they are
a hobby, so the monthly bill matters. The admin also wants deployments to come from git
(GitOps, [0004](0004-gitops-with-argo-cd.md)) rather than from commands run by hand.

Where should the workloads run, and on what kind of orchestrator?

The servers were first created by hand in the Hetzner console; this repository started on
2026-09-20 and adopted them on 2026-09-21
([`tofu/hcloud/README.md`, "Everything was created by hand and
adopted
afterwards"](../../tofu/hcloud/README.md#everything-was-created-by-hand-and-adopted-afterwards)).

## Decision Drivers

- Cost: a hobby budget.
- Containers, not just web hosting.
- GitOps without writing the tooling for it.
- As little manual care as necessary ([0008](0008-as-little-manual-care-as-possible.md)).
- Self-hostable, open source preferred, source access the minimum
  ([0007](0007-self-sufficient-open-source.md)).

## Considered Options

- k3s on Hetzner Cloud servers
- A managed Kubernetes service at another hoster
- Plain web hosting
- Docker, Docker Swarm or Podman on servers, with Portainer for GitOps
- Nomad, Talos Linux, RKE2, k0s (researched 2026-11-30 for this record)

The first four were the admin's options; Nomad, Talos Linux, RKE2 and k0s were not weighed by the
admin and are listed as researched for this record.

## Decision Outcome

Chosen option: "k3s on Hetzner Cloud servers", because managed Kubernetes and the other hosters
were too expensive for a hobby, and Kubernetes is what makes GitOps easy - Docker, Swarm or
Podman would have needed GitOps scripted by hand.

The admin's comparison: DigitalOcean asked about 40 EUR a month for one server, while Hetzner
gives four servers for a bit more. On 2026-11-30 the cluster cost about 60 EUR a month
([0003](0003-three-etcd-servers-plus-agents.md)).

k3s is the Kubernetes distribution on the nodes; the name appears only where something genuinely
is k3s - everything else is named after the `prod` cluster ([AGENTS.md,
"Conventions"](../../AGENTS.md#conventions)).

### Consequences

- Good, because Argo CD, Helm charts and operators work as on any Kubernetes - the whole
  ecosystem of upstream charts and operators is available.
- Good, because Hetzner maintains its own CSI driver, so volumes work without third-party glue
  ([`kubernetes/components/hcloud-csi/README.md`](../../kubernetes/components/hcloud-csi/README.md)).
- Bad, because the control plane is the admin's to run: etcd, upgrades, certificates and
  reboots are automated in this repository, not by a provider
  ([0003](0003-three-etcd-servers-plus-agents.md), the night's maintenance order in AGENTS.md).
- Bad, because Hetzner has no managed Kubernetes and no availability zones inside nbg1; a
  Hetzner-wide outage in the location takes the cluster down.
- Bad, because Kubernetes itself costs memory: k3s with etcd uses gigabytes on each server
  outside the pods ([`ansible/roles/k3s/README.md`,
  "Memory: eviction and reservation for
  k3s"](../../ansible/roles/k3s/README.md#memory-eviction-and-reservation-for-k3s)).

## Pros and Cons of the Options

### Managed Kubernetes at another hoster

- Good, because the control plane, its upgrades and its etcd are the provider's.
- Bad, because too expensive for a hobby (the admin's figure: about 40 EUR a month for one
  server at DigitalOcean). Researched 2026-11-30 for this record: DigitalOcean's control plane
  is free, its high-availability control plane costs USD 40 a month on top of the nodes.
- Bad, because Hetzner offers none (researched 2026-11-30 for this record: Hetzner's own blog
  calls Kubernetes on Hetzner Cloud "not a managed product"; a job posting suggests one is in
  development, without a date).

### Plain web hosting

- Good, because cheapest and nothing to run.
- Bad, because it does not run containers, which the tools need.

### Docker, Docker Swarm or Podman, with Portainer

- Good, because lighter than Kubernetes and familiar.
- Bad, because GitOps would need scripting of its own. Portainer's GitOps was only for Swarm and
  unproven for the admin.
- Researched 2026-11-30 for this record: Mirantis has committed to supporting Swarm through 2030;
  Portainer polls a git repository for stacks, but its webhooks need the Business Edition and a
  new image under an unchanged tag is not rolled out without a commit.

### Nomad (researched 2026-11-30 for this record)

- Good, because a single binary, lighter than Kubernetes.
- Bad, because under the Business Source License since 2023 (owned by IBM since 2025) -
  source-available, which [0007](0007-self-sufficient-open-source.md) would accept, but open
  source is preferred; a far smaller ecosystem of ready-made deployments than Helm charts.

### Talos Linux, RKE2, k0s (researched 2026-11-30 for this record)

- Good, because all three are conformant Kubernetes; Talos is an immutable, API-managed OS
  (MPL-2.0) with an official Hetzner Cloud image, so no Ansible layer for the OS would be needed.
- Bad, because Talos replaces the familiar Debian/SSH model and Omni, its management plane, is
  under the Business Source License; RKE2 is heavier than k3s from the same vendor; k0s has a
  smaller community around Hetzner.

## More Information

- [`tofu/hcloud/README.md`](../../tofu/hcloud/README.md) - the servers, network and firewall
- [`ansible/roles/k3s/README.md`](../../ansible/roles/k3s/README.md) - installing k3s
- k3s: https://docs.k3s.io/ (Apache-2.0, a CNCF project; 1.37 line released 2026-09:
  https://docs.k3s.io/blog/2026/09/10/K3s-1.37-release)
- Hetzner on Kubernetes: https://www.hetzner.com/blog/production-ready-kubernetes-auf-hetzner-cloud-ccm-csi-und-das-open-source-oekosystem-richtig-nutzen/
- DigitalOcean Kubernetes pricing: https://docs.digitalocean.com/products/kubernetes/details/pricing
- Docker Swarm support: https://www.mirantis.com/blog/mirantis-guarantees-long-term-support-for-swarm/
- Portainer: https://www.portainer.io/
- Nomad licence: https://developer.hashicorp.com/nomad/docs/ce-license-support
- Talos Linux: https://www.talos.dev/, Omni source and licence:
  https://www.siderolabs.com/blog/omni-source-code-now-available/
- RKE2: https://docs.rke2.io/, k0s: https://k0sproject.io/
