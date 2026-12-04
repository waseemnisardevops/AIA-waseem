# network_test.rego
# Tests for the AKS outbound-type rule in network.rego

package kestrel.network_test

import rego.v1
import data.kestrel.network

aks(profile) := {"resource_changes": [{
  "address": "module.aks.azurerm_kubernetes_cluster.this",
  "type": "azurerm_kubernetes_cluster",
  "change": {"actions": ["create"], "after": {
    "private_cluster_enabled": true,
    "network_profile": [profile]
  }}
}]}

test_nat_gateway_allowed if {
  count(network.deny) == 0 with input as aks({"outbound_type": "userAssignedNATGateway"})
}

test_firewall_routing_allowed if {
  count(network.deny) == 0 with input as aks({"outbound_type": "userDefinedRouting"})
}

test_load_balancer_outbound_denied if {
  denials := network.deny with input as aks({"outbound_type": "loadBalancer"})
  count(denials) == 1
}

test_missing_outbound_type_treated_as_default_and_denied if {
  denials := network.deny with input as aks({"network_plugin": "azure"})
  count(denials) == 1
}
