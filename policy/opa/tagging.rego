# tagging.rego
# OPA/Conftest policy — R12: Mandatory tag enforcement at IaC plan time
#
# Every Azure resource must carry: bu-code, data-class, cost-centre, owner

package kestrel.tagging

import future.keywords.contains
import future.keywords.if

mandatory_tags := {"bu-code", "data-class", "cost-centre", "owner"}

valid_data_classes := {"Public", "Internal", "Confidential", "Restricted"}

# Deny any resource missing a mandatory tag
deny contains msg if {
  resource := input.resource_changes[_]
  resource.change.actions[_] in {"create", "update"}
  tag := mandatory_tags[_]
  not resource.change.after.tags[tag]
  msg := sprintf(
    "Resource '%s' (type: %s) is missing mandatory tag '%s'. R12 requires: bu-code, data-class, cost-centre, owner",
    [resource.address, resource.type, tag]
  )
}

# Deny if data-class has an invalid value
deny contains msg if {
  resource := input.resource_changes[_]
  resource.change.actions[_] in {"create", "update"}
  data_class := resource.change.after.tags["data-class"]
  data_class != null
  not valid_data_classes[data_class]
  msg := sprintf(
    "Resource '%s' has invalid data-class '%s'. Must be one of: Public, Internal, Confidential, Restricted",
    [resource.address, data_class]
  )
}
