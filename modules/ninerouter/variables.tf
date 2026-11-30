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
