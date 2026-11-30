---
status: accepted
date: 2026-11-24
decision-makers: [D3strukt0r]
---

# Where redirects live: with the app they lead to, always temporary

## Context and Problem Statement

Several names only redirect: spare domains to the admin's main domain, an old site's former names
to its current address, the old name of a tool that moved onto the cluster. The first such
redirects (2026-11-06) got a component of their own, `domain-redirects`. When the Web Center text
converter moved onto the cluster on 2026-11-24, its old name needed a redirect too, and the
question came up where that one belongs.

Where do redirects live, and are they permanent or temporary?

## Decision Drivers

- Everything about an app stays in one folder ([0052](0052-app-objects-in-app-component.md)):
  removing an app removes its redirects with it.
- A redirect can be taken back: a domain may serve something of its own later.

## Considered Options

- Each app's redirects in its own component; `domain-redirects` only for targets outside the
  cluster; always 302
- All redirects in `domain-redirects`
- Permanent redirects (301 or 308)

## Decision Outcome

Chosen option: "each app's redirects in its own component, always 302" (the admin, 2026-11-24):

- An app's former or extra names that redirect to it are a Middleware and an Ingress in its own
  component (`components/weleda-webcenter-text-export/redirect.yaml`).
- [`kubernetes/components/domain-redirects`](../../kubernetes/components/domain-redirects/README.md)
  holds only redirects to targets **outside** the cluster; once such a target moves onto the
  cluster, its redirects move into its component.
- **Temporary (302)**: browsers keep a permanent redirect forever, and a domain such as `d3st.dev`
  may serve something of its own later.

Traefik answers the redirect itself (a `redirectRegex` Middleware), so no pod is involved, with
`cloudflare-only` first like every proxied route ([0015](0015-cloudflare-only-and-upload-scan.md)), and a certificate of its own so Cloudflare's
SSL scan can move the zone off `flexible` ([`kubernetes/components/traefik/README.md`,
"Decisions"](../../kubernetes/components/traefik/README.md#decisions)).

### Consequences

- Good, because an app's names, redirects included, are found and removed in one place.
- Good, because any redirect can be changed or dropped without visitors' browsers holding on to it.
- Bad (researched 2026-11-30 for this record), because a 302 tells search engines the move is
  temporary; the old name may stay in their index longer.
- Bad, because a redirect whose target moves onto the cluster has to be moved between components.

## Pros and Cons of the Options

### All redirects in `domain-redirects`

- Good, because every redirect in one list.
- Bad, because an app's names are split over two components, and removing the app leaves its
  redirects behind.

### Permanent redirects (301 or 308)

- Good (researched 2026-11-30 for this record), because browsers and search engines take the move
  as final and skip the hop next time.
- Bad, because browsers cache them without expiry; a mistake or a later change cannot be taken
  back for visitors who saw it.

## More Information

- MDN, redirections in HTTP (permanent vs temporary, caching):
  https://developer.mozilla.org/en-US/docs/Web/HTTP/Guides/Redirections
- Google Search on redirects (301/308 vs 302/307):
  https://developers.google.com/search/docs/crawling-indexing/301-redirects
- Traefik `redirectRegex` middleware:
  https://doc.traefik.io/traefik/reference/routing-configuration/http/middlewares/redirectregex/
