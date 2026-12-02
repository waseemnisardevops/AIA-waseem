################################################################################
# ACK Cluster (Alibaba Container Service for Kubernetes)
# Private cluster — API server not public (R1)
# etcd encrypted with KMS CMK (R5)
################################################################################

resource "alicloud_cs_managed_kubernetes" "china_bu" {
  name                 = "${local.prefix}-ack-${local.environment}"
  cluster_spec         = "ack.pro.small"
  version              = var.kubernetes_version

  # R1: Private API server
  api_server_public_eip = false

  # Node VSwitches
  worker_vswitch_ids = [alicloud_vswitch.ack_nodes.id]
  pod_vswitch_ids    = [alicloud_vswitch.ack_pods.id]

  # R5: Encrypt etcd with KMS CMK
  encryption_provider_key = alicloud_kms_key.cmk.id

  # Network
  service_cidr    = "10.100.0.0/16"
  pod_cidr        = "172.20.0.0/16"
  proxy_mode      = "ipvs"

  # R3: Enable RRSA for workload identity (no long-lived credentials)
  enable_rrsa = true

  # Security
  load_balancer_spec     = "slb.s2.small"
  delete_protection      = true

  tags = local.common_tags
}

output "ack_cluster_id" {
  value       = alicloud_cs_managed_kubernetes.china_bu.id
  description = "ACK cluster ID"
}

output "ack_rrsa_oidc_issuer" {
  value       = alicloud_cs_managed_kubernetes.china_bu.rrsa_metadata[0].issuer
  description = "RRSA OIDC issuer URL (equivalent of AKS OIDC issuer)"
}
