#!/usr/bin/env bash
# deploy.sh - Deploy mTLS infrastructure
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

echo "========================================="
echo "  mTLS Proxy Infrastructure Deployment"
echo "========================================="
echo ""

# Color codes for output
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m' # No Color

# Check prerequisites
echo -e "${YELLOW}[1/7] Checking prerequisites...${NC}"
command -v terraform >/dev/null 2>&1 || { echo -e "${RED}Error: terraform not found${NC}"; exit 1; }
command -v aws >/dev/null 2>&1 || { echo -e "${RED}Error: aws CLI not found${NC}"; exit 1; }
command -v jq >/dev/null 2>&1 || { echo -e "${RED}Error: jq not found${NC}"; exit 1; }

# Check AWS credentials
aws sts get-caller-identity >/dev/null 2>&1 || { echo -e "${RED}Error: AWS credentials not configured${NC}"; exit 1; }
echo -e "${GREEN}✓ Prerequisites check passed${NC}"
echo ""

# Check if binaries exist
echo -e "${YELLOW}[2/7] Checking Rust binaries...${NC}"
PROXY_BINARY="../mtls-proxy-binary"
UPSTREAM_BINARY="../mtls-upstream-binary"

if [ ! -f "$PROXY_BINARY" ]; then
  echo -e "${RED}Error: $PROXY_BINARY not found${NC}"
  echo "Build it first: cargo build --release --manifest-path ../mtls-proxy/Cargo.toml"
  echo "Then copy: cp ../mtls-proxy/target/release/mtls-proxy $PROXY_BINARY"
  exit 1
fi

if [ ! -f "$UPSTREAM_BINARY" ]; then
  echo -e "${RED}Error: $UPSTREAM_BINARY not found${NC}"
  echo "Build it first: cargo build --release --manifest-path ../upstream-server/Cargo.toml"
  echo "Then copy: cp ../upstream-server/target/release/upstream-server $UPSTREAM_BINARY"
  exit 1
fi
echo -e "${GREEN}✓ Binaries found${NC}"
echo ""

# Check if certificates exist
echo -e "${YELLOW}[3/7] Checking mTLS certificates...${NC}"
CERT_DIR="../mtls-certs"
REQUIRED_CERTS=(
  "$CERT_DIR/ca.crt"
  "$CERT_DIR/server.crt"
  "$CERT_DIR/server.key"
  "$CERT_DIR/client.crt"
  "$CERT_DIR/client.key"
  "$CERT_DIR/upstream.crt"
  "$CERT_DIR/upstream.key"
)

for cert in "${REQUIRED_CERTS[@]}"; do
  if [ ! -f "$cert" ]; then
    echo -e "${RED}Error: Certificate not found: $cert${NC}"
    echo "Generate certificates first (see scripts/dev-certs.sh or use mkcert)"
    exit 1
  fi
done
echo -e "${GREEN}✓ All certificates found${NC}"
echo ""

# Check and fix seed script permissions
echo -e "${YELLOW}[4/7] Checking seed scripts...${NC}"
SEED_SCRIPTS=(
  "./seed/seed_binaries.sh"
  "./seed/seed_secrets.sh"
)

for script in "${SEED_SCRIPTS[@]}"; do
  if [ ! -f "$script" ]; then
    echo -e "${RED}Error: Seed script not found: $script${NC}"
    exit 1
  fi
  # Make executable if not already
  if [ ! -x "$script" ]; then
    chmod +x "$script"
    echo "  Made $script executable"
  fi
done
echo -e "${GREEN}✓ Seed scripts ready${NC}"
echo ""

# Initialize Terraform
echo -e "${YELLOW}[5/7] Initializing Terraform...${NC}"
terraform init
echo ""

# Plan
echo -e "${YELLOW}[6/7] Planning deployment...${NC}"
terraform plan -out=tfplan
echo ""

# Confirm before apply
echo -e "${YELLOW}[7/7] Ready to deploy!${NC}"
echo ""
read -p "Do you want to apply this plan? (yes/no): " -r
echo ""
if [[ ! $REPLY =~ ^[Yy][Ee][Ss]$ ]]; then
  echo -e "${YELLOW}Deployment cancelled.${NC}"
  rm -f tfplan
  exit 0
fi

# Apply
echo -e "${GREEN}Applying Terraform configuration...${NC}"
terraform apply tfplan
rm -f tfplan

# Show outputs
echo ""
echo "========================================="
echo -e "${GREEN}  Deployment Complete!${NC}"
echo "========================================="
echo ""

# Check if outputs exist and display them
if terraform output proxy_public_ip >/dev/null 2>&1; then
  PROXY_IP=$(terraform output -raw proxy_public_ip)
  PROXY_PRIVATE_IP=$(terraform output -raw proxy_private_ip)
  UPSTREAM_IP=$(terraform output -raw upstream_private_ip)

  echo "Infrastructure Details:"
  echo "  Proxy Public IP:   $PROXY_IP"
  echo "  Proxy Private IP:  $PROXY_PRIVATE_IP"
  echo "  Upstream IP:       $UPSTREAM_IP"
  echo ""
  echo "Test your proxy:"
  echo "  curl --http2 -v \\"
  echo "    --cert ../mtls-certs/client.crt \\"
  echo "    --key  ../mtls-certs/client.key \\"
  echo "    --cacert ../mtls-certs/ca.crt \\"
  echo "    https://$PROXY_IP"
else
  echo -e "${YELLOW}Warning: Could not retrieve outputs. Run 'terraform output' to see them.${NC}"
fi

echo ""
echo -e "${YELLOW}Note: It may take 2-3 minutes for the instances to fully initialize.${NC}"
echo "You can check the status with:"
echo "  aws ec2 describe-instance-status --region eu-north-1"
echo ""
