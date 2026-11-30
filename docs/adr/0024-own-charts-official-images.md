---
status: accepted
date: 2026-10-19
decision-makers: [D3strukt0r]
---

# Charts and images: own chart for repeated apps, the project's official images over rebundles

## Context and Problem Statement

An app needs an image and, on Kubernetes, manifests. Both exist in many forms: the project's own
image, rebundled images (Bitnami, linuxserver.io) that add their own entrypoint and conventions,
upstream Helm charts, third-party charts, or manifests written here. Several WordPress sites run
the same design with different values; most other apps run once.

What do we build ourselves, and whose images and charts do we take?

## Decision Drivers

- Copy as little as possible (admin): a copy of a design per instance drifts, a rebundle is a
  copy of upstream's work maintained by someone else.
- Versions update themselves ([0009](0009-versions-update-themselves.md)): what we take must keep
  publishing versions we can follow.
- Restricted Pod Security ([0012](0012-pod-security-restricted.md)) and PHP on glibc
  ([0023](0023-php-not-on-alpine.md)) limit which images fit as they are.

## Considered Options

- Own Helm chart where several instances share a design; the project's official images
- One Kustomize base with an overlay per instance
- Rebundled images and their charts (Bitnami, linuxserver.io)

## Decision Outcome

Chosen option: "own Helm chart where instances share a design; official images", because it
copies the least: one chart instead of one manifest set per site, and the project's own image
instead of someone's repackaging of it. Helm was chosen over Kustomize for the chart because it
allows more customisation per instance (admin).

- **An app type with several instances gets a chart of our own** in `kubernetes/charts/<name>/`
  (on 2026-11-30 `wordpress`, since 2026-10-19; `cloudflare-only` as a subchart). Argo CD renders it
  from git on `master`, each instance's values live in `components/<app>/values.yaml`
  ([`kubernetes/charts/wordpress/README.md`](../../kubernetes/charts/wordpress/README.md)).
- **An app that runs once** takes upstream's chart where there is one, or plain manifests
  ([0009](0009-versions-update-themselves.md) decides which).
- **Images are the project's official ones.** Exceptions are allowed.

### Consequences

- Good, because a chart change reaches every WordPress site at once, and a fix is made once.
- Good, because official images follow the project's releases without a repackager in between.
- Bad, because a chart change also reaches every site at once - render and diff all of them first
  ([the chart's README, "Rolling out a chart
  change"](../../kubernetes/charts/wordpress/README.md#rolling-out-a-chart-change)).
- Bad, because official images often need more around them: an init container to copy code into
  an emptyDir, an nginx beside php-fpm, our own image where a feature is missing (Vaultwarden with
  S3, Synapse with the S3 media provider - [0022](0022-images-on-docker-hub.md)).

## Pros and Cons of the Options

### Own Helm chart, official images

- Good, because values replace copies and templates can express what differs per site.
- Bad, because the chart is ours to maintain, including its tests.

### Kustomize base with overlays

- Good, because there is no templating language; Argo CD renders it natively.
- Bad, because per-instance differences beyond patches (optional containers, computed names)
  become awkward - the reason Helm was preferred.

### Rebundled images (Bitnami, linuxserver.io)

- Good, because they come with a uniform layout and, for Bitnami, a chart per app.
- Bad, because they are copies of upstream maintained by a third party, who can change the
  terms. Checked 2026-11-30: the free `bitnami/wordpress` is published only as `latest`
  ("Bitnami Secure Image"); the versioned images moved to `bitnamilegacy`, frozen since
  2025-08-21; pinned and maintained versions are paid. Two components already had to leave
  Bitnami for that reason (phpMyAdmin, the RabbitMQ operators' chart).
- Bad, because linuxserver.io images start as root and drop privileges through their s6 init,
  which the restricted Pod Security Standard refuses (researched 2026-11-30 for this record).

## More Information

- First own chart: commit "feat: add a wordpress chart for the wordpress sites" (2026-10-19).
- Bitnami's announcement, "Upcoming changes to the Bitnami catalog (effective August 28th,
  2025)": <https://github.com/bitnami/charts/issues/35164>
- linuxserver.io images and their `PUID`/`PGID` model: <https://docs.linuxserver.io/general/understanding-puid-and-pgid/>
- Helm: <https://helm.sh/docs/>; Kustomize: <https://kubectl.docs.kubernetes.io/references/kustomize/>
