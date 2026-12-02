# DNS records for d3st.org (personal account).

resource "cloudflare_dns_record" "d3st_org_txt_apex" {
  provider = cloudflare.personal

  comment = "Have I Been Pwned Verify"
  content = "\"have-i-been-pwned-verification=dweb_2wmj0l4ncrfeiapkyo1pj6e2\""
  name    = "d3st.org"
  ttl     = 1
  type    = "TXT"
  zone_id = local.zone_ids["d3st.org"]
}

resource "cloudflare_dns_record" "d3st_org_txt_dmarc" {
  provider = cloudflare.personal

  comment = "AnonAddy DMARC"
  content = "\"v=DMARC1; p=quarantine; adkim=s\""
  name    = "_dmarc.d3st.org"
  ttl     = 1
  type    = "TXT"
  zone_id = local.zone_ids["d3st.org"]
}
