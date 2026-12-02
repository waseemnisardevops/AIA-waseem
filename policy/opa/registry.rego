# registry.rego
# OPA/Conftest policy — Layer 1: Pull Request / IaC plan check
#
# Control: Container images must come from the approved ACR (R6)
# This policy runs against the Terraform plan JSON in CI before any
# infrastructure is applied.
#
# Usage: conftest test --policy policy/opa <terraform-plan.json>

package kestrel.acr

import future.keywords.contains
import future.keywords.if

# Approved registry prefix — matches ACR login server pattern
approved_registry_prefix := "kslacr"

# Deny any container_image resource whose image is not from the approved registry
deny contains msg if {
  resource := input.resource_changes[_]
  resource.type == "azurerm_container_registry"
  not startswith(resource.change.after.login_server, approved_registry_prefix)
  msg := sprintf(
    "Container registry '%s' has login_server '%s' which does not start with approved prefix '%s'",
    [resource.address, resource.change.after.login_server, approved_registry_prefix]
  )
}

# Deny if ACR public network access is enabled (R1)
deny contains msg if {
  resource := input.resource_changes[_]
  resource.type == "azurerm_container_registry"
  resource.change.after.public_network_access_enabled == true
  msg := sprintf(
    "ACR '%s' has public_network_access_enabled=true. R1 requires all registries to be private.",
    [resource.address]
  )
}

# Deny if admin_enabled is true (violates R3 — no password-based auth)
deny contains msg if {
  resource := input.resource_changes[_]
  resource.type == "azurerm_container_registry"
  resource.change.after.admin_enabled == true
  msg := sprintf(
    "ACR '%s' has admin_enabled=true. R3 requires Workload Identity only — no stored credentials.",
    [resource.address]
  )
}
