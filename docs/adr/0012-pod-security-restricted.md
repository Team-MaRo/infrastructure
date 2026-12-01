---
status: accepted
date: 2026-09-26
decision-makers: [D3strukt0r]
---

# What a pod may do: the restricted Pod Security Standard, enforced by the API server

## Context and Problem Statement

The cluster runs infrastructure components and apps that are not all ours: WordPress, Matomo,
Zitadel and others come as upstream images. A container that runs as root, keeps its
capabilities or can escalate its privileges turns a bug in the app into a foothold on the node,
and from there on every other app on it.

How much may a pod do, and what enforces it so that a forgotten setting cannot slip through?

## Decision Drivers

- Restrict as much as possible, in layers: no single measure is trusted alone.
- The target is rootless containers - the wish behind it was Podman's rootless property.
- The enforcement must not depend on a component that can be down.
- Exceptions must stay possible for infrastructure that genuinely needs more, and visible in one
  reviewed place.

## Considered Options

- Pod Security Admission (built into the API server) at `restricted`, cluster-wide, with an
  exemption list
- Pod Security Admission at `baseline`
- A policy engine (Kyverno) enforcing the same rules
- Rootless k3s (the whole cluster runs without root on the host)

## Decision Outcome

Chosen option: "Pod Security Admission at `restricted`, cluster-wide", from the start
(2026-09-26, before the first app), because it is the strictest of Kubernetes' standards and the
API server enforces it itself.

- **Restricted** means for every container: `runAsNonRoot`, `allowPrivilegeEscalation: false`,
  `capabilities.drop: [ALL]` (only `NET_BIND_SERVICE` may come back), `seccompProfile:
  RuntimeDefault`, and no host namespaces, host paths or privileged mode. A pod that misses one
  is refused at creation, with the reasons in the error.
- **It is one layer of several.** Kyverno adds its own policies on top (allowed registries,
  routes only through Cloudflare); the nodes are hardened by cloud-init (SSH, fail2ban) and
  Ansible (kernel modules nothing needs are never loaded, `sctp` first - the restricted standard
  cannot stop a process from making the kernel load a module); pod traffic between nodes is
  encrypted ([0035](0035-wireguard-pod-network.md)).
- **Exceptions are a mechanism, not a state written here.** Infrastructure that needs more than
  the restricted standard goes onto the exemption list (`k3s_psa_exempt_namespaces`) in the
  commit that deploys it. An app goes there only as a temporary exception, with its reason and
  its end written next to the entry. A namespace label (`pod-security.kubernetes.io/enforce:
  baseline`) can loosen one namespace too, but is discouraged: every exception should stay on
  the one reviewed list.
- **Rootless inside the pods, not rootless k3s.** Where an app needs root inside its container,
  per-pod user namespaces (`hostUsers: false`) are the way to get there: since policy version
  1.35 the restricted level lets such a pod run as root without a feature gate (`runAsNonRoot`
  and `runAsUser` are not checked; the gate `UserNamespacesPodSecurityStandards` that relaxed
  them before was removed in 1.35), while every other restricted rule still applies. That holds
  as long as `psa.yaml` enforces version `latest` and no namespace pins an older one.

### Consequences

- Good, because a missing security setting fails loudly at deploy time instead of running.
- Good, because the API server cannot be down while pods are being created, so the check cannot
  be skipped.
- Bad, because many upstream charts need `securityContext` added or images swapped for rootless
  variants before they run.
- Bad, because an image that only runs as root needs an exception or a rebuild.

### Confirmation

The API server refuses a non-compliant pod (`psa.yaml`, written by the k3s role); `audit` and
`warn` are `restricted` too. A namespace on the exemption list is not evaluated at all - no
refusal, no warning, no audit entry - so an exemption hides its violations entirely, which is
why each one needs a reason and an end.

## Pros and Cons of the Options

### Pod Security Admission at `restricted`

- Good, because built in: no extra component, no webhook.
- Good, because it cannot fail open.
- Bad, because it can only refuse, never fix a pod, and knows only the three fixed levels.

### Pod Security Admission at `baseline`

- Good, because more upstream images run unchanged.
- Bad, because it allows root and keeps the default capabilities - far from the rootless target.

### Kyverno enforcing the same rules

- Good, because policies can mutate (add a missing `seccompProfile`) and have exceptions per
  workload.
- Bad, because a webhook policy is only as available as Kyverno. This repo's Kyverno policies run
  with `failurePolicy: Ignore`, so pods still start while Kyverno is down - which means they
  fail open. Kyverno's own default is `Fail`, which instead blocks every change while it is down
  (researched 2026-11-30 for this record). Either way, it is a second layer, not the base.

### Rootless k3s

- Good, because even the cluster's own processes would run without root on the host.
- Bad, because k3s's `--rootless` mode is experimental and multi-node rootless clusters are
  unsupported per its docs - a single-node mode, not an option for three servers.

## More Information

- How it is configured, and the exemption list: "Pod Security admission" in
  [`ansible/roles/k3s/README.md`](../../ansible/roles/k3s/README.md#pod-security-admission); per-pod
  user namespaces in ["Two flags the install has to set up
  front"](../../ansible/roles/k3s/README.md#two-flags-the-install-has-to-set-up-front) there.
- Kyverno's policies and their `failurePolicy`:
  [`kubernetes/components/kyverno/README.md`](../../kubernetes/components/kyverno/README.md).
- Node hardening: [`cloud-init/README.md`](../../cloud-init/README.md),
  [`ansible/roles/kernel_modules/README.md`](../../ansible/roles/kernel_modules/README.md).
- [Pod Security Standards](https://kubernetes.io/docs/concepts/security/pod-security-standards/),
  [Pod Security Admission](https://kubernetes.io/docs/concepts/security/pod-security-admission/),
  [User namespaces](https://kubernetes.io/docs/concepts/workloads/pods/user-namespaces/)
- [k3s rootless mode (experimental)](https://docs.k3s.io/advanced#running-k3s-with-rootless-mode-experimental),
  [k3s CIS hardening guide](https://docs.k3s.io/security/hardening-guide)
- [Kyverno policy settings, `failurePolicy`](https://kyverno.io/docs/writing-policies/policy-settings/)
