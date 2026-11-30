---
status: accepted
date: 2026-11-19
decision-makers: [D3strukt0r]
---

# Publishing our own images: Docker Hub until zot is known to handle the load

## Context and Problem Statement

Some workloads run images we build ourselves (on 2026-11-30 the Web Center text converter;
planned: a Vaultwarden build with S3 support, a Synapse build with the S3 media provider,
WordPress base images). Since 2026-10-28 the cluster runs its own registry, zot at `registry.d3strukt0r.dev`,
which mirrors the public registries for the nodes and could also hold our images.

Where should images we build be published?

## Decision Drivers

- The goal is that our own registry shares our images with the world
  ([0007](0007-self-sufficient-open-source.md): self-hosted over hosted).
- It is unclear whether the cluster's small nodes and zot's single replica can carry public
  pull traffic (admin, 2026-11-19).
- A registry inside the cluster must not be the only place an image the cluster needs lives:
  while zot is down, a node can still pull what is on a public registry
  ([`kubernetes/components/zot/README.md`,
  "Design"](../../kubernetes/components/zot/README.md#design)).

## Considered Options

- Docker Hub, pulled by the nodes through zot's mirror
- zot (`registry.d3strukt0r.dev`) as the public home of our images
- GitHub Container Registry (ghcr.io) (researched 2026-11-30 for this record)

## Decision Outcome

Chosen option: "Docker Hub, until zot is known to handle the load", because the admin's goal -
zot sharing our images with the world - waits until it is clear the server handles the load;
then everything moves to zot. zot holds an image of ours only where that is decided for that image.

The nodes still pull Docker Hub through zot's mirror, so a pull from the cluster reaches Docker
Hub once per layer, and Spegel shares layers between the nodes
([0040](0040-image-pulls-spegel-zot.md)).

### Consequences

- Good, because public pulls of our images cost the cluster nothing.
- Good, because an image the cluster needs is still pullable while zot is down.
- Bad, because a Docker Hub image on a free account is public: nothing secret may go into an
  image (stated in the [zot README](../../kubernetes/components/zot/README.md)).
- Bad, because it is a hosted service the cluster depends on for its own builds - the
  dependency [0007](0007-self-sufficient-open-source.md) allows as temporary.
- Bad, because anonymous pulls are rate limited per address; zot's mirror cache keeps the
  cluster's count low.

### Confirmation

Kyverno's `allowed-registries` policy admits images only from the listed registries, Docker Hub
and `registry.d3strukt0r.dev` among them
([`kubernetes/components/kyverno/README.md`](../../kubernetes/components/kyverno/README.md)).

## Pros and Cons of the Options

### Docker Hub

- Good, because it is the default registry every tool and every reader knows; no load on the
  cluster.
- Good, because Keel polls it with a manifest HEAD, which does not count against the pull limit
  ([`kubernetes/components/keel/README.md`](../../kubernetes/components/keel/README.md)).
- Bad, because unauthenticated pulls are limited to 100 per 6 hours per IPv4 address or IPv6
  /64, a personal account to 200 (Docker's documentation, read 2026-11-30).
- Bad, because it is a hosted, closed service.

### zot as the public home

- Good, because it is ours and open source; logins, per-repository rights and Zitadel login are
  already there.
- Bad, because public pull traffic lands on one replica on a small node, and whether that holds
  is not known.
- Bad, because images only in zot cannot be pulled by a node while zot is down.

### GitHub Container Registry (researched 2026-11-30 for this record)

- Good, because public images are free and the source repositories are already on GitHub, so
  a workflow pushes with its own token.
- Bad, because it is another hosted service, and the planned move to Forgejo
  ([0026](0026-forgejo.md)) would leave it behind.
- Not weighed by the admin.

## More Information

- Decided 2026-11-19, written into the docs on 2026-11-20 (commit "docs: freeze the wedding app,
  move our images to Docker Hub, warn on restores").
- **Next stage (decided, not built):** our images move to zot as their public home once it is
  clear the server handles the load. No date and no measure for "handles the load" are recorded.
- Docker Hub pull limits: <https://docs.docker.com/docker-hub/usage/>
- zot: <https://zotregistry.dev/>
- GitHub Container Registry:
  <https://docs.github.com/en/packages/working-with-a-github-packages-registry/working-with-the-container-registry>
