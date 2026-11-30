---
status: proposed
date: 2026-11-19
decision-makers: [D3strukt0r]
---

# Inspecting requests without depending on Cloudflare: Coraza with the Core Rule Set, report-only first

## Context and Problem Statement

The sites include WordPress with many plugins, and outdated plugins are a common way in. On
2026-11-19 the only web application firewall is Cloudflare's: the Free plan's managed ruleset, on
by default on every zone, which also got rules against PHP2Shell on 2026-10-21. It works only
for names behind Cloudflare's proxy, and the cluster is meant not to depend on Cloudflare beyond
DNS ([0007](0007-self-sufficient-open-source.md), [0033](0033-own-dns-eventually.md)).

Should the cluster inspect requests for attacks itself, and how is it introduced without breaking
the sites?

## Decision Drivers

- Attacks in request content (SQL injection, XSS, exploits of known plugin holes) blocked before
  the app.
- Open source, stays if DNS leaves Cloudflare.
- No false positives on real use: WordPress' block editor, WooCommerce, HTML in posts.

## Considered Options

- Coraza with the OWASP Core Rule Set as a Traefik plugin in the `cloudflare-only` chain, staged
- Only Cloudflare's managed ruleset
- ModSecurity in front of the sites (researched 2026-11-30 for this record)

## Decision Outcome

Chosen option: "Coraza with the OWASP Core Rule Set in the `cloudflare-only` chain, staged"
(the admin, 2026-11-19), because it is open source and stays if DNS leaves Cloudflare:

1. **Report-only on one site first**, measuring false positives.
2. **Then decide** blocking and the rollout per site from what step 1 found.

Weeks of report-only and per-site tuning are expected, as with the upload scan
([0015](0015-cloudflare-only-and-upload-scan.md)).

What it is for, and what not:

- **For** attacks in request content. CRS rule 930130 blocks the probes for secret and leftover
  files (`.env`, `.git/`, backups); it does not block requests to paths that merely do not exist
  (checked 2026-11-24).
- **Not** against HTTP floods: a flood of ordinary requests passes every rule, and the rules add
  CPU per request under load.
- **Only a stopgap** against holes in the runtime such as PHP2Shell: generic rules have no
  reliable defence there; only patching closes them.

### Consequences

- Good, because known attack patterns are refused at Traefik for every app, whatever its own
  defences, and it keeps working if Cloudflare's proxy goes.
- Bad, because false positives on WordPress are certain and need tuning per site; a real asset can
  look like a probe (a converter's `/assets/.env`).
- Bad, because CPU and memory per request in Traefik.

## Pros and Cons of the Options

### Only Cloudflare's managed ruleset

- Good, because already on, nothing to run or tune.
- Bad, because only behind Cloudflare's proxy, and gone if the proxy goes.

### ModSecurity (researched 2026-11-30 for this record)

- Good, because the reference engine for the Core Rule Set.
- Bad, because it would need an nginx or Apache in front of the sites or as Traefik's ForwardAuth;
  ModSecurity reached its end of life at Trustwave in 2024 and continues under OWASP.

Researched 2026-11-30 for this record: Coraza is an OWASP project (Apache-2.0) that reads
ModSecurity's rule language. For Traefik it runs as a WebAssembly plugin
(`coraza-http-wasm-traefik`); community reports describe high memory use with the full Core Rule
Set loaded, and Traefik's own commercial WAF claims to be far faster than the plugin - to be
measured in step 1.

## More Information

- Coraza: https://coraza.io/ (https://github.com/corazawaf/coraza)
- Coraza for Traefik: https://github.com/jcchavezs/coraza-http-wasm-traefik
- OWASP Core Rule Set: https://coreruleset.org/
- Traefik and Coraza (vendor's view):
  https://traefik.io/blog/exploring-traefiks-waf-integration-and-how-to-make-it-23x-faster
- Memory with the plugin: https://community.traefik.io/t/traefik-v3-coraza-waf-high-resource-usage/22814
- ModSecurity under OWASP: https://owasp.org/www-project-modsecurity/
- [`tofu/cloudflare/README.md`](../../tofu/cloudflare/README.md) - Cloudflare's managed ruleset
  on every zone
