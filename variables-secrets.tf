variable "postgres_password" {
  type        = string
  sensitive   = true
  ephemeral   = true
  description = "Infisical-loaded administrator password, used only by the SSH file provisioner. Required pipeline input (TF_VAR_postgres_password)."
  validation {
    condition     = length(trimspace(var.postgres_password)) > 0
    error_message = "Load a non-empty TF_VAR_postgres_password from Infisical."
  }
}

variable "app_infisical_tokens" {
  type        = map(string)
  default     = {}
  sensitive   = true
  ephemeral   = true
  description = "Infisical-loaded service tokens keyed by app name; never persisted in state or plans. Required for every app in var.apps (TF_VAR_app_infisical_tokens)."
  validation {
    condition = alltrue([
      for name in keys(var.apps) :
      try(length(trimspace(var.app_infisical_tokens[name])) > 0, false)
    ])
    error_message = "TF_VAR_app_infisical_tokens must contain a non-empty token for every configured app."
  }
}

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
