# Zones whose apex is on the prod cluster, like every web name: a proxied CNAME to
# prod.nodes.d3strukt0r.dev, and www the same where something serves it. No wildcards (the admin,
# 2026-12-08): every proxied name is its own record. What serves each name is in the README's
# "Names and what serves them". A zone moving its apex to the cluster is one entry here.
locals {
  cluster_apexes = {
    # The apex redirects to d3strukt0r.dev (kubernetes/components/domain-redirects).
    "d3st.dev"      = { www = false }
    "d3st.org"      = { www = false }
    "d3strukt0r.me" = { www = false }
    # Until something serves manuele-vaccari.ch on the cluster, Traefik answers 404 (with its
    # default certificate, kubernetes/components/traefik).
    "manuele-vaccari.ch" = { www = false }
    # The wedding website (kubernetes/components/wedding-manuele-robine).
    "manuele-robine.wedding" = { www = true }
    # Former names of the old wundexpertinplus site: apex and www redirect to
    # https://www.wundexpertinplus.com (kubernetes/components/domain-redirects).
    "wundexpertinplus.ch" = { www = true }
    "wundexpertin-bl.ch"  = { www = true }
  }

  cluster_apex_records = merge([
    for zone, z in local.cluster_apexes : merge(
      { "${zone} apex" = { zone = zone, name = zone } },
      z.www ? { "${zone} www" = { zone = zone, name = "www.${zone}" } } : {},
    )
  ]...)
}

resource "cloudflare_dns_record" "cluster_apex" {
  for_each = local.cluster_apex_records
  provider = cloudflare.personal

  content = "prod.nodes.d3strukt0r.dev"
  name    = each.value.name
  proxied = true
  ttl     = 1
  type    = "CNAME"
  zone_id = local.zone_ids[each.value.zone]

  lifecycle {
    precondition {
      condition     = local.zones[each.value.zone].account == "personal"
      error_message = "Cluster apex records are written with the personal account's provider; ${each.value.zone} is in another account."
    }
  }
}
