# The WooCommerce shop arepazo (kubernetes/components/arepazo), run by its own owner. Its project,
# roles and apps are those of every WordPress site (project_wordpress_sites.tf); here is what only
# it has. Its people - staff and customers - live in their own organisation `Arepazo`, which the
# shop's owner holds; the project stays in ours and is granted to it. Customers register themselves (login policy below), and the registration webhook
# gives every new member of Arepazo the role `arepazo:customer` (registration_roles below,
# kubernetes/components/zitadel README "Registration").
resource "zitadel_organization" "arepazo" {
  name = "Arepazo"
}

output "arepazo_org_id" {
  value = zitadel_organization.arepazo.id
}

# The site's `admins` (project_wordpress_sites.tf) are people of Arepazo: looked up there and
# granted through the project grant below.
locals {
  wordpress_site_own_orgs = {
    arepazo = {
      org_id           = zitadel_organization.arepazo.id
      project_grant_id = zitadel_project_grant.arepazo.id
    }
  }
}

# The instance's login policy (policies.tf) with registration on and no second factor required:
# a shopper should not need an authenticator app to buy something. Anyone may still add one in
# their account, and the shop's owner and staff should - this policy cannot require it for them
# only.
resource "zitadel_login_policy" "arepazo" {
  org_id = zitadel_organization.arepazo.id

  allow_register       = true
  force_mfa            = false
  force_mfa_local_only = false
  # Never asks after a login to set up a second factor.
  mfa_init_skip_lifetime = "0s"

  second_factors                = ["SECOND_FACTOR_TYPE_OTP", "SECOND_FACTOR_TYPE_U2F"]
  multi_factors                 = ["MULTI_FACTOR_TYPE_U2F_WITH_VERIFICATION"]
  passwordless_type             = "PASSWORDLESS_TYPE_ALLOWED"
  user_login                    = true
  allow_external_idp            = true
  allow_domain_discovery        = true
  disable_login_with_email      = false
  disable_login_with_phone      = false
  hide_password_reset           = false
  ignore_unknown_usernames      = false
  default_redirect_uri          = "https://www.arepazo.ch/mein-konto/"
  idps                          = []
  password_check_lifetime       = "240h0m0s"
  external_login_check_lifetime = "240h0m0s"
  second_factor_check_lifetime  = "18h0m0s"
  multi_factor_check_lifetime   = "12h0m0s"
}

# Arepazo may give its people every role of the project; its owner does that in the console.
resource "zitadel_project_grant" "arepazo" {
  org_id         = local.org_id
  project_id     = zitadel_project.wordpress["arepazo"].id
  granted_org_id = zitadel_organization.arepazo.id
  role_keys      = [for key, role in zitadel_project_role.wordpress : role.role_key if local.wordpress_site_roles[key].site == "arepazo"]
}

# What every new member of Arepazo gets, read by the registration webhook.
resource "zitadel_organization_metadata" "arepazo_registration_roles" {
  organization_id = zitadel_organization.arepazo.id
  key             = "registration-roles"
  value = jsonencode({
    project = zitadel_project.wordpress["arepazo"].id
    roles   = [zitadel_project_role.wordpress["arepazo:customer"].role_key]
  })
}

# The registration webhook's user (registration.tf) may read Arepazo, its metadata and its users
# and give them roles of the granted project - and nothing outside it.
resource "zitadel_org_member" "registration_arepazo" {
  org_id  = zitadel_organization.arepazo.id
  user_id = zitadel_machine_user.registration.id
  roles   = ["ORG_USER_MANAGER"]
}

# The shop owner's user, created in the console in Arepazo. He owns the organisation - its people,
# their roles and its settings - and is the shop's administrator (project_wordpress_sites.tf).
locals {
  arepazo_owner = "elvalle83"
}

resource "zitadel_org_member" "arepazo_owner" {
  org_id  = zitadel_organization.arepazo.id
  user_id = one(data.zitadel_human_users.wordpress_admin["arepazo:${local.arepazo_owner}"].user_ids)
  roles   = ["ORG_OWNER"]
}

moved {
  from = zitadel_org_member.arepazo_registration
  to   = zitadel_org_member.registration_arepazo
}
