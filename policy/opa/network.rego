# network.rego
# OPA/Conftest policy — R1: No public internet exposure
#
# Key Vault, ACR, and AKS must all have public access disabled

package kestrel.network

import future.keywords.contains
import future.keywords.if

# Key Vault must not be publicly accessible (R1)
deny contains msg if {
  resource := input.resource_changes[_]
  resource.type == "azurerm_key_vault"
  resource.change.after.public_network_access_enabled != false
  msg := sprintf(
    "Key Vault '%s' must have public_network_access_enabled=false (R1)",
    [resource.address]
  )
}

# Key Vault network ACL default action must be Deny (R1)
deny contains msg if {
  resource := input.resource_changes[_]
  resource.type == "azurerm_key_vault"
  resource.change.after.network_acls[_].default_action != "Deny"
  msg := sprintf(
    "Key Vault '%s' network_acls.default_action must be 'Deny' (R1)",
    [resource.address]
  )
}

# Key Vault must have purge protection enabled (security best practice)
deny contains msg if {
  resource := input.resource_changes[_]
  resource.type == "azurerm_key_vault"
  resource.change.after.purge_protection_enabled != true
  msg := sprintf(
    "Key Vault '%s' must have purge_protection_enabled=true",
    [resource.address]
  )
}

# AKS must be a private cluster (R1)
deny contains msg if {
  resource := input.resource_changes[_]
  resource.type == "azurerm_kubernetes_cluster"
  resource.change.after.private_cluster_enabled != true
  msg := sprintf(
    "AKS cluster '%s' must have private_cluster_enabled=true (R1)",
    [resource.address]
  )
}
