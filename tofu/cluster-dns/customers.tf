# One alias per customer whose DNS stays elsewhere: <two words>.customers.d3strukt0r.dev, a
# DNS-only CNAME to the pool. The customer points their own records at it once; moving the cluster
# changes the pool, never the customer's records (docs/adr/0092). The words name nobody; the
# record's comment, which Cloudflare keeps in the account and never serves, says whose it is.
# A customer whose zone is in our own account needs no alias - its records point at the pool
# directly (tofu/cloudflare). Customers that must stay private get the same shape in the private
# repository, never here.
#
# The words are written here, drawn once when the customer is added (README "Adding a customer
# alias"), and never change: a customer's DNS points at them, and only the customer could follow a
# new name. So neither the key nor `alias` is ever renamed, and the record cannot be destroyed.
locals {
  customers = {
    # The shop's zone is in its own Cloudflare account (tofu/cloudflare, records_arepazo_ch.tf).
    arepazo = { alias = "cuddly-boar", hostnames = ["arepazo.ch", "www.arepazo.ch"] }
  }
}

resource "cloudflare_dns_record" "customer" {
  for_each = local.customers

  zone_id = data.cloudflare_zone.d3strukt0r_dev.zone_id
  name    = "${each.value.alias}.customers.${local.zone}"
  type    = "CNAME"
  content = "prod.nodes.${local.zone}"
  proxied = false
  ttl     = 300
  comment = "alias for ${each.key} (${join(", ", each.value.hostnames)}) - tofu/cluster-dns"

  lifecycle {
    prevent_destroy = true
  }
}

# Two customers with the same words would share one record.
check "customer_aliases_distinct" {
  assert {
    condition     = length(distinct([for c in local.customers : c.alias])) == length(local.customers)
    error_message = "Two customers have the same alias words in local.customers."
  }
}

# The words were drawn by random_pet on 2026-12-09 and are written above since the same day; the
# state forgets the draw without touching anything.
removed {
  from = random_pet.customer

  lifecycle {
    destroy = false
  }
}

output "customer_aliases" {
  description = "Each customer's alias - the name their own DNS points at."
  value       = { for k, r in cloudflare_dns_record.customer : k => r.name }
}
