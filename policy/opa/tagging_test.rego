# tagging_test.rego
# Tests for tagging.rego — compatible with OPA v0.65+ (Rego v1)

package kestrel.tagging_test

import rego.v1
import data.kestrel.tagging

# --- Compliant: all mandatory tags present ---

test_all_tags_present_passes if {
  count(tagging.deny) == 0 with input as {
    "resource_changes": [
      {
        "address": "azurerm_resource_group.platform",
        "type": "azurerm_resource_group",
        "change": {
          "actions": ["create"],
          "after": {
            "tags": {
              "bu-code":     "platform",
              "data-class":  "Internal",
              "cost-centre": "CC-PLATFORM-001",
              "owner":       "platform-team@kestrellife.example"
            }
          }
        }
      }
    ]
  }
}

# --- Non-compliant: missing owner tag ---

test_missing_owner_denied if {
  denials := tagging.deny with input as {
    "resource_changes": [
      {
        "address": "azurerm_resource_group.platform",
        "type": "azurerm_resource_group",
        "change": {
          "actions": ["create"],
          "after": {
            "tags": {
              "bu-code":     "platform",
              "data-class":  "Internal",
              "cost-centre": "CC-PLATFORM-001"
            }
          }
        }
      }
    ]
  }
  count(denials) == 1
}

# --- Non-compliant: invalid data-class value ---

test_invalid_data_class_denied if {
  denials := tagging.deny with input as {
    "resource_changes": [
      {
        "address": "azurerm_resource_group.platform",
        "type": "azurerm_resource_group",
        "change": {
          "actions": ["create"],
          "after": {
            "tags": {
              "bu-code":     "platform",
              "data-class":  "Secret",
              "cost-centre": "CC-PLATFORM-001",
              "owner":       "platform-team@kestrellife.example"
            }
          }
        }
      }
    ]
  }
  count(denials) >= 1
}
