resource "aws_kms_key" "this" {
  description             = "CMK for ${var.alias}"
  enable_key_rotation     = var.enable_key_rotation
  deletion_window_in_days = var.deletion_window_in_days
  # dev-tips:
  # lifecycle { prevent_destroy = true }
}

resource "aws_kms_alias" "this" {
  name          = "alias/${var.alias}"
  target_key_id = aws_kms_key.this.key_id
}


