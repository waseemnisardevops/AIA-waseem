output "resource_group_name" {
  value       = azurerm_resource_group.platform.name
  description = "Platform resource group name"
}

output "aks_cluster_name" {
  value       = module.aks.cluster_name
  description = "AKS cluster name"
}

output "aks_oidc_issuer_url" {
  value       = module.aks.oidc_issuer_url
  description = "AKS OIDC issuer URL (for workload identity federation)"
}

output "acr_login_server" {
  value       = module.acr.acr_login_server
  description = "ACR login server FQDN"
}

output "key_vault_uri" {
  value       = module.keyvault.key_vault_uri
  description = "Key Vault URI"
}

output "policy_quote_api_client_id" {
  value       = azurerm_user_assigned_identity.policy_quote_api.client_id
  description = "Client ID for policy-quote-api workload identity"
}

output "nat_gateway_public_ip" {
  value       = module.network.nat_gateway_public_ip
  description = "Static outbound IP of the AKS NAT Gateway"
}

output "github_plan_client_id" {
  value       = azurerm_user_assigned_identity.github_plan.client_id
  description = "Set as repository variable AZURE_PLAN_CLIENT_ID (infra plan job)"
}

output "github_release_client_id" {
  value       = azurerm_user_assigned_identity.github_release.client_id
  description = "Set as repository variable AZURE_RELEASE_CLIENT_ID (app push-sign job)"
}

output "acr_name" {
  value       = module.acr.acr_name
  description = "Set as repository variable ACR_NAME"
}
