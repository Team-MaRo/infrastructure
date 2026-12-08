# Every name here is generated from the servers themselves, so a new or replaced node gets its
# names from the next apply, and nobody types an address (docs/adr/0091). All DNS-only: SSH and
# the Kubernetes API cannot pass Cloudflare's proxy, and the pool is a CNAME target - a service's
# own record decides whether it is proxied.

data "hcloud_servers" "prod" {
  with_selector = "cluster=prod"
}

data "cloudflare_zone" "d3strukt0r_dev" {
  filter = {
    name = "d3strukt0r.dev"
  }
}

locals {
  zone    = "d3strukt0r.dev"
  servers = { for s in data.hcloud_servers.prod.servers : s.name => s }

  # name -> the servers whose addresses it holds:
  #   <node>.nodes - each node, for SSH, Ansible and its reverse DNS (tofu/hcloud);
  #   api.prod     - the k3s servers, for the kubeconfig and the API certificate's names;
  #   prod.nodes   - the ingress nodes, the pool every web name points at.
  names = merge(
    { for name, s in local.servers : "${name}.nodes" => [name] },
    { "api.prod" = [for name, s in local.servers : name if s.labels["role"] == "server"] },
    { "prod.nodes" = [for name, s in local.servers : name if lookup(s.labels, "ingress", "false") == "true"] },
  )

  records = merge([
    for label, members in local.names : merge([
      for name in members : merge(
        { "${label} ${name} A" = { name = "${label}.${local.zone}", type = "A", content = local.servers[name].ipv4_address } },
        local.servers[name].ipv6_address == "" ? {} : {
          "${label} ${name} AAAA" = { name = "${label}.${local.zone}", type = "AAAA", content = local.servers[name].ipv6_address }
        },
      )
    ]...)
  ]...)
}

resource "cloudflare_dns_record" "this" {
  for_each = local.records

  zone_id = data.cloudflare_zone.d3strukt0r_dev.zone_id
  name    = each.value.name
  type    = each.value.type
  content = each.value.content
  proxied = false
  # Short, so a node that leaves a name is gone from clients' caches within minutes.
  ttl     = 300
  comment = "tofu/cluster-dns"

  lifecycle {
    precondition {
      condition     = length(local.names["prod.nodes"]) > 0
      error_message = "No server carries the label ingress=true: the pool prod.nodes would be empty. Set it in tofu/hcloud/locals.tf first."
    }
  }
}
