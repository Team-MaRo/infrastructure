---
status: proposed
date: 2026-11-19
decision-makers: [D3strukt0r]
---

# Where repositories and CI live: Forgejo as primary, GitHub as mirror

## Context and Problem Statement

All of the admin's repositories, this one included, live on GitHub, and their CI runs on GitHub
Actions. GitHub is a hosted, closed service ([0007](0007-self-sufficient-open-source.md)).

Where should the repositories and their CI live?

## Decision Drivers

- Self-hosted, open source preferred, source access the minimum
  ([0007](0007-self-sufficient-open-source.md)).
- How the project handles security issues (admin).
- CI close to GitHub Actions, so existing workflows carry over (admin).
- Fits the cluster's small nodes: no heavy stack (admin).
- The cluster must be able to repair itself without depending on a git server inside itself.

## Considered Options

- Forgejo
- Gitea
- GitLab (Community Edition)
- Stay on GitHub

## Decision Outcome

Chosen option: "Forgejo, primary, with GitHub as a push mirror", because Gitea seemed to ignore
security issues and Forgejo is friendlier there, and Forgejo Actions works like GitHub Actions
(admin). GitLab was rejected as too bloated and heavy.

Argo CD keeps reading this repository from the GitHub mirror: a cluster must not depend on a git
server inside itself to repair itself ([0004](0004-gitops-with-argo-cd.md)).

### Consequences

- Good, because the repositories, issues, packages and CI are self-hosted.
- Good, because existing GitHub Actions workflows mostly carry over.
- Bad, because Forgejo needs a volume for repositories and the indexer
  ([0017](0017-hetzner-volumes-retain.md)), beside the shared PostgreSQL and Object Storage.
- Bad, because a runner on Kubernetes needs privileged Docker-in-Docker - not on prod; CI runs on
  machines outside the cluster ([0088](0088-ci-in-throwaway-vms.md)).
- Bad, because git over SSH on port 22 moves the nodes' own sshd to another port - a lockout risk
  that needs a careful runbook.
- Bad, because the GitHub mirror stays a dependency of the cluster's GitOps.

## Pros and Cons of the Options

### Forgejo

- Good, because it is run by Codeberg e.V., a non-profit; GPL-3.0-or-later since v9.
- Good, because security fixes ship as soon as found, with advance notice of security releases
  available to everyone (Forgejo's own comparison page, read 2026-11-30 - Forgejo's claim, not an
  independent one).
- Good, because Forgejo Actions reads GitHub Actions syntax; ephemeral runners since Forgejo 15.
- Bad, because the Helm chart ships the LTS line; following latest stable means overriding the
  image tag.

### Gitea

- Good, because it is the original project, MIT, actively released (v28.4.0 of 2026-11-15).
- Bad, because it seemed to ignore security issues (admin). Forgejo's comparison page says Gitea
  "repeatedly makes choices that leave Gitea admins exposed to known vulnerabilities" and gives
  advance notice of security releases to customers only (Forgejo's claim, read 2026-11-30).
- Bad, because it is controlled by a company (Gitea Ltd) and open core (researched 2026-11-30 for
  this record).

### GitLab Community Edition

- Good, because it is the most complete package (CI, registry, issues, planning).
- Bad, because it is too bloated and heavy (admin): its docs give 8 vCPU and 16 GB as the
  single-node baseline, at least 8 GB in memory-constrained setups (read 2026-11-30).

### Stay on GitHub

- Good, because nothing to run, and GitHub Actions' hosted runners are free for public
  repositories.
- Bad, because it is the hosted dependency this decision removes.

## More Information

Design decided before the build (2026-11-19 and 2026-11-20), to be written into its component
README when built:

- Latest stable, not the LTS line.
- Git on SSH port 22 at `git.d3strukt0r.dev` (DNS-only, Cloudflare's free plan does not proxy
  SSH) through a Traefik TCP entry point; the nodes' sshd moves to another port first, one node at
  a time.
- CI on any connected machine; every job in a throwaway VM, contributors' jobs never on a trusted
  runner, trusted jobs (signing, releases) in a separate scope -
  [0088](0088-ci-in-throwaway-vms.md). On the admin's Mac the VMs are Tart, whose FSL licence
  (source-available) was accepted as an exception to
  [0007](0007-self-sufficient-open-source.md)'s preference for open source, for internal CI
  (2026-11-20).
- SonarQube is not for prod (4 GiB and a privileged init container); home lab only, if at all.

Links:

- Forgejo: <https://forgejo.org/>, compared to Gitea: <https://forgejo.org/compare-to-gitea/>
- Forgejo Actions: <https://forgejo.org/docs/latest/user/actions/>
- Gitea: <https://about.gitea.com/>
- GitLab requirements: <https://docs.gitlab.com/install/requirements/>
