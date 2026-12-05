################################################################################
# Azure Policy — R1: Restrict Public Internet Access
# Key Vault, ACR, and AKS must have public network access disabled.
################################################################################

# Policy: Key Vault must have public access disabled
resource "azurerm_policy_definition" "keyvault_no_public" {
  name         = "ksl-keyvault-no-public-access"
  policy_type  = "Custom"
  mode         = "Indexed"
  display_name = "[KSL] Key Vault must disable public access (R1)"

  policy_rule = jsonencode({
    if = {
      allOf = [
        {
          field  = "type"
          equals = "Microsoft.KeyVault/vaults"
        },
        {
          field     = "Microsoft.KeyVault/vaults/networkAcls.defaultAction"
          notEquals = "Deny"
        }
      ]
    }
    then = {
      effect = "[parameters('effect')]"
    }
  })

  parameters = jsonencode({
    effect = {
      type          = "String"
      defaultValue  = "Deny"
      allowedValues = ["Audit", "Deny", "Disabled"]
    }
  })
}

# Policy: ACR must have public access disabled
resource "azurerm_policy_definition" "acr_no_public" {
  name         = "ksl-acr-no-public-access"
  policy_type  = "Custom"
  mode         = "Indexed"
  display_name = "[KSL] ACR must disable public network access (R1)"

  policy_rule = jsonencode({
    if = {
      allOf = [
        {
          field  = "type"
          equals = "Microsoft.ContainerRegistry/registries"
        },
        {
          field     = "Microsoft.ContainerRegistry/registries/publicNetworkAccess"
          notEquals = "Disabled"
        }
      ]
    }
    then = {
      effect = "[parameters('effect')]"
    }
  })

  parameters = jsonencode({
    effect = {
      type          = "String"
      defaultValue  = "Deny"
      allowedValues = ["Audit", "Deny", "Disabled"]
    }
  })
}

# Policy: AKS must have private cluster enabled
resource "azurerm_policy_definition" "aks_private_cluster" {
  name         = "ksl-aks-private-cluster"
  policy_type  = "Custom"
  mode         = "Indexed"
  display_name = "[KSL] AKS cluster must be private (R1)"

  policy_rule = jsonencode({
    if = {
      allOf = [
        {
          field  = "type"
          equals = "Microsoft.ContainerService/managedClusters"
        },
        {
          field     = "Microsoft.ContainerService/managedClusters/apiServerAccessProfile.enablePrivateCluster"
          notEquals = true
        }
      ]
    }
    then = {
      effect = "[parameters('effect')]"
    }
  })

  parameters = jsonencode({
    effect = {
      type          = "String"
      defaultValue  = "Deny"
      allowedValues = ["Audit", "Deny", "Disabled"]
    }
  })
}

# Assignment at management group scope
resource "azurerm_management_group_policy_assignment" "restrict_public_access" {
  name                 = "ksl-restrict-public"
  display_name         = "[KSL] Restrict public internet access"
  policy_definition_id = azurerm_policy_set_definition.restrict_public_access.id
  management_group_id  = var.management_group_id
  enforce              = true

  identity {
    type = "SystemAssigned"
  }

  location = "southeastasia"
}

resource "azurerm_policy_set_definition" "restrict_public_access" {
  name         = "ksl-restrict-public-access"
  policy_type  = "Custom"
  display_name = "[KSL] Restrict public internet access (R1)"

  policy_definition_reference {
    policy_definition_id = azurerm_policy_definition.keyvault_no_public.id
    parameter_values     = jsonencode({ effect = { value = "Deny" } })
  }

  policy_definition_reference {
    policy_definition_id = azurerm_policy_definition.acr_no_public.id
    parameter_values     = jsonencode({ effect = { value = "Deny" } })
  }

  policy_definition_reference {
    policy_definition_id = azurerm_policy_definition.aks_private_cluster.id
    parameter_values     = jsonencode({ effect = { value = "Deny" } })
  }
}
