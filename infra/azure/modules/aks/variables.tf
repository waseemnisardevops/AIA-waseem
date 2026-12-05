variable "prefix" {
  type        = string
  description = "Resource name prefix (e.g., ksl)"
}

variable "environment" {
  type        = string
  description = "Environment name"
}

variable "location" {
  type        = string
  description = "Azure region"
}

variable "resource_group_name" {
  type        = string
  description = "Resource group name"
}

variable "resource_group_id" {
  type        = string
  description = "Resource group ID"
}

variable "kubernetes_version" {
  type        = string
  description = "Kubernetes version"
  default     = "1.30"
}

variable "aks_system_subnet_id" {
  type        = string
  description = "System node pool subnet ID"
}

variable "aks_user_subnet_id" {
  type        = string
  description = "User node pool subnet ID"
}

variable "vnet_id" {
  type        = string
  description = "VNet ID for RBAC assignment"
}

variable "aks_private_dns_zone_id" {
  type        = string
  description = "Private DNS zone ID for AKS"
}

variable "key_vault_id" {
  type        = string
  description = "Key Vault ID for CMK access"
}

variable "cmk_key_id" {
  type        = string
  description = "Customer-managed key ID for disk encryption"
}

variable "log_analytics_workspace_id" {
  type        = string
  description = "Log Analytics workspace ID for monitoring"
}

variable "system_node_count" {
  type        = number
  description = "Initial system node pool count"
  default     = 2
}

variable "system_node_vm_size" {
  type        = string
  description = "System node pool VM size"
  default     = "Standard_D2ds_v5"
}

variable "user_node_vm_size" {
  type        = string
  description = "User node pool VM size"
  default     = "Standard_D4ds_v5"
}

variable "create_user_node_pool" {
  type        = bool
  description = "Whether to create the user node pool (required: system pool runs critical add-ons only)"
  default     = true
}

variable "aks_admin_group_object_ids" {
  type        = list(string)
  description = "Azure AD group object IDs for AKS cluster admins"
  default     = []
}

variable "tags" {
  type        = map(string)
  description = "Tags to apply to all resources"
  default     = {}
}

variable "cluster_identity_id" {
  type        = string
  description = "User-assigned managed identity ID used by the AKS control plane"
}

variable "cluster_identity_principal_id" {
  type        = string
  description = "Principal ID of the AKS control plane identity"
}


variable "kubelet_identity_id" {
  type        = string
  description = "User-assigned managed identity ID for the kubelet (node) identity"
}

variable "kubelet_identity_client_id" {
  type        = string
  description = "Client ID of the kubelet identity"
}

variable "kubelet_identity_object_id" {
  type        = string
  description = "Object (principal) ID of the kubelet identity"
}
