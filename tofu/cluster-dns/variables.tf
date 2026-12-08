# Both are their own tokens, not tofu/hcloud's or tofu/cloudflare's: this module only reads the
# servers and only writes one zone (README, "Credentials").

variable "hcloud_token" {
  description = "Read-only Hetzner Cloud API token for the prod project. Set in terraform.tfvars."
  type        = string
  sensitive   = true
}

variable "cloudflare_token" {
  description = "Cloudflare API token limited to the zone d3strukt0r.dev (Zone Read, DNS Edit). Set in terraform.tfvars."
  type        = string
  sensitive   = true
}
