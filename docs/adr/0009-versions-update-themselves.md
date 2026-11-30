---
status: accepted
date: 2026-11-17
decision-makers: [D3strukt0r]
---

# Keeping versions current: each tool's own update mechanism instead of hand-bumped pins

## Context and Problem Statement

Images of our own had floated under Keel since 2026-10-02, and charts followed patch ranges since
2026-11-06; the remaining images, manifests and tools were pinned to exact versions. An audit on
2026-11-16 found nearly every such pin weeks behind, each needing a commit to move; a Valkey
security release went unnoticed for three weeks. On 2026-11-17 the rule was extended to every
version we set. Patch releases arrive constantly, and bumping each by hand is the kind
of care [0008](0008-as-little-manual-care-as-possible.md) wants to avoid.

How do versions move forward, and which kinds of release need a person?

## Decision Drivers

- No micro-managing patch releases.
- As little manual care as necessary ([0008](0008-as-little-manual-care-as-possible.md)).
- No stream of version-bump commits in git.
- Breaking changes avoided.

## Considered Options

- Each tool's own update mechanism: chart ranges, floating tags with Keel, ranges in scripts
- Exact pins bumped by hand (the state of the pins outside charts and Keel before 2026-11-17)
- Renovate pull requests for every version
- Argo CD Image Updater or Flux image automation (researched 2026-11-30 for this record)

## Decision Outcome

Chosen option: "each tool's own update mechanism", because the admin does not want to
micro-manage patch versions - they update automatically, one way or another.

- **Patch releases are always automatic.**
- **Minor releases** are automatic where they were checked first and are not critical for the
  software or its ecosystem - it depends on how strictly the maintainer follows semver.
- **Major releases** are usually done by hand; breaking changes are avoided.
- An upgrade that carries risk is pushed on its own, so a failure points at one change.

The mechanisms, in order of preference
([`kubernetes/components/argocd/README.md`,
"Chart versions"](../../kubernetes/components/argocd/README.md#chart-versions)):

- An upstream that publishes a Helm chart is deployed from it, with a range
  `targetRevision: "~X.Y.Z"`; Argo CD installs the newest chart in it without a commit.
- An image we set ourselves runs on a `major.minor` or `major` tag and Keel rolls it out when the
  tag moves ([`kubernetes/components/keel/README.md`](../../kubernetes/components/keel/README.md)).
- A version a script downloads (a plugin, a tool) is a `~`/`^` range resolved at run time.
- An exact pin only where floating is unsafe or impossible, with the reason next to it.

Renovate is for what these cannot cover (Kustomize URLs, exact tags, GitHub Actions), and
**never for Helm charts** - their patches already follow the range without commits.

### Consequences

- Good, because patches - security fixes included - arrive within hours of their release, with
  no commit.
- Good, because git holds only deliberate changes.
- Bad, because git no longer says exactly what runs: the running chart version is in Argo CD, the
  running image digest in the cluster.
- Bad, because a broken patch release rolls out by itself; the fix is an exact pin until upstream
  repairs it.
- Bad, because a maintainer who breaks semver (a minor inside a chart patch) brings a minor
  without a review.

### Confirmation

The `upgrade-versions` skill's `scripts/inventory.sh` lists every version location and how far it
is behind. An Application whose range resolves to nothing stays Unknown and alerts
(`ArgoCDApplicationOutOfSync`); a release that does not come up alerts as unhealthy.

## Pros and Cons of the Options

### Exact pins bumped by hand

- Good, because git says exactly what runs.
- Bad, because nearly every pin was weeks behind, and a security release went unnoticed for three
  weeks.

### Renovate for every version

- Good, because every update is a reviewable pull request with release notes.
- Bad, because a stream of pull requests to merge is the manual care this record avoids; for
  charts it duplicates what the range already does.

### Argo CD Image Updater or Flux image automation (researched 2026-11-30 for this record)

- Good, because they resolve a semver constraint against a registry's tags and can write the new
  tag back to git.
- Bad, because written back to git they produce the commit stream this record avoids; without
  write-back, Argo CD Image Updater changes the Application's parameters, not git.

## More Information

- [AGENTS.md, "Kubernetes"](../../AGENTS.md#kubernetes) - the summary of the rule
- Renovate is planned for what cannot float, not built on 2026-11-30.
- Argo CD tracking strategies (semver ranges for charts):
  https://argo-cd.readthedocs.io/en/stable/user-guide/tracking_strategies/
- Keel: https://keel.sh/
- Renovate: https://docs.renovatebot.com/ (AGPL-3.0)
- Argo CD Image Updater update strategies:
  https://argocd-image-updater.readthedocs.io/en/stable/basics/update-strategies/
- Flux image automation: https://fluxcd.io/flux/guides/image-update/
