# k3s

## Purpose

Brings up a three-server cluster with embedded etcd, plus workers (k3s agents). Every server
runs the control plane and schedules workloads, so losing one is survivable; workers only run
workloads (see "Workers" below). Besides the install, the role owns the
k3s configuration that may change later (`k3s_config`), kernel parameters, node labels, the
Pod Security admission file and the API server's authentication configuration.

## Context

How the playbooks and the inventory fit together is in [`../../README.md`](../../README.md).
How the running cluster upgrades itself is in
[`kubernetes/components/system-upgrade-controller/README.md`](../../../kubernetes/components/system-upgrade-controller/README.md).

## Design

### Why it is three plays

`prod.yml` runs `roles/k3s` in three plays rather than one. That is forced, not stylistic:
`--cluster-init` has to finish on one node before the others can join, joining wants
`serial: 1` so etcd keeps a quorum while members are added, workers join only once the servers
are there, and `hosts:` and `serial:` are play-level settings a role cannot change.

- **`prod-01` is written out literally** in the host patterns. A play's pattern is resolved
  before any host is selected, so inventory variables are not available to it - templating
  `hosts:` from `group_vars` fails with `'k3s_init_node' is undefined`.
  `k3s_init_node` in `group_vars/prod.yml` names the same node and has to be kept in step;
  the role deliberately has no default for it, since it names a host, which is inventory
  data.
- **The second play is `prod:!prod-01:!prod_agents`**, not `all:!prod-01`, which would sweep
  in `home`; the third is `prod_agents`.
- **The playbook touches nothing but the nodes.** Fetching a kubeconfig is
  `ansible/kubeconfig.yml`, deliberately separate - see "`kubeconfig.yml`" in
  [`../../README.md`](../../README.md#kubeconfigyml).
- **Install tasks are guarded by `creates: /usr/local/bin/k3s`**, so a re-run changes
  nothing. The trade is that editing `k3s_server_args` afterwards has no effect on a
  running node - those flags have to be right the first time (see "Two flags the install
  has to set up front" below).
- **A dry run cannot cover all of it.** The join needs a token only a real first play
  produces, so it is skipped under `--check`. What a dry run does verify is connectivity,
  private-interface detection and flag assembly on all three nodes.

### `k3s_config`: settings that may change later

**Everything that may change later goes in `k3s_config` instead.** The role writes it to
`/etc/rancher/k3s/config.yaml.d/50-ansible.yaml` (keys as in k3s's config file) before the
install, so a new node starts with them, and on a node already running k3s a change restarts
it and waits for `readyz` before moving on - one node at a time, thanks to `serial: 1`, so
etcd never loses its quorum. k3s reads drop-ins even without a `config.yaml` (checked in its
source). The first use is `disable: [local-storage]`, which removed the local-path
provisioner and its StorageClass: node disks are 40 GB and hold the OS, and data there dies
with the node.

Besides that it holds the etcd snapshot upload to S3, the WireGuard
backend for the pod network (`flannel-backend: wireguard-native`, which encrypts pod traffic
between nodes), and the paths to the Pod Security and the authentication configuration - each
described below.

### Memory: eviction and reservation for k3s

**The kubelet's own settings go in `k3s_kubelet_config`**, which the role writes as a
`KubeletConfiguration` drop-in to `/var/lib/rancher/k3s/agent/etc/kubelet.conf.d/50-ansible.conf`
(k3s 1.32 and later read that directory; a change restarts one node at a time, as above). Not
as `kubelet-arg` in `k3s_config`: the installer put `--kubelet-arg=fail-swap-on=false` on the
command line, and k3s lets a command-line flag replace the whole list from its config files. The
kubelet reads k3s's `00-k3s-defaults.conf` first and ours after it; **every field ours names
replaces k3s's as a whole**, maps included. What a group of nodes sets differently goes in
`k3s_kubelet_config_overrides`, merged into `k3s_kubelet_config` key by key - a group setting
`k3s_kubelet_config` itself would replace the whole map.

What it sets, and why (measured 2026-10-06):

- **`evictionHard`**: k3s sets only `imagefs.available` and `nodefs.available` (5% each), which
  drops the kubelet's memory threshold - no pod was ever evicted for memory, and prod-03 went
  down to 78 MiB available. `memory.available: 200Mi` has the kubelet evict pods (those
  furthest over their requests first) before the kernel's OOM killer chooses, which could hit
  k3s or etcd. The two disk values are k3s's, repeated because the map is replaced.
- **`kubeReserved: 2304Mi` and `systemReserved: 256Mi`** on the servers take memory k3s itself
  and the OS use out of the node's allocatable, so the scheduler stops placing pods into it:
  allocatable drops from 7.6 GiB to 4998 MiB on a cx33 (on `prod-01`, a cx43 since 2026-11-05:
  from 15.3 GiB to 12861 MiB). Measured 2026-11-13..19 under a 2304MiB GOMEMLIMIT: k3s (API
  server, etcd, controllers, kubelet) peaked at 2.5-2.6 GiB, containerd, the rest of the OS and
  the kernel about 0.4 GiB besides. 1.5 GiB is k3s's baseline with embedded etcd ([resource
  profiling](https://docs.k3s.io/reference/resource-profiling)); above that it grows mostly with
  the CRDs - 133 here, whose schemas the API server keeps parsed several times over - and the
  controllers watching them. 2304Mi (from 1536Mi on 2026-11-19) fits k3s under the 2048MiB limit
  plus the OS, rounded down so a drained `prod-01`'s pods still fit on the other nodes (about
  1 GiB to spare). The workers reserve 512Mi (below).
- **`GOMEMLIMIT=2048MiB` for k3s on the servers** (`k3s_gomemlimit`), not a kubelet setting: an
  `Environment=` line in the systemd drop-in `/etc/systemd/system/k3s.service.d/50-ansible.conf`.
  Go otherwise lets k3s's heap grow to twice what is live before collecting: measured 2026-11-13,
  2.1-2.4 GiB RSS (peaks 2.8-3.1 GiB in 7 days) for a live heap of 0.6-0.9 GiB, 1.35 GiB at most
  on the server holding the leaders of etcd, the controller manager and the scheduler - which
  server that is changes with restarts. The limit is soft: near it Go collects more often, above
  it Go caps the collector at about half the CPU and lets memory grow, so it never kills k3s. A
  live heap at the limit would cost that CPU. 2304MiB (2026-11-13) cut k3s's peaks to 2.5-2.6
  GiB from 2.8-3.1, and the limit was lowered to 2048MiB on 2026-11-19. That costs CPU on the
  largest server: at 2048MiB garbage collection took 23 % of k3s's CPU on `prod-01` on average,
  43 % at most (measured 2026-11-23; earlier figures of 4 % and 0.6 % came from the wrong
  metric). Agents run no API server or etcd and get none. `kubeReserved` is the
  scheduler's view of the same memory, sized from this measurement.
- **`imageMaximumGCAge: 72h`** deletes images no container has used for three days, however full
  the disk is. Without it only the kubelet's threshold cleans, above 85 % of the 37 GiB, and old
  versions from floating tags and chart releases pile up: 13.8-18.6 GiB of images per node on
  2026-11-08, prod-02 at 78 % used. The kubelet does not keep image ages across a restart: after
  every start it deletes nothing by age until the full period has passed, then every image not
  used since that start (`freeOldImages` in its source). k3s restarted after 11, 5, 1-2 and 3 days
  in the 17 days before - with a week, the cleanup would have run once. A deleted image comes back
  from zot when a pod needs it; k3s's pinned pause image is never deleted. The
  first age-based cleanup comes 72 h after a node's restart; `k3s crictl --timeout 60s rmi
  --prune` on a node frees the space at once (only images no container uses). With crictl's
  default 2 s timeout most removals report `DeadlineExceeded`, although containerd completes them
  (2026-11-08).

**What is capped and what is not.** The kubelet's default `enforceNodeAllocatable: [pods]`
turns the reservation into a hard limit **for the pods together**: their cgroup
(`kubepods.slice`) gets `memory.max` = capacity minus both reservations, 5198 MiB on a cx33
server (13061 MiB on `prod-01`, 6990 MiB on the worker). k3s and the OS get **no** limit -
enforcing `kubeReserved`/`systemReserved` would put one on k3s and etcd, so the role does not.
Three things can then happen as memory fills up, per node (the figures for a cx33 server):

| What | When | Effect |
|---|---|---|
| Eviction, pods' share | pods together above ~4.9 GiB (allocatable minus 200 MiB) | the kubelet evicts pods |
| Eviction, whole node | less than 200 MiB free of the 7.6 GiB - k3s grew past its reservation | the kubelet evicts pods |
| Cgroup limit | pods together at 5198 MiB, faster than the kubelet reacted | the kernel kills a process inside a pod - never k3s |

Pods using more than their requests go first, the PriorityClass `stateful-core` last among those
([`kubernetes/components/priority-classes/README.md`](../../../kubernetes/components/priority-classes/README.md)).

Checking what a kubelet uses, the nodes' allocatable memory, and the pods' cap:

```sh
kubectl --context d3strukt0r-prod-admin get --raw /api/v1/nodes/prod-01/proxy/configz \
  | jq '.kubeletconfig | {evictionHard, kubeReserved, systemReserved, imageMaximumGCAge, failSwapOn}'
kubectl --context d3strukt0r-prod-admin get nodes \
  -o custom-columns=NAME:.metadata.name,CAPACITY:.status.capacity.memory,ALLOCATABLE:.status.allocatable.memory
# from ansible/: the pods' cap and what they use now, in bytes
ansible prod -b -m ansible.builtin.shell \
  -a 'cat /sys/fs/cgroup/kubepods.slice/memory.max /sys/fs/cgroup/kubepods.slice/memory.current'
# from ansible/: GOMEMLIMIT as the running k3s sees it
ansible 'prod:!prod_agents' -b -m ansible.builtin.shell \
  -a 'tr "\0" "\n" < /proc/$(systemctl show -p MainPID --value k3s)/environ | grep GOMEMLIMIT'
```

### Kernel parameters and node labels

**Kernel parameters (`k3s_sysctls`) and node labels (`k3s_node_labels`)** are the role's
too. The sysctls go to `/etc/sysctl.d/50-ansible-k3s.conf` and apply at once, without a
restart. `net.ipv4.ip_unprivileged_port_start = 80` lets Traefik listen on 80/443 on the host
network without root. `fs.inotify.max_user_instances = 1024` replaces Debian's 128: containerd,
k3s and every container running as root share root's inotify instances, prod-01 held 114 of
the 128 on 2026-11-20, and at the limit new containers that watch files fail to start ("too
many open files"). Watches stay at the kernel's default (at most 665 used of 61023,
2026-11-22). Use and limit are measured by [`node_metrics`](../node_metrics/README.md), and
`NodeInotifyInstancesHigh` warns at 80 %. Labels are set with `k3s kubectl label` on
`k3s_init_node`, after reading the current ones, because k3s's `node-label` only applies at a
node's first registration and a kubelet may not set `node-role.kubernetes.io/*` on itself. That
uses the admin kubeconfig every server has and agents lack. `group_vars/prod.yml` labels every
node `node-role.kubernetes.io/ingress=true` (see
[`kubernetes/components/traefik/README.md`](../../../kubernetes/components/traefik/README.md));
`group_vars/prod_agents.yml` takes it away again for workers.

### Workers

**A worker is a k3s agent**: kubelet, containerd and flannel, no API server and no etcd - so
it adds capacity for workloads without touching etcd's quorum (three members stay three) and
costs far less memory than a server. A server in Hetzner with the label `role=agent`
(`tofu/hcloud`) lands in the inventory group **`prod_agents`**, whose
`group_vars/prod_agents.yml` sets `k3s_agent: true`. The role then:

- installs `k3s agent` against `k3s_init_node`'s private address with the server token, read
  from that node (`tasks/agent_join.yml`), with only `--node-ip` and `--flannel-iface`;
- writes `k3s_agent_config` (empty) instead of `k3s_config`, whose server keys (`etcd-*`,
  `disable`, `kube-apiserver-arg`, `flannel-backend`) stop an agent from starting - the
  flannel backend comes from the servers;
- skips the Pod Security and authentication files, which only an API server reads;
- restarts `k3s-agent` instead of `k3s`, and asks `k3s_init_node` whether the node is Ready
  (`tasks/wait_node_ready.yml`), since an agent has no API to ask;
- reserves less memory (`kubeReserved: 512Mi`) and sets `failSwapOn` in the kubelet drop-in, as
  agents do not get the servers' install flags (`k3s_kubelet_config_overrides`);
- sets no ingress label: workers run no Traefik and have no DNS record.

A dry run of a worker that does not exist yet can only show the drop-ins; the join needs the
real node.

### Two flags the install has to set up front

Both are in `roles/k3s/defaults/main.yml`, and both are install-time only:

- `--secrets-encryption`, which is free at install time and **cannot be enabled on an
  existing server without restarting it** - every server. Verify with
  `k3s secrets-encrypt status` on a node; it should report `Enabled`.
- `--kubelet-arg=fail-swap-on=false`, because kubelet refuses to start on a swap-enabled
  node. Swap is off while the swap role is not applied, so this changes nothing - it exists so the
  [swap role](../swap/README.md) can be enabled later without reinstalling k3s. Leave
  `swapBehavior` at its default `NoSwap`: swap then protects the node and system daemons
  while pods cannot use it. `LimitedSwap` only ever grants swap to Burstable pods anyway.

The cluster was installed at k3s `v1.37.0+k3s1` (Kubernetes 1.37, containerd 2.3.4) on
Debian 13 with kernel 6.12, and upgrades itself from there (see
[`kubernetes/components/system-upgrade-controller/README.md`](../../../kubernetes/components/system-upgrade-controller/README.md)). That combination clears every requirement for **per-pod
user namespaces** (`hostUsers: false`), which are GA and locked since Kubernetes 1.36 and need
Linux 6.3+, containerd 2.0+ and an idmap-capable filesystem. This is the answer to wanting
Podman's rootless property: k3s's own `--rootless` mode is experimental and, per its docs,
multi-node rootless clusters are unsupported, so it is a single-node mode and not an option
here.

The installer script is pinned as well: the role fetches `install.sh` from the release's
own tag (`raw.githubusercontent.com/k3s-io/k3s/<k3s_version>/install.sh`), not from
`get.k3s.io`, which always serves the latest script, and checks it against
`k3s_install_sha256` - it runs as root. **Bumping `k3s_version` means bumping
`k3s_install_sha256` too**; the command to compute it is next to the value in
`roles/k3s/defaults/main.yml`.

### Pod Security admission

Every namespace runs under the restricted Pod Security Standard, enforced by the API server
itself (Pod Security Admission), not by Kyverno, which lets pods through unchecked while it is
down, refuses policy changes until it is back and generates nothing until the first background
scan after that ("When Kyverno is down" in
[`kubernetes/components/kyverno/README.md`](../../../kubernetes/components/kyverno/README.md#when-kyverno-is-down)).
The built-in admission cannot be down while the API server is up
([ADR 0012](../../../docs/adr/0012-pod-security-restricted.md)).

- **Restricted means**, for every container: `runAsNonRoot`, `allowPrivilegeEscalation: false`,
  `capabilities.drop: [ALL]` (only `NET_BIND_SERVICE` may be added back), `seccompProfile:
  RuntimeDefault`, and no host namespaces, host paths or privileged mode. A pod that misses one
  is rejected at creation, with the reasons in the error. What that looks like in a manifest is
  "What an app pod must look like" in
  [`kubernetes/README.md`](../../../kubernetes/README.md#what-an-app-pod-must-look-like).

`ansible/roles/k3s` writes `/etc/rancher/k3s/psa.yaml` (an `AdmissionConfiguration` with
defaults `enforce`, `audit` and `warn` = `restricted`, version `latest`) and points the API
server at it through `kube-apiserver-arg: admission-control-config-file=...` in `k3s_config` -
the shape of k3s's own hardening guide. A change to the file restarts k3s one node at a time, like a drop-in change.

- **Infrastructure namespaces are exempt** - `k3s_psa_exempt_namespaces` in the role's
  defaults. Some of it must run privileged: kured and the CSI driver in `kube-system`, the
  upgrade Jobs in `system-upgrade`. A new infrastructure component that needs more than the
  restricted standard goes onto that list in the commit that deploys it; components that run
  restricted anyway (`cert-manager`, `monitoring`, `loki`) are not on it.
- **One app is exempt too, temporarily**: `wedding-manuele-robine`, whose images run as root
  (supervisord, nginx, php-fpm and cron on port 80). A TODO next to the entry: make the images
  rootless, then remove it. No other app goes on the list.
- **The namespace label can override the default.** A namespace labelled
  `pod-security.kubernetes.io/enforce: baseline` (or `privileged`) gets that instead, so whoever
  may edit namespaces - only the admin, on 2026-11-30 - can loosen it. Prefer adding a namespace
  to the exemption list over a label, so every exception stays in one reviewed place.
- **The exemption list and Kyverno's default-resources exclusions are independent**: one is about
  privileges, the other about default resources
  ([`kubernetes/components/kyverno/README.md`](../../../kubernetes/components/kyverno/README.md#default-resources)).

### Authentication: Zitadel's ID tokens

The everyday kubeconfig logs in through Zitadel (see "`kubeconfig.yml`" in
[`../../README.md`](../../README.md#kubeconfigyml)); the API server side of that is this role's.

- **The API server checks the token itself**: `ansible/roles/k3s` writes
  `/etc/rancher/k3s/authn.yaml`, an `AuthenticationConfiguration` (structured authentication,
  GA since Kubernetes 1.34), and passes it with `kube-apiserver-arg: authentication-config`.
  Issuer and audience are `k3s_oidc_issuer` and `k3s_oidc_client_id` in
  `inventories/group_vars/prod.yml`, which `kubeconfig.yml` reads too. Username is
  `preferred_username`, groups the webhook's `groups` claim, both prefixed `zitadel:` - so no
  token can name a built-in `system:` user or group. Zitadel's ID token audience is the client
  ID plus the project ID; one matching entry is enough.
- **k3s drops its `--anonymous-auth=false` once that file exists** (it warns "Not setting
  kube-apiserver 'anonymous-auth' flag"), which reopened `/version` and `/readyz` to anonymous
  requests. The file therefore says `anonymous: enabled: false` itself; anonymous requests get
  `401` again (checked 2026-09-30). A change to the file restarts k3s like `psa.yaml`: the API
  server reloads the `jwt` part on its own, but not every part.
- **Zitadel inside the cluster is no problem at start**: the API server starts without the
  issuer and retries every 10 seconds; certificates and ServiceAccount tokens work meanwhile.
  A typo in the issuer is therefore not caught at start - only a login shows it.

### Pod traffic between nodes is encrypted

k3s's pod network, Flannel, runs the `wireguard-native` backend (`flannel-backend` in
`k3s_config`) instead of the default `vxlan`: every pair of nodes is joined by a WireGuard
tunnel, interface `flannel-wg`, UDP 51820 over the private interface (`--flannel-iface`).
Each node generates its own key pair and Flannel publishes the public keys as node
annotations; nothing to manage. So all pod-to-pod traffic that leaves a node - External
Secrets reading from OpenBao, later databases - is encrypted on the Hetzner private network,
without TLS per service. The control plane (API server, kubelet, etcd) already used TLS.

- **The Hetzner firewall needs nothing**: it applies to the public side, not the private
  network the tunnels use.
- **Flannel options must be identical on all servers**, and the backend must never be
  changed casually: while nodes disagree, cross-node pod traffic breaks. The switch from
  `vxlan` (2026-09-26) was a rolling `prod.yml` run and then a rolling reboot of each node,
  which clears the old `flannel.1` interface and its routes. Going back is the same with
  `vxlan`.
- Check it with `ip -d link show flannel-wg` (type `wireguard`) on a node and the node
  annotation `flannel.alpha.coreos.com/backend-type` (`wireguard`). `wg` and `tcpdump` are
  not installed on the nodes.

### etcd snapshots to Object Storage

k3s takes its scheduled snapshots (00:00 and 12:00 UTC) onto each server's disk and uploads
each to `d3strukt0r-prod-etcd`. The bucket, the pruning and the restore are in
[`kubernetes/clusters/prod/etcd-snapshots/README.md`](../../../kubernetes/clusters/prod/etcd-snapshots/README.md);
what is k3s configuration is here.

- **Retention is 5 (the default) - per node on disk, but in total in the bucket.** All three
  servers prune the same `etcd-snapshot-*` names in the one bucket, so it holds the newest 5
  of all of them: about a day, the last two rounds (seen 2026-09-29, the docs do not say so).
  Every pruned snapshot stays readable for 7 more days as a noncurrent version (object lock
  and the bucket's lifecycle rule), so a week can be restored, the older part by version ID -
  see
  [`kubernetes/clusters/prod/etcd-snapshots/README.md`](../../../kubernetes/clusters/prod/etcd-snapshots/README.md). Raising it
  would be `etcd-snapshot-retention` in `k3s_config`, which sets the S3 retention too: the
  Secret has no retention key, and the `etcd-s3-retention` flag, like every `etcd-s3-*` flag,
  would make k3s ignore the Secret.
- **All S3 settings come from Secret `kube-system/k3s-etcd-snapshot-s3-config`.**
  `k3s_config` sets only `etcd-s3: true` and `etcd-s3-config-secret`; per k3s's docs, **any
  other `etcd-s3-*` flag makes it ignore the Secret.** The Secret is built by the
  ExternalSecret in `kubernetes/clusters/prod/etcd-snapshots/` (Application
  `etcd-snapshots`, in the cluster directory rather than `components/` because the bucket
  is prod's): endpoint, region `nbg1` and bucket in git, the cluster's own S3 key from
  OpenBao `secret/etcd-snapshot-s3` (`access-key`, `secret-key`). That key is kept in
  1Password ([`Hetzner | S3 | prod etcd snapshots`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=w2po7jqmxren7y7eruj73p5w4a&h=my.1password.com)) and copied into OpenBao with `bao kv put`
  (command in the etcd-snapshots README); a restore uses the admin key instead. Console label
  `prod etcd snapshots`.

### Pulling through zot

Every node's containerd pulls through the cluster's own registry, zot at
`registry.d3strukt0r.dev` ([`kubernetes/components/zot/README.md`](../../../kubernetes/components/zot/README.md)):
`/etc/rancher/k3s/registries.yaml` from `k3s_registries`.

- **The allowed registries other than zot itself** (each an entry in `k3s_registries`, the list
  in Kyverno's [`allowed-registries.yaml`](../../../kubernetes/components/kyverno/allowed-registries.yaml))
  go through zot's mirror: a `rewrite` puts the name under zot's prefix, so
  `docker.io/library/busybox` is fetched as `registry.d3strukt0r.dev/docker.io/library/busybox`.
  Manifests keep the original names, and Kyverno's allowed registries are unchanged.
- **Order per pull**: the node's own Spegel, then zot, then the origin registry, which k3s always
  tries last. Each of the six mirrors lists `k3s_spegel_url` (`http://<the node's private
  IP>:30020`) before zot.
- **Spegel shares layers between the nodes, by digest only**
  ([`kubernetes/components/spegel/README.md`](../../../kubernetes/components/spegel/README.md)):
  its registry filter answers every tag with 404, so containerd asks zot for the tag and then
  fetches the manifest and layers by digest from a node that has them. Listed in
  `registries.yaml` rather than written by Spegel itself, because k3s regenerates containerd's
  `certs.d` from this file on every start - an entry only Spegel wrote would vanish with the next
  k3s restart. k3s applies a mirror's `rewrite` to every endpoint, so Spegel gets
  `docker.io/library/...` paths; harmless, since it looks layers up by digest alone. Not
  reachable from outside (NodePort 30020 is not in the public firewall). While a node's Spegel is
  down, containerd gets a refused connection and goes on to zot at once.
- **zot**: a broken zot slows pulls down; it does not stop them - zot gives up on an unreachable
  upstream within about 8 s, so the origin comes next ([zot README,
  "Mirror"](../../../kubernetes/components/zot/README.md#mirror); before 2026-11-12 it held a pull
  for minutes). zot asks the origin for every tag (a HEAD request, which Docker Hub does not count
  against its pull limit), so a floating tag always resolves to the image it points to now.
- **Not k3s's embedded registry** (`embedded-registry`, off since 2026-11-19): k3s's built-in
  Spegel **answers every tag except `latest` from whichever node has it, without asking
  upstream** - by design, with no setting to change it (k3s#12799, our request k3s#15020; checked
  in v1.37.2's `pkg/spegel/spegel.go`). So floating tags never moved: measured 2026-11-19,
  `wordpress:7-php8.5-fpm` and `matomo:5-fpm` were on three different old images across the four
  nodes while zot and Docker Hub had the new one, and Keel's restarts kept getting the old image.
  Our own Spegel (above) keeps the layer sharing without that. Should k3s add the setting, the
  built-in one could replace it again (no DaemonSet, no PSA exemption).
- **Our own registry** (`registry.d3strukt0r.dev`) has only Spegel as its mirror endpoint, no
  rewrite: k3s adds the registry itself last, so a pull asks the node's Spegel, then zot
  directly, with the login below. Spegel serves what a node holds without a login - any pod
  that reaches a node's port 30020 can read our images by digest ([Spegel README, "Our own
  images"](../../../kubernetes/components/spegel/README.md#our-own-images)).
- **Checking that a node has a tag's current image**: `k3s ctr -n k8s.io images ls | grep
  '<image>:<tag>'` on the nodes (`ansible prod -b -m shell -a ...`) against the digest zot
  answers for it.
- **The login**: zot wants one for everything; the nodes use the API key of its read-only user
  `cluster`, from 1Password at run time (`k3s_registry_password` in `group_vars/prod.yml`, item
  [`Zot | Prod | cluster`](https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=od76biljijf6a7umrlojyd45ya&h=my.1password.com),
  field `api-key`). So `prod.yml` asks for 1Password, like `secrets.yml`. The file is root-only
  and the task `no_log`.
- **A change restarts k3s one node at a time** - containerd reads the file only at start - like
  a drop-in change. Running containers keep running.
- **Rotating the key**: make a new one ([zot README, "Making an API
  key"](../../../kubernetes/components/zot/README.md#making-an-api-key-for-cluster-or-admin)), put
  it into the item's `api-key`, run `prod.yml` (every node restarts in turn), then delete the old
  key in zot ([zot README, "Rotating a
  key"](../../../kubernetes/components/zot/README.md#rotating-a-key)).

## Runtime

### When k3s restarts by itself

A server's k3s exits when its controllers lose their leader leases, and systemd starts it again
at once (the unit k3s's install script writes). Running containers keep running - the containerd
shims outlive the unit ("remains running after unit stopped" in the journal) - and the node
rejoins by itself. A freeze of the VM is enough: on 2026-11-11 07:08, during Hetzner network
maintenance, prod-03 stood still for ~11.5 s (kernel: `clocksource: Long readout interval`),
etcd requests took 12-15 s, k3s logged `Error retrieving lease lock` and exited with status 1.
Nothing to do afterwards; it only restarts the kubelet's image-age count ("Memory" above).

## Decisions

- [0003](../../../docs/adr/0003-three-etcd-servers-plus-agents.md) Control-plane availability:
  three etcd servers, further capacity as agents
- [0011](../../../docs/adr/0011-memory-sizing.md) Sizing container memory: request from measured
  use, limit from the expected peak
- [0012](../../../docs/adr/0012-pod-security-restricted.md) What a pod may do: the restricted Pod
  Security Standard, enforced by the API server
- [0034](../../../docs/adr/0034-k3s-bundled-traefik-coredns.md) Ingress controller and cluster
  DNS: k3s's bundled ones, changed only through overlays
- [0035](../../../docs/adr/0035-wireguard-pod-network.md) Unencrypted private network: pod
  traffic through Flannel's WireGuard backend
- [0036](../../../docs/adr/0036-ipv4-only-cluster.md) IPv6 on a k3s cluster in a Hetzner private
  network: single-stack IPv4, IPv6 accepted at Traefik
- [0040](../../../docs/adr/0040-image-pulls-spegel-zot.md) Image pulls without rate limits or
  registry outages: Spegel between nodes, then zot's mirror
- [0061](../../../docs/adr/0061-two-kubeconfigs-break-glass.md) Access when the identity provider
  is down: Zitadel daily, a local break-glass login per system

**Reserve memory for k3s, never cap it, evict pods before the OOM killer** (decided
2026-10-06, after `prod-03` went down to 78 MiB available without a single eviction;
`GOMEMLIMIT` added 2026-11-13). k3s and etcd must never be the process the kernel kills - a
server lost that way costs an etcd member - and the scheduler should place pods only into memory
that is really free; on small nodes, memory reserved but unused is wasted. The price: each server
gives a large share of its memory to k3s, one reason the first worker was added, and a low
`GOMEMLIMIT` trades CPU for memory (on the largest server, garbage collection took a large share
of k3s's CPU, measured 2026-11-23). Rejected:

- **Enforcing the reservation on k3s too** (`enforceNodeAllocatable` with `kube-reserved`): k3s
  could never grow into the pods' share, but the cap would land on k3s and etcd themselves - the
  processes this protects.
- **k3s's defaults**: nothing to measure, but they are what left `prod-03` with 78 MiB and no
  eviction.

Next stage (decided 2026-11-24, not built on 2026-11-30): `GOMEMLIMIT` and `kubeReserved` per
server size - a higher limit on the large servers, since the limit buys nothing there but costs
CPU.

## Runbooks

### Running it

```shell
cd ansible
ansible-playbook prod.yml --check --diff
ansible-playbook prod.yml
```
