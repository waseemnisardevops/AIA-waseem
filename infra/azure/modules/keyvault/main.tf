################################################################################
# Key Vault Module
# Creates Key Vault with private endpoint, CMK with 180-day rotation (R4)
################################################################################

data "azurerm_client_config" "current" {}

resource "azurerm_key_vault" "this" {
  name                       = "${var.prefix}kv${var.environment}${random_string.suffix.result}"
  location                   = var.location
  resource_group_name        = var.resource_group_name
  tenant_id                  = data.azurerm_client_config.current.tenant_id
  sku_name                   = "premium" # Required for HSM-backed keys
  soft_delete_retention_days = 90
  purge_protection_enabled   = true # Required for CMK usage

  # R1: Not reachable from public internet
  public_network_access_enabled = true # DEMO: deliberate R1 violation
  network_acls {
    default_action = "Deny"
    bypass         = "AzureServices"
  }

  # Enable for AKS etcd encryption
  enable_rbac_authorization = true

  tags = var.tags
}

# Key Vault name must be globally unique
resource "random_string" "suffix" {
  length  = 6
  special = false
  upper   = false
}

# --- Customer-Managed Key (CMK) ---

resource "azurerm_key_vault_key" "cmk" {
  name         = "${var.prefix}-cmk-${var.environment}"
  key_vault_id = azurerm_key_vault.this.id
  key_type     = "RSA-HSM" # HSM-backed (Premium vault)
  key_size     = 2048

  key_opts = [
    "decrypt",
    "encrypt",
    "sign",
    "unwrapKey",
    "verify",
    "wrapKey",
  ]

  # R4: Key rotation every 180 days
  rotation_policy {
    automatic {
      time_before_expiry = "P30D" # Rotate 30 days before expiry
    }

    expire_after         = "P180D" # Key expires after 180 days
    notify_before_expiry = "P29D"  # Notify 29 days before expiry
  }

  tags = var.tags

  depends_on = [
    azurerm_role_assignment.terraform_sp_crypto_officer
  ]
}

# --- RBAC Assignments ---
# Required because we enabled RBAC authorization (not access policies)

# Grant the Terraform service principal permissions to manage keys
resource "azurerm_role_assignment" "terraform_sp_crypto_officer" {
  scope                = azurerm_key_vault.this.id
  role_definition_name = "Key Vault Crypto Officer"
  principal_id         = data.azurerm_client_config.current.object_id
}

# Note: AKS cluster identity RBAC on this Key Vault is managed in the
# root module (infra/azure/main.tf) to avoid a circular dependency.

# --- Private Endpoint (R1) ---

resource "azurerm_private_endpoint" "keyvault" {
  name                = "${var.prefix}-pep-kv-${var.environment}"
  location            = var.location
  resource_group_name = var.resource_group_name
  subnet_id           = var.private_endpoint_subnet_id

  private_service_connection {
    name                           = "${var.prefix}-psc-kv"
    private_connection_resource_id = azurerm_key_vault.this.id
    is_manual_connection           = false
    subresource_names              = ["vault"]
  }

  private_dns_zone_group {
    name                 = "default"
    private_dns_zone_ids = [var.keyvault_private_dns_zone_id]
  }

  tags = var.tags
}
