---
status: accepted
date: 2026-10-23
decision-makers: [D3strukt0r]
---

# Counting visitors without Google: one Matomo instance for every site

## Context and Problem Statement

The WordPress sites counted their visitors with Google Analytics: every visit went to Google. A
shop also needs its sales counted.

What counts the sites' visitors?

## Decision Drivers

- Data privacy: no Google at all, and no external service for visitor data (admin, 2026-11-30;
  "get rid of Google entirely", 2026-10-24).
- Self-hosted, open source preferred, source access the minimum
  ([0007](0007-self-sufficient-open-source.md)).
- E-commerce figures for the shop, and the Google Analytics history kept.
- Each site's owner sees their own sites, logging in through Zitadel
  ([0014](0014-zitadel-single-sign-on.md)).

## Considered Options

- Matomo, one instance for all sites
- Plausible Community Edition (researched 2026-11-30 for this record)
- Umami (researched 2026-11-30 for this record)
- Keep Google Analytics

Alternatives to Matomo were not weighed: the admin only knew Matomo (the admin, 2026-11-30). The
others are listed as researched for this record.

## Decision Outcome

Chosen option: "Matomo, one instance", built on 2026-10-23, because it keeps visitor data on the
cluster and does what Google Analytics did for the sites.

- **One instance** at `matomo.d3strukt0r.dev` for every site and owner, each owner seeing only
  their own sites through roles in Zitadel (RebelOIDC plugin).
- **Cookieless unless the visitor agrees**: everyone is counted without cookies; whoever allows
  statistics in the site's consent banner gets Matomo's cookies.
- **From the site's own address**: the tracker loads and reports through the site's nginx, so ad
  blockers' lists of Matomo's paths do not apply and no third-party host appears.
- **Orders from the server**, so a sale is counted even when the browser blocks the tracker.
- **The Google Analytics history imported** (2026-10-24), then every Google Analytics property
  moved to the trash for deletion.

The design is in [`kubernetes/components/matomo/README.md`](../../kubernetes/components/matomo/README.md)
and the chart's "Web analytics" section
([`kubernetes/charts/wordpress/README.md`](../../kubernetes/charts/wordpress/README.md#web-analytics)).

### Consequences

- Good, because visitor data stays on the cluster, in the shared MariaDB
  ([0016](0016-central-shared-databases.md)).
- Good, because one instance serves every site and owner.
- Bad, because Matomo is PHP and MariaDB with nightly archiving - heavier than the lighter
  tools below.
- Bad, because the Zitadel login rests on a third-party plugin (RebelOIDC) whose Matomo 6 support
  was missing on 2026-11-24; Matomo 6 waited for it (decided that day) until RebelOIDC 6.0 came
  on 2026-12-08, and every new major waits the same way.

## Pros and Cons of the Options

### Plausible Community Edition

- Good, because light, cookieless by design, AGPL-3.0.
- Bad, because the self-hosted edition lacks e-commerce revenue goals, funnels and SSO, which stay
  in the hosted product; it needs ClickHouse.

### Umami

- Good, because light, MIT, cookieless, PostgreSQL.
- Bad, because no e-commerce tracking comparable to Matomo's and no Google Analytics import.

### Google Analytics

- Good, because nothing to run.
- Bad, because visitor data goes to Google - the reason for the change.

## More Information

- Matomo: <https://matomo.org/> (GPL-3.0; 6.0.0 released 2026-11-23)
- RebelOIDC: <https://github.com/Digitalist-Open-Cloud/Matomo-Plugin-RebelOIDC>
- Google Analytics Importer: <https://plugins.matomo.org/GoogleAnalyticsImporter>
- Plausible CE: <https://github.com/plausible/community-edition>; what CE leaves out (revenue
  goals, funnels, SSO): <https://plausible.io/self-hosted-web-analytics>
- Umami: <https://umami.is/docs>
