# DNS records for wundexpertinplus.com (personal account).

resource "cloudflare_dns_record" "wundexpertinplus_com_aaaa_apex" {
  provider = cloudflare.personal

  content = "100::"
  name    = "wundexpertinplus.com"
  proxied = true
  ttl     = 1
  type    = "AAAA"
  zone_id = local.zone_ids["wundexpertinplus.com"]
}

resource "cloudflare_dns_record" "wundexpertinplus_com_aaaa_www" {
  provider = cloudflare.personal

  content = "100::"
  name    = "www.wundexpertinplus.com"
  proxied = true
  ttl     = 1
  type    = "AAAA"
  zone_id = local.zone_ids["wundexpertinplus.com"]
}

# The old WordPress site on the cluster (kubernetes/components/wundexpertinplus); the apex and
# www are the Cloudflare Worker (the AAAA records above).
resource "cloudflare_dns_record" "wundexpertinplus_com_cname_old" {
  provider = cloudflare.personal

  content = "pleasing-blowfish.customers.d3strukt0r.dev"
  name    = "old.wundexpertinplus.com"
  proxied = true
  ttl     = 1
  type    = "CNAME"
  zone_id = local.zone_ids["wundexpertinplus.com"]
}

resource "cloudflare_dns_record" "wundexpertinplus_com_txt_dmarc" {
  provider = cloudflare.personal

  comment = "DMARC, DKIM relaxed (no adkim=s): mailomat signs as mailomat.wundexpertinplus.com"
  content = "\"v=DMARC1; p=quarantine\""
  name    = "_dmarc.wundexpertinplus.com"
  ttl     = 1
  type    = "TXT"
  zone_id = local.zone_ids["wundexpertinplus.com"]
}
