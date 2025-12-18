output "bucket"      { value = aws_s3_bucket.this.bucket }
output "kms_key_arn" { value = aws_kms_key.this.arn }
output "secrets" {
  value = {
    proxy    = try(aws_secretsmanager_secret.proxy.name, null)
    upstream = try(aws_secretsmanager_secret.upstream.name, null)
  }
}
