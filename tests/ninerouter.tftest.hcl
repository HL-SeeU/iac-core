mock_provider "docker" {}
mock_provider "cloudflare" {}

variables {
  cloudflare_dns_enabled      = false
  cloudflare_main_domain      = "seeu.pro.vn"
  ssh_host                    = "203.0.113.10"
  ssh_user                    = "deploy"
  ssh_host_key                = "ssh-ed25519 dGVzdA=="
  acme_email                  = "ops@example.com"
  postgres_password           = "test-password"
  ninerouter_initial_password = "test-ninerouter-password"
  ninerouter_jwt_secret       = "test-ninerouter-jwt"
  ninerouter_api_key_secret   = "test-ninerouter-apikey"
  ninerouter_machine_id_salt  = "test-ninerouter-salt"
  name                        = "test-9router"
  network                     = "proxy"
  main_domain                 = "example.com"
  secret_directory            = "/opt/iac-core/secrets/ninerouter"
}

run "https_route_labels" {
  command = plan
  module {
    source = "./modules/ninerouter"
  }
  assert {
    condition = (
      contains(docker_container.this.labels, { label = "traefik.http.routers.test-9router.rule", value = "Host(`ai.example.com`)" }) &&
      contains(docker_container.this.labels, { label = "traefik.http.routers.test-9router.entrypoints", value = "websecure" }) &&
      contains(docker_container.this.labels, { label = "traefik.http.routers.test-9router.tls.certresolver", value = "letsencrypt" }) &&
      contains(docker_container.this.labels, { label = "traefik.http.services.test-9router.loadbalancer.server.port", value = "20128" }) &&
      docker_container.this.user == "0:0" &&
      length(docker_container.this.ports) == 0 &&
      length(docker_container.this.networks_advanced) == 1 &&
      one(docker_container.this.networks_advanced).name == "proxy"
    )
    error_message = "9router must route ai.example.com over HTTPS to port 20128 without published ports or extra networks."
  }
}

run "secret_wrapper_and_mounts" {
  command = plan
  module {
    source = "./modules/ninerouter"
  }
  assert {
    condition = (
      docker_container.this.command[0] == "/bin/sh" &&
      docker_container.this.command[1] == "-ec" &&
      strcontains(docker_container.this.command[2], "exec node custom-server.js") &&
      alltrue([for name in ["initial-password", "jwt-secret", "api-key-secret", "machine-id-salt"] :
      strcontains(docker_container.this.command[2], "/run/secrets/${name}")]) &&
      length(docker_container.this.mounts) == 4 &&
      alltrue([for m in docker_container.this.mounts :
        m.type == "bind" && m.read_only &&
        startswith(m.source, "/opt/iac-core/secrets/ninerouter/") &&
      startswith(m.target, "/run/secrets/")]) &&
      contains(docker_container.this.env, "AUTH_COOKIE_SECURE=true") &&
      contains(docker_container.this.env, "REQUIRE_API_KEY=true") &&
      contains(docker_container.this.env, "BASE_URL=https://ai.example.com") &&
      contains(docker_container.this.env, "DATA_DIR=/app/data") &&
      alltrue([for e in docker_container.this.env :
        !strcontains(e, "JWT_SECRET=") && !strcontains(e, "INITIAL_PASSWORD=") &&
      !strcontains(e, "API_KEY_SECRET=") && !strcontains(e, "MACHINE_ID_SALT=")])
    )
    error_message = "Secrets must arrive as read-only files read by the wrapper, never as Terraform-provided env values."
  }
}

run "data_volume_and_healthcheck" {
  command = plan
  module {
    source = "./modules/ninerouter"
  }
  assert {
    condition     = docker_volume.data.name == "test-9router-data"
    error_message = "SQLite state needs a protected named volume."
  }
  assert {
    condition = anytrue([for v in docker_container.this.volumes :
    v.volume_name == "test-9router-data" && v.container_path == "/app/data"])
    error_message = "The data volume must mount at /app/data."
  }
  assert {
    condition     = one(docker_container.this.healthcheck).test == tolist(["CMD", "wget", "-qO", "/dev/null", "http://127.0.0.1:20128/api/health"])
    error_message = "Readiness must be gated on /api/health."
  }
  assert {
    condition     = docker_container.this.wait == true
    error_message = "Terraform must wait for 9router readiness."
  }
  assert {
    condition     = terraform_data.secret_revision.triggers_replace == "1"
    error_message = "Secret revision must trigger replacement."
  }
}

run "ninerouter_hostname_and_dns_disabled" {
  command = plan
  assert {
    condition = (
      module.ninerouter.hostname == "ai.seeu.pro.vn" &&
      length(cloudflare_dns_record.ninerouter) == 0
    )
    error_message = "9router hostname must follow the main domain and DNS must stay disabled by default."
  }
}

run "ninerouter_dns" {
  command = plan
  variables {
    cloudflare_dns_enabled = true
    cloudflare_zone_id     = "1234567890abcdef1234567890abcdef"
  }
  assert {
    condition = (
      cloudflare_dns_record.ninerouter[0].name == "ai.seeu.pro.vn" &&
      cloudflare_dns_record.ninerouter[0].type == "CNAME" &&
      cloudflare_dns_record.ninerouter[0].content == "seeu.pro.vn" &&
      cloudflare_dns_record.ninerouter[0].zone_id == var.cloudflare_zone_id &&
      cloudflare_dns_record.ninerouter[0].proxied &&
      cloudflare_dns_record.ninerouter[0].ttl == 1 &&
      !contains(keys(cloudflare_dns_record.dynamic_service), "ai.seeu.pro.vn")
    )
    error_message = "9router must get one proxied CNAME to the main domain, excluded from dynamic discovery."
  }
}

run "empty_ninerouter_secret" {
  command = plan
  variables {
    ninerouter_jwt_secret = " "
  }
  expect_failures = [var.ninerouter_jwt_secret]
}
