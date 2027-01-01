---
status: accepted
date: 2026-09-30
decision-makers: [D3strukt0r]
---

# Access when the identity provider is down: Zitadel daily, a local break-glass login per system

## Context and Problem Statement

k3s writes one kubeconfig onto each server, with a client certificate for
`CN=system:admin, O=system:masters`. Kubernetes' RBAC documentation says a member of that group
"bypasses all RBAC rights checks and will always have unrestricted superuser access, which
cannot be revoked by removing RoleBindings or ClusterRoleBindings". The same question comes up
for every UI on the cluster (Argo CD, Grafana, OpenBao, zot, Matomo, RabbitMQ, the WordPress
sites): they log in through Zitadel ([0014](0014-zitadel-single-sign-on.md)), which itself runs
on the cluster.

How does the admin reach the cluster and its UIs every day, and how when Zitadel is down?

The two kubeconfigs exist since 2026-09-30; before, the admin certificate was the only one.

## Decision Drivers

- Everyday access should be an identity that can be limited and revoked.
- Zitadel runs on the cluster it guards: a broken cluster or a broken Zitadel must not lock the
  admin out.
- The admin certificate cannot be limited by any RBAC.

## Considered Options

- Two kubeconfigs: Zitadel every day, the admin certificate as break-glass
- The admin certificate every day
- Zitadel only

## Decision Outcome

Chosen option: "two kubeconfigs", because no RBAC can limit the admin certificate, so everyday
access is a second identity rather than policy against this one, and the certificate keeps
working when Zitadel is down.

- **`d3strukt0r-prod`**, every day: logs in through the browser with kubelogin (PKCE, public
  client, tokens in the macOS keychain); the file holds no credential. The API server checks
  Zitadel's ID tokens itself, usernames and groups prefixed `zitadel:` so no token can name a
  `system:` identity ([`ansible/roles/k3s/README.md`,
  "Authentication: Zitadel's ID
  tokens"](../../ansible/roles/k3s/README.md#authentication-zitadels-id-tokens)); rights come from
  Zitadel's role `infra-admin`
  ([`kubernetes/components/cluster-rbac/README.md`](../../kubernetes/components/cluster-rbac/README.md)).
- **`d3strukt0r-prod-admin`**, break-glass: the k3s admin certificate, kept only in 1Password and
  never on a workstation, since it cannot be revoked (user decision 2026-12-31; until then it lay in
  `~/.kube` and served as the everyday login). `ansible/kubeconfig.yml` puts it there and again
  before it expires
  ([`ansible/README.md`, "`kubeconfig.yml`"](../../ansible/README.md#kubeconfigyml)).
- **An agent works under a name of its own** (2027-01-01): a second context with the same login that
  acts as `Claude`, with the rights to read and to run commands in pods
  ([`kubernetes/components/cluster-rbac/README.md`](../../kubernetes/components/cluster-rbac/README.md)).
- **Every UI keeps a way in without Zitadel**, described in its README: a local admin account
  with its password in 1Password (Argo CD, Grafana, Matomo, zot, a break-glass administrator per
  WordPress site), OpenBao's root token, RabbitMQ's generated admin user, and a port-forward
  where the public route itself depends on the login gate.

### Consequences

- Good, because a person's cluster access is revoked in Zitadel, without touching a certificate.
- Good, because no outage of Zitadel, oauth2-proxy or the ingress can lock the admin out.
- Bad, because every system has a second, password-based way in whose secret must be kept and
  rotated in 1Password.
- Bad, because the admin certificate expires after a year in 1Password (k3s renews it
  only on the node), so `kubeconfig.yml` has to be re-run.
- Bad, because a command can stop and wait for a browser login once the refresh token has lapsed,
  an agent's shell included. AGENTS.md requires every `kubectl` command to name its context, since
  the admin's current context may be another cluster.

## Pros and Cons of the Options

### The admin certificate every day

- Good, because one file, no identity provider in the path.
- Bad, because it bypasses RBAC and cannot be revoked short of rotating the cluster's client CA.

### Zitadel only

- Good, because one way in to keep track of.
- Bad, because Zitadel runs on the cluster: when it or its database fails, nobody can log in to
  repair it.

### Considered by the research for this record (researched 2026-11-30 for this record)

- **Pinniped** (Apache-2.0, v0.48.0 released 2026-11-13): federates external identity providers
  into a cluster without configuring the API server. Here the API server's structured
  authentication configuration (GA in Kubernetes 1.34) does the same with one file and no extra
  component.

## More Information

- Kubernetes RBAC, "Default roles and role bindings" (`system:masters`):
  https://kubernetes.io/docs/reference/access-authn-authz/rbac/
- Structured authentication configuration:
  https://kubernetes.io/docs/reference/access-authn-authz/authentication/#using-authentication-configuration
- kubelogin (Apache-2.0, v1.36.5 released 2026-11-29): https://github.com/int128/kubelogin
- k3s certificate rotation: https://docs.k3s.io/cli/certificate
- Pinniped: https://pinniped.dev/
