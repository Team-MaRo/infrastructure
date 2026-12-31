---
status: accepted
date: 2026-11-20
decision-makers: [D3strukt0r]
---

# Bot protection for every app's forms: one self-hosted Cap service instead of hosted or per-app captchas

## Context and Problem Statement

Public forms on the WordPress sites (comments, logins, checkout, contact forms) and on future
Symfony apps need protection against bots. The usual captchas (reCAPTCHA, hCaptcha, Cloudflare
Turnstile) are hosted services that see every visitor; per-app plugins solve it again for every
app.

How are forms protected against bots, across all apps?

## Decision Drivers

- One service for many tools, Symfony apps included (admin, 2026-11-20: "a self hosted captcha
  container that i could use for multiple tools would be nice").
- No hosted captcha ([0007](0007-self-sufficient-open-source.md)); no deeper coupling to
  Cloudflare than DNS ([AGENTS.md, "Design principles"](../../AGENTS.md#design-principles)).
- No personal data to a third party: a proof-of-work puzzle instead of tracking the visitor.

## Considered Options

- Cap (`capd`, a central server, Apache-2.0)
- ALTCHA
- mCaptcha
- Prosopo Procaptcha
- Hosted captchas (reCAPTCHA, hCaptcha, Turnstile, Friendly Captcha)
- Zero Spam (a WordPress-only plugin)

## Decision Outcome

Chosen option: "Cap", because it is one central proof-of-work captcha service: `capd` holds a
site key per app, the browser gets a web-component widget, and any backend checks the token with
a reCAPTCHA-style server-side verify call over HTTP. WordPress uses the plugin "Privacy CAPTCHA
for Cap", Symfony apps the verify call. Hosted captchas are out
([0007](0007-self-sufficient-open-source.md)). It replaces the earlier choice of Zero Spam, which
stays only as a fallback if the WordPress plugin does not hold up.

The admin confirmed Cap on 2026-11-24 after a code review and asked for full coverage, WPForms
included. On 2026-12-30 the admin set what that means: whatever someone can send without being
logged in gets the check, nothing after the login does.

### Consequences

- Good, because one service and one way of verifying for every app.
- Good, because visitors solve a small puzzle in the browser; nothing goes to a third party.
- Bad, because `capd` keeps its keys and secrets in Valkey: its settings come from a file in git
  since 4.0.20, but site keys can only be created in the dashboard, by hand.
- Bad, because its dashboard has one shared admin key and no Single Sign-On; it shares host and
  port with the public API, so only the public paths are routed openly and the rest goes behind
  oauth2-proxy ([0062](0062-login-gate-oauth2-proxy.md)).
- Bad, because one replica (settings are cached per pod) and images pushed by hand without CI
  provenance; v4 broke v3 formats.
- Bad, because the WordPress plugin is small (about 200 installs). A code review on
  2026-11-20 (Claude's, for the admin) found captcha bypasses and an uncovered WooCommerce Store
  API checkout; the admin reported them upstream, fixed in 1.8.2 and 1.9.0 (2026-11-25). WPForms
  support came with 1.10.0 (2026-12-08).
- Bad, because the plugin refuses a form without a token even while Cap is down; the chart lets it
  through then ([chart README, "Captcha"](../../kubernetes/charts/wordpress/README.md#captcha)).

## Pros and Cons of the Options

### Cap

- Good, because Apache-2.0, very active (capd 4.0.22 of 2026-11-28), a standalone server.
- Bad, because of the operational points above.

### ALTCHA

- Good, because MIT and active (v3.7.0 of 2026-11-20).
- Bad, because it is libraries embedded per app, with no central server except the commercial
  "Sentinel"; its WordPress plugin is proprietary and paywalls WooCommerce and WPForms -
  rejected.

### mCaptcha

- Good, because AGPL, a central server.
- Bad, because stale: last pushed 2025-10, last release 2024-03.

### Prosopo Procaptcha

- Good, because Apache-2.0 and self-hostable.
- Bad, because heavier to run.

### Hosted captchas

- Bad, because each is a hosted service that sees every visitor (Friendly Captcha's verify server
  too) - out under [0007](0007-self-sufficient-open-source.md). Private Captcha is under
  PolyForm Noncommercial - out as well.

### Zero Spam

- Good, because nothing to run.
- Bad, because WordPress only - no answer for Symfony apps.

## More Information

- Cap: <https://github.com/tiagozip/cap>, docs: <https://capjs.js.org/>
- Privacy CAPTCHA for Cap (WordPress): <https://github.com/zirkeldesign/privacy-captcha-for-cap>
- ALTCHA: <https://altcha.org/>
- mCaptcha: <https://github.com/mCaptcha/mCaptcha>
- Prosopo: <https://prosopo.io/>
- A proof-of-work gate for a whole site against scraping floods (Anubis) is a different tool,
  parked under the DNS and WAF research ([0033](0033-own-dns-eventually.md)).
