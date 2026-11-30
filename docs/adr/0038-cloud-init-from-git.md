---
status: accepted
date: 2026-09-20
decision-makers: [D3strukt0r]
---

# Changing a node's bootstrap when Hetzner's `user_data` is immutable: an `#include` of a file in git

## Context and Problem Statement

A new Hetzner server needs a few things before Ansible can reach it: the admin user with its SSH
key, root and password logins off, sshd hardening, fail2ban and IP forwarding
([0005](0005-layers-tofu-cloud-init-ansible-argo-cd.md)). Hetzner passes `user_data` to
cloud-init at the first boot, but never allows it to be changed after a server is created, and
its API does not return it, so OpenTofu cannot see it either.

Where does the bootstrap live, so it can be improved without recreating servers?

The bootstrap file (then `cloud-init/k3s.yaml`) was the repository's first commit on 2026-09-20;
the first three servers fetch it through an `#include` in their `user_data`.

## Decision Drivers

- `user_data` is fixed at creation and invisible to OpenTofu.
- A rebuilt node should get the current bootstrap, not the one from its creation day.
- The hardening a fresh node needs before Ansible runs lives in one reviewable file.

## Considered Options

- A two-line `#include` of `cloud-init/node.yaml` on `master`, fetched over HTTPS
- The full cloud-config embedded in `user_data` (researched 2026-11-30 for this record)
- A minimal `user_data` and everything else from Ansible (researched 2026-11-30 for this record)

The admin weighed no alternatives; the options besides the chosen one were researched for this
record.

## Decision Outcome

Chosen option: "a two-line `#include`", because the server's `user_data` then never changes while
the file it points at can ([`cloud-init/README.md`](../../cloud-init/README.md)):

- Editing `node.yaml` and pushing changes what newly created or rebuilt nodes get, at once, with
  no OpenTofu run.
- It does nothing to running nodes: anything that changes on a live node is Ansible's job.
- The hardening is in it, so a node is locked down from its first boot: sshd allows only the admin
  user, fail2ban runs before that user exists.

### Consequences

- Good, because the bootstrap is reviewed in git like everything else.
- Good, because OpenTofu ignores `user_data` (`ignore_changes`), so editing the bootstrap never
  plans a server replacement.
- Bad, because a node built while `master` is broken gets the broken bootstrap.
- Bad, because the URL in `user_data` is fixed for the server's life: when the file was renamed
  from `k3s.yaml` to `node.yaml`, the old file had to stay as a forwarder for the servers created
  before; it holds no comments, since every line of an `#include` is read as a URL, and goes once
  those servers are gone.
- Bad, because the first boot depends on GitHub being reachable; cloud-init stops at the first URL
  it cannot fetch.

## Pros and Cons of the Options

### The full cloud-config embedded in `user_data` (researched 2026-11-30 for this record)

- Good, because no network dependency at first boot.
- Bad, because fixed per server for its life: an improvement reaches only servers created after
  it, and a rebuild repeats the old version.

### Minimal `user_data`, everything from Ansible (researched 2026-11-30 for this record)

- Good, because one tool configures the node.
- Bad, because the node is reachable over SSH with defaults until Ansible first runs.

## More Information

- cloud-init include file format: https://docs.cloud-init.io/en/latest/explanation/format/include.html
- Hetzner Cloud API, server creation (`user_data` only at creation): https://docs.hetzner.cloud/#servers-create-a-server
- [`tofu/hcloud/README.md`, "Attributes OpenTofu cannot
  see"](../../tofu/hcloud/README.md#attributes-opentofu-cannot-see)
