---
status: accepted
date: 2026-09-30
decision-makers: [D3strukt0r]
---

# Deleting an app from git: the Argo CD finalizer only where its data lives elsewhere

## Context and Problem Statement

Argo CD deploys everything on the cluster from git ([0004](0004-gitops-with-argo-cd.md)): the
`root` Application syncs `kubernetes/clusters/<name>/`, one Application per file. Deleting such a
file removes the Application. Whether that also deletes what the Application deployed is decided
by one finalizer, `resources-finalizer.argocd.argoproj.io`, per Application: with it, Argo CD
deletes everything the app deployed; without it, only the Application object goes, and its
resources keep running, untracked.

What happens to an app's resources when its file is deleted from git?

How Argo CD itself is installed and run is in
[`kubernetes/components/argocd/README.md`,
"Decisions"](../../kubernetes/components/argocd/README.md#decisions).

## Decision Drivers

- A file deleted by mistake must not take data with it.
- As little manual care as necessary ([0008](0008-as-little-manual-care-as-possible.md)):
  removing an app should not leave its resources behind where nothing is lost by deleting them.

## Considered Options

- The finalizer only on apps whose data lives elsewhere or does not matter
- The finalizer on every Application
- No finalizer anywhere

## Decision Outcome

Chosen option: "the finalizer only on apps whose data lives elsewhere or does not matter"
(2026-09-30).

- **On** apps whose data is in a shared database, Object Storage, or nowhere that matters.
- **Never on an app that brings CRDs**: deleting a CRD deletes every object of its kind - the
  PostgreSQL operator's app would take the database `Cluster` with it.
- **Never on an app with a volume**: a mistakenly deleted file must not take its data along.
- **Never on the foundation** (the root Applications, Argo CD, the CSI driver, Traefik, CoreDNS)
  and **never on the priority classes**: a pod naming a class that does not exist is refused.
- An app with the finalizer brings its own `namespace.yaml`, since Argo CD never deletes a
  namespace it created through `CreateNamespace`.
- An app's database objects in the shared databases stay when it goes: CloudNativePG retains
  them by default, and a MariaDB app's objects set `cleanupPolicy: Skip`.

The lists of apps on each side are in
[`kubernetes/components/argocd/README.md`,
"Pruning and the
finalizer"](../../kubernetes/components/argocd/README.md#pruning-and-the-finalizer), and AGENTS.md.

### Consequences

- Good, because a mistakenly deleted file cannot delete a database or a CRD with every object of
  its kind.
- Good, because removing a stateless app removes all of it, namespace included.
- Bad, because an app without the finalizer leaves its resources running, untracked, when its
  file is deleted - removing them is a manual step.
- Bad, because every new app needs the decision made for it, and a wrong side is only noticed
  when the file is deleted.

## Pros and Cons of the Options

The admin weighed no alternative to the chosen option; the two below were listed when this record
was written (2026-11-30).

### The finalizer on every Application

- Good, because deleting a file always cleans up completely.
- Bad, because one mistaken deletion of an operator's or a database's file deletes data.

### No finalizer anywhere

- Good, because nothing is ever deleted by removing a file.
- Bad, because every removal leaves resources behind that have to be found and deleted by hand.

## More Information

- App deletion and the finalizer: https://argo-cd.readthedocs.io/en/stable/user-guide/app_deletion/
