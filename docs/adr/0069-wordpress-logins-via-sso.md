---
status: accepted
date: 2026-10-20
decision-makers: [D3strukt0r]
---

# Linking identity-provider users to app accounts: by user ID, never by email

## Context and Problem Statement

Every WordPress site had its own local accounts and passwords. The cluster's apps log in through
Zitadel ([0014](0014-zitadel-single-sign-on.md)); the sites should too - including a customer's
shop, whose staff and customers belong to the customer, not to the admin.

How do people log in to a WordPress site, how is a Zitadel user matched to a WordPress account,
and where do roles come from?

## Decision Drivers

- One login and one second factor for everything ([0014](0014-zitadel-single-sign-on.md)).
- A customer manages their own people without the admin.
- No way to take over someone else's account.
- A way in when Zitadel is down.

## Considered Options

- The plugin OpenID Connect Generic Client, configured from constants, users matched by Zitadel's
  `sub`, roles from Zitadel at every login
- The same plugin, users matched by email
- Local WordPress accounts only

## Decision Outcome

Chosen option: "OpenID Connect Generic Client, matched by `sub`, roles from Zitadel", built on
2026-10-20 (rubynnn-portfolio first; arepazo the same day).

- **Matched by `sub`, never by email**: an organisation's admin in Zitadel can give a user any
  address and mark it verified, so linking by email would hand that user someone else's account.
  Existing accounts are linked once by hand.
- **Roles from Zitadel alone**: a Zitadel role `<site>:<role>` gives that WordPress role at every
  login; one changed in wp-admin is undone by the next. WordPress's own registration is off.
- **A linked account logs in only through Zitadel**: no password form, no password reset - those
  would get past Zitadel and its second factor.
- **A break-glass administrator** per site, local, its address unknown to Zitadel.
- **Customer organisations**: a customer's site gets its project granted to the customer's own
  Zitadel organisation, whose owner gives their staff their roles; customers register themselves
  into that organisation (arepazo, 2026-10-20).
- The button names the concept, never the tool: "Single Sign-On" ([AGENTS.md,
  "Conventions"](../../AGENTS.md#conventions); it read "OpenID Connect" until the relabel on
  2026-12-02).

The settings and runbooks are in
[`kubernetes/charts/wordpress/README.md`, "Login
through Zitadel"](../../kubernetes/charts/wordpress/README.md#login-through-zitadel) and
[`tofu/zitadel/README.md`](../../tofu/zitadel/README.md).

### Consequences

- Good, because leaving is one place: deactivating someone in Zitadel ends their logins (not their
  Application Passwords, which stay on by decision of 2026-10-21 - the chart's README says to
  delete them as well).
- Good, because a customer runs their own staff and customers in Zitadel.
- Bad, because a person with an existing account needs a manual link before their first login.
- Bad, because the login's state lives in Valkey when the object cache is on: while Valkey is
  down only the break-glass form works.
- Bad, because the plugin lacks syncing the profile; it is our own code in `files/oidc.php`, to
  carry across plugin updates (PKCE was too, until the plugin brought its own).

## Pros and Cons of the Options

### Matched by email

- Good, because existing accounts would link themselves.
- Bad, because an organisation admin could take over any account by giving a user its address.

### Local accounts only

- Good, because nothing to build.
- Bad, because a password and second factor per site, and nothing ends when someone leaves.

### Other plugins (researched 2026-11-30 for this record)

- miniOrange's OpenID Connect client keeps role mapping and several providers in its paid
  editions. OpenID Connect Generic Client is GPL, maintained (3.11.5, 2026-11-20) and can be
  configured fully from constants, which keeps its settings in git.

## More Information

**Next stage (decided, not built).** Branding for a customer organisation (decided 2026-11-20):
its own label policy in Zitadel, so the login page and Zitadel's mails show the customer's name
and logo instead of the admin's. The arepazo owner's own Zitadel user and grants, and moving the
shop's posts off the break-glass account (decided 2026-11-23), follow with it.

- OpenID Connect Generic Client: <https://github.com/oidc-wp/openid-connect-generic>
- Zitadel organisations and project grants: <https://zitadel.com/docs/guides/manage/console/organizations>
- Zitadel label policy (branding): <https://zitadel.com/docs/guides/manage/customize/branding>
- miniOrange OIDC client: <https://wordpress.org/plugins/miniorange-login-with-eve-online-google-facebook/>
