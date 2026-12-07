# Terraform tests for the Azure platform (B1). They run in CI with no cloud account:
# the azurerm provider is mocked, so nothing is created and no credentials are used.
# Each run plans real code and checks a setting a requirement depends on; a change
# that weakens one of them fails the build. Inputs are dummy IDs in the right format
# (all-zero subscription), because the provider validates ID formats even when mocked.

mock_provider "azurerm" {
  mock_data "azurerm_client_config" {
    defaults = {
      tenant_id = "00000000-0000-0000-0000-000000000000"
      object_id = "00000000-0000-0000-0000-000000000000"
    }
  }
}

# Whole platform: all modules wire together and plan
run "platform_plans_and_is_tagged" {
  command = plan

  variables {
    environment = "dev"
    bu_code     = "platform"
    data_class  = "Confidential"
    cost_centre = "CC-PLATFORM-001"
    owner       = "platform-team@kestrellife.example"
  }

  assert {
    condition     = alltrue([for t in ["bu-code", "data-class", "cost-centre", "owner"] : contains(keys(azurerm_resource_group.platform.tags), t)])
    error_message = "R12: resources must carry bu-code, data-class, cost-centre and owner"
  }
  assert {
    condition     = azurerm_federated_identity_credential.policy_quote_api.subject == "system:serviceaccount:policy-quote-api:policy-quote-api-sa"
    error_message = "R3: the app's workload identity must trust only its own service account"
  }

  # Pipeline identities: GitHub OIDC only, exact subjects, least privilege (R3, B2)
  assert {
    condition = alltrue([for c in [
      azurerm_federated_identity_credential.github_plan_main,
      azurerm_federated_identity_credential.github_plan_pr,
      azurerm_federated_identity_credential.github_release_staging,
    ] : c.issuer == "https://token.actions.githubusercontent.com"])
    error_message = "R3: pipeline identities must trust only GitHub's OIDC issuer"
  }
  assert {
    condition     = azurerm_federated_identity_credential.github_release_staging.subject == "repo:waseemnisardevops/AIA-waseem:environment:staging"
    error_message = "R3: the release identity must trust only the staging environment of this repository"
  }
  assert {
    condition     = azurerm_federated_identity_credential.github_plan_main.subject == "repo:waseemnisardevops/AIA-waseem:ref:refs/heads/main"
    error_message = "R3: the plan identity must trust only main and pull requests of this repository"
  }
  assert {
    condition     = toset(azurerm_role_definition.acr_image_importer.permissions[0].actions) == toset(["Microsoft.ContainerRegistry/registries/read", "Microsoft.ContainerRegistry/registries/importImage/action"])
    error_message = "Least privilege: the release identity may only read and import into the registry"
  }
  assert {
    condition     = azurerm_role_assignment.github_plan_reader.role_definition_name == "Reader"
    error_message = "Least privilege: the plan identity must be read-only"
  }
}

# Non-compliant input: an unknown data classification is rejected
run "rejects_invalid_data_class" {
  command = plan

  variables {
    environment = "dev"
    bu_code     = "platform"
    data_class  = "Secret"
    cost_centre = "CC-PLATFORM-001"
    owner       = "platform-team@kestrellife.example"
  }

  expect_failures = [var.data_class]
}

run "aks_is_private_and_encrypted" {
  command = plan

  module {
    source = "./modules/aks"
  }

  variables {
    prefix                        = "ksl"
    environment                   = "dev"
    location                      = "southeastasia"
    resource_group_name           = "ksl-rg-test"
    aks_system_subnet_id          = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/ksl-rg-test/providers/Microsoft.Network/virtualNetworks/vnet/subnets/aks-system"
    aks_user_subnet_id            = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/ksl-rg-test/providers/Microsoft.Network/virtualNetworks/vnet/subnets/aks-user"
    vnet_id                       = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/ksl-rg-test/providers/Microsoft.Network/virtualNetworks/vnet"
    aks_private_dns_zone_id       = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/ksl-rg-test/providers/Microsoft.Network/privateDnsZones/privatelink.southeastasia.azmk8s.io"
    key_vault_id                  = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/ksl-rg-test/providers/Microsoft.KeyVault/vaults/kslkvtest"
    cmk_key_id                    = "https://kslkvtest.vault.azure.net/keys/ksl-cmk-dev/0123456789abcdef0123456789abcdef"
    log_analytics_workspace_id    = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/ksl-rg-test/providers/Microsoft.OperationalInsights/workspaces/law"
    cluster_identity_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/ksl-rg-test/providers/Microsoft.ManagedIdentity/userAssignedIdentities/aks"
    cluster_identity_principal_id = "00000000-0000-0000-0000-000000000001"
    kubelet_identity_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/ksl-rg-test/providers/Microsoft.ManagedIdentity/userAssignedIdentities/kubelet"
    kubelet_identity_client_id    = "00000000-0000-0000-0000-000000000002"
    kubelet_identity_object_id    = "00000000-0000-0000-0000-000000000002"
  }

  assert {
    condition     = azurerm_kubernetes_cluster.this.private_cluster_enabled == true
    error_message = "R1: the AKS API server must be private"
  }
  assert {
    condition     = azurerm_kubernetes_cluster.this.key_management_service[0].key_vault_network_access == "Private"
    error_message = "R5: Kubernetes Secrets must be encrypted with the Key Vault key over a private path"
  }
  assert {
    condition     = azurerm_kubernetes_cluster.this.local_account_disabled == true
    error_message = "R3: the local admin account must be disabled"
  }
  assert {
    condition     = azurerm_kubernetes_cluster.this.workload_identity_enabled && azurerm_kubernetes_cluster.this.oidc_issuer_enabled
    error_message = "R3: workload identity and the OIDC issuer must be enabled"
  }
  assert {
    condition     = azurerm_kubernetes_cluster.this.network_profile[0].outbound_type == "userAssignedNATGateway"
    error_message = "ADR-2: outbound traffic must leave through the NAT Gateway"
  }
}

run "key_vault_is_private_with_rotating_cmk" {
  command = plan

  module {
    source = "./modules/keyvault"
  }

  variables {
    prefix                       = "ksl"
    environment                  = "dev"
    location                     = "southeastasia"
    resource_group_name          = "ksl-rg-test"
    private_endpoint_subnet_id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/ksl-rg-test/providers/Microsoft.Network/virtualNetworks/vnet/subnets/pep"
    keyvault_private_dns_zone_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/ksl-rg-test/providers/Microsoft.Network/privateDnsZones/privatelink.vaultcore.azure.net"
  }

  assert {
    condition     = azurerm_key_vault.this.public_network_access_enabled == false
    error_message = "R1: Key Vault must not be reachable from the internet"
  }
  assert {
    condition     = azurerm_key_vault.this.purge_protection_enabled == true
    error_message = "R4: purge protection is required for customer-managed keys"
  }
  assert {
    condition     = azurerm_key_vault_key.cmk.key_type == "RSA-HSM"
    error_message = "R4: the customer-managed key must be HSM-backed"
  }
  assert {
    condition     = azurerm_key_vault_key.cmk.rotation_policy[0].expire_after == "P180D"
    error_message = "R4: the key must rotate at least every 180 days"
  }
}

run "registry_is_private_with_no_admin_user" {
  command = plan

  module {
    source = "./modules/acr"
  }

  variables {
    prefix                            = "ksl"
    environment                       = "dev"
    location                          = "southeastasia"
    resource_group_name               = "ksl-rg-test"
    private_endpoint_subnet_id        = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/ksl-rg-test/providers/Microsoft.Network/virtualNetworks/vnet/subnets/pep"
    acr_private_dns_zone_id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/ksl-rg-test/providers/Microsoft.Network/privateDnsZones/privatelink.azurecr.io"
    cmk_key_id                        = "https://kslkvtest.vault.azure.net/keys/ksl-cmk-dev/0123456789abcdef0123456789abcdef"
    cmk_identity_client_id            = "00000000-0000-0000-0000-000000000001"
    acr_identity_id                   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/ksl-rg-test/providers/Microsoft.ManagedIdentity/userAssignedIdentities/acr"
    aks_kubelet_identity_principal_id = "00000000-0000-0000-0000-000000000002"
  }

  assert {
    condition     = azurerm_container_registry.this.public_network_access_enabled == false
    error_message = "R1: the registry must not be reachable from the internet"
  }
  assert {
    condition     = azurerm_container_registry.this.admin_enabled == false
    error_message = "R3: the registry admin (password) account must be disabled"
  }
  assert {
    condition     = azurerm_container_registry.this.network_rule_bypass_option == "AzureServices"
    error_message = "ADR-2: trusted Azure services must be able to import into the private registry"
  }
}
