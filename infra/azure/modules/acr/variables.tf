variable "prefix" {
  type        = string
  description = "Resource name prefix"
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

variable "private_endpoint_subnet_id" {
  type        = string
  description = "Subnet ID for private endpoint"
}

variable "acr_private_dns_zone_id" {
  type        = string
  description = "Private DNS zone ID for ACR"
}

variable "cmk_enabled" {
  type        = bool
  description = "Whether to enable CMK encryption for ACR"
  default     = true
}

variable "cmk_key_id" {
  type        = string
  description = "Key Vault key ID for CMK encryption"
  default     = null
}

variable "cmk_identity_client_id" {
  type        = string
  description = "User-assigned identity client ID for CMK access"
  default     = null
}

variable "acr_identity_id" {
  type        = string
  description = "User-assigned managed identity ID for ACR"
}

variable "aks_kubelet_identity_principal_id" {
  type        = string
  description = "AKS kubelet identity principal ID for AcrPull"
  default     = null
}

variable "ci_pipeline_principal_id" {
  type        = string
  description = "CI pipeline service principal for AcrPush"
  default     = null
}

variable "tags" {
  type        = map(string)
  description = "Tags to apply to all resources"
  default     = {}
}

variable "dr_location" {
  type        = string
  description = "DR region for registry geo-replication"
  default     = "eastasia"
}

variable "grant_aks_pull" {
  type        = bool
  description = "Grant AcrPull to the AKS kubelet identity. A bool, because count cannot depend on a value known only after apply"
  default     = true
}
