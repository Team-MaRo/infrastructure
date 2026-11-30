---
status: accepted
date: 2026-09-25
decision-makers: [D3strukt0r]
---

# Keeping private things out of a public GitOps repository: a private sibling synced by the same Argo CD

## Context and Problem Statement

This repository is public. Most of what it holds may be: the cluster's design, its manifests,
its runbooks. Some things may not - certain zones, apps and names, and personal data such as a
home address or last names. Argo CD deploys from git ([0004](0004-gitops-with-argo-cd.md)), so
whatever runs on the cluster has to be in some repository it can read.

Where does what must not be public live, and how does it reach the cluster?

The private repository was started on 2026-09-25; on 2026-10-03 Argo CD began deploying from it,
and the public repository may since name the private one, but never what is in it.

## Decision Drivers

- Public by default: the repository is meant to be read.
- What must not be public stays out of the public repository's files, history and commit
  messages.
- Both must deploy the same way, through Argo CD.

## Considered Options

- A public repository and a private sibling repository, both synced by the same Argo CD
- Everything in one private repository - not weighed by the admin; listed for this record
  (2026-11-30)
- Encrypted files in the public repository - not weighed by the admin; researched 2026-11-30 for
  this record
- Local, gitignored files

## Decision Outcome

Chosen option: "a public repository and a private sibling, both synced by the same Argo CD".

- **The split**: what must not be public goes into the private repository
  `Team-MaRo/infrastructure-private`. The public repository names that repository (the
  Application `private`, its read token in `argocd-integrations`, the webhook) but never what is
  in it.
- **How it reaches the cluster**: the public `root` deploys the Application `private`
  ([`kubernetes/clusters/prod/private.yaml`](../../kubernetes/clusters/prod/private.yaml)), which
  syncs the private repository's cluster directory with a read-only token
  ([`kubernetes/components/argocd-integrations/README.md`](../../kubernetes/components/argocd-integrations/README.md)).
  Like `root` it carries no finalizer.
- **Public includes certificates**: Certificate Transparency logs publish every name in a
  certificate, so a certificate or a DNS record never mixes a private name with a public one.
- **Personal data**: no home address or last names on public pages or in the repository unless a
  law clearly requires it; where an address is a configuration value (the admin IPs allowed to
  reach the API), it stays in a gitignored tfvars file.
- Before every public commit, the admin and the agents check the staged content for private
  names by hand. It is a manual habit: no automated check is built.

### Consequences

- Good, because the public repository can be shared and read as it is.
- Good, because private apps are deployed, pruned and self-healed exactly like public ones.
- Bad, because a mistake is expensive: anything pushed has to be removed from the whole history
  and force-pushed, and may already have been copied.
- Bad, because runbooks and examples in shared charts cannot list the sites by name; they read
  them from the cluster instead.
- Bad, because a yearly read token for the private repository has to be renewed by hand.

## Pros and Cons of the Options

### Everything in one private repository

- Good, because nothing can leak by a wrong commit.
- Bad, because nothing could be shared or read publicly. The main repository is public because
  the admin likes open source and wants no security by obscurity (the admin, 2026-11-30).

### Encrypted files in the public repository (researched 2026-11-30 for this record)

- Good, because one repository: SOPS or git-crypt encrypt chosen files or values, and Argo CD can
  decrypt with a plugin.
- Bad, because file names, structure and commit messages stay public, and a key that ever leaks
  opens the whole history.

### Local, gitignored files

- Good, because simple.
- Bad, because neither versioned nor deployable by Argo CD.

## More Information

- [`kubernetes/components/argocd/README.md`, "How
  quickly a push
  arrives"](../../kubernetes/components/argocd/README.md#how-quickly-a-push-arrives) - the same
  webhook for both repositories
- GitHub, removing sensitive data from a repository:
  https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/removing-sensitive-data-from-a-repository
- Certificate Transparency: https://certificate.transparency.dev/
- SOPS: https://getsops.io/, git-crypt: https://github.com/AGWA/git-crypt
- Argo CD private repositories:
  https://argo-cd.readthedocs.io/en/stable/user-guide/private-repositories/
