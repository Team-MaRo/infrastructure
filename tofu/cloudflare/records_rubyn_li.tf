# DNS records for rubyn.li (personal account).

resource "cloudflare_dns_record" "rubyn_li_txt_dmarc" {
  provider = cloudflare.personal

  content = "\"v=DMARC1; p=quarantine; adkim=s\""
  name    = "_dmarc.rubyn.li"
  ttl     = 1
  type    = "TXT"
  zone_id = local.zone_ids["rubyn.li"]
}
