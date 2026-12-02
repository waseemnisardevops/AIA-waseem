output "acr_id" {
  value       = azurerm_container_registry.this.id
  description = "Container Registry resource ID"
}

output "acr_name" {
  value       = azurerm_container_registry.this.name
  description = "Container Registry name"
}

output "acr_login_server" {
  value       = azurerm_container_registry.this.login_server
  description = "Container Registry login server FQDN"
}
