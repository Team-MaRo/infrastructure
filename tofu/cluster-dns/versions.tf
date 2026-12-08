terraform {
  required_version = ">= 1.5"

  required_providers {
    cloudflare = {
      source  = "cloudflare/cloudflare"
      version = "~> 5.25"
    }
    hcloud = {
      source  = "hetznercloud/hcloud"
      version = "~> 1.69"
    }
  }

  # Same bucket as the other modules, its own key. The one module with two providers: it reads
  # the servers and writes their names (README, docs/adr/0091).
  backend "s3" {
    bucket = "d3strukt0r-tfstate"
    key    = "cluster-dns/terraform.tfstate"
    region = "nbg1"

    # Credentials come from the [d3strukt0r-hetzner] profile in ~/.aws/credentials (tofu/README.md,
    # "Credentials").
    profile = "d3strukt0r-hetzner"

    endpoints = {
      s3 = "https://nbg1.your-objectstorage.com"
    }

    use_lockfile = true

    # Hetzner Object Storage is S3-compatible but not AWS, so every
    # AWS-specific preflight has to be turned off.
    skip_credentials_validation = true
    skip_region_validation      = true
    skip_requesting_account_id  = true
    skip_metadata_api_check     = true

    # Without this the lock object write fails against Hetzner.
    # See opentofu/opentofu#2605.
    skip_s3_checksum = true
  }
}
