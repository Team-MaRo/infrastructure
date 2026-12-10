# Matomo (web analytics): its own project, so who sees which site's statistics is decided here.
# A role `matomo:<siteID>:<view|write|admin>` grants that right on that Matomo site; the groups
# webhook turns these keys into the `matomo-permission-path` claim, from which Matomo's
# RebelOIDC plugin sets the user's site rights at every login (README "Matomo").
resource "zitadel_project" "matomo" {
  org_id = local.org_id
  name   = "Matomo"

  # The roles go into the tokens and reach the groups webhook.
  project_role_assertion = true
  # Zitadel refuses anyone without a role here, before Matomo is reached.
  project_role_check = true
  # And anyone whose organisation neither owns nor was granted the project.
  has_project_check = true
}

# `matomo:superuser` gives Matomo's superuser flag: the plugin sets or removes it at every login
# from the `groups` claim; the webhook makes no site right of it (README "Matomo").
resource "zitadel_project_role" "matomo" {
  # A site's roles join when it is added to Matomo (README "Matomo"); its ID is the site's
  # `matomo.siteId` (arepazo: 1).
  for_each = {
    "matomo:superuser" = "Superuser"
    "matomo:1:view"    = "arepazo.ch view"
    "matomo:1:write"   = "arepazo.ch write"
    "matomo:1:admin"   = "arepazo.ch admin"
  }

  org_id       = local.org_id
  project_id   = zitadel_project.matomo.id
  role_key     = each.key
  display_name = each.value
}

resource "zitadel_user_grant" "d3strukt0r_matomo" {
  org_id     = local.org_id
  project_id = zitadel_project.matomo.id
  user_id    = one(data.zitadel_human_users.d3strukt0r.user_ids)
  role_keys  = [zitadel_project_role.matomo["matomo:superuser"].role_key]
}

# Arepazo may give its people arepazo.ch's rights and nothing else - no other site, no
# superuser; its owner does that in the console (project_arepazo.tf).
resource "zitadel_project_grant" "matomo_arepazo" {
  org_id         = local.org_id
  project_id     = zitadel_project.matomo.id
  granted_org_id = zitadel_organization.arepazo.id
  role_keys      = [for key in ["matomo:1:view", "matomo:1:write", "matomo:1:admin"] : zitadel_project_role.matomo[key].role_key]
}

resource "zitadel_user_grant" "matomo_arepazo_owner" {
  org_id           = zitadel_organization.arepazo.id
  project_id       = zitadel_project.matomo.id
  project_grant_id = zitadel_project_grant.matomo_arepazo.id
  user_id          = one(data.zitadel_human_users.wordpress_admin["arepazo:${local.arepazo_owner}"].user_ids)
  role_keys        = [zitadel_project_role.matomo["matomo:1:admin"].role_key]
}

# Matomo's login (RebelOIDC, kubernetes/components/matomo). The plugin sends a PKCE challenge and
# the client secret in the request body, which Zitadel accepts for BASIC apps. The secret Zitadel
# returns at creation lands in this state, so it is regenerated in the console right after; the
# live secret is kept in 1Password and in Matomo's plugin settings only. The plugin reads roles
# and site rights by decoding the access token, so that must be a JWT.
resource "zitadel_application_oidc" "matomo" {
  org_id     = local.org_id
  project_id = zitadel_project.matomo.id
  name       = "matomo"

  app_type          = "OIDC_APP_TYPE_WEB"
  auth_method_type  = "OIDC_AUTH_METHOD_TYPE_BASIC"
  grant_types       = ["OIDC_GRANT_TYPE_AUTHORIZATION_CODE"]
  response_types    = ["OIDC_RESPONSE_TYPE_CODE"]
  access_token_type = "OIDC_TOKEN_TYPE_JWT"

  redirect_uris = ["https://matomo.d3strukt0r.dev/index.php?module=RebelOIDC&action=callback&provider=oidc"]
  # Matomo's login_logout_url (common.config.ini.php), which the plugin passes on at logout.
  post_logout_redirect_uris = ["https://matomo.d3strukt0r.dev/"]

  access_token_role_assertion = true
  id_token_userinfo_assertion = true
  id_token_role_assertion     = true
}

output "matomo_client_id" {
  value     = zitadel_application_oidc.matomo.client_id
  sensitive = true
}
