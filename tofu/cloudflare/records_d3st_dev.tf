# DNS records for d3st.dev (personal account).

resource "cloudflare_dns_record" "d3st_dev_txt_apex" {
  provider = cloudflare.personal

  comment = "Have I Been Pwned Verify"
  content = "\"have-i-been-pwned-verification=dweb_a5z0qvor1rjdwwtq981b19og\""
  name    = "d3st.dev"
  ttl     = 1
  type    = "TXT"
  zone_id = local.zone_ids["d3st.dev"]
}

resource "cloudflare_dns_record" "d3st_dev_txt_apex_4" {
  provider = cloudflare.personal

  comment = "box.com Verify"
  content = "\"box-domain-verification=3470b4078aa49daffbd25ad6dfa6088cf90b2740804c2b514915b619a848c1b0\""
  name    = "d3st.dev"
  ttl     = 1
  type    = "TXT"
  zone_id = local.zone_ids["d3st.dev"]
}

resource "cloudflare_dns_record" "d3st_dev_txt_dmarc" {
  provider = cloudflare.personal

  comment = "AnonAddy DMARC"
  content = "\"v=DMARC1; p=quarantine; adkim=s\""
  name    = "_dmarc.d3st.dev"
  ttl     = 1
  type    = "TXT"
  zone_id = local.zone_ids["d3st.dev"]
}

# Zitadel re-checks the organisation domain periodically, so this stays.
resource "cloudflare_dns_record" "d3st_dev_txt_zitadel_challenge" {
  provider = cloudflare.personal

  comment = "Zitadel Verify (organisation D3strukt0r)"
  content = "\"oJxpssHnYGh0ryQlYxMYnnvb0cxYWNOA\""
  name    = "_zitadel-challenge.d3st.dev"
  ttl     = 1
  type    = "TXT"
  zone_id = local.zone_ids["d3st.dev"]
}
