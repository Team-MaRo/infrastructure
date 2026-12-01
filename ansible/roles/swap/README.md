# swap

## Purpose

Provisions a swap file and the kernel tuning that makes swap safe on a Kubernetes
node.

## Design

### Written but unreferenced

**Written and verified, but not applied.** No playbook lists it, so it does nothing. That is
deliberate: when it was written (2026-09-22) nothing ran on the nodes, so there was no memory
pressure to measure and any tuning value would have been guesswork. Applying it is a decision
to take from measured memory pressure, not from these values.

To enable it, add it to the `roles:` list of the first two plays in `ansible/prod.yml`:

```yaml
  roles:
    - swap
    - role: k3s
```

That line *is* the decision, which is why there is no `swap_enabled` flag sitting at false
and then wonder about later. k3s was installed with `--kubelet-arg=fail-swap-on=false`, so
kubelet will not object (see "Two flags the install has to set up front" in the
[k3s role](../k3s/README.md#two-flags-the-install-has-to-set-up-front)).

### The values, and what they do not claim

The values are in [`defaults/main.yml`](defaults/main.yml), each with its derivation. They
follow the *Recommended starting point* in the Kubernetes
[swap deep-dive](https://kubernetes.io/blog/2025/08/19/tuning-linux-swap-for-kubernetes-a-deep-dive/),
not the values that post used while experimenting.

- **`vm.swappiness` is the kernel default**, set only to record intent: the role changes nothing
  about it, so do not call it tuned ("On swappiness" below).
- **`vm.min_free_kbytes` is a share of the *reported* RAM**, so not a round number. The blog
  contradicts itself here: it recommends "2-3% of total node memory", but its own test used
  512 MiB on a 5 GiB node, roughly 10%.
- **`vm.watermark_scale_factor` is the one value that genuinely changes behaviour**: it widens
  the reclaim window so kswapd can page out before the node hits a critical state.

Check `min_free_kbytes` against the node rather than a fixed figure:

```shell
echo "want $(awk '/MemTotal/{printf "%d", int($2/1024)*1024*0.03}' /proc/meminfo), got $(sysctl -n vm.min_free_kbytes)"
```

If OOM kills still happen under real load, `min_free_kbytes` is the number to raise -
benchmark rather than trusting either of the blog's figures.

#### On swappiness

Worth knowing before changing `swap_swappiness` from the kernel default, because it is one of
the most mythologised knobs in Linux.

It is **not** an eagerness dial. The kernel defines it as the relative IO cost of swapping
versus filesystem paging, on a 0-200 scale where 100 means the two are equally expensive
(`anon_prio = swappiness`, `file_prio = 200 - swappiness`). A low value asserts that swap
IO is far costlier than file IO - true of spinning disks, false here, where swap and the
filesystem share the same local NVMe.

Low values also do not avoid disk IO. They shift the thrashing from anonymous pages to the
page cache: instead of writing out cold anonymous memory once, the kernel repeatedly
evicts and re-reads binaries, libraries and cached data. That can be slower, and can help
cause the contention it was meant to avoid.

If a low value is ever wanted, **1 is the floor, not 0**: since a 2012 vmscan change, 0
refuses to scan anonymous pages at all until severe contention.

The hardware here would justify something nearer 100. It stays at the default because an unmeasured
100 is no better founded than an unmeasured 1 - measure first.

## Risks

### Swap is not encrypted

**Swap is deliberately not encrypted.** It would only protect paged-out memory against
someone reading the disk offline, and on the same unencrypted root filesystem sit the etcd
datastore with every Kubernetes Secret, the cluster CA private keys, the join token and a
cluster-admin kubeconfig. Encrypting swap alone shutters a window beside an open door; the
answer to that threat is full-disk encryption, which on Hetzner costs unattended reboots - a
real trade for a 3-node etcd cluster.
