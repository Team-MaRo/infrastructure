# No mail, in either direction, for domains that once carried mail (the old wundexpertinplus site's):
# a null MX (RFC 7505) so nobody tries to deliver to them, and SPF and DMARC that tell receivers
# to refuse anything sent in their name. A domain that gives up mail is one entry here.
#
# sponte.me refuses mail too, but stays in its own file: it has no null MX, and its values are
# written differently (quoted, `p=reject;`).
locals {
  no_mail_domains = toset(["wundexpertinplus.ch", "wundexpertin-bl.ch"])

  no_mail_records = merge([
    for domain in local.no_mail_domains : {
      "${domain} mx"    = { zone = domain, name = domain, type = "MX", content = ".", priority = 0 }
      "${domain} spf"   = { zone = domain, name = domain, type = "TXT", content = "v=spf1 -all", priority = null }
      "${domain} dmarc" = { zone = domain, name = "_dmarc.${domain}", type = "TXT", content = "v=DMARC1; p=reject", priority = null }
    }
  ]...)
}

resource "cloudflare_dns_record" "no_mail" {
  for_each = local.no_mail_records
  provider = cloudflare.personal

  content  = each.value.content
  name     = each.value.name
  priority = each.value.priority
  ttl      = 1
  type     = each.value.type
  zone_id  = local.zone_ids[each.value.zone]

  lifecycle {
    precondition {
      condition     = local.zones[each.value.zone].account == "personal"
      error_message = "no-mail records are written with the personal account's provider; ${each.value.zone} is in another account."
    }
  }
}
