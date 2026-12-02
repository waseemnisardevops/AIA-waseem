# registry_test.rego
# Tests for registry.rego — compliant and non-compliant cases (B3)
# Compatible with OPA v0.65+ (Rego v1)

package kestrel.acr_test

import rego.v1
import data.kestrel.acr

# --- Compliant case: should produce no denials ---

test_compliant_acr_passes if {
  count(acr.deny) == 0 with input as {
    "resource_changes": [
      {
        "address": "module.acr.azurerm_container_registry.this",
        "type": "azurerm_container_registry",
        "change": {
          "actions": ["create"],
          "after": {
            "login_server": "kslacrtestdev.azurecr.io",
            "public_network_access_enabled": false,
            "admin_enabled": false
          }
        }
      }
    ]
  }
}

# --- Non-compliant: public access enabled — should deny ---

test_public_acr_denied if {
  denials := acr.deny with input as {
    "resource_changes": [
      {
        "address": "module.acr.azurerm_container_registry.this",
        "type": "azurerm_container_registry",
        "change": {
          "actions": ["create"],
          "after": {
            "login_server": "kslacrtestdev.azurecr.io",
            "public_network_access_enabled": true,
            "admin_enabled": false
          }
        }
      }
    ]
  }
  count(denials) == 1
}

# --- Non-compliant: admin_enabled — should deny ---

test_admin_acr_denied if {
  denials := acr.deny with input as {
    "resource_changes": [
      {
        "address": "module.acr.azurerm_container_registry.this",
        "type": "azurerm_container_registry",
        "change": {
          "actions": ["create"],
          "after": {
            "login_server": "kslacrtestdev.azurecr.io",
            "public_network_access_enabled": false,
            "admin_enabled": true
          }
        }
      }
    ]
  }
  count(denials) == 1
}

# --- Non-compliant: wrong registry prefix ---

test_unapproved_registry_denied if {
  denials := acr.deny with input as {
    "resource_changes": [
      {
        "address": "module.acr.azurerm_container_registry.this",
        "type": "azurerm_container_registry",
        "change": {
          "actions": ["create"],
          "after": {
            "login_server": "dockerhub.example.com",
            "public_network_access_enabled": false,
            "admin_enabled": false
          }
        }
      }
    ]
  }
  count(denials) == 1
}
