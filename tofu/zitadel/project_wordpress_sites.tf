locals {
  # Every WordPress site (kubernetes/components/<site>) and what differs between them; a new site
  # is one more entry (README "Adding a WordPress site"). A role is named after the WordPress role
  # it gives - the site's mu-plugin sets that role at every login (charts/wordpress, README "Login
  # through Zitadel"); without one Zitadel refuses the login. WordPress takes every role it knows,
  # so another one is one more entry in `roles`.
  wordpress_sites = {
    # The shop, whose staff and customers are in its own organisation (project_arepazo.tf).
    # Customers hold a role too, so they reach the Claude app; WordPress gives a customer no right
    # to write anything.
    arepazo = {
      name = "Arepazo"
      host = "www.arepazo.ch"
      roles = {
        administrator = "Administrator"
        shop_manager  = "Shop manager"
        customer      = "Customer"
      }
      # My account, where WooCommerce's own logout ends. Zitadel takes only exact addresses, so a
      # translation of it (Polylang) is one more entry.
      extra_post_logout_paths = ["/mein-konto/"]
      # The shop's owner (project_arepazo.tf); his first login through Zitadel creates his
      # WordPress account as administrator (charts/wordpress, README "Login through Zitadel").
      admins = [local.arepazo_owner]
    }

    rubynnn-portfolio = {
      name  = "Rubynnn Portfolio"
      host  = "old.robines.space"
      roles = { administrator = "Administrator", editor = "Editor" }
      # The site's owner, administrator like the user: she designs the site too, and editors cannot
      # touch the theme (edit_theme_options). Her WordPress account `ruby` is linked to this user
      # by hand (charts/wordpress, README "Linking an existing account").
      admins = ["Ruby"]
    }

    # The user's WordPress account `D3strukt0r` is linked to the personal user by hand
    # (charts/wordpress, README "Linking an existing account").
    wundexpertinplus = {
      name  = "Wund Expertin Plus"
      host  = "old.wundexpertinplus.com"
      roles = { administrator = "Administrator", editor = "Editor" }
    }

    # The user's first login through Zitadel created their WordPress account, as administrator
    # from their grant (charts/wordpress, README "Login through Zitadel").
    d3strukt0r-portfolio = {
      name  = "D3strukt0r Portfolio"
      host  = "old.d3strukt0r.dev"
      roles = { administrator = "Administrator", editor = "Editor" }
    }
  }

  wordpress_site_roles = merge([
    for site, config in local.wordpress_sites : {
      for role, display_name in config.roles : "${site}:${role}" => {
        site         = site
        display_name = display_name
      }
    }
  ]...)

  # Everyone besides the personal user who administers a site: `admins` holds user names, each
  # granted the site's administrator role. They are users of this organisation, or of the site's
  # own one where it has one (local.wordpress_site_own_orgs, project_arepazo.tf).
  wordpress_site_admins = merge([
    for site, config in local.wordpress_sites : {
      for user in try(config.admins, []) : "${site}:${user}" => { site = site, user = user }
    }
  ]...)
}

# Each site its own project, so who may log in to it is decided here and nowhere else.
resource "zitadel_project" "wordpress" {
  for_each = local.wordpress_sites

  org_id = local.org_id
  name   = each.value.name

  # The roles go into userinfo, where WordPress reads them.
  project_role_assertion = true
  # Zitadel refuses anyone without a role here, before WordPress is reached.
  project_role_check = true
  # And anyone whose organisation neither owns nor was granted the project.
  has_project_check = true
}

resource "zitadel_project_role" "wordpress" {
  for_each = local.wordpress_site_roles

  org_id       = local.org_id
  project_id   = zitadel_project.wordpress[each.value.site].id
  role_key     = each.key
  display_name = each.value.display_name

  # A role key cannot be changed, only replaced: the new one first, so the grants below move over
  # before the old one goes.
  lifecycle {
    create_before_destroy = true
  }
}

# WordPress runs on a server and can keep a secret, so the app is confidential, with the plugin's
# PKCE (OpenID Connect Generic Client) on top. The secret Zitadel returns at creation lands in
# this state, so it is regenerated once in the console right after; the live secret is kept in
# 1Password and OpenBao secret/<site>-oidc only. The plugin sends it in the request body
# (client_secret_post), which Zitadel accepts for BASIC apps as well.
resource "zitadel_application_oidc" "wordpress" {
  for_each = local.wordpress_sites

  org_id     = local.org_id
  project_id = zitadel_project.wordpress[each.key].id
  name       = each.key

  app_type         = "OIDC_APP_TYPE_WEB"
  auth_method_type = "OIDC_AUTH_METHOD_TYPE_BASIC"
  grant_types      = ["OIDC_GRANT_TYPE_AUTHORIZATION_CODE"]
  response_types   = ["OIDC_RESPONSE_TYPE_CODE"]

  redirect_uris = ["https://${each.value.host}/wp-admin/admin-ajax.php?action=openid-connect-authorize"]
  # Where WordPress sends people after logging out: the login page (charts/wordpress files/oidc.php
  # trims it to exactly this), and a site's own extra addresses.
  post_logout_redirect_uris = [
    for path in concat(["/wp-login.php?loggedout=true"], try(each.value.extra_post_logout_paths, [])) :
    "https://${each.value.host}${path}"
  ]
}

output "wordpress_client_ids" {
  value     = { for site, app in zitadel_application_oidc.wordpress : site => app.client_id }
  sensitive = true
}

# Claude (claude.ai, Claude Desktop, Claude Code) editing the site over MCP as the person who
# connects it (charts/wordpress, README "Content through Claude"). A public client with PKCE - the
# connector holds no secret; in the site's project, so the role check applies to it as to the
# login. The site checks its tokens with Zitadel at every request, so deactivating someone here
# ends their access within a minute.
resource "zitadel_application_oidc" "wordpress_claude" {
  for_each = local.wordpress_sites

  org_id     = local.org_id
  project_id = zitadel_project.wordpress[each.key].id
  name       = "${each.key}-claude"

  app_type         = "OIDC_APP_TYPE_NATIVE"
  auth_method_type = "OIDC_AUTH_METHOD_TYPE_NONE"
  grant_types      = ["OIDC_GRANT_TYPE_AUTHORIZATION_CODE", "OIDC_GRANT_TYPE_REFRESH_TOKEN"]
  response_types   = ["OIDC_RESPONSE_TYPE_CODE"]

  # claude.ai's connectors, and Claude Code on its fixed callback port (--callback-port 33418).
  redirect_uris = ["https://claude.ai/api/mcp/auth_callback", "http://localhost:33418/callback"]
}

output "wordpress_claude_client_ids" {
  # Public clients' IDs; the provider marks every client_id sensitive.
  value = { for site, app in zitadel_application_oidc.wordpress_claude : site => nonsensitive(app.client_id) }
}

resource "zitadel_user_grant" "d3strukt0r_wordpress" {
  for_each = local.wordpress_sites

  org_id     = local.org_id
  project_id = zitadel_project.wordpress[each.key].id
  user_id    = one(data.zitadel_human_users.d3strukt0r.user_ids)
  role_keys  = [zitadel_project_role.wordpress["${each.key}:administrator"].role_key]
}

data "zitadel_human_users" "wordpress_admin" {
  for_each = local.wordpress_site_admins

  org_id           = try(local.wordpress_site_own_orgs[each.value.site].org_id, local.org_id)
  user_name        = each.value.user
  user_name_method = "TEXT_QUERY_METHOD_EQUALS"
}

resource "zitadel_user_grant" "wordpress_admin" {
  for_each = local.wordpress_site_admins

  org_id           = try(local.wordpress_site_own_orgs[each.value.site].org_id, local.org_id)
  project_id       = zitadel_project.wordpress[each.value.site].id
  project_grant_id = try(local.wordpress_site_own_orgs[each.value.site].project_grant_id, null)
  user_id          = one(data.zitadel_human_users.wordpress_admin[each.key].user_ids)
  role_keys        = [zitadel_project_role.wordpress["${each.value.site}:administrator"].role_key]

  lifecycle {
    precondition {
      condition     = length(data.zitadel_human_users.wordpress_admin[each.key].user_ids) == 1
      error_message = "No user ${each.value.user} in ${each.value.site}'s organisation - create the human user in the console first."
    }
  }
}
