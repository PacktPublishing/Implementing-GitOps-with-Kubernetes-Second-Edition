data "azurerm_client_config" "current" {}

data "azurerm_resource_group" "main" {
  name = var.resource_group_name
}

data "azurerm_kubernetes_cluster" "main" {
  name                = var.cluster_name
  resource_group_name = var.resource_group_name
}

locals {
  issuer = data.azurerm_kubernetes_cluster.main.oidc_issuer_url
}

resource "random_string" "suffix" {
  length  = 6
  special = false
  upper   = false
}

# Key Vault with Azure RBAC (no access policies) and purge protection.
# For production, also disable public network access and use a private
# endpoint; it is left open here so the walkthrough works from a laptop.
resource "azurerm_key_vault" "app" {
  name                       = "${var.key_vault_name_prefix}-${random_string.suffix.result}"
  location                   = data.azurerm_resource_group.main.location
  resource_group_name        = data.azurerm_resource_group.main.name
  tenant_id                  = var.tenant_id
  sku_name                   = "standard"
  rbac_authorization_enabled = true
  purge_protection_enabled   = true
  soft_delete_retention_days = 30
}

# With Azure RBAC, Owner or Contributor on the vault gives no access to its
# data. The operator who writes the secret values needs this role. Role
# assignments can take a few minutes to propagate.
resource "azurerm_role_assignment" "operator" {
  scope                = azurerm_key_vault.app.id
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = data.azurerm_client_config.current.object_id
}

# -----------------------------------------------------------------------------
# Tenant: one identity per namespace, allowed to read ONE secret.
# -----------------------------------------------------------------------------
resource "azurerm_user_assigned_identity" "eso_reader" {
  name                = "id-${var.app_namespace}-eso-reader"
  location            = data.azurerm_resource_group.main.location
  resource_group_name = data.azurerm_resource_group.main.name
}

# The subject is the whole security boundary: one service account in one
# namespace on one cluster issuer.
resource "azurerm_federated_identity_credential" "eso_reader" {
  name                      = "fic-${var.app_namespace}-eso-reader"
  user_assigned_identity_id = azurerm_user_assigned_identity.eso_reader.id
  audience                  = ["api://AzureADTokenExchange"]
  issuer                    = local.issuer
  subject                   = "system:serviceaccount:${var.app_namespace}:eso-reader"
}

# Scoped to the secret, not the vault: this identity cannot read any other
# secret in the vault.
resource "azurerm_role_assignment" "eso_reader" {
  scope                = "${azurerm_key_vault.app.id}/secrets/${var.app_secret_name}"
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_user_assigned_identity.eso_reader.principal_id
}

# -----------------------------------------------------------------------------
# Platform: the identity behind the ClusterSecretStore, also ONE secret.
# -----------------------------------------------------------------------------
resource "azurerm_user_assigned_identity" "eso_platform" {
  name                = "id-eso-platform"
  location            = data.azurerm_resource_group.main.location
  resource_group_name = data.azurerm_resource_group.main.name
}

resource "azurerm_federated_identity_credential" "eso_platform" {
  name                      = "fic-eso-platform"
  user_assigned_identity_id = azurerm_user_assigned_identity.eso_platform.id
  audience                  = ["api://AzureADTokenExchange"]
  issuer                    = local.issuer
  subject                   = "system:serviceaccount:external-secrets:eso-platform"
}

resource "azurerm_role_assignment" "eso_platform" {
  scope                = "${azurerm_key_vault.app.id}/secrets/${var.platform_secret_name}"
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_user_assigned_identity.eso_platform.principal_id
}

# Secret VALUES are deliberately not managed here: anything in a Terraform
# resource ends up in state (Chapter 9). They are written out of band,
# between the two applies described in README step 1.

# -----------------------------------------------------------------------------
# Audit evidence: the Kubernetes audit log is not collected by default on AKS.
# Send it to the Chapter 8 Log Analytics workspace.
# -----------------------------------------------------------------------------
data "azurerm_log_analytics_workspace" "main" {
  name                = "log-${var.cluster_name}"
  resource_group_name = var.resource_group_name
}

resource "azurerm_monitor_diagnostic_setting" "aks_audit" {
  name                       = "aks-audit-to-log-analytics"
  target_resource_id         = data.azurerm_kubernetes_cluster.main.id
  log_analytics_workspace_id = data.azurerm_log_analytics_workspace.main.id

  # kube-audit-admin: every write, without the read noise of kube-audit.
  enabled_log {
    category = "kube-audit-admin"
  }
}
