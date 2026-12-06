output "eso_reader_client_id" {
  description = "Annotate the eso-reader service account with this value"
  value       = azurerm_user_assigned_identity.eso_reader.client_id
}

output "eso_platform_client_id" {
  description = "Annotate the eso-platform service account with this value"
  value       = azurerm_user_assigned_identity.eso_platform.client_id
}

output "key_vault_name" {
  value = azurerm_key_vault.app.name
}

output "key_vault_uri" {
  value = azurerm_key_vault.app.vault_uri
}
