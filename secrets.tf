resource "terraform_data" "postgres_secret" {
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
    content     = var.postgres_password
    destination = "/tmp/iac-secret-${self.id}/password"
  }

  provisioner "remote-exec" {
    inline = [
      "set -eu",
      "trap 'rm -rf /tmp/iac-secret-${self.id}' EXIT",
      "sudo -n install -o root -g root -m 0600 /tmp/iac-secret-${self.id}/password '${var.host_root}/secrets/postgres-password'",
    ]
  }
}

resource "terraform_data" "app_secrets" {
  for_each = var.apps

  triggers_replace = [terraform_data.host.id, var.credentials_revision, each.value.user]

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
    content     = var.app_infisical_tokens[each.key]
    destination = "/tmp/iac-secret-${self.id}/token"
  }

  provisioner "remote-exec" {
    inline = [
      "set -eu",
      "trap 'rm -rf /tmp/iac-secret-${self.id}' EXIT",
      "sudo -n install -o '${split(":", each.value.user)[0]}' -g '${split(":", each.value.user)[1]}' -m 0400 /tmp/iac-secret-${self.id}/token '${var.host_root}/secrets/apps/${each.key}-token'",
    ]
  }
}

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
