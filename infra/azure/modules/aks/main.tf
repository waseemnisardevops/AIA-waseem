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

  sku_tier                  = "Standard" # SLA-backed control plane
  automatic_channel_upgrade = "patch"
  local_account_disabled    = true # Entra ID only, no local kubeconfig admin
  azure_policy_enabled      = true # Azure Policy add-on for Kubernetes
  disk_encryption_set_id    = azurerm_disk_encryption_set.aks.id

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
    max_pods            = 50
    # Only critical add-ons on the system pool; workloads run on the user pool
    only_critical_addons_enabled = true
    # Encrypt temp disks and caches on the VM host (CKV_AZURE_227)
    enable_host_encryption = true

    upgrade_settings {
      max_surge = "33%"
    }

    tags = var.tags
  }

  # --- Identity ---
  identity {
    type         = "UserAssigned"
    identity_ids = [var.cluster_identity_id]
  }

  # Kubelet (node) identity, created up front so AcrPull can be granted before
  # the cluster exists. The control-plane identity needs Managed Identity
  # Operator on it (granted in the root module).
  kubelet_identity {
    client_id                 = var.kubelet_identity_client_id
    object_id                 = var.kubelet_identity_object_id
    user_assigned_identity_id = var.kubelet_identity_id
  }

  # --- R5: Kubernetes Secrets in etcd encrypted with a customer-managed key ---
  # Uses the AKS KMS plugin. AKS needs a VERSIONED key ID here (the provider
  # rejects a versionless one). After Key Vault rotates the key (R4), the next
  # Terraform apply moves the cluster to the new version and AKS re-encrypts.
  # The previous key version must stay enabled until that is done (ADR-4).
  key_management_service {
    key_vault_key_id         = var.cmk_key_id
    key_vault_network_access = "Private"
  }

  # --- Network Profile ---
  network_profile {
    network_plugin    = "azure"
    network_policy    = "azure" # or "calico" — enables Kyverno NetworkPolicy enforcement
    load_balancer_sku = "standard"
    # Outbound traffic leaves through the NAT Gateway on the AKS subnets, not the
    # cluster load balancer. The subnet associations are created in modules/network.
    outbound_type  = "userAssignedNATGateway"
    service_cidr   = "10.100.0.0/16"
    dns_service_ip = "10.100.0.10"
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

  depends_on = [azurerm_role_assignment.aks_private_dns, azurerm_role_assignment.aks_network_contributor, azurerm_role_assignment.des_crypto_user]

  lifecycle {
    ignore_changes = [
      default_node_pool[0].node_count, # Ignore autoscaler changes
      kubernetes_version               # Manage upgrades separately
    ]
  }
}

# --- Node OS/data disk encryption with the same CMK (defence in depth) ---
# This is a Disk Encryption Set. It covers node disks, NOT Kubernetes Secrets;
# Secrets encryption (R5) is the key_management_service block above.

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
  count                  = var.create_user_node_pool ? 1 : 0
  name                   = "user"
  kubernetes_cluster_id  = azurerm_kubernetes_cluster.this.id
  vm_size                = var.user_node_vm_size
  vnet_subnet_id         = var.aks_user_subnet_id
  enable_auto_scaling    = true
  min_count              = 1
  max_count              = 10
  os_disk_size_gb        = 50
  max_pods               = 50
  enable_host_encryption = true
  mode                   = "User"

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
  principal_id         = var.cluster_identity_principal_id
}

# Private DNS zone rights are required for a custom private DNS zone (R1)
resource "azurerm_role_assignment" "aks_private_dns" {
  scope                = var.aks_private_dns_zone_id
  role_definition_name = "Private DNS Zone Contributor"
  principal_id         = var.cluster_identity_principal_id
}

