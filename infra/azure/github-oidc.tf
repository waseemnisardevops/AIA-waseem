################################################################################
# Pipeline identities: GitHub Actions signs in to Azure with OIDC (R3, B2)
#
# GitHub issues each job a short-lived token. Entra ID accepts it only if a
# federated credential below matches the token's issuer, audience and subject.
# No client secret exists. Two identities keep each job to least privilege:
#
#   plan    - infra pipeline "Terraform Plan" job. Read-only on the platform.
#   release - app pipeline "push-sign" job. May only import images into the ACR.
#
# The subject must match exactly. A job that uses a GitHub environment gets
# "repo:<owner>/<repo>:environment:<name>"; otherwise it gets the branch or
# "pull_request". After apply, set the repository variables
# AZURE_PLAN_CLIENT_ID and AZURE_RELEASE_CLIENT_ID from the outputs.
#
# Bootstrap: these identities are created by the same Terraform they are used to
# plan, so the first apply is run once by a platform administrator.
################################################################################

locals {
  github_oidc_issuer   = "https://token.actions.githubusercontent.com"
  github_oidc_audience = ["api://AzureADTokenExchange"]
}

# --- Plan identity -------------------------------------------------------------

resource "azurerm_user_assigned_identity" "github_plan" {
  name                = "${local.prefix}-mi-gh-plan-${local.environment}"
  location            = local.location
  resource_group_name = azurerm_resource_group.platform.name
  tags                = local.common_tags
}

# Push to main
resource "azurerm_federated_identity_credential" "github_plan_main" {
  name                = "github-plan-main"
  resource_group_name = azurerm_resource_group.platform.name
  parent_id           = azurerm_user_assigned_identity.github_plan.id
  issuer              = local.github_oidc_issuer
  audience            = local.github_oidc_audience
  subject             = "repo:${var.github_repository}:ref:refs/heads/main"
}

# Pull requests from branches in this repository. GitHub does not give fork
# pull requests an OIDC token with write access, so forks cannot use this.
resource "azurerm_federated_identity_credential" "github_plan_pr" {
  name                = "github-plan-pull-request"
  resource_group_name = azurerm_resource_group.platform.name
  parent_id           = azurerm_user_assigned_identity.github_plan.id
  issuer              = local.github_oidc_issuer
  audience            = local.github_oidc_audience
  subject             = "repo:${var.github_repository}:pull_request"
}

# Read-only. Reading the Terraform state needs "Storage Blob Data Reader" on the
# state container, which lives outside this configuration (bootstrap). Refreshing
# private resources still needs a private network path (ADR-2).
resource "azurerm_role_assignment" "github_plan_reader" {
  scope                = azurerm_resource_group.platform.id
  role_definition_name = "Reader"
  principal_id         = azurerm_user_assigned_identity.github_plan.principal_id
}

# --- Release identity ----------------------------------------------------------

resource "azurerm_user_assigned_identity" "github_release" {
  name                = "${local.prefix}-mi-gh-release-${local.environment}"
  location            = local.location
  resource_group_name = azurerm_resource_group.platform.name
  tags                = local.common_tags
}

# The push-sign job runs in the "staging" GitHub environment
resource "azurerm_federated_identity_credential" "github_release_staging" {
  name                = "github-release-staging"
  resource_group_name = azurerm_resource_group.platform.name
  parent_id           = azurerm_user_assigned_identity.github_release.id
  issuer              = local.github_oidc_issuer
  audience            = local.github_oidc_audience
  subject             = "repo:${var.github_repository}:environment:staging"
}

# Custom role: import images into this registry and nothing else. Import is a
# management-plane action, so the hosted runner never needs to reach the
# private registry endpoint (R1, ADR-2: stage and import).
resource "azurerm_role_definition" "acr_image_importer" {
  name        = "${local.prefix}-acr-image-importer-${local.environment}"
  scope       = module.acr.acr_id
  description = "Import container images into the Kestrel Life registry (stage and import)."

  permissions {
    actions = [
      "Microsoft.ContainerRegistry/registries/read",
      "Microsoft.ContainerRegistry/registries/importImage/action",
    ]
    not_actions = []
  }

  assignable_scopes = [module.acr.acr_id]
}

resource "azurerm_role_assignment" "github_release_import" {
  scope              = module.acr.acr_id
  role_definition_id = azurerm_role_definition.acr_image_importer.role_definition_resource_id
  principal_id       = azurerm_user_assigned_identity.github_release.principal_id
}
