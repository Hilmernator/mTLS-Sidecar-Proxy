# -----------------------
# IAM Role: Proxy
# -----------------------

resource "aws_iam_role" "proxy" {
  name = "${var.project_name}-proxy-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "ec2.amazonaws.com"
        }
        Action = "sts:AssumeRole"
      }
    ]
  })

  tags = merge(var.tags, {
    Name = "${var.project_name}-proxy-role"
  })
}

resource "aws_iam_instance_profile" "proxy" {
  name = "${var.project_name}-proxy-profile"
  role = aws_iam_role.proxy.name

  tags = merge(var.tags, {
    Name = "${var.project_name}-proxy-profile"
  })
}

# Proxy Policy: Secrets Manager (read proxy secret)
resource "aws_iam_role_policy" "proxy_secrets" {
  name = "secrets-access"
  role = aws_iam_role.proxy.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "secretsmanager:GetSecretValue",
          "secretsmanager:DescribeSecret"
        ]
        Resource = aws_secretsmanager_secret.proxy.arn
      }
    ]
  })
}

# Proxy Policy: KMS (decrypt secrets)
resource "aws_iam_role_policy" "proxy_kms" {
  name = "kms-decrypt"
  role = aws_iam_role.proxy.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "kms:Decrypt",
          "kms:DescribeKey"
        ]
        Resource = aws_kms_key.this.arn
      }
    ]
  })
}

# Proxy Policy: S3 (download binary)
resource "aws_iam_role_policy" "proxy_s3" {
  name = "s3-binary-download"
  role = aws_iam_role.proxy.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "s3:GetObject"
        ]
        Resource = "${aws_s3_bucket.this.arn}/mtls-proxy-binary"
      },
      {
        Effect = "Allow"
        Action = [
          "s3:ListBucket"
        ]
        Resource = aws_s3_bucket.this.arn
      }
    ]
  })
}

# Proxy Policy: SSM Parameter Store (read upstream IP)
resource "aws_iam_role_policy" "proxy_ssm_read" {
  name = "ssm-parameter-read"
  role = aws_iam_role.proxy.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "ssm:GetParameter",
          "ssm:GetParameters"
        ]
        Resource = "arn:aws:ssm:${var.region}:${data.aws_caller_identity.current.account_id}:parameter/mtls/upstream/ip"
      }
    ]
  })
}

# Optional: SSM Session Manager for proxy (for debugging without SSH)
resource "aws_iam_role_policy_attachment" "proxy_ssm_managed" {
  role       = aws_iam_role.proxy.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

# -----------------------
# IAM Role: Upstream
# -----------------------

resource "aws_iam_role" "upstream" {
  name = "${var.project_name}-upstream-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "ec2.amazonaws.com"
        }
        Action = "sts:AssumeRole"
      }
    ]
  })

  tags = merge(var.tags, {
    Name = "${var.project_name}-upstream-role"
  })
}

resource "aws_iam_instance_profile" "upstream" {
  name = "${var.project_name}-upstream-profile"
  role = aws_iam_role.upstream.name

  tags = merge(var.tags, {
    Name = "${var.project_name}-upstream-profile"
  })
}

# Upstream Policy: Secrets Manager (read upstream secret)
resource "aws_iam_role_policy" "upstream_secrets" {
  name = "secrets-access"
  role = aws_iam_role.upstream.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "secretsmanager:GetSecretValue",
          "secretsmanager:DescribeSecret"
        ]
        Resource = aws_secretsmanager_secret.upstream.arn
      }
    ]
  })
}

# Upstream Policy: KMS (decrypt secrets)
resource "aws_iam_role_policy" "upstream_kms" {
  name = "kms-decrypt"
  role = aws_iam_role.upstream.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "kms:Decrypt",
          "kms:DescribeKey"
        ]
        Resource = aws_kms_key.this.arn
      }
    ]
  })
}

# Upstream Policy: S3 (download binary)
resource "aws_iam_role_policy" "upstream_s3" {
  name = "s3-binary-download"
  role = aws_iam_role.upstream.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "s3:GetObject"
        ]
        Resource = "${aws_s3_bucket.this.arn}/mtls-upstream-binary"
      },
      {
        Effect = "Allow"
        Action = [
          "s3:ListBucket"
        ]
        Resource = aws_s3_bucket.this.arn
      }
    ]
  })
}

# Upstream Policy: SSM Parameter Store (write/delete IP parameter)
resource "aws_iam_role_policy" "upstream_ssm_write" {
  name = "ssm-parameter-write"
  role = aws_iam_role.upstream.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "ssm:PutParameter",
          "ssm:DeleteParameter",
          "ssm:GetParameter"
        ]
        Resource = "arn:aws:ssm:${var.region}:${data.aws_caller_identity.current.account_id}:parameter/mtls/upstream/ip"
      }
    ]
  })
}

# Optional: SSM Session Manager for upstream (for debugging without SSH)
resource "aws_iam_role_policy_attachment" "upstream_ssm_managed" {
  role       = aws_iam_role.upstream.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

# -----------------------
# Data Source: Current AWS Account
# -----------------------

data "aws_caller_identity" "current" {}
