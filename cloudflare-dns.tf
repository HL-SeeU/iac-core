locals {
  # Keep in sync with https://www.cloudflare.com/ips/.
  cloudflare_proxy_cidrs = [
    "173.245.48.0/20",
    "103.21.244.0/22",
    "103.22.200.0/22",
    "103.31.4.0/22",
    "141.101.64.0/18",
    "108.162.192.0/18",
    "190.93.240.0/20",
    "188.114.96.0/20",
    "197.234.240.0/22",
    "198.41.128.0/17",
    "162.158.0.0/15",
    "104.16.0.0/13",
    "104.24.0.0/14",
    "172.64.0.0/13",
    "131.0.72.0/22",
    "2400:cb00::/32",
    "2606:4700::/32",
    "2803:f800::/32",
    "2405:b500::/32",
    "2405:8100::/32",
    "2a06:98c0::/29",
    "2c0f:f248::/32",
  ]
}

resource "cloudflare_dns_record" "traefik_main_domain" {
  count = var.cloudflare_dns_enabled ? 1 : 0

  zone_id = var.cloudflare_zone_id
  name    = var.cloudflare_main_domain
  type    = "A"
  content = var.ssh_host
  ttl     = 1
  proxied = true
  comment = "Terraform-managed Traefik origin"

  lifecycle {
    precondition {
      condition     = can(cidrnetmask("${var.ssh_host}/32"))
      error_message = "TF_VAR_ssh_host must be the VM's public IPv4 address when managing a Cloudflare A record."
    }
  }

  depends_on = [module.traefik]
}

resource "cloudflare_dns_record" "traefik_www" {
  count = var.cloudflare_dns_enabled ? 1 : 0

  zone_id = var.cloudflare_zone_id
  name    = "www.${var.cloudflare_main_domain}"
  type    = "A"
  content = var.ssh_host
  ttl     = 1
  proxied = true
  comment = "Terraform-managed www alias for Traefik"
}

resource "cloudflare_dns_record" "dockhand" {
  count = var.cloudflare_dns_enabled ? 1 : 0

  zone_id = var.cloudflare_zone_id
  name    = module.dockhand.hostname
  type    = "CNAME"
  content = cloudflare_dns_record.traefik_main_domain[0].name
  ttl     = 1
  proxied = true
  comment = "Terraform-managed Dockhand HTTPS hostname"
}

resource "cloudflare_dns_record" "ninerouter" {
  count = var.cloudflare_dns_enabled ? 1 : 0

  zone_id = var.cloudflare_zone_id
  name    = module.ninerouter.hostname
  type    = "CNAME"
  content = cloudflare_dns_record.traefik_main_domain[0].name
  ttl     = 1
  proxied = true
  comment = "Terraform-managed 9router AI gateway"
}

resource "cloudflare_dns_record" "traefik_dashboard" {
  count = var.cloudflare_dns_enabled ? 1 : 0

  zone_id = var.cloudflare_zone_id
  name    = module.traefik.dashboard_hostname
  type    = "CNAME"
  content = cloudflare_dns_record.traefik_main_domain[0].name
  ttl     = 1
  proxied = true
  comment = "Terraform-managed Traefik dashboard"
}

# For file provider dynamic services
resource "cloudflare_dns_record" "dynamic_service" {
  for_each = var.cloudflare_dns_enabled ? setsubtract(local.traefik_dynamic_hostnames, toset([
    lower(var.cloudflare_main_domain),
    lower("www.${var.cloudflare_main_domain}"),
    lower(module.dockhand.hostname),
    lower(module.ninerouter.hostname),
    lower(module.traefik.dashboard_hostname),
  ])) : toset([])

  zone_id = var.cloudflare_zone_id
  name    = each.key
  type    = "CNAME"
  content = cloudflare_dns_record.traefik_main_domain[0].name
  ttl     = 1
  proxied = true
  comment = "Terraform-managed Traefik dynamic service"

  lifecycle {
    precondition {
      condition = (
        length(each.key) <= 253 &&
        can(regex("^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?(\\.[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?)+$", each.key)) &&
        endswith(each.key, ".${lower(var.cloudflare_main_domain)}")
      )
      error_message = "Dynamic HTTP Host domains must be valid subdomains of cloudflare_main_domain: ${each.key}."
    }
  }
}
