variable "name" {
  type = string
}

variable "image" {
  type        = string
  default     = "postgres:17-bookworm"
  description = "PostgreSQL image; major version upgrades require a separate migration."
}

variable "network" {
  type = string
}

variable "password_file_path" {
  type        = string
  description = "Existing secret file on the Docker host, never read by Terraform."
}

variable "memory_mb" {
  type        = number
  default     = 1024
  description = "PostgreSQL memory limit in MB."
  validation {
    condition     = var.memory_mb >= 128 && floor(var.memory_mb) == var.memory_mb
    error_message = "Database memory must be an integer of at least 128 MB."
  }
}

variable "cpus" {
  type        = number
  default     = 1
  description = "PostgreSQL CPU quota."
  validation {
    condition     = var.cpus > 0
    error_message = "Database CPU quota must be positive."
  }
}
