---
status: accepted
date: 2026-09-25
decision-makers: [D3strukt0r]
---

# Secrets in a public GitOps repository: OpenBao with External Secrets instead of encrypted values in git

## Context and Problem Statement

Every app needs passwords, keys and tokens. The repository is public and is what Argo CD deploys
([0004](0004-gitops-with-argo-cd.md)), so the values cannot be in it in plain text, and they must
not end up in OpenTofu's state either. Yet a workload needs them as ordinary Kubernetes Secrets.

Where do secret values live, and how do they reach the cluster?

## Decision Drivers

- No secret value in git in plain text, nor in OpenTofu state.
- Changing a value should be an edit in a UI or one command, not a commit per value.
- Nothing that breaks silently or is easy to get wrong by hand.
- Self-hosted, open source preferred, source access the minimum
  ([0007](0007-self-sufficient-open-source.md)).

## Considered Options

- OpenBao in the cluster, External Secrets Operator (ESO) syncing into Secrets
- Sealed Secrets (encrypted values in git)
- HashiCorp Vault with ESO
- 1Password with its Kubernetes operator
- SOPS-encrypted files in git (researched 2026-11-30 for this record)

## Decision Outcome

Chosen option: "OpenBao + External Secrets", because a value is changed in OpenBao's UI or CLI
and reaches the workload by itself, while git only says where to look.

- Values go into OpenBao by hand (`bao kv put`), never through OpenTofu.
- An ExternalSecret next to the workload names each key it pulls (`data`, never `dataFrom`) and
  refreshes on the interval the shared Component sets
  ([`kubernetes/shared/external-secret-defaults/README.md`](../../kubernetes/shared/external-secret-defaults/README.md)).
- Only the bootstrap Secrets OpenBao itself needs come from 1Password, through Ansible.

### Consequences

- Good, because git holds no values at all - encrypted values in git would have been acceptable,
  but here git knows only the path.
- Good, because a value change needs no commit and no sealing step.
- Bad, because OpenBao becomes a component the cluster cannot start apps without - its seal key,
  snapshots and restore need their own care
  ([`kubernetes/components/openbao/README.md`](../../kubernetes/components/openbao/README.md)).
- Bad, because the one `ClusterSecretStore` may read all of `secret/`: every namespace that
  references it reaches every value. Accepted while one admin runs the cluster; to be narrowed
  per namespace once others deploy.

## Pros and Cons of the Options

### OpenBao + External Secrets

- Good, because a UI and a CLI to change values, with admin login through Single Sign-On.
- Good, because MPL-2.0 under the Linux Foundation, actively released, and
  it keeps Vault's API, so Vault's tooling (the OpenTofu provider) works.
- Bad, because it is one more stateful service.

### Sealed Secrets

Known to the admin from work.

- Good, because the encrypted value is in git, next to the workload.
- Bad, because it needs a sealing controller, and every value change is a git push instead of a
  UI edit.
- Bad, because the seal command is a hassle, and a value is sealed per namespace without that
  being visible from the value - copied to another namespace, it breaks silently. Error-prone.

### HashiCorp Vault

- Good, because the original, with the most documentation.
- Bad, because of its licence: the Business Source Licence since August 2023, worse than
  OpenBao's MPL-2.0.

### 1Password operator

- Good, because the values are already kept in 1Password.
- Bad, because it is an external service the admin has only because of work; it is to be
  replaced by a self-hosted Vaultwarden eventually ([0025](0025-vaultwarden.md)).

### SOPS (researched 2026-11-30 for this record)

- Good, because no server: values are encrypted in git with age or a KMS key, and Argo CD can
  decrypt them through a plugin.
- Bad, because every value change is still a commit, and the decryption key must reach Argo CD.

## More Information

- [`kubernetes/components/external-secrets/README.md`](../../kubernetes/components/external-secrets/README.md) -
  the store, writing an ExternalSecret.
- [`tofu/openbao/README.md`](../../tofu/openbao/README.md) - the engine, Kubernetes auth, the
  policies, putting values in.
- [`kubernetes/components/openbao/README.md`](../../kubernetes/components/openbao/README.md) -
  how OpenBao runs; one replica: [0051](0051-openbao-single-replica.md).
- [OpenBao](https://openbao.org/), [repository](https://github.com/openbao/openbao)
- [External Secrets Operator](https://external-secrets.io/latest/),
  [OpenBao provider](https://external-secrets.io/latest/provider/openbao/)
- [Sealed Secrets](https://github.com/bitnami-labs/sealed-secrets)
- [HashiCorp licensing FAQ](https://www.hashicorp.com/en/license-faq)
- [1Password Connect Kubernetes operator](https://github.com/1Password/onepassword-operator)
- [SOPS](https://getsops.io/)
