################################################################################
# Root Module Variables
################################################################################

variable "prefix" {
  type        = string
  description = "Resource name prefix"
  default     = "ksl"
}

variable "environment" {
  type        = string
  description = "Environment name (dev, staging, prod)"
}

variable "location" {
  type        = string
  description = "Primary Azure region"
  default     = "southeastasia"
}

variable "platform_address_space" {
  type        = string
  description = "Platform VNet address space"
  default     = "10.42.0.0/16"
}

variable "kubernetes_version" {
  type        = string
  description = "Kubernetes version for AKS"
  default     = "1.30"
}

variable "aks_admin_group_object_ids" {
  type        = list(string)
  description = "Azure AD group object IDs with cluster-admin access"
  default     = []
}


# --- R12: Mandatory tags ---

variable "bu_code" {
  type        = string
  description = "Business unit code (mandatory tag)"
}

variable "data_class" {
  type        = string
  description = "Data classification (mandatory tag): Public, Internal, Confidential, Restricted"
  default     = "Internal"

  validation {
    condition     = contains(["Public", "Internal", "Confidential", "Restricted"], var.data_class)
    error_message = "data_class must be one of: Public, Internal, Confidential, Restricted"
  }
}

variable "cost_centre" {
  type        = string
  description = "Cost centre code (mandatory tag)"
}

variable "owner" {
  type        = string
  description = "Owner email or team name (mandatory tag)"
}

variable "github_repository" {
  type        = string
  description = "GitHub repository (owner/name) whose workflows may sign in to Azure with OIDC"
  default     = "waseemnisardevops/AIA-waseem"
}
