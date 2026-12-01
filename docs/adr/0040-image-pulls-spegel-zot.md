---
status: accepted
date: 2026-10-28
decision-makers: [D3strukt0r]
---

# Image pulls without rate limits or registry outages: Spegel between nodes, then zot's mirror

## Context and Problem Statement

Every node pulls its images from Docker Hub, GHCR, Quay and a few other registries. Docker Hub
limits anonymous pulls; a registry outage stops new pods; a node that drains onto another pulls
the same layers from the internet again. Where our own images are published is decided in
[0022](0022-images-on-docker-hub.md).

Through what do the nodes pull images?

zot and the pull-through were added on 2026-10-28; the layer sharing between nodes took the
form described here on 2026-11-19.

## Decision Drivers

- Pulls keep working when an upstream registry or Docker Hub's limit gets in the way.
- A floating tag must always resolve to the image it points to when pulled - Keel and the nightly
  restarts depend on it ([0009](0009-versions-update-themselves.md)).
- Small: four small nodes ([0037](0037-cx-servers-only.md)).
- Logins and per-repository rights for our own images.

## Considered Options

- zot as the registry and pull-through mirror, layers shared between nodes by Spegel
- Distribution (`registry:2`) as the mirror
- Harbor
- k3s's embedded registry (its built-in Spegel) for sharing between nodes
- kube-image-keeper or Dragonfly (researched 2026-11-30 for this record)

## Decision Outcome

Chosen option: "zot, with Spegel between the nodes". Every pull goes, in order
([`ansible/roles/k3s/README.md`, "Pulling through
zot"](../../ansible/roles/k3s/README.md#pulling-through-zot)):

1. **the node's own Spegel** - manifests and layers **by digest** from another node that has them;
   it answers every tag with 404;
2. **zot**, `registry.d3strukt0r.dev` - every tag, checked against upstream on each request, so a
   floating tag resolves to its current image;
3. **the origin registry**, which k3s always tries last.

zot, because it is one Go program with logins, per-repository rights, a mirror of several
registries and its own garbage collection, and no database. Distribution has no real login model,
needs one instance per mirrored registry and collects garbage only offline; Harbor needs about ten
containers, PostgreSQL and Redis - too much for four small nodes (research 2026-10-28,
[`kubernetes/components/zot/README.md`](../../kubernetes/components/zot/README.md)).

Our own Spegel, not k3s's embedded registry, because k3s's built-in Spegel answers every tag
except `latest` from whichever node has it, without asking upstream - by design, with no setting
(k3s#12799, our request k3s#15020; checked in k3s v1.37.2's `pkg/spegel/spegel.go`). Measured
2026-11-19: two floating tags (`wordpress:7-php8.5-fpm`, `matomo:5-fpm`) were on three
different old images across the four nodes while zot and Docker Hub had the new one, so Keel's
restarts kept getting old images. It was switched off that day and replaced by Spegel itself with
a filter that refuses tags
([`kubernetes/components/spegel/README.md`](../../kubernetes/components/spegel/README.md)).

### Consequences

- Good, because a broken zot or a broken Spegel slows pulls down but does not stop them: each step
  falls through to the next.
- Good, because a drained node's pods start from layers a neighbour already has.
- Good, because tags always come from zot, so floating tags move.
- Bad, because zot is one replica; images only in our registry cannot be pulled by a node that
  lacks them while zot is down.
- Bad, because Spegel asks for no login: any pod that reaches a node's port 30020 can read our
  images by digest. Accepted while our images hold no secrets.
- Bad, because Spegel needs root and host paths (on the Pod Security exemption list,
  [0012](0012-pod-security-restricted.md)).

## Pros and Cons of the Options

### Distribution (`registry:2`)

- Good, because the reference implementation, tiny.
- Bad, because no real login model, one instance per mirrored registry, garbage collection only
  offline.

### Harbor

- Good, because full-featured: proxy-cache projects, scanning, replication, a UI.
- Bad, because about ten containers plus PostgreSQL and Redis - too much for a few small nodes.

### k3s's embedded registry

- Good, because built in: no DaemonSet, no exemption.
- Bad, because it answers tags from peers without asking upstream, so floating tags froze. Should
  k3s add a setting for that, it could replace our Spegel again.

### kube-image-keeper or Dragonfly (researched 2026-11-30 for this record)

- kube-image-keeper (MIT) rewrites pod images to a cache in the cluster - a proxy DaemonSet and a
  cache StatefulSet with its own storage; it caches, it does not share between nodes.
- Dragonfly (CNCF graduated) distributes layers peer to peer at large scale, but a standard
  installation brings a scheduler, a manager and databases - heavier than Spegel for a cluster
  this small.

## More Information

- zot: https://zotregistry.dev/ (CNCF Sandbox; https://github.com/project-zot/zot)
- Spegel: https://github.com/spegel-org/spegel
- k3s embedded registry mirror (tags, `latest`): https://docs.k3s.io/installation/registry-mirror
- Harbor proxy cache: https://goharbor.io/docs/main/administration/configure-proxy-cache/
- Distribution: https://distribution.github.io/distribution/
- kube-image-keeper: https://github.com/enix/kube-image-keeper
- Dragonfly: https://d7y.io/
