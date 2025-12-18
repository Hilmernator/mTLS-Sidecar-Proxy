# ---------------------------
# Security Groups (no inline rules)
# ---------------------------

resource "aws_security_group" "proxy_sg" {
  name        = "${var.project_name}-proxy-sg"
  description = "Proxy SG"
  vpc_id      = aws_vpc.this.id
  revoke_rules_on_delete = true
  tags = merge(var.tags, { Name = "${var.project_name}-proxy-sg" })
}

resource "aws_security_group" "upstream_sg" {
  name        = "${var.project_name}-upstream-sg"
  description = "Upstream SG"
  vpc_id      = aws_vpc.this.id
  revoke_rules_on_delete = true
  tags = merge(var.tags, { Name = "${var.project_name}-upstream-sg" })
}

resource "aws_security_group" "vpce" {
  name        = "${var.project_name}-vpce-sg"
  description = "SG for interface VPC endpoints (e.g. Secrets Manager)"
  vpc_id      = aws_vpc.this.id
  revoke_rules_on_delete = true
  tags = merge(var.tags, { Name = "${var.project_name}-vpce-sg" })
}

# ---------------------------
# Rules
# ---------------------------

# Proxy: allow HTTPS from your IP only
resource "aws_security_group_rule" "proxy_https_from_my_ip" {
  type              = "ingress"
  security_group_id = aws_security_group.proxy_sg.id
  from_port         = 443
  to_port           = 443
  protocol          = "tcp"
  cidr_blocks       = [var.my_ip_cidr]     # e.g. "1.2.3.4/32"
  description       = "Allow 443 from my IP"
}

# Proxy to Upstream: mTLS on 8443 (egress targeting upstream SG)
resource "aws_security_group_rule" "proxy_to_upstream_8443" {
  type                         = "egress"
  security_group_id            = aws_security_group.proxy_sg.id
  from_port                    = 8443
  to_port                      = 8443
  protocol                     = "tcp"
  source_security_group_id     = aws_security_group.upstream_sg.id
  description                  = "Proxy to Upstream on 8443"
}

# (Optional) Proxy to VPCe: allow HTTPS to interface endpoints (e.g., if proxy needs AWS APIs)
resource "aws_security_group_rule" "proxy_to_vpce_https" {
  type                         = "egress"
  security_group_id            = aws_security_group.proxy_sg.id
  from_port                    = 443
  to_port                      = 443
  protocol                     = "tcp"
  source_security_group_id     = aws_security_group.vpce.id
  description                  = "Proxy to VPCe on 443"
}

# Proxy: allow HTTPS to internet (for package downloads during bootstrap)
resource "aws_security_group_rule" "proxy_egress_https" {
  type              = "egress"
  security_group_id = aws_security_group.proxy_sg.id
  from_port         = 443
  to_port           = 443
  protocol          = "tcp"
  cidr_blocks       = ["0.0.0.0/0"]
  description       = "Allow HTTPS to internet for package downloads"
}

# Upstream: allow 8443 only from Proxy SG
resource "aws_security_group_rule" "upstream_8443_from_proxy" {
  type                      = "ingress"
  security_group_id         = aws_security_group.upstream_sg.id
  from_port                 = 8443
  to_port                   = 8443
  protocol                  = "tcp"
  source_security_group_id  = aws_security_group.proxy_sg.id
  description               = "mTLS from proxy (8443)"
}

# Upstream to VPCe: allow HTTPS to interface endpoints (Secrets Manager, etc.)
resource "aws_security_group_rule" "upstream_to_vpce_https" {
  type                         = "egress"
  security_group_id            = aws_security_group.upstream_sg.id
  from_port                    = 443
  to_port                      = 443
  protocol                     = "tcp"
  source_security_group_id     = aws_security_group.vpce.id
  description                  = "Upstream to VPCe on 443"
}

# Upstream: allow HTTPS to internet (for package downloads during bootstrap)
resource "aws_security_group_rule" "upstream_egress_https" {
  type              = "egress"
  security_group_id = aws_security_group.upstream_sg.id
  from_port         = 443
  to_port           = 443
  protocol          = "tcp"
  cidr_blocks       = ["0.0.0.0/0"]
  description       = "Allow HTTPS to internet for package downloads"
}

# VPCe SG: allow HTTPS inbound from Proxy and Upstream SGs
resource "aws_security_group_rule" "vpce_ingress_from_proxy" {
  type              = "ingress"
  security_group_id = aws_security_group.vpce.id
  from_port         = 443
  to_port           = 443
  protocol          = "tcp"
  source_security_group_id = aws_security_group.proxy_sg.id
  description       = "Allow 443 from Proxy SG"
}

resource "aws_security_group_rule" "vpce_ingress_from_upstream" {
  type              = "ingress"
  security_group_id = aws_security_group.vpce.id
  from_port         = 443
  to_port           = 443
  protocol          = "tcp"
  source_security_group_id = aws_security_group.upstream_sg.id
  description       = "Allow 443 from Upstream SG"
}

# (Optional) VPCe egress is typically ephemeral/return traffic; most leave it wide open or default.
resource "aws_security_group_rule" "vpce_egress_all" {
  type              = "egress"
  security_group_id = aws_security_group.vpce.id
  from_port         = 0
  to_port           = 0
  protocol          = "-1"
  cidr_blocks       = ["0.0.0.0/0"]
  description       = "Allow return traffic"
}
