# Grafana's generic OAuth login: authorization code with PKCE and a client secret, regenerated in
# the console and kept in 1Password and OpenBao secret/grafana-oidc only. The client ID goes into
# kubernetes/components/kube-prometheus-stack/values.yaml.
# 1Password "Zitadel | Prod | Grafana"
#   https://start.1password.com/open/i?a=RWQYBTIV4BG3RD74KLKHPJVTXU&v=rgb7ahgkjpry4bld5uyx5ya5au&i=t6mfzm6knwuye5fndcppyh35xe&h=my.1password.com
resource "zitadel_application_oidc" "grafana" {
  org_id     = local.org_id
  project_id = zitadel_project.infrastructure.id
  name       = "Grafana"

  app_type         = "OIDC_APP_TYPE_WEB"
  auth_method_type = "OIDC_AUTH_METHOD_TYPE_BASIC"
  grant_types      = ["OIDC_GRANT_TYPE_AUTHORIZATION_CODE"]
  response_types   = ["OIDC_RESPONSE_TYPE_CODE"]

  redirect_uris             = ["https://grafana.d3strukt0r.dev/login/generic_oauth"]
  post_logout_redirect_uris = ["https://grafana.d3strukt0r.dev/login"]

  # Grafana reads the role from the ID token's `groups`, added by the groups webhook.
  id_token_userinfo_assertion = true
  id_token_role_assertion     = true
}

output "grafana_client_id" {
  value     = zitadel_application_oidc.grafana.client_id
  sensitive = true
}
