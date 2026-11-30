locals {
  database_name = "${var.name_prefix}-postgres"
}

module "traefik" {
  source = "./modules/traefik"

  name                     = "${var.name_prefix}-traefik"
  network                  = docker_network.proxy.name
  trusted_proxy_cidrs      = local.cloudflare_proxy_cidrs
  acme_email               = var.acme_email
  main_domain              = var.cloudflare_main_domain
  observability_enabled    = module.observability.enabled
  tracing_endpoint         = module.observability.tracing_endpoint
  tcp_entrypoints          = local.traefik_tcp_entrypoints
  dynamic_config_directory = local.traefik_dynamic_directory

  depends_on = [terraform_data.host, terraform_data.traefik_files]
}

module "database" {
  source = "./modules/database"

  name               = local.database_name
  network            = docker_network.database.name
  password_file_path = "${var.host_root}/secrets/postgres-password"

  depends_on = [terraform_data.postgres_secret]
}

module "dockhand" {
  source = "./modules/dockhand"

  name        = "${var.name_prefix}-dockhand"
  main_domain = var.cloudflare_main_domain
  network     = docker_network.proxy.name

  depends_on = [terraform_data.host]
}

module "ninerouter" {
  source = "./modules/ninerouter"

  name             = "${var.name_prefix}-9router"
  main_domain      = var.cloudflare_main_domain
  network          = docker_network.proxy.name
  secret_directory = "${var.host_root}/secrets/ninerouter"
  secret_revision  = var.credentials_revision

  depends_on = [terraform_data.host, terraform_data.ninerouter_secrets]
}

module "apps" {
  for_each = var.apps
  source   = "./modules/app-container"

  name        = "${var.name_prefix}-${each.key}"
  image       = each.value.image
  memory_mb   = each.value.memory_mb
  cpus        = each.value.cpus
  user        = each.value.user
  command     = each.value.command
  healthcheck = each.value.healthcheck
  networks = concat(
    [docker_network.proxy.name],
    each.value.database_access ? [docker_network.database.name] : [],
  )
  environment = merge(
    each.value.database_access ? { DB_HOST = local.database_name } : {},
    each.value.environment,
  )
  infisical_project_id  = each.value.infisical_project_id
  infisical_environment = each.value.infisical_environment
  infisical_path        = each.value.infisical_path
  infisical_token_path  = "${var.host_root}/secrets/apps/${each.key}-token"
  secret_revision       = var.credentials_revision

  labels = {
    "traefik.enable"                                             = "true"
    "traefik.docker.network"                                     = docker_network.proxy.name
    "traefik.http.routers.${each.key}.rule"                      = "Host(`${each.value.domain}`)"
    "traefik.http.routers.${each.key}.entrypoints"               = "websecure"
    "traefik.http.routers.${each.key}.tls"                       = "true"
    "traefik.http.routers.${each.key}.tls.certresolver"          = "letsencrypt"
    "traefik.http.routers.${each.key}.service"                   = each.key
    "traefik.http.services.${each.key}.loadbalancer.server.port" = tostring(each.value.port)
  }

  depends_on = [terraform_data.app_secrets, module.database, module.traefik]
}
