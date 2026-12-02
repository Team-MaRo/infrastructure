# DNS records for robines.space (personal account).

# The old WordPress portfolio on the cluster (kubernetes/components/robines-portfolio); robines.space
# and www are the Cloudflare Worker (the AAAA records below).
resource "cloudflare_dns_record" "robines_space_cname_old" {
  provider = cloudflare.personal

  content = "prod.d3strukt0r.dev"
  name    = "old.robines.space"
  proxied = true
  ttl     = 1
  type    = "CNAME"
  zone_id = local.zone_ids["robines.space"]
}

resource "cloudflare_dns_record" "robines_space_cname_wildcard" {
  provider = cloudflare.personal

  content = "robines.space"
  name    = "*.robines.space"
  proxied = true
  ttl     = 1
  type    = "CNAME"
  zone_id = local.zone_ids["robines.space"]
}

resource "cloudflare_dns_record" "robines_space_txt_dmarc" {
  provider = cloudflare.personal

  comment = "DMARC, DKIM relaxed (no adkim=s): mailomat signs as mailomat.robines.space"
  content = "\"v=DMARC1; p=quarantine\""
  name    = "_dmarc.robines.space"
  ttl     = 1
  type    = "TXT"
  zone_id = local.zone_ids["robines.space"]
}

resource "cloudflare_dns_record" "robines_space_txt_apex" {
  provider = cloudflare.personal

  comment = "Have i been pwned"
  content = "\"hibp-verify=dweb_o8whz76xdp1qvmz8qzpo7mr0\""
  name    = "robines.space"
  ttl     = 1
  type    = "TXT"
  zone_id = local.zone_ids["robines.space"]
}

resource "cloudflare_dns_record" "robines_space_aaaa_apex" {
  provider = cloudflare.personal

  content = "100::"
  name    = "robines.space"
  proxied = true
  ttl     = 1
  type    = "AAAA"
  zone_id = local.zone_ids["robines.space"]
}

resource "cloudflare_dns_record" "robines_space_aaaa_www" {
  provider = cloudflare.personal

  content = "100::"
  name    = "www.robines.space"
  proxied = true
  ttl     = 1
  type    = "AAAA"
  zone_id = local.zone_ids["robines.space"]
}
