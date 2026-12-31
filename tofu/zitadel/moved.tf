# Resource addresses of the WordPress sites, from one set per site to the shared definition in
# project_wordpress_sites.tf. These move entries in the state only; no API call is made for them,
# so every client ID and secret stays as it is.
#
# Kept rather than deleted after the apply, so any state copy still holding the old addresses
# migrates the same way.

moved {
  from = zitadel_project.arepazo
  to   = zitadel_project.wordpress["arepazo"]
}

moved {
  from = zitadel_project_role.arepazo["administrator"]
  to   = zitadel_project_role.wordpress["arepazo:administrator"]
}

moved {
  from = zitadel_project_role.arepazo["shop_manager"]
  to   = zitadel_project_role.wordpress["arepazo:shop_manager"]
}

moved {
  from = zitadel_project_role.arepazo["customer"]
  to   = zitadel_project_role.wordpress["arepazo:customer"]
}

moved {
  from = zitadel_application_oidc.arepazo
  to   = zitadel_application_oidc.wordpress["arepazo"]
}

moved {
  from = zitadel_application_oidc.arepazo_claude
  to   = zitadel_application_oidc.wordpress_claude["arepazo"]
}

moved {
  from = zitadel_user_grant.d3strukt0r_arepazo
  to   = zitadel_user_grant.d3strukt0r_wordpress["arepazo"]
}

moved {
  from = zitadel_project.wundexpertinplus
  to   = zitadel_project.wordpress["wundexpertinplus"]
}

moved {
  from = zitadel_project_role.wundexpertinplus_administrator
  to   = zitadel_project_role.wordpress["wundexpertinplus:administrator"]
}

moved {
  from = zitadel_project_role.wundexpertinplus_editor
  to   = zitadel_project_role.wordpress["wundexpertinplus:editor"]
}

moved {
  from = zitadel_application_oidc.wundexpertinplus
  to   = zitadel_application_oidc.wordpress["wundexpertinplus"]
}

moved {
  from = zitadel_application_oidc.wundexpertinplus_claude
  to   = zitadel_application_oidc.wordpress_claude["wundexpertinplus"]
}

moved {
  from = zitadel_user_grant.d3strukt0r_wundexpertinplus
  to   = zitadel_user_grant.d3strukt0r_wordpress["wundexpertinplus"]
}

moved {
  from = zitadel_project.d3strukt0r_portfolio
  to   = zitadel_project.wordpress["d3strukt0r-portfolio"]
}

moved {
  from = zitadel_project_role.d3strukt0r_portfolio_administrator
  to   = zitadel_project_role.wordpress["d3strukt0r-portfolio:administrator"]
}

moved {
  from = zitadel_project_role.d3strukt0r_portfolio_editor
  to   = zitadel_project_role.wordpress["d3strukt0r-portfolio:editor"]
}

moved {
  from = zitadel_application_oidc.d3strukt0r_portfolio
  to   = zitadel_application_oidc.wordpress["d3strukt0r-portfolio"]
}

moved {
  from = zitadel_application_oidc.d3strukt0r_portfolio_claude
  to   = zitadel_application_oidc.wordpress_claude["d3strukt0r-portfolio"]
}

moved {
  from = zitadel_user_grant.d3strukt0r_d3strukt0r_portfolio
  to   = zitadel_user_grant.d3strukt0r_wordpress["d3strukt0r-portfolio"]
}

# rubynnn-portfolio's earlier name. Removed after the apply.

moved {
  from = zitadel_project.wordpress["rubynnn-portfolio"]
  to   = zitadel_project.wordpress["rubynnn-portfolio"]
}

moved {
  from = zitadel_project_role.wordpress["rubynnn-portfolio:administrator"]
  to   = zitadel_project_role.wordpress["rubynnn-portfolio:administrator"]
}

moved {
  from = zitadel_project_role.wordpress["rubynnn-portfolio:editor"]
  to   = zitadel_project_role.wordpress["rubynnn-portfolio:editor"]
}

moved {
  from = zitadel_application_oidc.wordpress["rubynnn-portfolio"]
  to   = zitadel_application_oidc.wordpress["rubynnn-portfolio"]
}

moved {
  from = zitadel_application_oidc.wordpress_claude["rubynnn-portfolio"]
  to   = zitadel_application_oidc.wordpress_claude["rubynnn-portfolio"]
}

moved {
  from = zitadel_user_grant.d3strukt0r_wordpress["rubynnn-portfolio"]
  to   = zitadel_user_grant.d3strukt0r_wordpress["rubynnn-portfolio"]
}

moved {
  from = zitadel_user_grant.wordpress_admin["rubynnn-portfolio:Ruby"]
  to   = zitadel_user_grant.wordpress_admin["rubynnn-portfolio:Ruby"]
}
