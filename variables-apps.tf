variable "apps" {
  description = "Service definitions. Environment must contain only non-secret configuration. Required pipeline input (TF_VAR_apps JSON, validated by scripts/runner-env.sh)."
  type = map(object({
    image                 = string
    domain                = string
    port                  = number
    command               = list(string)
    user                  = string
    memory_mb             = optional(number, 256)
    cpus                  = optional(number, 0.5)
    environment           = optional(map(string), {})
    database_access       = optional(bool, true)
    infisical_project_id  = string
    infisical_environment = optional(string, "prod")
    infisical_path        = string
    healthcheck           = optional(list(string))
  }))
  default = {}
  validation {
    condition = alltrue([
      for name, app in var.apps :
      can(regex("^[a-z][a-z0-9-]*$", name)) &&
      can(regex("^[A-Za-z0-9][A-Za-z0-9.-]*\\.[A-Za-z]{2,}$", app.domain)) &&
      app.port >= 1 && app.port <= 65535 && floor(app.port) == app.port &&
      app.memory_mb >= 16 && floor(app.memory_mb) == app.memory_mb && app.cpus > 0 &&
      length(app.command) > 0 && alltrue([for arg in app.command : length(arg) > 0]) &&
      can(regex("^[0-9]+:[0-9]+$", app.user)) && length(app.infisical_project_id) > 0 &&
      startswith(app.infisical_path, "/") &&
      (app.healthcheck == null ? true : length(app.healthcheck) > 0)
    ])
    error_message = "Each app needs a valid name/domain/port, positive limits, command, numeric UID:GID, Infisical project/path, and a non-empty healthcheck if specified."
  }

  validation {
    condition     = length(distinct([for app in values(var.apps) : app.domain])) == length(var.apps)
    error_message = "App domains must be unique."
  }
}
