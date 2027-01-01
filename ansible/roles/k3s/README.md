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
provisioner and its StorageClass: node disks are 40 GB and hold the OS
([ADR 0017](../../../docs/adr/0017-hetzner-volumes-retain.md)).

On the servers the role adds the **API certificate's names** to it (`tls-san`): the API's name
`k3s_api_name` and every server's node name `<node>.nodes.<cluster_dns_zone>`, both from
`group_vars/prod.yml` and generated in DNS by [`tofu/cluster-dns`](../../../tofu/cluster-dns/README.md)
([0091](../../../docs/adr/0091-names-instead-of-addresses.md)). The servers' public addresses
stay in the certificate too, from the install-time `--tls-san` flags, so the API can be reached
without DNS ("Reaching the API without DNS" below). Agents serve no API and get no names.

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

What it sets - the values and their derivations, with the measurements behind them, are the
comments beside them in [`defaults/main.yml`](defaults/main.yml):

- **`evictionHard`**: k3s's defaults drop the kubelet's memory threshold, so `memory.available`
  is set to have the kubelet evict pods (those furthest over their requests first) before the
  kernel's OOM killer chooses, which could hit k3s or etcd. The two disk values are k3s's,
  repeated because the map is replaced.
- **`kubeReserved` and `systemReserved`** on the servers take memory k3s itself and the OS use
  out of the node's allocatable, so the scheduler stops placing pods into it. The large servers
  reserve more, as k3s may use more there; the workers reserve less (below).
- **`GOMEMLIMIT` for k3s on the servers** (`k3s_gomemlimit`), not a kubelet setting: an
  `Environment=` line in the systemd drop-in `/etc/systemd/system/k3s.service.d/50-ansible.conf`.
  Go otherwise lets k3s's heap grow to twice what is live before collecting. The limit is soft:
  near it Go collects more often, above it Go caps the collector at about half the CPU and lets
  memory grow, so it never kills k3s - a live heap at the limit costs that CPU. So it depends on
  the server's memory: higher on the large ones, where it has room. Agents run no API
  server or etcd and get none. `kubeReserved` is the scheduler's view of the same memory.
- **`imageMaximumGCAge`** deletes images no container has used for that long, however full the
  disk is; without it only the kubelet's disk threshold cleans, and old versions from floating
  tags and chart releases pile up. The kubelet does not keep image ages across a restart, so the
  first age-based cleanup comes that long after a node's restart and then deletes every image
  not used since it. To free the space at once on a
  node: `k3s crictl --timeout 60s rmi --prune` (only images no container uses). With crictl's
  default 2 s timeout most removals report `DeadlineExceeded`, although containerd completes them
  (2026-11-08).

**What is capped and what is not.** The kubelet's default `enforceNodeAllocatable: [pods]`
turns the reservation into a hard limit **for the pods together**: their cgroup
(`kubepods.slice`) gets `memory.max` = capacity minus both reservations (the commands below read
it per node; the figures measured are beside `kubeReserved` in
[`defaults/main.yml`](defaults/main.yml)). k3s and the OS get **no** limit -
enforcing `kubeReserved`/`systemReserved` would put one on k3s and etcd, so the role does not.
Three things can then happen as memory fills up, per node:

| What | When | Effect |
|---|---|---|
| Eviction, pods' share | pods together above allocatable (`kubepods.slice`'s `memory.max` minus `memory.available`) | the kubelet evicts pods |
| Eviction, whole node | less than `memory.available` free on the node - k3s grew past its reservation | the kubelet evicts pods |
| Cgroup limit | pods together at `kubepods.slice`'s `memory.max`, faster than the kubelet reacted | the kernel kills a process inside a pod - never k3s |

Pods using more than their requests go first, the PriorityClass `stateful-core` last among those
([`kubernetes/components/priority-classes/README.md`](../../../kubernetes/components/priority-classes/README.md)).

Checking what a kubelet uses, the nodes' allocatable memory, and the pods' cap:

```sh
kubectl --context d3strukt0r-prod get --raw /api/v1/nodes/prod-01/proxy/configz \
  | jq '.kubeletconfig | {evictionHard, kubeReserved, systemReserved, imageMaximumGCAge, failSwapOn}'
kubectl --context d3strukt0r-prod get nodes \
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
restart; each value and its reason (Traefik on 80/443 without root, root's inotify instances)
is the comment beside it in [`defaults/main.yml`](defaults/main.yml). inotify use and limit are
measured by [`node_metrics`](../node_metrics/README.md), and `NodeInotifyInstancesHigh` warns
before the limit. Labels are set with `k3s kubectl label` on
`k3s_init_node`, after reading the current ones, because k3s's `node-label` only applies at a
node's first registration and a kubelet may not set `node-role.kubernetes.io/*` on itself. That
uses the admin kubeconfig every server has and agents lack. `group_vars/prod_ingress.yml` labels
the nodes of the group `prod_ingress` - those with the Hetzner label `ingress=true`, the same
label `tofu/cluster-dns` builds the pool from - `node-role.kubernetes.io/ingress=true` (see
[`kubernetes/components/traefik/README.md`](../../../kubernetes/components/traefik/README.md)).
The role only adds labels: a node set to `ingress=false` loses its label by hand, after it has
left the pool (`k3s kubectl label node <node> node-role.kubernetes.io/ingress-` on a server).

### Workers

**A worker is a k3s agent**: kubelet, containerd and flannel, no API server and no etcd - etcd
stays at three members; an agent never runs as a server
([ADR 0003](../../../docs/adr/0003-three-etcd-servers-plus-agents.md)). A server in Hetzner
with the label `role=agent` (`tofu/hcloud`) lands in the inventory group **`prod_agents`**,
whose `group_vars/prod_agents.yml` sets `k3s_agent: true`. The role then:

- installs `k3s agent` against `k3s_init_node`'s private address with the server token, read
  from that node (`tasks/agent_join.yml`), with only `--node-ip` and `--flannel-iface`;
- writes `k3s_agent_config` (empty) instead of `k3s_config`, whose server keys (`etcd-*`,
  `disable`, `kube-apiserver-arg`, `flannel-backend`) stop an agent from starting - the
  flannel backend comes from the servers;
- skips the Pod Security and authentication files, which only an API server reads;
- restarts `k3s-agent` instead of `k3s`, and asks `k3s_init_node` whether the node is Ready
  (`tasks/wait_node_ready.yml`), since an agent has no API to ask;
- reserves less memory and sets `failSwapOn` in the kubelet drop-in, as agents do not get the
  servers' install flags (`k3s_kubelet_config_overrides` in `group_vars/prod_agents.yml`);
- sets no ingress label: workers run no Traefik and have no DNS record.

A dry run of a worker that does not exist yet can only show the drop-ins; the join needs the
real node.

### Two flags the install has to set up front

Both are in `k3s_server_args` in [`defaults/main.yml`](defaults/main.yml), and both are
install-time only:

- `--secrets-encryption`, which encrypts Secrets at rest in etcd, is free at install time and
  **cannot be enabled on an existing server without restarting it** - every server. Verify with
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
Linux 6.3+, containerd 2.0+ and an idmap-capable filesystem - rootless inside the pods rather
than rootless k3s ([ADR 0012](../../../docs/adr/0012-pod-security-restricted.md)).

The installer script is pinned as well: the role fetches `install.sh` from the release's
own tag (`raw.githubusercontent.com/k3s-io/k3s/<k3s_version>/install.sh`), not from
`get.k3s.io`, which always serves the latest script, and checks it against
`k3s_install_sha256` - it runs as root. **Bumping `k3s_version` means bumping
`k3s_install_sha256` too**; the command to compute it is next to the value in
[`defaults/main.yml`](defaults/main.yml).

### Pod Security admission

Every namespace runs under the restricted Pod Security Standard, enforced by the API server
(Pod Security Admission) - why not Kyverno: [ADR 0012](../../../docs/adr/0012-pod-security-restricted.md)
and "When Kyverno is down" in
[`kubernetes/components/kyverno/README.md`](../../../kubernetes/components/kyverno/README.md#when-kyverno-is-down).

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

- **Infrastructure namespaces are exempt** - `k3s_psa_exempt_namespaces` in
  [`defaults/main.yml`](defaults/main.yml). Some of it must run privileged: kured and the CSI
  driver in `kube-system`, the upgrade Jobs in `system-upgrade`. A new infrastructure component
  that needs more than the restricted standard goes onto that list in the commit that deploys it;
  components that run restricted anyway (`cert-manager`, `monitoring`, `loki`) are not on it.
- **One app is exempt too, temporarily**: `wedding-manuele-robine`, whose images run as root
  (supervisord, nginx, php-fpm and cron on port 80). A TODO next to the entry: make the images
  rootless, then remove it. No other app goes on the list.
- **An exempt namespace is not evaluated at all** - no refusal, no warning, no audit entry - so
  an exemption hides its violations entirely; each one needs its reason and its end next to the
  entry.
- **Root inside a pod through user namespaces needs version `latest`.** Since policy version
  1.35 the restricted level lets a pod with `hostUsers: false` run as root without a feature
  gate (`runAsNonRoot` and `runAsUser` are not checked; the gate
  `UserNamespacesPodSecurityStandards` that relaxed them before was removed in 1.35), while every
  other restricted rule still applies. That holds as long as `psa.yaml` enforces version
  `latest` and no namespace pins an older one.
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

### Audit log

The API server records who did what through the API
([0095](../../../docs/adr/0095-kubernetes-api-audit-log.md)): `k3s_audit_policy` in
[`defaults/main.yml`](defaults/main.yml) says what, the role writes it to
`/etc/rancher/k3s/audit-policy.yaml`, and the `audit-*` entries of `kube-apiserver-arg` point at it
and at the log, `/var/log/kubernetes/audit/audit.log` on each server. Alloy sends it to Loki
([`kubernetes/components/alloy/README.md`](../../../kubernetes/components/alloy/README.md)), which
keeps it longer than other logs; Grafana's dashboard "Kubernetes audit" shows it.

- **People completely, components only where it matters.** Every request of a person, of the
  break-glass certificate and of anyone unexpected is recorded, failed logins included; the
  cluster's own components only when they open a door into a pod or change secrets or access
  rights. They make nearly all of the requests.
- **Never a body** (level `Metadata`): who, when, from where, with what program, which object, the
  result - not a secret's value. `kubectl exec` is recorded with its start command, so a password
  never goes into that command; what is typed in the shell is not recorded.
- **A refused request of a component is not recorded**: the policy is applied before the result is
  known. `apiserver_request_total{code="403"}` counts them.
- **A mistake in the policy keeps the API server from starting.** Try a change in a throwaway k3s of
  the same version first (`rancher/k3s` with the policy mounted and the same four arguments). A
  change restarts k3s one node at a time, like `psa.yaml`.
- **When the disk is full the API goes on answering** and only the entries are lost (tried
  2027-01-01); the alert `KubernetesAuditLogFailing` says so.

### Pod traffic between nodes is encrypted

k3s's pod network, Flannel, runs the `wireguard-native` backend (`flannel-backend` in
`k3s_config`) instead of the default `vxlan`: every pair of nodes is joined by a WireGuard
tunnel, interface `flannel-wg`, UDP 51820 over the private interface (`--flannel-iface`).
Each node generates its own key pair and Flannel publishes the public keys as node
annotations ([ADR 0035](../../../docs/adr/0035-wireguard-pod-network.md)).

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

k3s takes its scheduled snapshots (k3s's default schedule, in the `k3s_config` comment in
[`defaults/main.yml`](defaults/main.yml)) onto each server's disk and uploads
each to `d3strukt0r-prod-etcd`. The bucket, the pruning and the restore are in
[`kubernetes/clusters/prod/etcd-snapshots/README.md`](../../../kubernetes/clusters/prod/etcd-snapshots/README.md);
what is k3s configuration is here.

- **Retention is 5 (the default) - per node on disk, but in total in the bucket.** All three
  servers prune the same `etcd-snapshot-*` names in the one bucket, so it holds the newest 5
  of all of them: about a day, the last two rounds (seen 2026-09-29, the docs do not say so).
  Every pruned snapshot stays readable as a noncurrent version while the bucket's lock and
  lifecycle rule keep it ([`tofu/objectstorage/snapshots.tf`](../../../tofu/objectstorage/snapshots.tf)),
  the older part
  restored by version ID - see
  [`kubernetes/clusters/prod/etcd-snapshots/README.md`](../../../kubernetes/clusters/prod/etcd-snapshots/README.md). Raising it
  would be `etcd-snapshot-retention` in `k3s_config`, which sets the S3 retention too: the
  Secret has no retention key, and the `etcd-s3-retention` flag, like every `etcd-s3-*` flag,
  would make k3s ignore the Secret.
- **All S3 settings come from Secret `kube-system/k3s-etcd-snapshot-s3-config`.**
  `k3s_config` sets only `etcd-s3: true` and `etcd-s3-config-secret`; per k3s's docs, **any
  other `etcd-s3-*` flag makes it ignore the Secret.** How the Secret is built, and the key
  behind it:
  [`kubernetes/clusters/prod/etcd-snapshots/README.md`](../../../kubernetes/clusters/prod/etcd-snapshots/README.md).

### Pulling through zot

Every node's containerd pulls through the cluster's own registry, zot at
`registry.d3strukt0r.dev` ([`kubernetes/components/zot/README.md`](../../../kubernetes/components/zot/README.md)):
`/etc/rancher/k3s/registries.yaml` from `k3s_registries` in
[`defaults/main.yml`](defaults/main.yml).

- **The allowed registries other than zot itself** (each an entry in `k3s_registries`, the list
  in Kyverno's [`allowed-registries.yaml`](../../../kubernetes/components/kyverno/allowed-registries.yaml))
  go through zot's mirror: a `rewrite` puts the name under zot's prefix, so
  `docker.io/library/busybox` is fetched as `registry.d3strukt0r.dev/docker.io/library/busybox`.
  Manifests keep the original names, and Kyverno's allowed registries are unchanged.
- **Order per pull**: the node's own Spegel, then zot, then the origin registry, which k3s always
  tries last; each mirror lists `k3s_spegel_url` before zot, so a broken Spegel or zot slows
  pulls down but does not stop them. How a pull goes through Spegel:
  [`kubernetes/components/spegel/README.md`](../../../kubernetes/components/spegel/README.md).
- **zot**: a broken zot only slows pulls; containerd falls back to the origin ([zot README,
  "Mirror"](../../../kubernetes/components/zot/README.md#mirror)).
- **Not k3s's embedded registry**: `embedded-registry` is off since 2026-11-19 - it answers tags
  from peers without asking upstream
  ([ADR 0040](../../../docs/adr/0040-image-pulls-spegel-zot.md)).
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
- [0095](../../../docs/adr/0095-kubernetes-api-audit-log.md) Who did what on the cluster:
  the Kubernetes API's audit log, people completely and components hardly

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

`GOMEMLIMIT` and `kubeReserved` go by the server's size (decided 2026-11-24, built 2027-01-01): a
higher limit on the large servers, since a low one buys nothing there but costs CPU.

## Runbooks

### Running it

```shell
cd ansible
ansible-playbook prod.yml --check --diff
ansible-playbook prod.yml
```

### Reaching the API without DNS

When `api.prod.d3strukt0r.dev` does not resolve (a DNS outage, Cloudflare down), take a server's
public address from the Hetzner API and point `kubectl` at it; the address is in the API
certificate's names. Single Sign-On needs DNS as well, so this is a case for the break-glass
kubeconfig ("Using the break-glass kubeconfig" in
[`ansible/README.md`](../../README.md#using-the-break-glass-kubeconfig)):

```shell
hcloud server list -o columns=name,ipv4
kubectl --context d3strukt0r-prod-admin --server https://<a server's address>:6443 get nodes
```

The same works with any address, even one not in the certificate, by telling `kubectl` which
name to check it against: add `--tls-server-name api.prod.d3strukt0r.dev`.

### Who did this?

Grafana's dashboard "Kubernetes audit", or Explore with the datasource Loki. Searching the line
first keeps a query cheap:

```
{job="kubernetes-audit"} |= "zitadel:<username>" != "impersonatedUser"    # everything one person did
{job="kubernetes-audit"} |= `"impersonatedUser":{"username":"Claude"`     # everything Claude did
{job="kubernetes-audit"} |= `"resource":"secrets"` |= "<secret's name>"   # who touched one secret
{job="kubernetes-audit"} |= `"subresource":"exec"`                        # every shell into a pod
{job="kubernetes-audit"} |= `"verb":"delete"` |= "<object's name>"        # who deleted it
{job="kubernetes-audit"} |= `"code":401`                                  # failed logins
```

### The break-glass login was used and it was not you

`BreakGlassLoginUsed` fires for every use from outside the servers, the admin's own included. If it
was nobody you know, someone has the admin certificate, and no role or login removes it:

1. See what it did, and from where: `{job="kubernetes-audit"} |= "system:admin"`. `sourceIPs` can
   begin with addresses the client made up; the last one is real.
2. Lock the address out: port 6443 is open only to `admin_ips`
   ([`tofu/hcloud/README.md`](../../../tofu/hcloud/README.md)). An address inside the cluster means
   a pod or a server is taken over.
3. Replace the client certificate authority, which ends every client certificate:
   [k3s's docs, "Rotating CA certificates"](https://docs.k3s.io/cli/certificate). Not tried here
   (2027-01-01); rehearse it in a throwaway k3s first.
4. Change every secret it read, then run `ansible-playbook kubeconfig.yml` for the new certificate.
