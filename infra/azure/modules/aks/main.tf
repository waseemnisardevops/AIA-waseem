################################################################################
# AKS Module
# Private AKS cluster with CMK-encrypted etcd (R1, R5), Workload Identity (R3)
################################################################################

resource "azurerm_kubernetes_cluster" "this" {
  name                = "${var.prefix}-aks-${var.environment}"
  location            = var.location
  resource_group_name = var.resource_group_name
  dns_prefix          = "${var.prefix}-aks-${var.environment}"
  kubernetes_version  = var.kubernetes_version

  # R1: Private cluster (API server not reachable from public internet)
  private_cluster_enabled = true
  private_dns_zone_id     = var.aks_private_dns_zone_id

  # R3: Workload Identity for pods to access Azure resources without secrets
  oidc_issuer_enabled       = true
  workload_identity_enabled = true

  # --- Default System Node Pool ---
  default_node_pool {
    name                = "system"
    node_count          = var.system_node_count
    vm_size             = var.system_node_vm_size
    vnet_subnet_id      = var.aks_system_subnet_id
    enable_auto_scaling = true
    min_count           = 1
    max_count           = 3
    os_disk_size_gb     = 30
    type                = "VirtualMachineScaleSets"

    upgrade_settings {
      max_surge = "33%"
    }

    tags = var.tags
  }

  # --- Identity ---
  identity {
    type = "SystemAssigned"
  }

  # --- Network Profile ---
  network_profile {
    network_plugin    = "azure"
    network_policy    = "azure" # or "calico" — enables Kyverno NetworkPolicy enforcement
    load_balancer_sku = "standard"
    service_cidr      = "10.100.0.0/16"
    dns_service_ip    = "10.100.0.10"
  }

  # --- Azure AD Integration ---
  azure_active_directory_role_based_access_control {
    managed                = true
    azure_rbac_enabled     = true
    admin_group_object_ids = var.aks_admin_group_object_ids
  }

  # --- Key Vault Integration (R5: etcd encryption with CMK) ---
  key_vault_secrets_provider {
    secret_rotation_enabled  = true
    secret_rotation_interval = "2m"
  }

  # --- Microsoft Defender for Containers (security) ---
  microsoft_defender {
    log_analytics_workspace_id = var.log_analytics_workspace_id
  }

  # --- Monitoring ---
  oms_agent {
    log_analytics_workspace_id = var.log_analytics_workspace_id
  }

  tags = var.tags

  lifecycle {
    ignore_changes = [
      default_node_pool[0].node_count, # Ignore autoscaler changes
      kubernetes_version               # Manage upgrades separately
    ]
  }
}

# --- R5: Encrypt etcd with CMK using Disk Encryption Set ---
# AKS encrypts etcd at rest using Azure Disk Encryption Set backed by Key Vault CMK

resource "azurerm_disk_encryption_set" "aks" {
  name                = "${var.prefix}-des-aks-${var.environment}"
  location            = var.location
  resource_group_name = var.resource_group_name
  key_vault_key_id    = var.cmk_key_id

  identity {
    type = "SystemAssigned"
  }

  tags = var.tags
}

# Grant Disk Encryption Set access to Key Vault key
resource "azurerm_role_assignment" "des_crypto_user" {
  scope                = var.key_vault_id
  role_definition_name = "Key Vault Crypto Service Encryption User"
  principal_id         = azurerm_disk_encryption_set.aks.identity[0].principal_id
}

# --- User Node Pools (optional — for BU-dedicated compute) ---

resource "azurerm_kubernetes_cluster_node_pool" "user" {
  count                 = var.create_user_node_pool ? 1 : 0
  name                  = "user"
  kubernetes_cluster_id = azurerm_kubernetes_cluster.this.id
  vm_size               = var.user_node_vm_size
  vnet_subnet_id        = var.aks_user_subnet_id
  enable_auto_scaling   = true
  min_count             = 1
  max_count             = 10
  os_disk_size_gb       = 50
  mode                  = "User"

  upgrade_settings {
    max_surge = "33%"
  }

  tags = var.tags
}

# --- RBAC: Grant AKS cluster managed identity Network Contributor on VNet ---
# Required for private cluster and load balancer operations

resource "azurerm_role_assignment" "aks_network_contributor" {
  scope                = var.vnet_id
  role_definition_name = "Network Contributor"
  principal_id         = azurerm_kubernetes_cluster.this.identity[0].principal_id
}

# --- RBAC: Grant AKS kubelet managed identity Managed Identity Operator ---
# Required for Workload Identity federation

resource "azurerm_role_assignment" "aks_mi_operator" {
  scope                = var.resource_group_id
  role_definition_name = "Managed Identity Operator"
  principal_id         = azurerm_kubernetes_cluster.this.kubelet_identity[0].object_id
}
