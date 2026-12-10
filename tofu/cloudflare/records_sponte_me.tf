# DNS records for sponte.me (personal account). Its mail goes through addy (records_addy.tf), which
# alone sends for it, so DMARC requires its exact DKIM domain.

resource "cloudflare_dns_record" "sponte_me_txt_dmarc" {
  provider = cloudflare.personal

  content = "\"v=DMARC1; p=quarantine; adkim=s\""
  name    = "_dmarc.sponte.me"
  ttl     = 1
  type    = "TXT"
  zone_id = local.zone_ids["sponte.me"]
}
