################################################################################
# CI Federation — GitLab to Alibaba Cloud (R9, R10)
#
# The China BU uses self-managed GitLab hosted in mainland China.
# GitHub.com is unreliable from mainland China, so GitLab runners push
# to Alibaba ACR and deploy to ACK directly — no GitHub dependency.
#
# GitLab CI uses OIDC federation to assume a RAM role (no stored access key).
# The GitLab instance issues a JWT per job; Alibaba STS validates it.
################################################################################

# OIDC Provider trusting the self-managed GitLab instance
resource "alicloud_ram_oidc_provider" "gitlab_ci" {
  oidc_provider_name = "${local.prefix}-oidc-gitlab-ci"
  issuer_url         = var.gitlab_oidc_issuer_url # e.g., https://gitlab.internal.kestrellife.cn
  fingerprint_list   = [var.gitlab_oidc_thumbprint]
  description        = "OIDC provider for self-managed GitLab CI (China BU)"
}

# RAM Role for GitLab CI pipeline — push images + deploy to ACK
resource "alicloud_ram_role" "gitlab_ci_pipeline" {
  name        = "${local.prefix}-ram-gitlab-ci-pipeline"
  description = "CI pipeline role for China BU GitLab runners"

  document = jsonencode({
    Version = "1"
    Statement = [
      {
        Effect = "Allow"
        Action = "sts:AssumeRole"
        Principal = {
          Federated = [alicloud_ram_oidc_provider.gitlab_ci.arn]
        }
        Condition = {
          StringLike = {
            # Restrict to pipelines from approved project paths
            "${alicloud_ram_oidc_provider.gitlab_ci.oidc_provider_name}:sub" = "project_path:kestrel-life/*:ref_type:branch:ref:main"
          }
        }
      }
    ]
  })
}

# Minimal permissions: push to ACR, deploy to ACK namespace
resource "alicloud_ram_role_policy_attachment" "gitlab_ci_acr_push" {
  policy_type = "System"
  policy_name = "AliyunContainerRegistryFullAccess"
  role_name   = alicloud_ram_role.gitlab_ci_pipeline.name
}

resource "alicloud_ram_role_policy_attachment" "gitlab_ci_ack_deploy" {
  policy_type = "System"
  policy_name = "AliyunCSKubernetesNamespacedFullAccess"
  role_name   = alicloud_ram_role.gitlab_ci_pipeline.name
}

output "gitlab_ci_ram_role_arn" {
  value       = alicloud_ram_role.gitlab_ci_pipeline.arn
  description = "RAM role ARN for GitLab CI pipeline OIDC federation"
}
