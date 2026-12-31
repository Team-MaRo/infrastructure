# One alias per customer application: <two words>.customers.d3strukt0r.dev, a DNS-only CNAME to
# the pool of the cluster the application runs on. Every hostname of the application points at its
# alias, wherever that hostname's zone is, so one application moves to another cluster by changing
# its `cluster` here, without touching any zone (docs/adr/0092). The words name nobody; the
# record's comment, which Cloudflare keeps in the account and never serves, says whose it is.
# Customers that must stay private get the same shape in the private repository, never here.
#
# The words are written here, drawn once when the application is added (README "Adding a customer
# alias"), and never change: a customer's DNS may point at them, and only the customer could follow
# a new name. So `alias` never changes, the key only with a `moved` block, and the record cannot be
# destroyed.
locals {
  customers = {
    # The shop's zone is in its own Cloudflare account (tofu/cloudflare, records_arepazo_ch.tf).
    arepazo = {
      alias     = "cuddly-boar"
      cluster   = "prod"
      hostnames = ["arepazo.ch", "www.arepazo.ch"]
    }
    wedding-manuele-robine = {
      alias     = "curious-baboon"
      cluster   = "prod"
      hostnames = ["manuele-robine.wedding", "www.manuele-robine.wedding", "api.manuele-robine.wedding"]
    }
    rubynnn-portfolio = {
      alias     = "noble-sloth"
      cluster   = "prod"
      hostnames = ["old.robines.space"]
    }
    # The .ch names redirect to the customer's site (kubernetes/components/domain-redirects).
    wundexpertinplus = {
      alias   = "pleasing-blowfish"
      cluster = "prod"
      hostnames = [
        "old.wundexpertinplus.com",
        "wundexpertinplus.ch", "www.wundexpertinplus.ch",
        "wundexpertin-bl.ch", "www.wundexpertin-bl.ch",
      ]
    }
  }
}

resource "cloudflare_dns_record" "customer" {
  for_each = local.customers

  zone_id = data.cloudflare_zone.d3strukt0r_dev.zone_id
  name    = "${each.value.alias}.customers.${local.zone}"
  type    = "CNAME"
  content = "${each.value.cluster}.nodes.${local.zone}"
  proxied = false
  ttl     = 300
  # A comment holds at most 100 characters on the free plan: the application, not its hostnames.
  comment = "alias for ${each.key} - tofu/cluster-dns"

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
