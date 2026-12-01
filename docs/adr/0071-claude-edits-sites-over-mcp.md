---
status: accepted
date: 2026-10-21
decision-makers: [D3strukt0r]
---

# An AI agent editing the WordPress sites: Claude over MCP, logged in through Single Sign-On

## Context and Problem Statement

Content on the WordPress sites - posts, pages, products, translations, SEO fields - is edited in
wp-admin. Claude can do that work by chat if the site offers it as an MCP server, but whatever
Claude does there, it must do as a person, with that person's rights, and nothing must reach
Claude that it should not see.

Should the sites be editable through Claude, and how is that access controlled?

## Decision Drivers

- Each person acts with their own WordPress rights; who may is decided in Zitadel alone
  ([0014](0014-zitadel-single-sign-on.md), [0069](0069-wordpress-logins-via-sso.md)).
- Leaving ends access in one place.
- No personal data (users, orders, customers) flows to Claude.
- No extra key Zitadel never sees.

## Considered Options

- WordPress's MCP Adapter with an abilities plugin, Claude logging in through Zitadel
- The same plugins with their own OAuth server or a site-wide bearer token
- No MCP; edits only in wp-admin

## Decision Outcome

Chosen option: "MCP Adapter, Claude logging in through Zitadel", built on 2026-10-21.

- **Two plugins**: MCP Adapter (WordPress's own) serves the abilities; Enable Abilities for MCP
  brings abilities for content, translations, SEO fields and products.
- **Login through Zitadel**: each site's Zitadel project has a second, public app for Claude
  (PKCE). The site introspects each token, accepts only that app's, and acts as the WordPress
  account linked to the Zitadel user; the plugins' own OAuth server and site-wide token are off.
- **A fixed list of what Claude may do**, in the chart's code, not the plugin's settings: read and
  write content, never delete it, nothing about people, no code. Everything else any plugin marks
  public for MCP is made private.
- **MCP Adapter only on patch releases**, a new minor read first; plugins of this kind have had
  access-control flaws (AI Engine's MCP let subscribers become admins).

The details are in
[`kubernetes/charts/wordpress/README.md`,
"Content through Claude"](../../kubernetes/charts/wordpress/README.md#content-through-claude).

### Consequences

- Good, because deactivating someone in Zitadel ends their Claude access within a minute (tested
  2026-10-22).
- Good, because Claude works with the rights of whoever is logged in, no more.
- Bad, because Claude reads text others wrote and acts with the person's rights: prompt injection
  is possible - writing tools stay on "ask before use".
- Bad, because MCP Adapter is young; its access control is trusted with the sites' content.
- Bad, because WordPress Application Passwords also open the MCP route and are not ended by
  Zitadel (kept by decision of 2026-10-21).

## Pros and Cons of the Options

### The plugins' own OAuth server or a site-wide token

- Good, because nothing to build.
- Bad, because each is a key Zitadel never sees; leaving would not end it.

### No MCP

- Good, because no new way into the sites.
- Bad, because content work stays manual.

### Automattic's WordPress MCP plugin (researched 2026-11-30 for this record)

- Archived and deprecated in favour of MCP Adapter; not an option for new sites.

## More Information

- MCP Adapter: <https://github.com/WordPress/mcp-adapter> (GPL-2.0; v0.7.2, 2026-11-19)
- Abilities API: <https://github.com/WordPress/abilities-api>
- Enable Abilities for MCP: <https://wordpress.org/plugins/enable-abilities-for-mcp/>
- MCP authorization (OAuth 2.1, RFC 9728 resource metadata):
  <https://modelcontextprotocol.io/specification/draft/basic/authorization>
- Automattic WordPress MCP (archived): <https://github.com/Automattic/wordpress-mcp>
