################################################################################
# Kestrel Life Platform — Azure Root Module
# Regions: Southeast Asia (primary), East Asia (DR)
# Prefix:  ksl
################################################################################

terraform {
  required_version = ">= 1.6.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 3.110"
    }
    azuread = {
      source  = "hashicorp/azuread"
      version = "~> 2.53"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }

  # State stored in Azure Storage Account (backend config supplied at init)
  backend "azurerm" {}
}

provider "azurerm" {
  features {
    key_vault {
      purge_soft_delete_on_destroy    = false
      recover_soft_deleted_key_vaults = true
    }
    resource_group {
      prevent_deletion_if_contains_resources = true
    }
  }

  # R3: OIDC federation — no client secret
  use_oidc = true
}

provider "azuread" {
  use_oidc = true
}

# --- Locals ---

locals {
  prefix      = var.prefix
  environment = var.environment
  location    = var.location

  # R12: Mandatory tags on all resources
  common_tags = {
    bu-code     = var.bu_code
    data-class  = var.data_class
    cost-centre = var.cost_centre
    owner       = var.owner
    environment = var.environment
    managed-by  = "terraform"
  }
}

# --- Resource Group ---

resource "azurerm_resource_group" "platform" {
  name     = "${local.prefix}-rg-platform-${local.environment}"
  location = local.location
  tags     = local.common_tags
}

# --- Log Analytics Workspace (monitoring for all modules) ---

resource "azurerm_log_analytics_workspace" "platform" {
  name                = "${local.prefix}-law-platform-${local.environment}"
  location            = local.location
  resource_group_name = azurerm_resource_group.platform.name
  sku                 = "PerGB2018"
  retention_in_days   = 90
  tags                = local.common_tags
}

# --- Network Module ---

module "network" {
  source = "./modules/network"

  prefix              = local.prefix
  environment         = local.environment
  location            = local.location
  resource_group_name = azurerm_resource_group.platform.name
  address_space       = var.platform_address_space
  tags                = local.common_tags
}

# --- Key Vault Module ---
# Note: We do NOT pass the AKS cluster identity here to break the cycle.
# The AKS → Key Vault RBAC assignment is done below after both are created.

module "keyvault" {
  source = "./modules/keyvault"

  prefix                       = local.prefix
  environment                  = local.environment
  location                     = local.location
  resource_group_name          = azurerm_resource_group.platform.name
  private_endpoint_subnet_id   = module.network.private_endpoints_subnet_id
  keyvault_private_dns_zone_id = module.network.keyvault_private_dns_zone_id
  tags                         = local.common_tags

  depends_on = [module.network]
}

# AKS control-plane identity. Created before the cluster so it can be granted
# Key Vault access up front (needed for KMS etcd encryption, R5).
resource "azurerm_user_assigned_identity" "aks" {
  name                = "${local.prefix}-mi-aks-${local.environment}"
  location            = local.location
  resource_group_name = azurerm_resource_group.platform.name
  tags                = local.common_tags
}

# Kubelet (node) identity. AcrPull is granted to it in the ACR module.
resource "azurerm_user_assigned_identity" "aks_kubelet" {
  name                = "${local.prefix}-mi-aks-kubelet-${local.environment}"
  location            = local.location
  resource_group_name = azurerm_resource_group.platform.name
  tags                = local.common_tags
}

# AKS requires the control-plane identity to manage the kubelet identity
resource "azurerm_role_assignment" "aks_kubelet_operator" {
  scope                = azurerm_user_assigned_identity.aks_kubelet.id
  role_definition_name = "Managed Identity Operator"
  principal_id         = azurerm_user_assigned_identity.aks.principal_id
}

resource "azurerm_role_assignment" "aks_kv_crypto_user" {
  scope                = module.keyvault.key_vault_id
  role_definition_name = "Key Vault Crypto User"
  principal_id         = azurerm_user_assigned_identity.aks.principal_id
}

# --- ACR User-Assigned Managed Identity (for CMK) ---

resource "azurerm_user_assigned_identity" "acr" {
  name                = "${local.prefix}-mi-acr-${local.environment}"
  location            = local.location
  resource_group_name = azurerm_resource_group.platform.name
  tags                = local.common_tags
}

resource "azurerm_role_assignment" "acr_kv_crypto" {
  scope                = module.keyvault.key_vault_id
  role_definition_name = "Key Vault Crypto Service Encryption User"
  principal_id         = azurerm_user_assigned_identity.acr.principal_id
}

# --- Container Registry Module ---

module "acr" {
  source = "./modules/acr"

  prefix                            = local.prefix
  environment                       = local.environment
  location                          = local.location
  resource_group_name               = azurerm_resource_group.platform.name
  private_endpoint_subnet_id        = module.network.private_endpoints_subnet_id
  acr_private_dns_zone_id           = module.network.acr_private_dns_zone_id
  cmk_enabled                       = true
  cmk_key_id                        = module.keyvault.cmk_id
  cmk_identity_client_id            = azurerm_user_assigned_identity.acr.client_id
  acr_identity_id                   = azurerm_user_assigned_identity.acr.id
  aks_kubelet_identity_principal_id = azurerm_user_assigned_identity.aks_kubelet.principal_id
  ci_pipeline_principal_id          = var.ci_pipeline_principal_id
  tags                              = local.common_tags

  depends_on = [module.keyvault, azurerm_role_assignment.acr_kv_crypto]
}

# --- AKS Module ---

module "aks" {
  source = "./modules/aks"

  prefix                        = local.prefix
  environment                   = local.environment
  location                      = local.location
  resource_group_name           = azurerm_resource_group.platform.name
  resource_group_id             = azurerm_resource_group.platform.id
  aks_system_subnet_id          = module.network.aks_system_subnet_id
  aks_user_subnet_id            = module.network.aks_user_subnet_id
  vnet_id                       = module.network.vnet_id
  aks_private_dns_zone_id       = module.network.aks_private_dns_zone_id
  key_vault_id                  = module.keyvault.key_vault_id
  cmk_key_id                    = module.keyvault.cmk_id
  cluster_identity_id           = azurerm_user_assigned_identity.aks.id
  cluster_identity_principal_id = azurerm_user_assigned_identity.aks.principal_id
  kubelet_identity_id           = azurerm_user_assigned_identity.aks_kubelet.id
  kubelet_identity_client_id    = azurerm_user_assigned_identity.aks_kubelet.client_id
  kubelet_identity_object_id    = azurerm_user_assigned_identity.aks_kubelet.principal_id
  log_analytics_workspace_id    = azurerm_log_analytics_workspace.platform.id
  aks_admin_group_object_ids    = var.aks_admin_group_object_ids
  kubernetes_version            = var.kubernetes_version
  tags                          = local.common_tags

  depends_on = [module.network, module.keyvault, azurerm_role_assignment.aks_kv_crypto_user, azurerm_role_assignment.aks_kubelet_operator]
}

# --- Workload Identity for policy-quote-api (R3: B5) ---
# This managed identity is federated with the K8s service account
# so the app pod can access Key Vault without any stored credential.

resource "azurerm_user_assigned_identity" "policy_quote_api" {
  name                = "${local.prefix}-mi-policy-quote-api-${local.environment}"
  location            = local.location
  resource_group_name = azurerm_resource_group.platform.name
  tags                = local.common_tags
}

resource "azurerm_federated_identity_credential" "policy_quote_api" {
  name                = "policy-quote-api-federation"
  resource_group_name = azurerm_resource_group.platform.name
  parent_id           = azurerm_user_assigned_identity.policy_quote_api.id
  audience            = ["api://AzureADTokenExchange"]
  issuer              = module.aks.oidc_issuer_url
  subject             = "system:serviceaccount:policy-quote-api:policy-quote-api-sa"
}

# Grant the workload identity read access to Key Vault secrets
resource "azurerm_role_assignment" "policy_quote_api_kv_secrets" {
  scope                = module.keyvault.key_vault_id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_user_assigned_identity.policy_quote_api.principal_id
}
