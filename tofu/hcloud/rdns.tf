# Reverse DNS: each node's addresses point back at its node name, which tofu/cluster-dns points
# forward at the same addresses (docs/adr/0091). A mail server checks that both directions agree.
# tofu/cluster-dns runs after this module (it reads the servers' labels from here), so a new
# node's address points at its name a minute before the name exists - harmless while no node
# sends mail.
locals {
  rdns = merge([
    for name, s in hcloud_server.this : {
      "${name} ipv4" = { server_id = s.id, ip_address = s.ipv4_address, name = name }
      "${name} ipv6" = { server_id = s.id, ip_address = s.ipv6_address, name = name }
    }
  ]...)
}

resource "hcloud_rdns" "this" {
  for_each = local.rdns

  server_id  = each.value.server_id
  ip_address = each.value.ip_address
  dns_ptr    = "${each.value.name}.nodes.d3strukt0r.dev"
}
