# Zones whose apex is on a cluster, like every web name: a proxied CNAME, and where something
# serves www a CNAME from www to the apex. A customer application's apex points at its alias
# (`alias`, the words from tofu/cluster-dns, `tofu output customer_aliases` there; docs/adr/0092),
# the admin's own apexes at prod.nodes.d3strukt0r.dev. No wildcards (the admin, 2026-12-08): every
# proxied name is its own record. What serves each name is in the README's "Names and what serves
# them". A zone moving its apex to the cluster is one entry here.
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
    "manuele-robine.wedding" = { www = true, alias = "curious-baboon" }
    # Former names of the old wundexpertinplus site: apex and www redirect to
    # https://www.wundexpertinplus.com (kubernetes/components/domain-redirects).
    "wundexpertinplus.ch" = { www = true, alias = "pleasing-blowfish" }
    "wundexpertin-bl.ch"  = { www = true, alias = "pleasing-blowfish" }
  }

  cluster_apex_records = merge([
    for zone, z in local.cluster_apexes : merge(
      { "${zone} apex" = { zone = zone, name = zone, target = try("${z.alias}.customers.d3strukt0r.dev", "prod.nodes.d3strukt0r.dev") } },
      z.www ? { "${zone} www" = { zone = zone, name = "www.${zone}", target = zone } } : {},
    )
  ]...)
}

resource "cloudflare_dns_record" "cluster_apex" {
  for_each = local.cluster_apex_records
  provider = cloudflare.personal

  content = each.value.target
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
