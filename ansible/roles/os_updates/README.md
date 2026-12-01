# os_updates

## Purpose

**OS updates** come from the Hetzner Debian image itself: `unattended-upgrades` is enabled
and installs security and stable updates every day, from Debian and Debian-Security. This
role only moves *when*: it moves `apt-daily-upgrade.timer` (Debian's default is 06:00 on the
node's clock plus up to an hour) with a drop-in,
`/etc/systemd/system/apt-daily-upgrade.timer.d/50-ansible.conf`, into the night in Zurich time
(the time and its random delay in [`defaults/main.yml`](defaults/main.yml)), after the k3s
upgrade window and before kured's reboot window - the times are "The night's maintenance order"
in [`AGENTS.md`](../../../AGENTS.md#the-nights-maintenance-order).
systemd evaluates the time zone in `OnCalendar` itself.

## Runtime

- **The package lists are fetched once a night**, shortly before the install run:
  `apt-daily.timer`, with a drop-in of the same shape (its time also in
  [`defaults/main.yml`](defaults/main.yml)). unattended-upgrades installs only what
  the last fetch found, and Debian fetches twice a day at random times. So each node installed
  from lists of a different age (the kernel that reached one node a night early is in
  [0059](../../../docs/adr/0059-night-maintenance-order.md#consequences)). Fetched within the
  same few minutes, the lists bring every node to the same state each night, and kured reboots all
  that need it in the same window. The fetch also downloads the packages, so the install run
  only installs; the fetch changes nothing on the node, so it may overlap the k3s upgrades.
- Debian's `Automatic-Reboot` stays off; reboots are kured's
  ([ADR 0059](../../../docs/adr/0059-night-maintenance-order.md)).
- Watched by alerts on apt's own numbers:
  `NodeUpdatesPending` when an update unattended-upgrades should take has waited too long,
  `NodePackageListsStale` when the fetch has not run for too long (thresholds in
  [`rules.yaml`](../../../kubernetes/components/kube-prometheus-stack/rules.yaml)).

## Decisions

- [0059](../../../docs/adr/0059-night-maintenance-order.md) Automation that restarts nodes: fixed
  night windows that never overlap

## Runbooks

### Running it

Tagged `os_updates`:

```shell
cd ansible
ansible-playbook prod.yml --tags os_updates
ansible prod -m command -a 'systemctl list-timers apt-daily.timer apt-daily-upgrade.timer --no-pager'   # next runs, in UTC
```
