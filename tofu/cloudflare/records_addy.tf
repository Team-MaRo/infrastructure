# addy.io (formerly AnonAddy) receives mail for these domains: its two MX hosts, its SPF include,
# its two DKIM keys as CNAMEs (DNS-only: a proxied name would not hand out addy's keys), and the
# verification token addy shows when a domain is added. Each domain's DMARC record stays in its
# own file: the policy differs per domain. A new domain is one entry here.
#
# Two older differences are kept rather than rewritten: `quoted = false` means the TXT values were
# written without surrounding quotes, and `comments = false` means the records carry no comment
# (except the verification token's).
locals {
  addy_domains = {
    "d3st.dev"       = { verify = "87b4e4ca1e1631bbd7c005871f9af76c91ac4c17", quoted = true, comments = true }
    "d3st.org"       = { verify = "2ccd78c27a71efbd432a4a83f2e9ec31a0b3d526", quoted = false, comments = true }
    "d3strukt0r.dev" = { verify = "2e2cf60f7d0fc0c21beaacf519fc39b74ff4c258", quoted = true, comments = true }
    "robines.space"  = { verify = "16ba508bade4a3c12adb31c79ec44837f2cd07d5", quoted = true, comments = true }
    "rubyn.li"       = { verify = "02d53c25c95f7b99f771693efe1d88cf738cedb7", quoted = true, comments = false }
  }

  addy_records = merge([
    for domain, d in local.addy_domains : {
      "${domain} dk1" = {
        zone     = domain
        comment  = d.comments ? "AnonAddy (Proxy not supported!)" : null
        content  = "dk1._domainkey.anonaddy.me"
        name     = "dk1._domainkey.${domain}"
        priority = null
        type     = "CNAME"
      }
      "${domain} dk2" = {
        zone     = domain
        comment  = d.comments ? "AnonAddy (Proxy not supported!)" : null
        content  = "dk2._domainkey.anonaddy.me"
        name     = "dk2._domainkey.${domain}"
        priority = null
        type     = "CNAME"
      }
      "${domain} mx" = {
        zone     = domain
        comment  = d.comments ? "AnonAddy" : null
        content  = "mail.anonaddy.me"
        name     = domain
        priority = 10
        type     = "MX"
      }
      "${domain} mx2" = {
        zone     = domain
        comment  = d.comments ? "AnonAddy" : null
        content  = "mail2.anonaddy.me"
        name     = domain
        priority = 20
        type     = "MX"
      }
      "${domain} spf" = {
        zone     = domain
        comment  = d.comments ? "AnonAddy SPF" : null
        content  = d.quoted ? "\"v=spf1 include:spf.anonaddy.me -all\"" : "v=spf1 include:spf.anonaddy.me -all"
        name     = domain
        priority = null
        type     = "TXT"
      }
      "${domain} verify" = {
        zone     = domain
        comment  = "AnonAddy Verify"
        content  = d.quoted ? "\"aa-verify=${d.verify}\"" : "aa-verify=${d.verify}"
        name     = domain
        priority = null
        type     = "TXT"
      }
    }
  ]...)
}

resource "cloudflare_dns_record" "addy" {
  for_each = local.addy_records
  provider = cloudflare.personal

  comment  = each.value.comment
  content  = each.value.content
  name     = each.value.name
  priority = each.value.priority
  ttl      = 1
  type     = each.value.type
  zone_id  = local.zone_ids[each.value.zone]

  lifecycle {
    precondition {
      condition     = local.zones[each.value.zone].account == "personal"
      error_message = "addy records are written with the personal account's provider; ${each.value.zone} is in another account."
    }
  }
}
