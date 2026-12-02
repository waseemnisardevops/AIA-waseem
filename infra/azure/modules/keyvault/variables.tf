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

variable "private_endpoint_subnet_id" {
  type        = string
  description = "Subnet ID for private endpoint"
}

variable "keyvault_private_dns_zone_id" {
  type        = string
  description = "Private DNS zone ID for Key Vault"
}

variable "tags" {
  type        = map(string)
  description = "Tags to apply to all resources"
  default     = {}
}
