resource "aws_secretsmanager_secret" "proxy" {
  name                    = var.proxy_secret_name
  kms_key_id              = aws_kms_key.this.arn
  recovery_window_in_days = 0   # omedelbar radering i dev
  tags = { Project = "mtls" }
}

resource "aws_secretsmanager_secret" "upstream" {
  name                    = var.upstream_secret_name
  kms_key_id              = aws_kms_key.this.arn
  recovery_window_in_days = 0
  tags = { Project = "mtls" }
}


