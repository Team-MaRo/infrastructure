resource "hcloud_placement_group" "prod" {
  name = "prod"
  type = "spread"
}

# Workers spread among themselves only; what must survive one host failure runs on the servers
# (docs/adr/0094).
resource "hcloud_placement_group" "prod_workers" {
  name = "prod-workers"
  type = "spread"
}
