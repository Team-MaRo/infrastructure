---
status: accepted
date: 2026-09-20
decision-makers: [D3strukt0r]
---

# Which tool owns which part of the system: OpenTofu, cloud-init, Ansible and Argo CD as one-way layers

## Context and Problem Statement

The cluster consists of cloud resources (servers, network, firewall, buckets, DNS), the
operating system on each node, k3s itself, and what runs on Kubernetes. Each needs a declarative
home in git. Which tool owns which part, and how do the parts depend on each other?

The layers came together between 2026-09-20 and 2026-09-23: the OpenTofu modules adopting the
Hetzner and Cloudflare resources (09-21), the Ansible layer and k3s (09-22), Argo CD (09-23).

## Decision Drivers

- Use each tool for its strength.
- Every part declarative and in git.
- A failure in one layer must not break the others.

## Considered Options

- OpenTofu for cloud resources, cloud-init for the first boot, Ansible for the running nodes,
  Argo CD for Kubernetes
- Terraform instead of OpenTofu
- Other tool combinations - not evaluated by the admin. Researched 2026-11-30 for this record:
  Pulumi; Crossplane or Cluster API (cloud resources from inside Kubernetes); an immutable OS
  such as Talos instead of cloud-init and Ansible.

## Decision Outcome

Chosen option: "OpenTofu, cloud-init, Ansible, Argo CD", because each is used for its strength:
OpenTofu for the infrastructure, Ansible for the VMs, Argo CD for Kubernetes.

- **OpenTofu** creates the cloud resources, one root module per provider with its own state key
  ([`tofu/README.md`](../../tofu/README.md); the split is
  [0065](0065-independent-tofu-modules.md)).
- **cloud-init** prepares a node once as it boots, from `cloud-init/node.yaml` on `master`
  ([`cloud-init/README.md`](../../cloud-init/README.md); [0038](0038-cloud-init-from-git.md)).
- **Ansible** configures the running nodes from then on and installs k3s
  ([`ansible/README.md`](../../ansible/README.md)).
- **Argo CD** deploys everything on the cluster from `kubernetes/`
  ([0004](0004-gitops-with-argo-cd.md)).

The layers run in that order and **do not reach back**: OpenTofu does not configure the OS,
Ansible does not apply Kubernetes manifests while Argo CD runs (it bootstraps Argo CD once and
applies the bootstrap Secrets from 1Password whenever they change), and Argo CD does not create
cloud resources.

OpenTofu rather than Terraform because of its licence: OpenTofu is open source, Terraform no
longer is (the admin, 2026-11-30; [0007](0007-self-sufficient-open-source.md)).

### Consequences

- Good, because a change has one obvious home, and each directory documents itself.
- Good, because each tofu module and each layer needs only its own credentials and can break
  only its own plan.
- Bad, because four tools to know, each with its own way to run and to dry-run.
- Bad, because some facts cross layers (a node's role is a Hetzner label in OpenTofu, an Ansible
  group, and a k3s server or agent) and must be kept in step.

## Pros and Cons of the Options

### Terraform instead of OpenTofu

- Good, because the original, with the same providers.
- Bad, because of its licence (the admin's reason): under the Business Source License since 2023
  and owned by IBM since 2025 - source-available, which
  [0007](0007-self-sufficient-open-source.md) would accept, but open source is preferred and the
  open fork exists: OpenTofu, under the Linux Foundation, a CNCF sandbox project since 2025.

### Pulumi (researched 2026-11-30 for this record)

- Good, because infrastructure in a general-purpose language.
- Bad, because code instead of declarations; its state service defaults to Pulumi's own cloud.

### Crossplane or Cluster API (researched 2026-11-30 for this record)

- Good, because cloud resources reconciled from Kubernetes, in the same GitOps flow.
- Bad, because the cluster would manage the servers it runs on: a broken cluster cannot repair
  itself, and a bootstrap cluster is needed first.

### An immutable OS such as Talos (researched 2026-11-30 for this record)

- Good, because no OS configuration layer: the node's configuration is one API-applied document.
- Bad, because no SSH or package manager; the Debian-based tooling and runbooks would change
  entirely.

## More Information

- [AGENTS.md, "What this is"](../../AGENTS.md#what-this-is) - the layers and their READMEs
- OpenTofu: https://opentofu.org/, CNCF: https://www.cncf.io/projects/opentofu/
- Terraform's licence change: https://www.hashicorp.com/blog/hashicorp-adopts-business-source-license
- cloud-init: https://cloudinit.readthedocs.io/
- Ansible: https://docs.ansible.com/
- Pulumi: https://www.pulumi.com/docs/
- Crossplane: https://www.crossplane.io/, Cluster API: https://cluster-api.sigs.k8s.io/
- Talos Linux: https://www.talos.dev/
