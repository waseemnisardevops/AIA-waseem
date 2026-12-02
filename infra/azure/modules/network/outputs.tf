output "vnet_id" {
  value       = azurerm_virtual_network.this.id
  description = "Virtual Network ID"
}

output "vnet_name" {
  value       = azurerm_virtual_network.this.name
  description = "Virtual Network name"
}

output "aks_system_subnet_id" {
  value       = azurerm_subnet.aks_system.id
  description = "AKS system node pool subnet ID"
}

output "aks_user_subnet_id" {
  value       = azurerm_subnet.aks_user.id
  description = "AKS user node pool subnet ID"
}

output "private_endpoints_subnet_id" {
  value       = azurerm_subnet.private_endpoints.id
  description = "Private endpoints subnet ID"
}

output "keyvault_private_dns_zone_id" {
  value       = azurerm_private_dns_zone.keyvault.id
  description = "Key Vault private DNS zone ID"
}

output "acr_private_dns_zone_id" {
  value       = azurerm_private_dns_zone.acr.id
  description = "Container Registry private DNS zone ID"
}

output "aks_private_dns_zone_id" {
  value       = azurerm_private_dns_zone.aks.id
  description = "AKS private DNS zone ID"
}
