# DNS records for arepazo.ch (arepazo account).

# The shop on the prod cluster (kubernetes/components/arepazo), the way a customer whose DNS is not
# ours points at it: a proxied CNAME (flattened at the apex) to its alias, which tofu/cluster-dns
# keeps pointing at the pool (`tofu output customer_aliases` there; docs/adr/0092). The zone is in
# its own account, and a proxied CNAME to a DNS-only name in another account works - to a proxied
# one it gets error 1014 (tested 2026-12-04 and 2026-12-09). www. follows through its CNAME to the
# apex. Until 2026-12-09 this was one A and AAAA record per node, typed by hand.
resource "cloudflare_dns_record" "arepazo_ch_cname_apex" {
  provider = cloudflare.arepazo

  content = "cuddly-boar.customers.d3strukt0r.dev"
  name    = "arepazo.ch"
  proxied = true
  ttl     = 1
  type    = "CNAME"
  zone_id = local.zone_ids["arepazo.ch"]
}

resource "cloudflare_dns_record" "arepazo_ch_cname_autodiscover" {
  provider = cloudflare.arepazo

  content = "autodiscover.outlook.com"
  name    = "autodiscover.arepazo.ch"
  ttl     = 1
  type    = "CNAME"
  zone_id = local.zone_ids["arepazo.ch"]
}

resource "cloudflare_dns_record" "arepazo_ch_cname_domainconnect" {
  provider = cloudflare.arepazo

  content = "_domainconnect.gd.domaincontrol.com"
  name    = "_domainconnect.arepazo.ch"
  ttl     = 1
  type    = "CNAME"
  zone_id = local.zone_ids["arepazo.ch"]
}

resource "cloudflare_dns_record" "arepazo_ch_cname_www" {
  provider = cloudflare.arepazo

  content = "arepazo.ch"
  name    = "www.arepazo.ch"
  proxied = true
  ttl     = 1
  type    = "CNAME"
  zone_id = local.zone_ids["arepazo.ch"]
}

resource "cloudflare_dns_record" "arepazo_ch_mx_apex" {
  provider = cloudflare.arepazo

  content  = "arepazo-ch.mail.protection.outlook.com"
  name     = "arepazo.ch"
  priority = 0
  ttl      = 1
  type     = "MX"
  zone_id  = local.zone_ids["arepazo.ch"]
}

resource "cloudflare_dns_record" "arepazo_ch_txt_apex" {
  provider = cloudflare.arepazo

  content = "\"google-site-verification=AxYYpTxn4z0tGGYFn2YQPqaLi-x5j4GrxzjUf6kI1o0\""
  name    = "arepazo.ch"
  ttl     = 3600
  type    = "TXT"
  zone_id = local.zone_ids["arepazo.ch"]
}

resource "cloudflare_dns_record" "arepazo_ch_txt_apex_2" {
  provider = cloudflare.arepazo

  content = "\"v=spf1 include:spf.protection.outlook.com -all\""
  name    = "arepazo.ch"
  ttl     = 1
  type    = "TXT"
  zone_id = local.zone_ids["arepazo.ch"]
}

resource "cloudflare_dns_record" "arepazo_ch_txt_apex_3" {
  provider = cloudflare.arepazo

  content = "\"v=verifydomain MS=5017473\""
  name    = "arepazo.ch"
  ttl     = 1
  type    = "TXT"
  zone_id = local.zone_ids["arepazo.ch"]
}

# DMARC p=none (kubernetes/components/arepazo README "Decisions"): asks receivers to act on nothing,
# so Microsoft 365's mail fares as without a record, and mailomat's mail aligns through its DKIM.
# The reports are temporary (since 2026-12-09): the evidence that Microsoft 365's mail passes, then
# rua and the record arepazo.ch._report._dmarc.d3strukt0r.dev go again.
resource "cloudflare_dns_record" "arepazo_ch_txt_dmarc" {
  provider = cloudflare.arepazo

  content = "\"v=DMARC1; p=none; rua=mailto:dmarc-arepazo@d3strukt0r.dev\""
  name    = "_dmarc.arepazo.ch"
  ttl     = 1
  type    = "TXT"
  zone_id = local.zone_ids["arepazo.ch"]
}
