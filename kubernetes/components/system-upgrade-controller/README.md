# system-upgrade-controller

## Purpose

k3s upgrades itself. `kubernetes/components/system-upgrade-controller/` deploys Rancher's
system-upgrade-controller (release manifests pinned in [`kustomization.yaml`](kustomization.yaml) -
upstream publishes no chart) and two
Plans in `plan.yaml`: `server` for the three servers and `agent` for the workers (nodes without
the `control-plane` label). For each node it runs a privileged Job that replaces the k3s binary
and restarts k3s. Ansible's `k3s_version` is therefore only the
version a node is *installed* with; the Ansible install never upgrades (`creates:`), and a new
node catches up in the next window.

## Design

The controller's memory is a patch in [`kustomization.yaml`](kustomization.yaml), the derivation
beside it: the manifest sets none, and `system-upgrade` has no LimitRange
([sizing rule](../kyverno/README.md#default-resources)).

### How it upgrades

- **Channel `stable`** (since 2026-11-11): patch releases, and the next minor once k3s promotes it -
  weeks after its release (1.37.0 came out 2026-09-14 and reached `stable` with 1.37.2 on
  2026-11-04), one minor at a time, as Kubernetes' skew policy wants. Until then the Plans followed
  `v1.37`: `stable` was still 1.36 when the cluster was installed at 1.37.0, and k3s-upgrade refuses
  to downgrade - the Job fails with `Current … is higher` and leaves the node cordoned. Since
  2026-11-11 a minor arrives by itself; the Hetzner CSI driver's support for it is checked when
  `stable` moves ("Moving to the next minor" under "Runbooks") - its CI lagged by one before.
- **Window 02:30-03:30 Europe/Zurich, daily** (`window` in [`plan.yaml`](plan.yaml)), after the
  scheduled etcd snapshot, so each upgrade starts with a fresh snapshot in Object Storage, and
  before the OS updates (the other windows: "The night's maintenance order" in
  [`AGENTS.md`](../../../AGENTS.md#the-nights-maintenance-order)). The channel is polled every 15
  minutes; Jobs start only inside the window but may run past it.
- **Workers after servers.** The `agent` Plan's `prepare` step (`prepare server`) waits until
  the `server` Plan has finished, so a worker is never newer than the servers. Its channel and
  window are the server Plan's, and the two channels must be changed together.
- **One node at a time, cordoned but not drained.** Restarting k3s leaves running pods alone
  (the containerd shims survive), so a drain would only move volumes around. The API is
  briefly unavailable on each node; etcd keeps quorum with two of three.
- **A failed Job leaves its node cordoned** ("Watching it" under "Runbooks").
- **On a worker, one failed pod per upgrade is normal.** The first pod replaces the binary and
  restarts k3s-agent, which runs the kubelet that runs the pod - its end is never reported, so
  it shows `Unknown`, exit code 255. The Job's retry finds `Binary already been replaced`, exits
  0 and uncordons the node: the Job ends with one success and one failure (first seen
  2026-10-07 on prod-04). Only a Job without a success, or a node left cordoned, needs a look.
- The script exits early when the binary is already the target version, so re-running a
  Plan is harmless.

## Decisions

- [0008](../../../docs/adr/0008-as-little-manual-care-as-possible.md) One part-time admin:
  self-healing by design over manual runbooks
- [0009](../../../docs/adr/0009-versions-update-themselves.md) Keeping versions current: each tool's
  own update mechanism instead of hand-bumped pins
- [0059](../../../docs/adr/0059-night-maintenance-order.md) Automation that restarts nodes: fixed
  night windows that never overlap

**k3s upgrades itself through system-upgrade-controller, from the `stable` channel** (controller
since 2026-09-25, `stable` since 2026-11-11). No upgrade by hand, also not for a minor; one minor
at a time; etcd keeps its quorum; the upgrade fits the night's maintenance order. `stable`
brings patches and the next minor by themselves, the minor only once k3s promotes it. The price:
a minor arrives at night by itself, so the CSI driver's support for it has to be checked when
`stable` moves, and a failed Job leaves its node cordoned until someone looks. Rejected:

- **A minor's channel (`v1.37`), moved by hand**: a minor never arrives unannounced, but every
  minor is a step by hand; it was only a stopgap until `stable` caught up.
- **`latest`** (researched 2026-11-30): k3s's docs describe its releases as not yet through
  community hardening and recommend `stable` for production.
- **Upgrades through Ansible, run by hand** (researched 2026-11-30): the admin decides each
  upgrade, but a manual run per release; the role installs only (`creates:`), by design.

## Runbooks

### Watching it

```shell
kubectl --context d3strukt0r-prod-admin -n system-upgrade get plan -o wide          # the version each Plan aims for
kubectl --context d3strukt0r-prod-admin -n system-upgrade get jobs                 # one per node and upgrade
kubectl --context d3strukt0r-prod-admin get nodes                                  # versions, SchedulingDisabled
```

A node left `SchedulingDisabled` after a failed Job: read the Job's log, fix the cause, then
`kubectl uncordon <node>`.

### Moving to the next minor

It happens by itself, in the night after `stable` moves to it. Which version `stable` is on,
and which the Plans see:

```shell
curl -s https://update.k3s.io/v1-release/channels | jq -r '.data[] | select(.id=="stable") | .latest'
kubectl --context d3strukt0r-prod-admin -n system-upgrade get plans -o custom-columns=NAME:.metadata.name,CHANNEL:.spec.channel,LATEST:.status.latestVersion
```

When a new minor comes out, check before it reaches `stable` that the Hetzner CSI driver
supports it ([`../hcloud-csi/README.md`](../hcloud-csi/README.md)) and read its release notes. To
hold it back until then, set both Plans' `channel` to the current minor
(`https://update.k3s.io/v1-release/channels/v1.<current>`), then back to `stable` once it is
checked - never to a channel that skips a minor.

A k3s upgrade that changes the bundled Traefik means checking the Yaegi pin of the upload-scan
plugin's tests and running them again ([`../traefik/README.md`](../traefik/README.md#the-image)).
