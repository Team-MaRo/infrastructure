---
status: accepted
date: 2026-09-27
decision-makers: [D3strukt0r]
---

# Ingress controller and cluster DNS: k3s's bundled ones, changed only through overlays

## Context and Problem Statement

k3s ([0002](0002-k3s-on-hetzner-cloud.md)) ships packaged components: Traefik as the ingress
controller and CoreDNS as the cluster DNS, both deployed from manifests k3s writes to disk and
re-applies on every start and upgrade. Either can be switched off (`--disable`) and replaced by
something installed separately, or kept and adjusted.

Should the cluster's ingress controller and DNS server be k3s's own, or installed and upgraded
separately?

The first change to the bundled Traefik (moving it to the host network) was committed on
2026-09-27; the first overlay on CoreDNS on 2026-11-09.

## Decision Drivers

- As little manual care as necessary ([0008](0008-as-little-manual-care-as-possible.md)).
- Fewer components to install and upgrade, and k3s keeps both in step with itself (the admin,
  2026-11-30).

## Considered Options

- Keep both, change them only through overlays k3s leaves alone
- Disable them and install Traefik and CoreDNS from their upstream charts through Argo CD
  (researched 2026-11-30 for this record)
- Disable Traefik and use another ingress controller (researched 2026-11-30 for this record)

The admin weighed no alternatives; the options besides the chosen one were researched for this
record.

## Decision Outcome

Chosen option: "keep both, change them only through overlays".

- **Traefik** is configured only through a `HelmChartConfig`, the mechanism k3s documents for
  changing a packaged chart's values: host network, ports, memory, access log, plugins and an
  image tag above k3s's when a security fix cannot wait
  ([`kubernetes/components/traefik/README.md`](../../kubernetes/components/traefik/README.md)).
- **CoreDNS** gets more than one replica and a disruption budget through a partial Deployment
  that Argo CD applies server-side, owning only `spec.replicas`
  ([`kubernetes/components/coredns/README.md`](../../kubernetes/components/coredns/README.md)).
  Why: on 2026-11-09 kured drained the node holding the only CoreDNS pod; its replacement waited
  over three minutes for its image, and cluster DNS was down for about four minutes, failing
  every job that resolved a name in between.

### Consequences

- Good, because k3s upgrades both together with Kubernetes; no chart of their own to follow.
- Good, because the overlays are small and visible in git.
- Bad, because the versions are k3s's choice: a Traefik security fix that k3s has not bundled
  needs an image override, removed again by hand once k3s catches up ([Traefik README, "The
  image"](../../kubernetes/components/traefik/README.md#the-image)).
- Bad, because an overlay works only while k3s's manifest does not set the same field. Should
  k3s's CoreDNS manifest start setting `replicas`, k3s and Argo CD would take turns ([CoreDNS
  README, "How the replica count gets
  in"](../../kubernetes/components/coredns/README.md#how-the-replica-count-gets-in)).
- Bad, because the CoreDNS Deployment is k3s's: without `Prune=false,Delete=false`, removing the
  overlay would delete cluster DNS.

## Pros and Cons of the Options

### Install Traefik and CoreDNS from their upstream charts (researched 2026-11-30 for this record)

- Good, because versions and every value are ours, and Argo CD shows the whole object.
- Bad, because k3s must be started with `--disable` on every server, and a missing cluster DNS is
  then ours to install - k3s's docs warn that without CoreDNS a DNS provider must be installed by
  hand.
- Bad, because one more chart per component to follow ([0009](0009-versions-update-themselves.md)).

### Another ingress controller (researched 2026-11-30 for this record)

- Good, because Envoy Gateway or Cilium would be equally standard (ingress-nginx is retired,
  [0032](0032-gateway-api.md)).
- Bad, because everything built on Traefik's middlewares - `cloudflare-only`, the upload scan
  plugin ([0015](0015-cloudflare-only-and-upload-scan.md)) - would have to be rebuilt. The move to
  the Gateway API stays on Traefik ([0032](0032-gateway-api.md)).

## More Information

- k3s packaged components: https://docs.k3s.io/installation/packaged-components
- k3s networking services (Traefik, CoreDNS, `--disable`):
  https://docs.k3s.io/networking/networking-services
- Kubernetes disruption budgets: https://kubernetes.io/docs/tasks/run-application/configure-pdb/
