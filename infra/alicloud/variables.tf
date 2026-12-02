variable "prefix" {
  type    = string
  default = "ksl"
}

variable "environment" {
  type    = string
  default = "prod"
}

variable "region" {
  type        = string
  description = "Alibaba Cloud region (must be mainland China for data sovereignty)"
  default     = "cn-shanghai"

  validation {
    condition     = startswith(var.region, "cn-")
    error_message = "China BU must deploy to a mainland China region (cn-*)."
  }
}

variable "platform_address_space" {
  type    = string
  default = "10.43.0.0/16" # Separate space from Azure (10.42.0.0/16)
}

variable "kubernetes_version" {
  type    = string
  default = "1.30.3-aliyun.1"
}

variable "gitlab_oidc_issuer_url" {
  type        = string
  description = "OIDC issuer URL of the self-managed GitLab instance"
}

variable "gitlab_oidc_thumbprint" {
  type        = string
  description = "TLS certificate thumbprint of the GitLab OIDC endpoint"
}

# R12: Mandatory tags
variable "bu_code" {
  type    = string
  default = "china-bu"
}

variable "data_class" {
  type    = string
  default = "Confidential"
}

variable "cost_centre" {
  type    = string
  default = "CC-CHINA-001"
}

variable "owner" {
  type    = string
  default = "china-platform-team@kestrellife.example"
}
