output "cluster_id" {
  value       = azurerm_kubernetes_cluster.this.id
  description = "AKS cluster resource ID"
}

output "cluster_name" {
  value       = azurerm_kubernetes_cluster.this.name
  description = "AKS cluster name"
}

output "cluster_fqdn" {
  value       = azurerm_kubernetes_cluster.this.private_fqdn
  description = "AKS cluster private FQDN"
}

output "kubelet_identity_principal_id" {
  value       = azurerm_kubernetes_cluster.this.kubelet_identity[0].object_id
  description = "Kubelet managed identity principal ID (for AcrPull)"
}

output "cluster_identity_principal_id" {
  value       = azurerm_kubernetes_cluster.this.identity[0].principal_id
  description = "Cluster managed identity principal ID"
}

output "oidc_issuer_url" {
  value       = azurerm_kubernetes_cluster.this.oidc_issuer_url
  description = "OIDC issuer URL for Workload Identity federation"
}

output "disk_encryption_set_id" {
  value       = azurerm_disk_encryption_set.aks.id
  description = "Disk Encryption Set ID (CMK for etcd)"
}
