# -----------------------
# VPC Endpoints
# -----------------------
# These allow private subnet instances to access AWS services
# without routing through the NAT Gateway (cost saving + security)

# Interface Endpoint: Secrets Manager
resource "aws_vpc_endpoint" "secretsmanager" {
  vpc_id              = aws_vpc.this.id
  service_name        = "com.amazonaws.${var.region}.secretsmanager"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = [aws_subnet.private.id]
  security_group_ids  = [aws_security_group.vpce.id]
  private_dns_enabled = true

  tags = merge(var.tags, {
    Name = "${var.project_name}-secretsmanager-endpoint"
  })
}

# Interface Endpoint: SSM (Systems Manager / Parameter Store)
resource "aws_vpc_endpoint" "ssm" {
  vpc_id              = aws_vpc.this.id
  service_name        = "com.amazonaws.${var.region}.ssm"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = [aws_subnet.private.id]
  security_group_ids  = [aws_security_group.vpce.id]
  private_dns_enabled = true

  tags = merge(var.tags, {
    Name = "${var.project_name}-ssm-endpoint"
  })
}

# Gateway Endpoint: S3 (FREE - no hourly charge!)
resource "aws_vpc_endpoint" "s3" {
  vpc_id            = aws_vpc.this.id
  service_name      = "com.amazonaws.${var.region}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = [
    aws_route_table.private.id,
    aws_route_table.public.id   # Also add to public for consistency
  ]

  tags = merge(var.tags, {
    Name = "${var.project_name}-s3-endpoint"
  })
}

# Optional: Interface Endpoint for SSM Session Manager (if you keep the managed policy)
# This is needed if you want to use SSM Session Manager for SSH-less access
resource "aws_vpc_endpoint" "ssmmessages" {
  vpc_id              = aws_vpc.this.id
  service_name        = "com.amazonaws.${var.region}.ssmmessages"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = [aws_subnet.private.id]
  security_group_ids  = [aws_security_group.vpce.id]
  private_dns_enabled = true

  tags = merge(var.tags, {
    Name = "${var.project_name}-ssmmessages-endpoint"
  })
}

# Optional: Interface Endpoint for EC2 Messages (SSM Session Manager dependency)
resource "aws_vpc_endpoint" "ec2messages" {
  vpc_id              = aws_vpc.this.id
  service_name        = "com.amazonaws.${var.region}.ec2messages"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = [aws_subnet.private.id]
  security_group_ids  = [aws_security_group.vpce.id]
  private_dns_enabled = true

  tags = merge(var.tags, {
    Name = "${var.project_name}-ec2messages-endpoint"
  })
}

# -----------------------
# Outputs
# -----------------------

output "vpc_endpoints" {
  description = "VPC Endpoint IDs"
  value = {
    secretsmanager = aws_vpc_endpoint.secretsmanager.id
    ssm            = aws_vpc_endpoint.ssm.id
    s3             = aws_vpc_endpoint.s3.id
    ssmmessages    = aws_vpc_endpoint.ssmmessages.id
    ec2messages    = aws_vpc_endpoint.ec2messages.id
  }
}
