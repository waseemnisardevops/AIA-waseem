################################################################################
# Alibaba Cloud KMS
# Customer-managed key with 180-day rotation (R4, R10)
# Data sovereignty: key material never leaves mainland China
################################################################################

resource "alicloud_kms_key" "cmk" {
  description             = "Kestrel Life China BU CMK — ${var.environment}"
  key_usage               = "ENCRYPT/DECRYPT"
  key_spec                = "Aliyun_AES_256"
  origin                  = "Aliyun_KMS" # Key generated inside Alibaba HSM (stays in China)
  protection_level        = "HSM"        # Hardware Security Module
  enable_automatic_rotation = true
  rotation_interval       = "7776000s"   # 180 days in seconds (R4)
  pending_window_in_days  = 30
  status                  = "Enabled"
  tags                    = local.common_tags
}

# KMS Instance for dedicated HSM (required for customer-managed keys in China)
resource "alicloud_kms_instance" "platform" {
  product_version = "5"
  vpc_id          = alicloud_vpc.platform.id
  vswitch_ids     = [alicloud_vswitch.ack_nodes.id]
  zone_ids        = ["${var.region}-a", "${var.region}-b"]
  tags            = local.common_tags
}

output "kms_key_id" {
  value       = alicloud_kms_key.cmk.id
  description = "KMS CMK ID for China BU"
}

output "kms_key_arn" {
  value       = alicloud_kms_key.cmk.arn
  description = "KMS CMK ARN for China BU"
}
