# kured

## Purpose

Reboots are kured's (its Helm chart from `https://kubereboot.github.io/charts` with a patch range in
`targetRevision` of [`kured.yaml`](../../clusters/prod/kured.yaml), so its patch releases arrive by
themselves; the reboot window and the rest in [`values.yaml`](values.yaml), in `kube-system`; until
2026-11-17 the pinned release manifest). A kernel update leaves `/var/run/reboot-required` behind -
written by unattended-upgrades' hook in `/etc/kernel/postinst.d/` - and kured, checking periodically
inside its nightly window (`period` and the window in [`values.yaml`](values.yaml)), takes a lock
on its own DaemonSet, cordons and **drains** the node, reboots it and uncordons it once it is
back; then the next node may take the lock. The pods a drain moved stay where they landed, so
the last node rebooted comes back nearly empty; the descheduler moves some back after the window
([`../descheduler/README.md`](../descheduler/README.md)); the window ends early enough that this
happens at night too (since 2026-11-23; before, the window reached into the morning and so did the
descheduler, whose moves took sites offline for minutes). How that window fits between the k3s
upgrades and the OS updates, and its times, are "The night's maintenance order" in
[`AGENTS.md`](../../../AGENTS.md#the-nights-maintenance-order).

## Design

### How it reboots

- **Drain, unlike the k3s upgrade.** A reboot does stop every container, so pods are
  evicted first. OpenBao moves to another node and its volume re-attaches there, so it is
  briefly unavailable; External Secrets only delays refreshes meanwhile.
- **A drain that cannot finish blocks the reboot** (no `--force-reboot`), and nothing ever
  times it out (`--drain-timeout` 0): a PodDisruptionBudget allowing no disruption keeps the
  node cordoned and waiting.
  `kubectl --context d3strukt0r-prod-admin -n kube-system logs -l app.kubernetes.io/name=kured`
  shows it. A drain that has started keeps going after the window; deleting the kured pod on
  that node stops it (the new one waits for the next window), then `kubectl uncordon`.
- **Never the MariaDB primary's node** (`--blocking-pod-selector=k8s.mariadb.com/role=primary`,
  since 2026-11-03): an evicted primary comes back unable to rejoin and is rebuilt from a backup
  (`../mariadb/README.md`, "A planned reboot never evicts the primary"). kured checks the
  selector before it takes the lock or cordons, and only against pods on its own node, so a
  blocked node stays schedulable and the next node may reboot meanwhile; its log says "Reboot
  required, but blocked at this time". `--annotate-nodes` marks a node that needs a reboot with
  `weave.works/kured-reboot-in-progress`, even while it is blocked, and removes it only after a
  reboot it did itself - a node rebooted otherwise (a resize, by hand) keeps a stale mark. (The
  second mark, `weave.works/kured-most-recent-reboot-needed`, is never removed at all.) mariadb's
  CronJob `mariadb-primary-off-rebooting-node` switches the primary away when the primary's node
  has the mark **and** kured's metric `kured_reboot_required` is 1 there (read from Prometheus;
  without an answer, on the mark alone) - never onto a node that is cordoned or due for a reboot
  itself (`../mariadb/README.md`) - and kured reboots the node on its next round.
- **Memory set in the values** (`resources` in [`values.yaml`](values.yaml), the derivation
  beside it): the chart sets none, and kube-system has no LimitRange
  ([sizing rule](../kyverno/README.md#default-resources)).
- **Only kernels set the sentinel.** A host service using an updated library keeps the old
  copy until it restarts - there is no `needrestart` on these nodes - but containers bring
  their own libraries anyway, so this only concerns the few host daemons.

## Runtime

- **`NodeRebootPending`** (warning, `kube-prometheus-stack/rules.yaml`) fires when a node has needed
  a reboot through a missed window and the next - a blocked node is never cordoned, so
  `NodeCordonedTooLong` does not see it. The metric `kured_reboot_required` comes from the
  PodMonitor `pod-monitor.yaml`. Check kured's log on the node and the last job of
  `mariadb-primary-off-rebooting-node` in `mariadb`: its last line says why it did not switch
  (MariaDB or the other pod not Ready, that pod terminating, its node cordoned or due for a reboot
  itself).

## Decisions

- [0008](../../../docs/adr/0008-as-little-manual-care-as-possible.md) One part-time admin:
  self-healing by design over manual runbooks
- [0059](../../../docs/adr/0059-night-maintenance-order.md) Automation that restarts nodes: fixed
  night windows that never overlap

## Runbooks

### Watching and testing it

kured reboots a node when a kernel update asks for it (`/var/run/reboot-required`), one
node at a time and only inside its window: cordon, drain, reboot, uncordon.

```shell
kubectl --context d3strukt0r-prod-admin -n kube-system logs -l app.kubernetes.io/name=kured --prefix   # every node
```

To test it, or to have a node rebooted in the next window without a kernel update, create
the file yourself:

```shell
ssh prod-03 sudo touch /var/run/reboot-required
```

`/var/run` is a tmpfs, so the file disappears with the reboot.
