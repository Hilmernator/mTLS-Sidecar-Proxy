resource "null_resource" "seed_binaries" {
  triggers = {
    proxy_sha    = filesha256("${path.module}/../mtls-proxy-binary")
    upstream_sha = filesha256("${path.module}/../mtls-upstream-binary")
    bucket       = aws_s3_bucket.this.bucket
  }
  provisioner "local-exec" {
    working_dir = path.module
    interpreter = ["/bin/bash","-c"]
    command = <<-EOC
      ./seed/seed_binaries.sh "${var.region}" "${aws_s3_bucket.this.bucket}"
    EOC
  }
  depends_on = [aws_s3_bucket.this]
}

resource "null_resource" "seed_proxy_secret" {
  triggers = {
    ca_sha         = filesha256("${path.module}/../mtls-certs/ca.crt")
    server_sha     = filesha256("${path.module}/../mtls-certs/server.crt")
    server_key_sha = filesha256("${path.module}/../mtls-certs/server.key")
    client_sha     = filesha256("${path.module}/../mtls-certs/client.crt")
    client_key_sha = filesha256("${path.module}/../mtls-certs/client.key")
    secret_name    = aws_secretsmanager_secret.proxy.name
  }
  provisioner "local-exec" {
    working_dir = path.module
    interpreter = ["/bin/bash","-c"]
    command = <<-EOC
      ./seed/seed_secrets.sh --region "${var.region}" --proxy \
        --secret "${aws_secretsmanager_secret.proxy.name}"
    EOC
  }
  depends_on = [aws_secretsmanager_secret.proxy]
}

resource "null_resource" "seed_upstream_secret" {
  triggers = {
    ca_sha      = filesha256("${path.module}/../mtls-certs/ca.crt")
    up_crt_sha  = filesha256("${path.module}/../mtls-certs/upstream.crt")
    up_key_sha  = filesha256("${path.module}/../mtls-certs/upstream.key")
    secret_name = aws_secretsmanager_secret.upstream.name
  }
  provisioner "local-exec" {
    working_dir = path.module
    interpreter = ["/bin/bash","-c"]
    command = <<-EOC
      ./seed/seed_secrets.sh --region "${var.region}" --upstream \
        --secret "${aws_secretsmanager_secret.upstream.name}"
    EOC
  }
  depends_on = [aws_secretsmanager_secret.upstream]
}
