---
status: accepted
date: 2026-09-24
decision-makers: [D3strukt0r]
---

# Running OpenBao on a small cluster: one replica, a static seal key, snapshots

## Context and Problem Statement

Every secret value lives in OpenBao ([0013](0013-secrets-in-openbao.md)). OpenBao keeps its data
encrypted and must be unsealed before it answers; a high-availability setup runs three or more
members. The cluster is run by one admin who should not have to unseal anything by hand
([0008](0008-as-little-manual-care-as-possible.md)).

How many replicas does OpenBao run, how does it unseal, how is it backed up, and who can reach
it?

## Decision Drivers

- No manual step after a restart or a node loss.
- Running workloads must not depend on OpenBao being up.
- A backup that restores without the cluster.
- Convenience for the admin, against exposure of the login endpoints.

## Considered Options

- One replica on Raft storage, a static seal key from the password manager, snapshots to Object
  Storage
- Three replicas on Raft (high availability)
- Shamir unseal keys entered by hand
- Auto-unseal through a cloud KMS or another OpenBao's transit engine (researched 2026-11-30 for
  this record)

## Decision Outcome

Chosen option: "one replica, Raft, static seal, snapshots", a deliberate simplicity choice like
Argo CD's non-HA setup
([`kubernetes/components/argocd/README.md`,
"Decisions"](../../kubernetes/components/argocd/README.md#decisions)): External Secrets copies
values into Kubernetes Secrets, so OpenBao being down while its pod moves delays changes but breaks
no running workload.

- **Raft storage** even with one member, since Raft snapshots are the backup format. On a Hetzner
  Volume ([0017](0017-hetzner-volumes-retain.md)).
- **Static seal**: a key in a Kubernetes Secret, written once by Ansible from the password
  manager. OpenBao unseals itself on every start, and the cluster never talks to the password
  manager. The seal key is the one thing that must never be lost.
- **Snapshots on a schedule** to an object-locked bucket that the snapshot key cannot purge
  ([0047](0047-object-storage-buckets.md)); interval and retention in
  [`kubernetes/components/openbao/README.md`,
  "Backups"](../../kubernetes/components/openbao/README.md#backups).
- **The UI and API are public** at their own address (user decision): every call still needs a
  token, but the login endpoints face the internet - the accepted trade-off for convenience.
  Admins log in through Single Sign-On ([0014](0014-zitadel-single-sign-on.md)); the root token
  is the break-glass login, kept only in the password manager.

### Consequences

- Good, because a restart or a moved pod needs no one; OpenBao is back in seconds.
- Good, because the restore needs only a snapshot and the seal key - tested offline on
  2026-09-30.
- Bad, because while the pod moves, value changes and new ExternalSecrets wait.
- Bad, because anyone holding the seal Secret and the volume (or a snapshot) can read every
  value; both are protected by the cluster's admin access and the bucket policy.
- Bad, because the login endpoints are reachable from the internet.

### Confirmation

`OpenBaoSnapshotMissing` fires when successful snapshots stop; a failed snapshot run raises
`CronJobNotSucceeding` earlier ([`kubernetes/components/openbao/README.md`,
"Backups"](../../kubernetes/components/openbao/README.md#backups)).

## Pros and Cons of the Options

### Three replicas on Raft

- Good, because OpenBao stays available through the loss of one member.
- Bad, because three volumes and a join and upgrade procedure, for a service whose short absence
  breaks nothing that runs.

### Shamir keys entered by hand

- Good, because no key ever sits in the cluster.
- Bad, because every restart waits for the admin to unseal.

### KMS or transit auto-unseal (researched 2026-11-30 for this record)

- Good, because the unseal key never sits in the cluster.
- Bad, because a cloud KMS is a provider dependency Hetzner does not offer, and a transit
  engine needs a second OpenBao to run and unseal first.

## More Information

- [`kubernetes/components/openbao/README.md`](../../kubernetes/components/openbao/README.md) - how
  it runs, the static seal, initialisation, backups, restore.
- [`tofu/openbao/README.md`](../../tofu/openbao/README.md) - its configuration.
- [OpenBao static seal](https://openbao.org/docs/configuration/seal/static/),
  [Raft storage](https://openbao.org/docs/configuration/storage/raft/),
  [seal concepts](https://openbao.org/docs/concepts/seal/)
- [OpenBao Helm chart](https://github.com/openbao/openbao-helm),
  [openbao#795 (scheduled snapshots)](https://github.com/openbao/openbao/issues/795)
- [Vault integrated storage reference architecture](https://developer.hashicorp.com/vault/tutorials/day-one-raft/raft-reference-architecture)
  (OpenBao's upstream; 3 or 5 members for HA)
