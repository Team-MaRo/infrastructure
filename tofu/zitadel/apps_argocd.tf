# Argo CD logs in through Zitadel directly (no Dex), with authorization code and PKCE. The UI's
# client also has a secret, regenerated in the console and kept in 1Password and OpenBao
# secret/argocd-oidc only; the CLI's is public, since a program on the admin's machine cannot keep
# one. The client IDs are not secret; they go into
# kubernetes/components/argocd/patches/argocd-cm.yaml.
# 1Password "Zitadel | Prod | Argo CD"
#   https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=galnmojboqapzv2ta2ltayq6ra&h=my.1password.com

resource "zitadel_application_oidc" "argocd" {
  org_id     = local.org_id
  project_id = zitadel_project.infrastructure.id
  name       = "Argo CD"

  app_type         = "OIDC_APP_TYPE_WEB"
  auth_method_type = "OIDC_AUTH_METHOD_TYPE_BASIC"
  grant_types      = ["OIDC_GRANT_TYPE_AUTHORIZATION_CODE"]
  response_types   = ["OIDC_RESPONSE_TYPE_CODE"]

  redirect_uris             = ["https://argocd.d3strukt0r.dev/auth/callback"]
  post_logout_redirect_uris = ["https://argocd.d3strukt0r.dev"]

  # Argo CD reads the user from the ID token: profile, roles and the webhook's `groups` must be
  # in it, not only behind the userinfo endpoint.
  id_token_userinfo_assertion = true
  id_token_role_assertion     = true
}

# `argocd login --sso` opens the browser and receives the code on a local port. Native apps may
# redirect to http://localhost. The CLI asks for offline_access; with refresh tokens its session
# outlives the ID token instead of ending with it.
resource "zitadel_application_oidc" "argocd_cli" {
  org_id     = local.org_id
  project_id = zitadel_project.infrastructure.id
  name       = "Argo CD CLI"

  app_type         = "OIDC_APP_TYPE_NATIVE"
  auth_method_type = "OIDC_AUTH_METHOD_TYPE_NONE"
  grant_types      = ["OIDC_GRANT_TYPE_AUTHORIZATION_CODE", "OIDC_GRANT_TYPE_REFRESH_TOKEN"]
  response_types   = ["OIDC_RESPONSE_TYPE_CODE"]

  redirect_uris = ["http://localhost:8085/auth/callback"]

  id_token_userinfo_assertion = true
  id_token_role_assertion     = true
}

# The provider marks client IDs sensitive; read them with `tofu output -raw <name>`.
output "argocd_client_id" {
  value     = zitadel_application_oidc.argocd.client_id
  sensitive = true
}

output "argocd_cli_client_id" {
  value     = zitadel_application_oidc.argocd_cli.client_id
  sensitive = true
}
