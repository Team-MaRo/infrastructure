---
status: accepted
date: 2026-10-01
decision-makers: [D3strukt0r]
---

# Trusting a tool with unattended failure paths: read its open bugs, then prove it in a throwaway app

## Context and Problem Statement

The cluster leans on automation that acts without anyone watching
([0008](0008-as-little-manual-care-as-possible.md)): operators fail databases over, controllers
reboot nodes and roll out images. A tool that works in its demo can still fail exactly where it
is trusted - during a failover, a restart, an outage of something it depends on - and then it
acts wrongly with nobody there.

What has to be known about a tool before it is recommended or deployed?

Written into [AGENTS.md's design principles](../../AGENTS.md#design-principles) on 2026-10-01
("Before recommending a tool, look for open bugs in the failure paths it would be trusted with");
the first throwaway proofs ran on 2026-09-30 and 2026-10-02.

## Decision Drivers

- One admin with limited operations experience: a tool's failure path is where help is least
  available.
- Automation that is trusted and wrong acts without anyone watching.
- Documentation describes the happy path; issue trackers describe the rest.

## Considered Options

- Search the open issues for the failure paths, then prove the feature with a throwaway app
- Trust the documentation and the release notes - not weighed by the admin; listed for this
  record (2026-11-30)
- Judge projects by health scores - not weighed by the admin; researched 2026-11-30 for this
  record

## Decision Outcome

Chosen option: "search the open issues for the failure paths, then prove it with a throwaway
app".

- **Before recommending a tool**, read its open issues for the paths it would be trusted with -
  failover, restart, upgrade, the outage of what it depends on - and its maintenance state (last
  release, maintainers). What bears on its use here goes into its README ("Open bugs" in
  [`kubernetes/components/spegel/README.md`](../../kubernetes/components/spegel/README.md#open-bugs),
  "Open bugs that bear on the numbers" in
  [`kubernetes/components/vertical-pod-autoscaler/README.md`](../../kubernetes/components/vertical-pod-autoscaler/README.md#open-bugs-that-bear-on-the-numbers)).
- **Before relying on a feature**, prove it with a throwaway app on the cluster and remove the app
  afterwards: KubeElasti holding the first request of a sleeping app (2026-09-30), Keel rolling
  out a pushed image exactly once without fighting Argo CD (2026-10-02). Bigger rehearsals run in
  kind ([0063](0063-rehearsals-in-kind.md)).
- A bug found that way is reported or fixed upstream ([AGENTS.md,
  "Conventions"](../../AGENTS.md#conventions)).

Examples of what the search turned up: for JuiceFS, mount-pod OOM bugs and I/O errors on
failover (2026-10-31; it was later rejected); PatchMon stays off prod because its agent has no switch that turns off remote actions
([`ansible/roles/node_metrics/README.md`](../../ansible/roles/node_metrics/README.md)); kured never reboots the MariaDB primary's node, since an
evicted primary comes back unable to rejoin.

### Consequences

- Good, because known failure modes are found before they happen, and each README says which
  open bugs it lives with.
- Good, because a proof on the real cluster shows the interaction with Argo CD, Traefik and the
  Pod Security Standard, which a demo does not.
- Bad, because each adoption takes longer: research and a proof before the first real use.
- Bad, because the search finds known bugs only; a tool can still fail in a way nobody has
  reported.

## Pros and Cons of the Options

### Trust the documentation and the release notes

- Good, because quick.
- Bad, because documentation describes what works; the failure paths are in the issue tracker.

### Health scores such as OpenSSF Scorecard or CHAOSS metrics (researched 2026-11-30 for this record)

- Good, because automated and comparable: Scorecard rates a repository's security practices
  (branch protection, signed releases, pinned dependencies), CHAOSS defines metrics for
  community health.
- Bad, because neither says whether the tool works in the path it would be trusted with here.
  Useful beside the search, not instead of it.

## More Information

- [AGENTS.md, "Design principles"](../../AGENTS.md#design-principles)
- [`kubernetes/components/kubeelasti/README.md`](../../kubernetes/components/kubeelasti/README.md),
  [`kubernetes/components/keel/README.md`](../../kubernetes/components/keel/README.md) - the
  throwaway proofs
- OpenSSF Scorecard: https://scorecard.dev/
- CHAOSS: https://chaoss.community/
