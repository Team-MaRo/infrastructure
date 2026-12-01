---
status: accepted
date: 2026-09-30
decision-makers: [D3strukt0r]
---

# Rarely used apps holding memory: scale to zero with KubeElasti, which holds the first request

## Context and Problem Statement

Some apps are used rarely - a converter, an old site, a tool opened once a week - yet each holds
its memory requests on the small nodes all day ([0011](0011-memory-sizing.md)). Scaling such an
app to zero frees that memory, but the first request after a pause must still get a real answer,
including requests from API clients and not only from browsers.

How can a rarely used app sleep without breaking the clients that wake it?

## Decision Drivers

- The first request is answered by the app itself, not by a waiting page - API clients must not
  break.
- Small footprint: the sleeping machinery must not cost what the sleeping apps save.
- Works with Traefik and with Argo CD's self-heal.

## Considered Options

- KubeElasti
- Sablier
- KEDA's HTTP add-on
- Knative Serving

## Decision Outcome

Chosen option: "KubeElasti", because it **holds** the first request until the app is ready and
answers with the real response, while Sablier on Kubernetes can only answer the first request with
an HTML waiting page, which breaks API clients (the admin, 2026-09-30). KEDA's HTTP add-on and
Knative were rejected as too heavy.

It was proven the same day with a throwaway app: asleep after 275 s idle, the first request
through Traefik held and answered after 3.1 s, Argo CD stayed Synced. The operator and resolver
use about 24 and 12 MiB
([`kubernetes/components/kubeelasti/README.md`](../../kubernetes/components/kubeelasti/README.md)).

**Apps only, never infrastructure**: an app that is a candidate is checked when it moves onto the
cluster; infrastructure components stay awake.

### Consequences

- Good, because an idle app holds no memory, and wakes in seconds for any client.
- Good, because the app's Service is never changed and its Deployment has no `replicas` in git, so
  Argo CD and KubeElasti do not fight.
- Bad, because each sleeping app needs four pieces in its component (Service annotation, a header
  Middleware, the ElastiService, a health check that does not wake it) - Traefik skips the
  resolver's endpoints otherwise (KubeElasti#285, open).
- Bad, because pre-1.0 and from one vendor, with no commit for weeks at the time of adoption; in
  0.1.30 deleting an ElastiService while its app sleeps leaves the app at zero. HTTP only, and
  only a Service's first port while asleep.
- Bad, because the first request waits for the app to start.

## Pros and Cons of the Options

### Sablier

- Good, because light, and works with Traefik as a plugin.
- Bad, because on Kubernetes the first request gets an HTML waiting page, which breaks API
  clients. Researched 2026-11-30 for this record: its Traefik plugin's blocking strategy (which
  would hold the request) is documented as not supported on Kubernetes.

### KEDA's HTTP add-on

- Good, because part of the widely used KEDA project; scales 0-to-N, not only 0-to-1.
- Bad, because beta, with an interceptor proxy permanently in front of every app, about
  200-350 MiB.
- Researched 2026-11-30 for this record: the add-on is described as beta, maintained by the
  community rather than KEDA's core maintainers.

### Knative Serving

- Good, because mature scale-to-zero with request buffering.
- Bad, because far heavier: its own serving layer and networking layer, and apps become Knative
  Services instead of plain Deployments.

## More Information

- KubeElasti: https://github.com/truefoundry/KubeElasti (CNCF Sandbox since 2026-01;
  https://www.cncf.io/projects/kubeelasti/)
- Health checks that do not wake services (`probeResponse`):
  https://www.cncf.io/blog/2026/07/29/your-kubernetes-health-checks-are-accidentally-waking-your-services-heres-the-fix/
- Sablier: https://github.com/sablierapp/sablier
- KEDA HTTP add-on: https://github.com/kedacore/http-add-on
- Knative Serving: https://knative.dev/docs/serving/
