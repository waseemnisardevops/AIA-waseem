################################################################################
# RRSA — RAM Roles for Service Accounts
# Azure Workload Identity equivalent for Alibaba Cloud (R3)
#
# RRSA lets a Kubernetes pod assume a RAM role without any stored access key.
# The pod receives a short-lived token from the ACK OIDC issuer, which is
# exchanged for a RAM role STS credential automatically.
################################################################################

# RAM OIDC Provider — trusts the ACK cluster's OIDC issuer
resource "alicloud_ims_oidc_provider" "ack" {
  oidc_provider_name = "${local.prefix}-oidc-ack-${local.environment}"
  issuer_url         = alicloud_cs_managed_kubernetes.china_bu.rrsa_metadata[0].issuer
  fingerprints       = [alicloud_cs_managed_kubernetes.china_bu.rrsa_metadata[0].oidc_thumbprint]
  client_ids         = ["sts.aliyuncs.com"] # RRSA token audience
  description        = "OIDC provider for ACK cluster RRSA"
}

# RAM Role for policy-quote-api workload
resource "alicloud_ram_role" "policy_quote_api" {
  role_name   = "${local.prefix}-ram-policy-quote-api"
  description = "Workload identity for policy-quote-api (China BU)"

  assume_role_policy_document = jsonencode({
    Version = "1"
    Statement = [
      {
        Effect = "Allow"
        Action = "sts:AssumeRole"
        Principal = {
          Federated = [alicloud_ims_oidc_provider.ack.arn]
        }
        Condition = {
          StringEquals = {
            # Restrict to the specific K8s service account
            "oidc:aud" = "sts.aliyuncs.com"
            "oidc:sub" = "system:serviceaccount:policy-quote-api:policy-quote-api-sa"
          }
        }
      }
    ]
  })
}

# Grant role access to KMS for secret decryption
resource "alicloud_ram_role_policy_attachment" "policy_quote_api_kms" {
  policy_type = "System"
  policy_name = "AliyunKMSReadOnlyAccess"
  role_name   = alicloud_ram_role.policy_quote_api.role_name
}

output "policy_quote_api_ram_role_arn" {
  value       = alicloud_ram_role.policy_quote_api.arn
  description = "RAM role ARN for policy-quote-api workload identity"
}
