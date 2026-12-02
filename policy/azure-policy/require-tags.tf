################################################################################
# Azure Policy — R12: Mandatory Tag Enforcement (Layer 2: cloud control plane)
# Enforces bu-code, data-class, cost-centre, and owner on all resources.
# Mode: Deny (R8: moved from audit to enforcement)
################################################################################

locals {
  mandatory_tags = ["bu-code", "data-class", "cost-centre", "owner"]
}

# One policy definition per mandatory tag (Azure Policy approach)
resource "azurerm_policy_definition" "require_tag" {
  for_each = toset(local.mandatory_tags)

  name         = "ksl-require-tag-${each.key}"
  policy_type  = "Custom"
  mode         = "Indexed"
  display_name = "[KSL] Require tag: ${each.key}"
  description  = "Denies creation of any resource missing the mandatory tag '${each.key}'. R12."

  policy_rule = jsonencode({
    if = {
      field  = "tags['${each.key}']"
      exists = "false"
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
      metadata = {
        displayName = "Effect"
        description = "Deny (enforcement) or Audit (observation mode)"
      }
    }
  })
}

# Initiative (policy set) bundling all tag policies
resource "azurerm_policy_set_definition" "require_mandatory_tags" {
  name         = "ksl-require-mandatory-tags"
  policy_type  = "Custom"
  display_name = "[KSL] Require mandatory tags (R12)"
  description  = "Initiative enforcing bu-code, data-class, cost-centre and owner tags on all resources."

  dynamic "policy_definition_reference" {
    for_each = azurerm_policy_definition.require_tag
    content {
      policy_definition_id = policy_definition_reference.value.id
      parameter_values = jsonencode({
        effect = { value = "Deny" }
      })
    }
  }
}

# Assignment at management group scope (applies to all BU subscriptions)
resource "azurerm_management_group_policy_assignment" "require_mandatory_tags" {
  name                 = "ksl-require-tags"
  display_name         = "[KSL] Require mandatory tags"
  policy_definition_id = azurerm_policy_set_definition.require_mandatory_tags.id
  management_group_id  = var.management_group_id

  # R8: Enforcement mode — blocks non-compliant resources
  enforce = true

  identity {
    type = "SystemAssigned"
  }

  location = "southeastasia"
}
