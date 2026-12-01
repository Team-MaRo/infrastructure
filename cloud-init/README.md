# cloud-init

## Purpose

Node bootstrap, fetched over HTTPS at first boot rather than embedded in the server. The
`user_data` on every node in `../tofu/hcloud` is just this two-line `#include`:

```yaml
#include
https://raw.githubusercontent.com/Team-MaRo/infrastructure/refs/heads/master/cloud-init/node.yaml
```

## Design

Two consequences of that indirection:

- Editing `node.yaml` and pushing changes what **newly created or rebuilt** nodes get,
  immediately, with no OpenTofu run involved.
- It does nothing to running nodes. Anything that has to change on a live node is
  Ansible's job - see [`../ansible/`](../ansible/README.md).

Because the URL points at `master`, a rebuilt node picks up whatever is on that branch at
the time, not whatever existed when the node was first created.

### What `node.yaml` does

- Creates the `d3strukt0r` user with NOPASSWD sudo and one SSH key, disables the root
  account, and turns off password authentication.
- Drops `/etc/ssh/sshd_config.d/00-hardening.conf`, named to sort *before* cloud-init's
  own `50-cloud-init.conf`, because sshd takes the first value it sees for a given
  option. It sets `PermitRootLogin no`, `MaxAuthTries 3`, no X11 or agent forwarding, and
  `AllowUsers d3strukt0r` - which is why Ansible connects as that user and no other.
- Installs and enables fail2ban, with `backend = systemd` because Debian cloud images
  ship without rsyslog and therefore have no `/var/log/auth.log`.
- Writes `/etc/sysctl.d/99-kubernetes.conf` enabling IPv4 and IPv6 forwarding, required
  for pod networking. Ansible's swap role uses a separate `99-swap.conf`; no keys overlap.
  Nodes created before the rename have the same content as `99-k3s.conf`.
- Reboots once when it is done.

### Why `k3s.yaml` still exists

It is a two-line forwarder to `node.yaml`, from when the file carried the distribution's
name. The servers created before the rename, `prod-01..03`, reference the old URL in their
user-data, and Hetzner never allows user-data to be changed after creation. Without the
forwarder, rebuilding one of those servers would fetch a 404, cloud-init would stop, and
the SSH user would never be created. New servers point at `node.yaml` directly.

It holds no comments on purpose: in an `#include` file every line is read as a URL, and
cloud-init stops at the first one it cannot fetch. Per the cloud-init docs, included
content "can be any kind of user-data format", which is what lets it chain to `node.yaml`.
**Tested 2026-10-07** on a throwaway cx23 created with exactly the old nodes' user-data:
cloud-init fetched `k3s.yaml`, then `node.yaml`, and finished without errors - user, sshd
hardening, fail2ban, forwarding and the one reboot all in place, about 1.5 minutes after
creation.

Delete it once none of those three servers exists any more.

## Decisions

- [0005](../docs/adr/0005-layers-tofu-cloud-init-ansible-argo-cd.md) Which tool owns which part
  of the system: OpenTofu, cloud-init, Ansible and Argo CD as one-way layers
- [0038](../docs/adr/0038-cloud-init-from-git.md) Changing a node's bootstrap when Hetzner's
  `user_data` is immutable: an `#include` of a file in git

## Runbooks

### Waiting for a new node

Never wait for a new node by trying to log in again and again: fail2ban is running before the
`d3strukt0r` user exists, and a few failed logins ban the address (`maxretry` and `bantime` in
[`node.yaml`](node.yaml)) - the first test above locked itself out that way. Watch only whether port 22
answers (`nc -z <ip> 22`): it opens, closes for the final reboot, and opens again; log in
after that.
