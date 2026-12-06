variable "subscription_id" { type = string }
variable "tenant_id" { type = string }

variable "resource_group_name" {
  type    = string
  default = "gitops-ch08-rg"
}

variable "cluster_name" {
  type    = string
  default = "aks-gitops-ch08"
}

# Key Vault names are global and, with purge protection, stay reserved for the
# retention period after a destroy. A random suffix keeps re-runs possible.
variable "key_vault_name_prefix" {
  type    = string
  default = "kv-gitops-ch12"
}

variable "app_namespace" {
  type    = string
  default = "weather-app"
}

# The one secret each identity may read. Both must exist before the second
# apply (README step 1): Azure accepts a role assignment on a secret only
# once the secret exists.
variable "app_secret_name" {
  type    = string
  default = "weather-app-db"
}

variable "platform_secret_name" {
  type    = string
  default = "platform-registry-dockerconfig"
}
