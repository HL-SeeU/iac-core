resource "docker_image" "this" {
  name         = var.image
  keep_locally = true
}

resource "docker_volume" "data" {
  name = "${var.name}-data"

  lifecycle {
    prevent_destroy = true
  }
}

resource "terraform_data" "secret_revision" {
  triggers_replace = var.secret_revision
}

resource "docker_container" "this" {
  name        = var.name
  image       = docker_image.this.image_id
  restart     = "unless-stopped"
  user        = "0:0" # Image entrypoint chowns data dirs, then drops to node via su-exec.
  memory      = var.memory_mb
  memory_swap = var.memory_mb * 2 # Docker's implicit default made explicit to prevent provider drift.
  cpus        = tostring(var.cpus)

  env = [
    "DATA_DIR=/app/data",
    "AUTH_COOKIE_SECURE=true",
    "REQUIRE_API_KEY=true",
    "BASE_URL=https://${var.sub_domain}.${var.main_domain}",
  ]

  # Keep the image entrypoint (chown + su-exec node). The wrapper runs as node,
  # reads the delivered secret files and execs the upstream CMD. Secret values
  # never pass through Terraform env or state.
  command = ["/bin/sh", "-ec", <<-EOT
    INITIAL_PASSWORD="$(cat /run/secrets/initial-password)"
    JWT_SECRET="$(cat /run/secrets/jwt-secret)"
    API_KEY_SECRET="$(cat /run/secrets/api-key-secret)"
    MACHINE_ID_SALT="$(cat /run/secrets/machine-id-salt)"
    for value in "$INITIAL_PASSWORD" "$JWT_SECRET" "$API_KEY_SECRET" "$MACHINE_ID_SALT"; do
      test -n "$value" || { echo "9router secret file is empty" >&2; exit 1; }
    done
    export INITIAL_PASSWORD JWT_SECRET API_KEY_SECRET MACHINE_ID_SALT
    exec node custom-server.js
  EOT
  ]

  networks_advanced {
    name = var.network
  }

  dynamic "labels" {
    for_each = {
      "traefik.enable"                                             = "true"
      "traefik.docker.network"                                     = var.network
      "traefik.http.routers.${var.name}.rule"                      = "Host(`${var.sub_domain}.${var.main_domain}`)"
      "traefik.http.routers.${var.name}.entrypoints"               = "websecure"
      "traefik.http.routers.${var.name}.tls"                       = "true"
      "traefik.http.routers.${var.name}.tls.certresolver"          = "letsencrypt"
      "traefik.http.routers.${var.name}.service"                   = var.name
      "traefik.http.services.${var.name}.loadbalancer.server.port" = "20128"
    }
    content {
      label = labels.key
      value = labels.value
    }
  }

  dynamic "mounts" {
    for_each = toset(["initial-password", "jwt-secret", "api-key-secret", "machine-id-salt"])
    content {
      type      = "bind"
      source    = "${var.secret_directory}/${mounts.value}"
      target    = "/run/secrets/${mounts.value}"
      read_only = true
    }
  }

  volumes {
    volume_name    = docker_volume.data.name
    container_path = "/app/data"
  }

  healthcheck {
    test         = ["CMD", "wget", "-qO", "/dev/null", "http://127.0.0.1:20128/api/health"]
    interval     = "30s"
    timeout      = "5s"
    retries      = 3
    start_period = "30s"
  }

  wait         = true
  wait_timeout = 180
  log_driver   = "json-file"
  log_opts     = { "max-size" = "10m", "max-file" = "3" }

  lifecycle {
    replace_triggered_by = [terraform_data.secret_revision]
  }
}
