output "key_vault_id" {
  value       = azurerm_key_vault.this.id
  description = "Key Vault resource ID"
}

output "key_vault_uri" {
  value       = azurerm_key_vault.this.vault_uri
  description = "Key Vault URI"
}

output "key_vault_name" {
  value       = azurerm_key_vault.this.name
  description = "Key Vault name"
}

output "cmk_id" {
  value       = azurerm_key_vault_key.cmk.id
  description = "Customer-managed key ID"
}

output "cmk_versionless_id" {
  value       = azurerm_key_vault_key.cmk.versionless_id
  description = "Customer-managed key versionless ID (always points to current version)"
}
