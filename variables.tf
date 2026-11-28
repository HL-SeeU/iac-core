variable "host_root" {
  type        = string
  default     = "/opt/iac-core"
  description = "Host directory for automatically provisioned secret files. Optional pipeline override; scripts/runner-env.sh defaults it to /opt/iac-core."
  validation {
    condition     = can(regex("^/[A-Za-z0-9_-]+(/[A-Za-z0-9_-]+)*$", var.host_root))
    error_message = "Use an absolute path containing only letters, digits, underscores and hyphens."
  }
}

variable "name_prefix" {
  type        = string
  default     = "iac-core"
  description = "Prefix for Docker containers, networks and volumes. Optional pipeline override."
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]*$", var.name_prefix))
    error_message = "Use lowercase letters, digits and hyphens, starting with a letter."
  }
}

variable "acme_email" {
  type        = string
  description = "Email for Let's Encrypt account registration. Required pipeline input (TF_VAR_acme_email, checked by scripts/runner-env.sh)."
  validation {
    condition     = can(regex("^[^@ ]+@[^@ ]+\\.[^@ ]+$", var.acme_email))
    error_message = "Provide a valid email address."
  }
}

variable "credentials_revision" {
  type        = string
  default     = "1"
  description = "Bump after credential rotation to redeliver files and recreate app containers. Optional pipeline override."
  validation {
    condition     = length(trimspace(var.credentials_revision)) > 0
    error_message = "credentials_revision must not be empty."
  }
}
