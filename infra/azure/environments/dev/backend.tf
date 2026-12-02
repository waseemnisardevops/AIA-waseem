# Backend configuration for dev environment
# Values are supplied via -backend-config flags in CI or a backend.hcl file
# No secrets stored in code (R3)

# terraform init \
#   -backend-config="resource_group_name=ksl-rg-tfstate-dev" \
#   -backend-config="storage_account_name=ksltfstatedev" \
#   -backend-config="container_name=tfstate" \
#   -backend-config="key=platform/dev/terraform.tfstate"
#
# In CI the storage account is accessed via OIDC (ARM_USE_OIDC=true),
# no storage account key or SAS token is stored in pipeline secrets.
