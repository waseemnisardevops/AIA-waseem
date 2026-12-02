################################################################################
# Kestrel Life — Alibaba Cloud (China BU) Skeleton
# Region: cn-shanghai (mainland China — data sovereignty R10, R61)
#
# This IaC skeleton mirrors the Azure platform building blocks on Alibaba Cloud.
# It does not need to run; it demonstrates the architecture pattern (B6).
#
# Key differences from Azure:
# - ACK (Alibaba Container Service for Kubernetes) instead of AKS
# - Alibaba KMS instead of Azure Key Vault
# - RRSA (RAM Roles for Service Accounts) instead of Azure Workload Identity
# - Self-managed GitLab CI runners hosted in mainland China (R9, R10)
#   because GitHub.com access from mainland China is slow and unreliable
################################################################################

terraform {
  required_version = ">= 1.6.0"

  required_providers {
    alicloud = {
      source  = "aliyun/alicloud"
      version = "~> 1.223"
    }
  }

  backend "oss" {
    # Alibaba Cloud OSS backend — config supplied at init
    # bucket  = "ksl-tfstate-cn"
    # prefix  = "platform/china/terraform.tfstate"
    # region  = "cn-shanghai"
    # All access via RAM role (RRSA) — no access key stored in code
  }
}

provider "alicloud" {
  region = var.region

  # R3 equivalent: RRSA OIDC federation from GitLab CI runner (no access key)
  # Set via environment variables in GitLab CI:
  #   ALICLOUD_OIDC_TOKEN      (from GitLab CI ID token)
  #   ALICLOUD_OIDC_PROVIDER   (RAM OIDC provider ARN)
  #   ALICLOUD_ROLE_ARN        (RAM role ARN)
}

locals {
  prefix      = var.prefix
  environment = var.environment
  region      = var.region

  # R12: Mandatory tags (Alibaba Cloud uses resource tags similarly to Azure)
  common_tags = {
    bu-code     = var.bu_code
    data-class  = var.data_class
    cost-centre = var.cost_centre
    owner       = var.owner
    environment = var.environment
    managed-by  = "terraform"
  }
}

# --- VPC (equivalent of Azure VNet) ---

resource "alicloud_vpc" "platform" {
  vpc_name    = "${local.prefix}-vpc-${local.environment}"
  cidr_block  = var.platform_address_space
  description = "Kestrel Life China BU platform VPC"
  tags        = local.common_tags
}

resource "alicloud_vswitch" "ack_nodes" {
  vswitch_name = "${local.prefix}-vsw-ack-nodes"
  vpc_id       = alicloud_vpc.platform.id
  cidr_block   = cidrsubnet(var.platform_address_space, 4, 0)
  zone_id      = "${var.region}-a"
  tags         = local.common_tags
}

resource "alicloud_vswitch" "ack_pods" {
  vswitch_name = "${local.prefix}-vsw-ack-pods"
  vpc_id       = alicloud_vpc.platform.id
  cidr_block   = cidrsubnet(var.platform_address_space, 4, 1)
  zone_id      = "${var.region}-b"
  tags         = local.common_tags
}
