---
status: accepted
date: 2027-01-01
decision-makers: [D3strukt0r]
---

# Who did what on the cluster: the Kubernetes API's audit log, people completely and components hardly

## Context and Problem Statement

Nothing showed afterwards who had read a secret, opened a shell in a pod or deleted an object.
After a stolen laptop or login, nobody could have said what was taken. Since 2026-12-31 the
everyday login names a person and the admin certificate is for emergencies only
([0061](0061-two-kubeconfigs-break-glass.md)), so a log of the API's requests can tell people apart.

What does the cluster record about its use, and how long is it kept?

## Decision Drivers

- After a break-in, know what was read and changed.
- The cluster's components make nearly all of the requests (over 2 million a day on 2026-12-31);
  a log of everything would bury the few that matter and load Loki.
- No secret's value may end up in a log.

## Considered Options

- The API server's audit log: people completely, components only for shells and changes to secrets
  and access rights
- The same, with every read of a secret by a component
- Everything
- No audit log

## Decision Outcome

Chosen option: "people completely, components only for shells and changes to secrets and access
rights", decided 2026-12-31, because it answers the question above with a log a person can read.
It is built into Kubernetes, and Alloy, Loki and Grafana are there already.

- **Metadata only**: who, when, from where, which object, the result; never a request's or an
  answer's content.
- **Kept longer than every other log** (`retention_stream` in
  [`loki/values.yaml`](../../kubernetes/components/loki/values.yaml)), because a break-in is often
  noticed only weeks later.
- **Locked against deletion, for everyone** (decided 2027-01-01): Loki's whole bucket, in COMPLIANCE
  mode. The admin had wanted that someone can always delete
  ([0018](0018-backups-versioned-crosswise.md)), which stays the rule for backups; here the key that
  could lift a lock lies on the machine whose theft the log should survive, and the cost is small
  (about 1 GB for 30 days). Rather than a second copy in a locked bucket, which would need a job of
  its own; rather than for the audit log alone, since all logs share the bucket.
- **The break-glass certificate raises a critical alert** whenever it is used from outside the
  servers, since it should lie unused.

### Consequences

- Good, because a person's every action has a name, a time and an address.
- Good, because the admin and their coding agent, which use the same login, are told apart: the agent
  acts as `Claude`.
- Good, because the stolen admin certificate shows itself at its first use.
- Bad, because a shell is recorded only as opened, with its start command, not what is done in it;
  SSH, OpenBao and database logins are not in it at all.
- Bad, because a component's stolen token can read secrets unrecorded.
- Bad, because the lock covers only the first part of the audit log's retention; after it, whoever has
  the admin's rights can delete, and that can be undone for a few days.
- Bad, because they can also stop the recording on a server; `KubernetesAuditLogStopped` says so.
- Bad, because nobody can remove a secret or personal data from a log before the lock ends, and
  because ending the contract with Hetzner deletes everything, locked or not.

### Confirmation

Tried on 2027-01-01 in a throwaway k3s of the running version: a person's reads, shell, tunnel and
deletion, a refused stranger, a failed login and the certificate from outside were recorded, a
secret's value was nowhere in the file, and with a full disk the API went on answering.

The lock, the same day: in throwaway buckets, one of them at Hetzner, the storage's own admin could
neither delete a file nor shorten its lock, and after everything had been "deleted" and Loki's volume
was gone, every line came back.

## Pros and Cons of the Options

### Every read of a secret by a component too

- Good, because a stolen ServiceAccount token would show.
- Bad, because components read secrets about 85,000 times a day (2026-12-31); telling the unusual
  one apart needs a list of every usual reader, kept by hand.

### Everything

- Good, because nothing is missing.
- Bad, because of the volume above, several gigabytes a day.

### No audit log

- Good, because it costs nothing and k3s stays as it is.
- Bad, because the question after a break-in stays unanswered.

## More Information

- [`tofu/objectstorage/loki.tf`](../../tofu/objectstorage/loki.tf) - the lock and its times.
- [`ansible/roles/k3s/README.md`, "Audit log"](../../ansible/roles/k3s/README.md#audit-log) - the
  policy and the runbooks.
- [Kubernetes: auditing](https://kubernetes.io/docs/tasks/debug/debug-cluster/audit/)
