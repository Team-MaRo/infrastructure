# Zones whose apex is on the prod cluster, like every web name: a proxied CNAME to
# prod.d3strukt0r.dev, plus one second name - the wildcard, which follows through its CNAME to the
# apex, or www, a CNAME to prod.d3strukt0r.dev like the apex. What serves each apex is in the
# README's "Names and what serves them". A zone moving its apex to the cluster is one entry here.
locals {
  cluster_apexes = {
    # The apex redirects to d3strukt0r.dev (kubernetes/components/domain-redirects); the wildcard
    # gets Traefik's 404.
    "d3st.dev"      = { alias = "wildcard" }
    "d3st.org"      = { alias = "wildcard" }
    "d3strukt0r.me" = { alias = "wildcard" }
    # Until something serves manuele-vaccari.ch on the cluster, Traefik answers 404.
    "manuele-vaccari.ch" = { alias = "wildcard" }
    # The wedding website (kubernetes/components/wedding-manuele-robine); www. follows through the
    # wildcard.
    "manuele-robine.wedding" = { alias = "wildcard" }
    # Former names of the old wundexpertinplus site: apex and www redirect to
    # https://www.wundexpertinplus.com (kubernetes/components/domain-redirects).
    "wundexpertinplus.ch" = { alias = "www" }
    "wundexpertin-bl.ch"  = { alias = "www" }
  }

  cluster_apex_records = merge([
    for zone, z in local.cluster_apexes : {
      "${zone} apex" = { zone = zone, name = zone, content = "prod.d3strukt0r.dev" }
      "${zone} ${z.alias}" = {
        zone    = zone
        name    = z.alias == "wildcard" ? "*.${zone}" : "www.${zone}"
        content = z.alias == "wildcard" ? zone : "prod.d3strukt0r.dev"
      }
    }
  ]...)
}

resource "cloudflare_dns_record" "cluster_apex" {
  for_each = local.cluster_apex_records
  provider = cloudflare.personal

  content = each.value.content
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
