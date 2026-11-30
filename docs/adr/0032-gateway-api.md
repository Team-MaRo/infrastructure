---
status: proposed
date: 2026-11-24
decision-makers: [D3strukt0r]
---

# Routing after Ingress was frozen: Gateway API with ListenerSet

## Context and Problem Statement

Traefik routes the cluster's HTTP traffic from Ingress objects (and a few Traefik IngressRoutes);
cert-manager creates each app's certificate from an Ingress annotation. Kubernetes has frozen the
Ingress API - stable and not deprecated, but no longer developed - and recommends the Gateway API
instead.

Should the routes move to the Gateway API, and how?

## Decision Drivers

- Stay on the API Kubernetes develops, without urgency: Ingress is frozen, not deprecated.
- Each app keeps its own HTTPS listener and certificate in its own namespace; one app's bad
  certificate must not break another's.
- Routes still pass the `cloudflare-only` chain, enforced by Kyverno
  ([0015](0015-cloudflare-only-and-upload-scan.md)).
- Keep k3s's bundled Traefik and the CRDs k3s ships ([0034](0034-k3s-bundled-traefik-coredns.md)).

## Considered Options

- Gateway API with ListenerSet: one shared Gateway, each app's listener and certificate in its
  namespace
- Gateway API without ListenerSet: every hostname a listener on the central Gateway, a
  ReferenceGrant per app
- Stay on Ingress

## Decision Outcome

Chosen option: "Gateway API with ListenerSet", Claude's suggestion, which the admin took on
2026-11-24 ("yes we'll do it"). Ingress is frozen, not deprecated, so there is no urgency; with
ListenerSet each app keeps its own HTTPS listener and Certificate in its namespace, attached to one
shared Gateway.

All routes move to HTTPRoute, and Traefik's Ingress provider is switched off at the end.

It waits for Traefik 3.8 (the first release with ListenerSet, 2026-11-23) and k3s v1.37.3, which
brings the Gateway API CRDs v1.7 that Traefik 3.8 requires, and the Traefik chart's RBAC for
ListenerSets. The CRDs belong to k3s; they are not taken over (2026-11-24).

### Consequences

- Good, because routing features come natively (redirects as a filter, method and query matches,
  exact paths) instead of Traefik-specific annotations.
- Good, because a certificate error stays in its own app's listener.
- Bad, because every route is rewritten - own manifests, the WordPress chart, third-party charts
  (their HTTPRoute values or our own manifests) - and Kyverno's route policy extended to
  HTTPRoutes.
- Bad, because cert-manager cannot create the certificates from the Gateway in another namespace
  and its ListenerSet support is alpha: each app writes its Certificate explicitly.
- Bad, because the Traefik upgrade to 3.8 has to pass the upload-scan plugin's tests first.

## Pros and Cons of the Options

### Gateway API with ListenerSet

- Good, because listeners are delegated per namespace, as Ingress did per object.
- Bad, because ListenerSet is new in Traefik (3.8) and needs Gateway API v1.7.

### Gateway API without ListenerSet

- Good, because it works with what the cluster already has.
- Bad, because every hostname is a listener in the one central Gateway, with a ReferenceGrant
  per app, and one bad `certificateRef` blanks its whole listener.

### Stay on Ingress

- Good, because nothing to do; Kubernetes "has no plans to remove Ingress".
- Bad, because it gets no new features, and controllers are moving away from it: ingress-nginx
  was retired and its repository archived in 2026 (researched 2026-11-30 for this record).

## More Information

Plan agreed 2026-11-24 (to be written into the Traefik README when built): Traefik 3.8 first,
then phase 0 (provider on, our own Gateway in `kubernetes/components/traefik`), phase 1 a pilot
on Gatus, phase 2 our own routes and the WordPress chart, phase 3 third-party charts, phase 4
Ingress provider off - one phase per commit.

Links:

- Kubernetes, Ingress frozen: <https://kubernetes.io/docs/concepts/services-networking/ingress/>
- Gateway API: <https://gateway-api.sigs.k8s.io/>; ListenerSet (GEP-1713):
  <https://gateway-api.sigs.k8s.io/geps/gep-1713/>
- Traefik Kubernetes Gateway provider:
  <https://doc.traefik.io/traefik/routing/providers/kubernetes-gateway/>
- Traefik v3.8.0 release: <https://github.com/traefik/traefik/releases/tag/v3.8.0>
- ingress-nginx retirement: <https://kubernetes.io/blog/2025/11/11/ingress-nginx-retirement/>
- Current setup: [`kubernetes/components/traefik/README.md`](../../kubernetes/components/traefik/README.md)
