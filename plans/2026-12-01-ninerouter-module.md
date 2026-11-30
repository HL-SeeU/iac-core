# 9router (ninerouter) Module Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use compose:subagent (recommended) or compose:execute to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a dedicated `ninerouter` Terraform module deploying the 9router AI gateway (`decolua/9router:0.5.123`) at `https://ai.<main-domain>`, dockhand-style, with file-delivered secrets and an auto-managed proxied Cloudflare CNAME.

**Architecture:** Fixed infrastructure module (like `modules/dockhand`): Docker container on the proxy network, Traefik routing via labels, protected named volume for SQLite state. Secrets (`INITIAL_PASSWORD`, `JWT_SECRET`, `API_KEY_SECRET`, `MACHINE_ID_SALT`) follow the `app_secrets` pattern: ephemeral+sensitive root variables → SSH file provisioner → node-owned `0400` files → container command wrapper reads them and execs the upstream CMD. No secret ever enters Docker env or Terraform state.

**Tech Stack:** Terraform >= 1.10 (ephemeral variables), kreuzwerker/docker provider, cloudflare provider, `terraform test` with mock providers, bash runner regression tests.

## Approved Design (conversation, 2026-12-01)

- **[D1]** Module `modules/ninerouter/` (Terraform identifiers cannot start with a digit; container name stays `<prefix>-9router`). Image pinned `decolua/9router:0.5.123`. User `0:0`, keep image entrypoint (`/entrypoint.sh` chowns then `su-exec node`), override CMD with `/bin/sh -ec` wrapper reading 4 secret files then `exec node custom-server.js`. Proxy network only, no published ports, no docker.sock. Volume `<name>-data` → `/app/data`, `prevent_destroy`. Non-secret env: `DATA_DIR=/app/data`, `AUTH_COOKIE_SECURE=true`, `REQUIRE_API_KEY=true`, `BASE_URL=https://ai.<main_domain>`. Healthcheck `wget http://127.0.0.1:20128/api/health`, `wait=true`. Memory 512MB / 0.5 CPU defaults. Recreate on `secret_revision` change. Output `hostname`.
- **[D2]** Secret plumbing: 4 `sensitive + ephemeral` root variables with non-empty validation; `terraform_data.ninerouter_secrets` installs files `1000:1000` `0400` into `<host_root>/secrets/ninerouter/`; `prepare-host.sh` creates the directory `0700`; `runner-env.sh` requires the 4 keys.
- **[D3]** Root wiring: `module "ninerouter"` in `main.tf` (depends_on host + secret delivery); `cloudflare_dns_record.ninerouter` proxied CNAME `ai` → main A record; hostname added to `dynamic_service` exclusion set.
- **[D4]** Tests: new `tests/ninerouter.tftest.hcl` (module + root runs); 4 new variable values in the 5 root-level tftest files; `tests/runner.sh` defaults + missing-key failure case.
- **[D5]** Docs: `config/infisical/README.md` (4 required keys + 9router section + DNS paragraph), `docs/architecture.md` (responsibility row + network boundary paragraph).

## Global Constraints

- Secrets are `sensitive = true` + `ephemeral = true`; used ONLY by SSH file provisioners — never `docker_container.env`, never resource triggers, never state/plans.
- Image default exactly `decolua/9router:0.5.123` (numbered tag, no `v` prefix).
- Module label / directory: `ninerouter`. Container name: `${var.name_prefix}-9router`. Hostname: `ai.${var.cloudflare_main_domain}` (module `sub_domain` default `"ai"`).
- Secret file names: `initial-password`, `jwt-secret`, `api-key-secret`, `machine-id-salt` under `${var.host_root}/secrets/ninerouter/`; owner `1000:1000` (node user of `node:22-alpine`), mode `0400`; parent dir `0700` root.
- Container mounts are bind `mounts` (read_only), not auto-creating volumes; missing source file must be an error.
- DNS record: `type="CNAME"`, `content=cloudflare_dns_record.traefik_main_domain[0].name`, `ttl=1`, `proxied=true`, gated by `var.cloudflare_dns_enabled`.
- Follow existing formatting (2-space indent, aligned `=`); run `terraform fmt -recursive` before every commit.
- Do NOT touch `.terraform.lock.hcl` (no provider changes).
- User adds the 4 Infisical keys themselves before the next deployment — no Infisical/CI workflow changes in this plan.
- Verification commands run from repo root `D:\Workspaces\iac-core` (Windows; bash available via Git Bash): `terraform test`, `bash tests/runner.sh`, `terraform validate`.

---

### Task 1: Module `ninerouter` + module-level tests

**Covers:** D1

**Files:**
- Create: `modules/ninerouter/terraform.tf`
- Create: `modules/ninerouter/variables.tf`
- Create: `modules/ninerouter/main.tf`
- Create: `modules/ninerouter/outputs.tf`
- Test: `tests/ninerouter.tftest.hcl` (module runs only in this task; root runs added in Task 3)

**Interfaces:**
- Consumes: nothing (self-contained module).
- Produces: module inputs `name`, `image`, `memory_mb`, `cpus`, `sub_domain`, `main_domain`, `network`, `secret_directory`, `secret_revision`; output `hostname` (= `"${sub_domain}.${main_domain}"`). Root wiring in Task 3 relies on these exact names. Secret file base names listed in Global Constraints are the contract between Task 2 (delivery) and the wrapper below.

- [ ] **Step 1: Write the failing module tests**

Create `tests/ninerouter.tftest.hcl`:

```hcl
mock_provider "docker" {}

variables {
  name             = "test-9router"
  network          = "proxy"
  main_domain      = "example.com"
  secret_directory = "/opt/iac-core/secrets/ninerouter"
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
    condition = (
      docker_volume.data.name == "test-9router-data" &&
      anytrue([for v in docker_container.this.volumes :
        v.volume_name == "test-9router-data" && v.container_path == "/app/data"]) &&
      one(docker_container.this.healthcheck).test == ["CMD", "wget", "-qO", "/dev/null", "http://127.0.0.1:20128/api/health"] &&
      docker_container.this.wait == true &&
      terraform_data.secret_revision.triggers_replace == "1"
    )
    error_message = "SQLite state needs a protected named volume, an /api/health readiness gate and revision-triggered replacement."
  }
}
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `terraform test -filter=tests/ninerouter.tftest.hcl`
Expected: FAIL — module source `./modules/ninerouter` does not exist yet.

- [ ] **Step 3: Create the module**

`modules/ninerouter/terraform.tf` (same as dockhand):

```hcl
terraform {
  required_providers {
    docker = {
      source = "kreuzwerker/docker"
    }
  }
}
```

`modules/ninerouter/variables.tf`:

```hcl
variable "name" {
  type = string
}

variable "image" {
  type        = string
  default     = "decolua/9router:0.5.123"
  description = "9router image; pin to a reviewed version tag or digest for repeatable deployments."
}

variable "memory_mb" {
  type        = number
  default     = 512
  description = "9router memory limit in MB."
  validation {
    condition     = var.memory_mb >= 128 && floor(var.memory_mb) == var.memory_mb
    error_message = "9router memory must be an integer of at least 128 MB."
  }
}

variable "cpus" {
  type        = number
  default     = 0.5
  description = "9router CPU quota."
  validation {
    condition     = var.cpus > 0
    error_message = "9router CPUs must be positive."
  }
}

variable "sub_domain" {
  type        = string
  default     = "ai"
  description = "Subdomain for the 9router AI gateway."
  validation {
    condition     = can(regex("^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$", var.sub_domain))
    error_message = "9router sub_domain must be a valid lowercase DNS label."
  }
}

variable "main_domain" {
  type        = string
  description = "Parent domain for the public 9router HTTPS hostname."
  validation {
    condition     = can(regex("^[A-Za-z0-9][A-Za-z0-9.-]*\\.[A-Za-z]{2,}$", var.main_domain))
    error_message = "A valid main_domain is required for the public 9router route."
  }
}

variable "network" {
  type        = string
  description = "Docker proxy network always shared with Traefik."
  validation {
    condition     = length(trimspace(var.network)) > 0
    error_message = "A non-empty Traefik network is required for 9router."
  }
}

variable "secret_directory" {
  type        = string
  description = "Host directory holding the delivered 9router secret files (root-only parent, node-readable files)."
  validation {
    condition     = can(regex("^/[A-Za-z0-9_-]+(/[A-Za-z0-9_-]+)*$", var.secret_directory))
    error_message = "secret_directory must be an absolute host path."
  }
}

variable "secret_revision" {
  type        = string
  default     = "1"
  description = "Bump to redeliver secret files and recreate the container."
}
```

`modules/ninerouter/main.tf`:

```hcl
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
```

`modules/ninerouter/outputs.tf`:

```hcl
output "hostname" {
  value       = "${var.sub_domain}.${var.main_domain}"
  description = "9router hostname used by the HTTPS router and DNS record."
}
```

- [ ] **Step 4: Format and run tests to verify they pass**

Run: `terraform fmt -recursive`
Run: `terraform test -filter=tests/ninerouter.tftest.hcl`
Expected: PASS (3 runs). If a `contains`/object assertion fails on extra provider attributes, adjust the assertion to field-wise `alltrue`/`anytrue` checks (as already done for mounts/volumes) — do not weaken what is being verified.

- [ ] **Step 5: Commit**

```bash
git add modules/ninerouter tests/ninerouter.tftest.hcl
git commit -m "feat: add ninerouter module for the 9router AI gateway"
```

---

### Task 2: Secret plumbing (variables, delivery, runner)

**Covers:** D2, D4 (runner + existing test files)

**Files:**
- Modify: `variables-secrets.tf` (append 4 variables)
- Modify: `secrets.tf` (append `terraform_data.ninerouter_secrets`)
- Modify: `scripts/prepare-host.sh:12` (add directory)
- Modify: `scripts/runner-env.sh:39-41` (required keys)
- Modify: `tests/runner.sh` (defaults, mock assertions, failure case)
- Modify: `tests/webmin.tftest.hcl:11`, `tests/observability.tftest.hcl:11`, `tests/mysql-proxy.tftest.hcl:11`, `tests/infrastructure.tftest.hcl:11`, `tests/first-deployment.tftest.hcl:11` (variable values)

**Interfaces:**
- Consumes: nothing from Task 1 (delivery is independent of the module).
- Produces: root variables `ninerouter_initial_password`, `ninerouter_jwt_secret`, `ninerouter_api_key_secret`, `ninerouter_machine_id_salt` (all `string`, sensitive, ephemeral); resource `terraform_data.ninerouter_secrets`; host directory `${var.host_root}/secrets/ninerouter` containing the 4 files named in Global Constraints. Task 3's `depends_on` uses `terraform_data.ninerouter_secrets`.

- [ ] **Step 1: Add the failing runner regression**

In `tests/runner.sh`, inside `defaults()` after the line `export TF_VAR_acme_email=ops@example.test TF_VAR_postgres_password=SECRET_POSTGRES` add:

```bash
  export TF_VAR_ninerouter_initial_password=SECRET_NINEROUTER_PASSWORD
  export TF_VAR_ninerouter_jwt_secret=SECRET_NINEROUTER_JWT
  export TF_VAR_ninerouter_api_key_secret=SECRET_NINEROUTER_APIKEY
  export TF_VAR_ninerouter_machine_id_salt=SECRET_NINEROUTER_SALT
```

In the mock `terraform` script, after `[[ $TF_VAR_postgres_password == SECRET_POSTGRES ]]` add:

```bash
[[ $TF_VAR_ninerouter_initial_password == SECRET_NINEROUTER_PASSWORD ]]
[[ $TF_VAR_ninerouter_jwt_secret == SECRET_NINEROUTER_JWT ]]
[[ $TF_VAR_ninerouter_api_key_secret == SECRET_NINEROUTER_APIKEY ]]
[[ $TF_VAR_ninerouter_machine_id_salt == SECRET_NINEROUTER_SALT ]]
```

After the existing block:

```bash
defaults; unset TF_VAR_postgres_password
expect_failure "missing configuration"
[[ ! -s $work/order ]]
```

add:

```bash
defaults; unset TF_VAR_ninerouter_jwt_secret
expect_failure "missing 9router secret"
[[ ! -s $work/order ]]
```

- [ ] **Step 2: Run to verify it fails**

Run: `bash tests/runner.sh`
Expected: FAIL at `[[ ! -s $work/order ]]` after `ok: missing 9router secret` — the runner does not require the new key yet, so preflight runs and writes to `order` before the mock terraform rejects the unset variable. After Step 3 the runner rejects the missing key **before** preflight, leaving `order` empty.

- [ ] **Step 3: Implement the plumbing**

Append to `variables-secrets.tf`:

```hcl
variable "ninerouter_initial_password" {
  type        = string
  sensitive   = true
  ephemeral   = true
  description = "Infisical-loaded first-login dashboard password for 9router, used only by the SSH file provisioner. Required pipeline input (TF_VAR_ninerouter_initial_password)."
  validation {
    condition     = length(trimspace(var.ninerouter_initial_password)) > 0
    error_message = "Load a non-empty TF_VAR_ninerouter_initial_password from Infisical."
  }
}

variable "ninerouter_jwt_secret" {
  type        = string
  sensitive   = true
  ephemeral   = true
  description = "Infisical-loaded JWT signing secret for 9router dashboard sessions, used only by the SSH file provisioner. Required pipeline input (TF_VAR_ninerouter_jwt_secret)."
  validation {
    condition     = length(trimspace(var.ninerouter_jwt_secret)) > 0
    error_message = "Load a non-empty TF_VAR_ninerouter_jwt_secret from Infisical."
  }
}

variable "ninerouter_api_key_secret" {
  type        = string
  sensitive   = true
  ephemeral   = true
  description = "Infisical-loaded encryption secret for 9router endpoint API keys, used only by the SSH file provisioner. Required pipeline input (TF_VAR_ninerouter_api_key_secret)."
  validation {
    condition     = length(trimspace(var.ninerouter_api_key_secret)) > 0
    error_message = "Load a non-empty TF_VAR_ninerouter_api_key_secret from Infisical."
  }
}

variable "ninerouter_machine_id_salt" {
  type        = string
  sensitive   = true
  ephemeral   = true
  description = "Infisical-loaded machine-id salt for 9router, used only by the SSH file provisioner. Required pipeline input (TF_VAR_ninerouter_machine_id_salt)."
  validation {
    condition     = length(trimspace(var.ninerouter_machine_id_salt)) > 0
    error_message = "Load a non-empty TF_VAR_ninerouter_machine_id_salt from Infisical."
  }
}
```

Append to `secrets.tf`:

```hcl
resource "terraform_data" "ninerouter_secrets" {
  triggers_replace = [terraform_data.host.id, var.credentials_revision]

  connection {
    type     = "ssh"
    host     = var.ssh_host
    user     = var.ssh_user
    port     = var.ssh_port
    agent    = true
    host_key = var.ssh_host_key_check ? var.ssh_host_key : ""
    timeout  = "5m"
  }

  provisioner "remote-exec" {
    inline = ["mkdir -m 700 /tmp/iac-secret-${self.id}"]
  }

  provisioner "file" {
    content     = var.ninerouter_initial_password
    destination = "/tmp/iac-secret-${self.id}/initial-password"
  }

  provisioner "file" {
    content     = var.ninerouter_jwt_secret
    destination = "/tmp/iac-secret-${self.id}/jwt-secret"
  }

  provisioner "file" {
    content     = var.ninerouter_api_key_secret
    destination = "/tmp/iac-secret-${self.id}/api-key-secret"
  }

  provisioner "file" {
    content     = var.ninerouter_machine_id_salt
    destination = "/tmp/iac-secret-${self.id}/machine-id-salt"
  }

  # 1000:1000 is the node user of the node:22-alpine base image; the container
  # wrapper runs as node via su-exec and must be able to read these files.
  provisioner "remote-exec" {
    inline = [
      "set -eu",
      "trap 'rm -rf /tmp/iac-secret-${self.id}' EXIT",
      "sudo -n install -o 1000 -g 1000 -m 0400 /tmp/iac-secret-${self.id}/initial-password '${var.host_root}/secrets/ninerouter/initial-password'",
      "sudo -n install -o 1000 -g 1000 -m 0400 /tmp/iac-secret-${self.id}/jwt-secret '${var.host_root}/secrets/ninerouter/jwt-secret'",
      "sudo -n install -o 1000 -g 1000 -m 0400 /tmp/iac-secret-${self.id}/api-key-secret '${var.host_root}/secrets/ninerouter/api-key-secret'",
      "sudo -n install -o 1000 -g 1000 -m 0400 /tmp/iac-secret-${self.id}/machine-id-salt '${var.host_root}/secrets/ninerouter/machine-id-salt'",
    ]
  }
}
```

In `scripts/prepare-host.sh`, after `install -d -m 0700 "$host_root/secrets/apps"` add:

```bash
install -d -m 0700 "$host_root/secrets/ninerouter"
```

In `scripts/runner-env.sh`, change the required-key loop header from:

```bash
  for name in TF_CLOUD_ORGANIZATION TF_WORKSPACE TF_TOKEN_app_terraform_io \
    TF_VAR_ssh_host TF_VAR_ssh_user TF_VAR_ssh_port TF_VAR_acme_email \
    TF_VAR_postgres_password VM_SSH_PRIVATE_KEY; do
```

to:

```bash
  for name in TF_CLOUD_ORGANIZATION TF_WORKSPACE TF_TOKEN_app_terraform_io \
    TF_VAR_ssh_host TF_VAR_ssh_user TF_VAR_ssh_port TF_VAR_acme_email \
    TF_VAR_postgres_password VM_SSH_PRIVATE_KEY \
    TF_VAR_ninerouter_initial_password TF_VAR_ninerouter_jwt_secret \
    TF_VAR_ninerouter_api_key_secret TF_VAR_ninerouter_machine_id_salt; do
```

- [ ] **Step 4: Add the new variable values to the 5 root-level tftest files**

In `tests/webmin.tftest.hcl`, `tests/observability.tftest.hcl`, `tests/mysql-proxy.tftest.hcl`, after the line `  postgres_password      = "test-password"` add:

```hcl
  ninerouter_initial_password = "test-ninerouter-password"
  ninerouter_jwt_secret       = "test-ninerouter-jwt"
  ninerouter_api_key_secret   = "test-ninerouter-apikey"
  ninerouter_machine_id_salt  = "test-ninerouter-salt"
```

In `tests/infrastructure.tftest.hcl`, after `  postgres_password      = "ephemeral-test-password"` add the same 4 lines (2-space indent).

In `tests/first-deployment.tftest.hcl`, after `    postgres_password      = "ephemeral-plan-only-password"` add the same 4 lines with **4-space** indent (inside the run block).

Do NOT touch `tests/traefik-ratelimit.tftest.hcl` (module-level only, no root variables).

- [ ] **Step 5: Run both suites to verify they pass**

Run: `bash tests/runner.sh`
Expected: ends with `Runner regression tests passed.` including `ok: missing 9router secret`.

Run: `terraform test`
Expected: PASS for all files (ninerouter module runs + all existing runs).

- [ ] **Step 6: Commit**

```bash
git add variables-secrets.tf secrets.tf scripts/prepare-host.sh scripts/runner-env.sh tests/runner.sh tests/webmin.tftest.hcl tests/observability.tftest.hcl tests/mysql-proxy.tftest.hcl tests/infrastructure.tftest.hcl tests/first-deployment.tftest.hcl
git commit -m "feat: deliver 9router secrets as node-owned files via the runner pipeline"
```

---

### Task 3: Root wiring — module call + Cloudflare DNS

**Covers:** D3, D4 (root test runs)

**Files:**
- Modify: `main.tf` (add module call after `module "dockhand"`)
- Modify: `cloudflare-dns.tf:62-92` (new record + exclusion)
- Test: `tests/ninerouter.tftest.hcl` (extend variables block, add root runs)

**Interfaces:**
- Consumes: Task 1 module inputs/output `hostname`; Task 2 `terraform_data.ninerouter_secrets` and the 4 root variables.
- Produces: `module.ninerouter` (output `hostname`), `cloudflare_dns_record.ninerouter` (count-gated list). Nothing later depends on new names.

- [ ] **Step 1: Add the failing root runs**

In `tests/ninerouter.tftest.hcl`, add `mock_provider "cloudflare" {}` after `mock_provider "docker" {}`, extend the file-level `variables` block to the union below (module runs keep using `name`/`network`/`main_domain`/`secret_directory`; root runs use the rest — undeclared-for-target values are ignored, same pattern as `webmin.tftest.hcl`):

```hcl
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
```

Append these root runs:

```hcl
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
```

- [ ] **Step 2: Run to verify the new runs fail**

Run: `terraform test -filter=tests/ninerouter.tftest.hcl`
Expected: FAIL — `module.ninerouter` and `cloudflare_dns_record.ninerouter` do not exist yet.

- [ ] **Step 3: Wire the root**

In `main.tf`, after the `module "dockhand" { ... }` block add:

```hcl
module "ninerouter" {
  source = "./modules/ninerouter"

  name             = "${var.name_prefix}-9router"
  main_domain      = var.cloudflare_main_domain
  network          = docker_network.proxy.name
  secret_directory = "${var.host_root}/secrets/ninerouter"
  secret_revision  = var.credentials_revision

  depends_on = [terraform_data.host, terraform_data.ninerouter_secrets]
}
```

In `cloudflare-dns.tf`, after the `cloudflare_dns_record "dockhand"` resource add:

```hcl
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
```

In the `dynamic_service` `for_each` exclusion list, after `lower(module.dockhand.hostname),` add:

```hcl
    lower(module.ninerouter.hostname),
```

- [ ] **Step 4: Format and run the full suite**

Run: `terraform fmt -recursive`
Run: `terraform test`
Expected: PASS — all files, including the 3 new root runs and the existing `skip_separately_managed_dns` / `webmin_dns` runs (exclusion set changed).

- [ ] **Step 5: Commit**

```bash
git add main.tf cloudflare-dns.tf tests/ninerouter.tftest.hcl
git commit -m "feat: wire ninerouter into the root with a managed Cloudflare CNAME"
```

---

### Task 4: Docs + final verification

**Covers:** D5

**Files:**
- Modify: `config/infisical/README.md` (required key table, DNS paragraph, new section)
- Modify: `docs/architecture.md` (responsibilities table, network boundaries)

**Interfaces:**
- Consumes: final names/paths from Tasks 1–3 (must match exactly).
- Produces: documentation only.

- [ ] **Step 1: Update `config/infisical/README.md`**

In the required-keys table, after the `TF_VAR_postgres_password` row add:

```markdown
| `TF_VAR_ninerouter_initial_password` | 9router first-login dashboard password; change it in the dashboard after deployment |
| `TF_VAR_ninerouter_jwt_secret` | Long random secret signing 9router dashboard sessions |
| `TF_VAR_ninerouter_api_key_secret` | Long random secret encrypting 9router endpoint API keys |
| `TF_VAR_ninerouter_machine_id_salt` | Long random salt for the 9router machine id |
```

In the Cloudflare DNS paragraph, after the sentence ending `...including Webmin.` (the one describing automatic CNAMEs), add:

```markdown
A further proxied CNAME maps `ai.<main-domain>` to the main domain for the
9router AI gateway.
```

After the Traefik-dashboard paragraph (ending `...No dashboard secret or credentials revision is needed.` and the Basic Auth upgrade note), add a new section:

```markdown
## 9router AI gateway

The `ninerouter` module runs `decolua/9router` (pinned version tag) at
`https://ai.<main-domain>` with its SQLite state in a protected named volume.
The four `TF_VAR_ninerouter_*` secrets are delivered as node-owned `0400` files
under `<host_root>/secrets/ninerouter/` and read by the container command
wrapper; they never enter Docker environment variables or Terraform state.
The module enforces `REQUIRE_API_KEY=true` and `AUTH_COOKIE_SECURE=true`.
`INITIAL_PASSWORD` only seeds the first dashboard login: sign in and change it.
Create endpoint API keys in the dashboard for your coding tools. Rotate the
secrets by updating Infisical and bumping `TF_VAR_credentials_revision`.
```

- [ ] **Step 2: Update `docs/architecture.md`**

In the Responsibilities table, after the `Docker administration UI` row add:

```markdown
| AI coding gateway | 9router (`ninerouter` module) with Traefik HTTPS route, protected data volume and file-delivered secrets |
```

In "Network boundaries", after the Dockhand paragraph (ending `...No external authentication or IP allowlist is automatically installed.`) add:

```markdown
9router joins only the proxy network and publishes no host ports. Its dashboard
and OpenAI-compatible API share `ai.<main-domain>` over HTTPS; the module forces
`REQUIRE_API_KEY=true` and `AUTH_COOKIE_SECURE=true`. The first-login password
and signing secrets arrive as read-only files, not container environment values.
```

- [ ] **Step 3: Full verification**

Run: `terraform fmt -check -recursive`
Expected: no output (exit 0).

Run: `terraform validate`
Expected: `Success! The configuration is valid.`

Run: `terraform test`
Expected: PASS, all files.

Run: `bash tests/runner.sh`
Expected: `Runner regression tests passed.`

- [ ] **Step 4: Commit**

```bash
git add config/infisical/README.md docs/architecture.md
git commit -m "docs: document the 9router gateway, its secrets and DNS record"
```

---

## Post-implementation (user actions, not code)

1. Add the 4 `TF_VAR_ninerouter_*` keys to Infisical `prod` `/infrastructure` (long random values, ≥32 chars).
2. Run the deployment workflow / `scripts/terraform.sh apply`.
3. Sign in at `https://ai.seeu.pro.vn`, change the initial password, add provider accounts, create an endpoint API key, confirm "Require API key" is on.
