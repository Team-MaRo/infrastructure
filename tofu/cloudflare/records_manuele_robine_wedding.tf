# DNS records for manuele-robine.wedding (personal account).

resource "cloudflare_dns_record" "manuele_robine_wedding_txt_apex" {
  provider = cloudflare.personal

  comment = "Brave Creators"
  content = "\"brave-ledger-verification=da7c817db9cea16e297a30e5b95940e4cd4a8f780c8272bbdfc50f73fd426bfd\""
  name    = "manuele-robine.wedding"
  ttl     = 1
  type    = "TXT"
  zone_id = local.zone_ids["manuele-robine.wedding"]
}
