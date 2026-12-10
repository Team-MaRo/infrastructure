# DNS records for manuele-robine.wedding (personal account). Its mail goes through addy
# (records_addy.tf), which alone sends for it, so DMARC requires its exact DKIM domain.

resource "cloudflare_dns_record" "manuele_robine_wedding_txt_dmarc" {
  provider = cloudflare.personal

  content = "\"v=DMARC1; p=quarantine; adkim=s\""
  name    = "_dmarc.manuele-robine.wedding"
  ttl     = 1
  type    = "TXT"
  zone_id = local.zone_ids["manuele-robine.wedding"]
}

resource "cloudflare_dns_record" "manuele_robine_wedding_txt_apex" {
  provider = cloudflare.personal

  comment = "Brave Creators"
  content = "\"brave-ledger-verification=da7c817db9cea16e297a30e5b95940e4cd4a8f780c8272bbdfc50f73fd426bfd\""
  name    = "manuele-robine.wedding"
  ttl     = 1
  type    = "TXT"
  zone_id = local.zone_ids["manuele-robine.wedding"]
}

# The wedding's API (kubernetes/components/wedding-manuele-robine): the same application as the
# apex, so it follows the apex to the application's alias (records_cluster_apex.tf).
resource "cloudflare_dns_record" "manuele_robine_wedding_cname_api" {
  provider = cloudflare.personal

  content = "manuele-robine.wedding"
  name    = "api.manuele-robine.wedding"
  proxied = true
  ttl     = 1
  type    = "CNAME"
  zone_id = local.zone_ids["manuele-robine.wedding"]
}
