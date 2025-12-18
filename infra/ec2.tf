# -----------------------
# Data Sources
# -----------------------

data "aws_ami" "amazon_linux_2023" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-*-x86_64"]
  }

  filter {
    name   = "architecture"
    values = ["x86_64"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

# -----------------------
# EC2: mTLS Proxy (Public Subnet)
# -----------------------

resource "aws_instance" "proxy" {
  ami                    = data.aws_ami.amazon_linux_2023.id
  instance_type          = var.proxy_instance_type
  subnet_id              = aws_subnet.public.id
  vpc_security_group_ids = [aws_security_group.proxy_sg.id]
  iam_instance_profile   = aws_iam_instance_profile.proxy.name

  # Optional: SSH key for debugging (remove in production if using SSM Session Manager only)
  key_name = var.ssh_key_name != "" ? var.ssh_key_name : null

  user_data = file("${path.module}/user_data/proxy.sh")

  # Enable detailed monitoring (optional, small additional cost)
  monitoring = false

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"  # IMDSv2 only
    http_put_response_hop_limit = 1
    instance_metadata_tags      = "enabled"
  }

  root_block_device {
    volume_type           = "gp3"
    volume_size           = 30  # Amazon Linux 2023 requires minimum 30GB
    encrypted             = true
    delete_on_termination = true
  }

  tags = merge(var.tags, {
    Name = "${var.project_name}-proxy"
    Role = "mtls-proxy"
  })

  depends_on = [
    aws_secretsmanager_secret.proxy,
    aws_s3_bucket.this,
    null_resource.seed_binaries,
    null_resource.seed_proxy_secret
  ]
}

# -----------------------
# EC2: Upstream Server (Private Subnet)
# -----------------------

resource "aws_instance" "upstream" {
  ami                    = data.aws_ami.amazon_linux_2023.id
  instance_type          = var.upstream_instance_type
  subnet_id              = aws_subnet.private.id
  vpc_security_group_ids = [aws_security_group.upstream_sg.id]
  iam_instance_profile   = aws_iam_instance_profile.upstream.name

  # Optional: SSH key for debugging (access via proxy or SSM)
  key_name = var.ssh_key_name != "" ? var.ssh_key_name : null

  user_data = file("${path.module}/user_data/upstream.sh")

  # Enable detailed monitoring (optional)
  monitoring = var.enable_detailed_monitoring

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"  # IMDSv2 only
    http_put_response_hop_limit = 1
    instance_metadata_tags      = "enabled"
  }

  root_block_device {
    volume_type           = "gp3"
    volume_size           = 30  # Amazon Linux 2023 requires minimum 30GB
    encrypted             = true
    delete_on_termination = true
  }

  tags = merge(var.tags, {
    Name = "${var.project_name}-upstream"
    Role = "mtls-upstream"
  })

  depends_on = [
    aws_secretsmanager_secret.upstream,
    aws_s3_bucket.this,
    null_resource.seed_binaries,
    null_resource.seed_upstream_secret
  ]
}

# -----------------------
# Outputs
# -----------------------

output "proxy_instance_id" {
  description = "EC2 instance ID for the proxy"
  value       = aws_instance.proxy.id
}

output "proxy_public_ip" {
  description = "Public IP address of the proxy"
  value       = aws_instance.proxy.public_ip
}

output "proxy_private_ip" {
  description = "Private IP address of the proxy"
  value       = aws_instance.proxy.private_ip
}

output "upstream_instance_id" {
  description = "EC2 instance ID for the upstream server"
  value       = aws_instance.upstream.id
}

output "upstream_private_ip" {
  description = "Private IP address of the upstream server"
  value       = aws_instance.upstream.private_ip
}
