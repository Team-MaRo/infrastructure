---
paths:
  - "ansible/**"
---

# Ansible

Editing here: read [`ansible/README.md`](../../ansible/README.md) and the role's own `README.md`
first, and update the role's README in the same change.

These rules apply:

- Running from `ansible/`, the selection model, never `hosts: all`, no feature flags, `prod-01`
  written out, install guards, secrets through `op`, who runs playbooks -> "Rules" in
  [`ansible/README.md`](../../ansible/README.md#rules)
- Pod Security and its exemption list -> "Pod Security admission" in
  [`ansible/roles/k3s/README.md`](../../ansible/roles/k3s/README.md#pod-security-admission)
- 1Password references -> "Conventions" in [`AGENTS.md`](../../AGENTS.md#conventions)
