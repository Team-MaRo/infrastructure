# Cluster RBAC

## Purpose

Cluster-wide rights for people who log in to kubectl through Zitadel (Application
`cluster-rbac`, with the finalizer). How that login works - the everyday kubeconfig and the
break-glass admin certificate - is "`kubeconfig.yml`" in
[`ansible/README.md`](../../../ansible/README.md#kubeconfigyml); how the API server accepts
Zitadel's tokens is "Authentication: Zitadel's ID tokens" in
[`ansible/roles/k3s/README.md`](../../../ansible/roles/k3s/README.md#authentication-zitadels-id-tokens).

## Design

- **Rights come from `kubernetes/components/cluster-rbac/`**: the ClusterRoleBinding
  `zitadel-infra-admin` (`infra-admin.yaml`) binds group `zitadel:infra-admin` to
  `cluster-admin` - so the role `infra-admin` in Zitadel's project `Infrastructure` makes you
  cluster admin. RBAC that belongs to one app stays in that app's component.
- The API server prefixes every username and group from a Zitadel token with `zitadel:`, so
  these bindings can never match a built-in `system:` name.
- **Revoking**: Kubernetes never asks Zitadel whether a token is still good. A removed role or
  a deactivated user keeps working until the ID token expires; then the refresh fails. Deleting
  the binding ends it at once. The refresh token lapses after its idle and total limits in any
  case - a browser login comes back then. The lifetimes are the instance's
  (`zitadel_default_oidc_settings` in
  [`tofu/zitadel/policies.tf`](../../../tofu/zitadel/policies.tf)).

## Decisions

- [0014](../../../docs/adr/0014-zitadel-single-sign-on.md) One login for every tool: Zitadel
  instead of Keycloak, Authentik or Authelia
- [0061](../../../docs/adr/0061-two-kubeconfigs-break-glass.md) Access when the identity provider
  is down: Zitadel daily, a local break-glass login per system

## Runbooks

### Checking it

Logged in through Zitadel (context `d3strukt0r-prod`, "`kubeconfig.yml`" in
[`ansible/README.md`](../../../ansible/README.md#kubeconfigyml)):

```shell
kubectl --context d3strukt0r-prod auth whoami   # zitadel:<username>, group zitadel:infra-admin
```
