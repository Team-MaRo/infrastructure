---
status: accepted
date: 2026-09-25
decision-makers: [D3strukt0r]
---

# Automation that restarts nodes: fixed night windows that never overlap

## Context and Problem Statement

Several things restart or change a node by themselves: k3s upgrades
(system-upgrade-controller), OS updates (unattended-upgrades), reboots after a kernel update
(kured), and since November the descheduler and the WordPress sites' nightly restarts. Each
comes with its own default schedule - Debian installs updates at 06:00 on the node's UTC clock
plus up to an hour, k3s's upgrade Plans run whenever the channel moves. Two servers down at the
same time lose etcd's quorum ([0003](0003-three-etcd-servers-plus-agents.md)), and a single
replica app is down while its pod moves.

When may automation touch a node, and in which order?

The order was written down on 2026-09-25, when the k3s upgrades and the OS updates were moved
earlier in the night; kured's window, the descheduler and the WordPress restarts were fitted in
later.

## Decision Drivers

- An upgrade and a reboot must never take out two etcd members at once.
- As little manual care as necessary ([0008](0008-as-little-manual-care-as-possible.md)): all of
  it runs by itself, so it must not collide by itself either.
- Outages that remain (a single-replica site moving) belong in the night, not the morning.
- The nodes' clocks stay on UTC; the windows are meant in Zurich time.

## Considered Options

- Fixed windows at night, one after the other, done by 06:00 Zurich time
- Each tool on its own default schedule
- Debian's `Automatic-Reboot` instead of kured
- Not rebalancing after the reboots (no descheduler), or rebalancing in the morning

## Decision Outcome

Chosen option: "fixed windows at night, one after the other, done by 06:00", because windows
that never overlap mean an upgrade and a reboot can never take out two etcd members at once, and
everything that can interrupt an app happens while nobody uses it.

The order (the table with the times is ["The night's maintenance order" in
AGENTS.md](../../AGENTS.md#the-nights-maintenance-order); each window's settings are in its owner's
README):

1. etcd snapshot (k3s's own schedule,
   [`kubernetes/clusters/prod/etcd-snapshots/README.md`](../../kubernetes/clusters/prod/etcd-snapshots/README.md)),
   so every upgrade starts after a fresh snapshot.
2. k3s upgrades, one node at a time, cordoned but not drained
   ([`kubernetes/components/system-upgrade-controller/README.md`](../../kubernetes/components/system-upgrade-controller/README.md)).
3. Package lists fetched on every node within the same minutes, then OS updates installed
   ([`ansible/roles/os_updates/README.md`](../../ansible/roles/os_updates/README.md)) - so every
   node installs from lists of the same age and reboots in the same night.
4. Reboots by kured, one node at a time, only where a kernel update asks for one, **never the
   node of the MariaDB primary** (why: [0048](0048-mariadb-semi-sync.md))
   ([`kubernetes/components/kured/README.md`](../../kubernetes/components/kured/README.md)).
5. The descheduler moves pods back onto a node the reboots left empty
   ([`kubernetes/components/descheduler/README.md`](../../kubernetes/components/descheduler/README.md)).
6. WordPress sites restart where a plugin or theme has a newer release in its range
   ([`kubernetes/charts/wordpress/README.md`,
   "Nightly updates"](../../kubernetes/charts/wordpress/README.md#nightly-updates)).

A new scheduled job that touches nodes must fit between them.

### Consequences

- Good, because at most one node is restarting at any time, and a k3s upgrade always has a
  snapshot from the same night to fall back on.
- Good, because the nodes stay on the same package state; kernel 6.12.113 had reached prod-03 a
  night before the others while Debian fetched lists at random times (2026-10-17).
- Good, because the visible effects (a single-replica site down for a few minutes while its
  pod moves) happen at night.
- Bad, because the windows are short: a kured drain that starts late keeps going past its window,
  and a blocked drain waits until the next night.
- Bad, because the times are spread over several files (a Plan, a systemd drop-in, chart values,
  CronJobs) and only the table in AGENTS.md shows them together.

### Confirmation

`NodeRebootPending` warns when a node has needed a reboot for too long, `NodeUpdatesPending` when
an update has waited too long, `NodePackageListsStale` when the lists were not fetched; a failed
upgrade Job leaves its node cordoned (`NodeCordonedTooLong`), and a failed descheduler run raises
`CronJobNotSucceeding`. Their thresholds are in
[`rules.yaml`](../../kubernetes/components/kube-prometheus-stack/rules.yaml).

## Pros and Cons of the Options

### Each tool on its own default schedule

- Good, because nothing to configure.
- Bad, because Debian's updates at 06:00 plus up to an hour and an upgrade or reboot at any time
  can overlap and take out two etcd members.

### Debian's `Automatic-Reboot` instead of kured

- Good, because no extra component.
- Bad, because it would reboot every node at the same time, without draining.

### Rebalancing in the morning, or not at all

- Good, because no pod moves without a reboot having moved it first.
- Bad, because the last node rebooted stays nearly empty. Run at 06:30 until 2026-11-23, the
  descheduler's evictions took arepazo offline for 2 min 23 s and robines-portfolio for about a
  minute in the morning, and Jetpack's uptime check mailed "offline"; so kured's window moved
  earlier and the descheduler just after it (their times in
  [`kured/values.yaml`](../../kubernetes/components/kured/values.yaml) and
  [`descheduler/values.yaml`](../../kubernetes/components/descheduler/values.yaml)).

### Considered by the research for this record (researched 2026-11-30 for this record)

- **An immutable OS whose upgrade drains, replaces OS and Kubernetes, and reboots in one step**
  (Talos Linux's `talosctl upgrade`): one window instead of several, but it means another
  operating system and tooling ([0005](0005-layers-tofu-cloud-init-ansible-argo-cd.md)).
- **kured alone with `--reboot-days`/`--start-time`** covers only reboots; the k3s and OS
  windows still need their own schedules - which is what is done here.

## More Information

- [AGENTS.md, "The night's maintenance order"](../../AGENTS.md#the-nights-maintenance-order) - the
  table with every time
- kured (Apache-2.0): https://kured.dev/docs/,
  https://github.com/kubereboot/kured
- descheduler (Apache-2.0): https://github.com/kubernetes-sigs/descheduler
- system-upgrade-controller (Apache-2.0):
  https://github.com/rancher/system-upgrade-controller, k3s automated upgrades:
  https://docs.k3s.io/upgrades/automated
- unattended-upgrades: https://wiki.debian.org/UnattendedUpgrades
- Talos Linux: https://www.talos.dev/
