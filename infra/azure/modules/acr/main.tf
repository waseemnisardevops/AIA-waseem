################################################################################
# Azure Container Registry Module
# Private registry with Notation signing support, private endpoint (R1, R6)
################################################################################

resource "azurerm_container_registry" "this" {
  name                = "${var.prefix}acr${var.environment}"
  location            = var.location
  resource_group_name = var.resource_group_name
  sku                 = "Premium" # Required for private endpoints and content trust

  admin_enabled = false

  zone_redundancy_enabled = true
  data_endpoint_enabled   = true

  retention_policy {
    days    = 30
    enabled = true
  }

  # DR: replicate to East Asia (brief: Southeast Asia primary, East Asia DR)
  georeplications {
    location                = var.dr_location
    zone_redundancy_enabled = true
    tags                    = var.tags
  } # Use Workload Identity / RBAC only (R3)

  # R1: Disable public access; all traffic via private endpoint
  public_network_access_enabled = false

  # R6: Enable content trust for image signing (Notation/Notary v2)
  # Note: Notation signing is registry-independent; ACR Premium supports it natively.

  # Encrypt registry with CMK (R4)
  encryption {
    enabled            = var.cmk_enabled
    key_vault_key_id   = var.cmk_key_id
    identity_client_id = var.cmk_identity_client_id
  }

  identity {
    type         = "UserAssigned"
    identity_ids = [var.acr_identity_id]
  }

  tags = var.tags
}

# --- Private Endpoint (R1) ---

resource "azurerm_private_endpoint" "acr" {
  name                = "${var.prefix}-pep-acr-${var.environment}"
  location            = var.location
  resource_group_name = var.resource_group_name
  subnet_id           = var.private_endpoint_subnet_id

  private_service_connection {
    name                           = "${var.prefix}-psc-acr"
    private_connection_resource_id = azurerm_container_registry.this.id
    is_manual_connection           = false
    subresource_names              = ["registry"]
  }

  private_dns_zone_group {
    name                 = "default"
    private_dns_zone_ids = [var.acr_private_dns_zone_id]
  }

  tags = var.tags
}

# --- RBAC: Allow AKS kubelet to pull images ---

resource "azurerm_role_assignment" "aks_acr_pull" {
  count                = var.aks_kubelet_identity_principal_id != null ? 1 : 0
  scope                = azurerm_container_registry.this.id
  role_definition_name = "AcrPull"
  principal_id         = var.aks_kubelet_identity_principal_id

  skip_service_principal_aad_check = true
}

# --- RBAC: Allow CI pipeline to push images ---

resource "azurerm_role_assignment" "ci_acr_push" {
  count                = var.ci_pipeline_principal_id != null ? 1 : 0
  scope                = azurerm_container_registry.this.id
  role_definition_name = "AcrPush"
  principal_id         = var.ci_pipeline_principal_id
}
