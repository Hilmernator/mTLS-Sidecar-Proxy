#!/usr/bin/env bash
# destroy.sh - Destroy mTLS infrastructure
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

echo "========================================="
echo "  mTLS Proxy Infrastructure Destruction"
echo "========================================="
echo ""

# Color codes
RED='\033[0;31m'
YELLOW='\033[1;33m'
GREEN='\033[0;32m'
NC='\033[0m' # No Color

# Warning
echo -e "${RED}WARNING: This will destroy ALL resources including:${NC}"
echo "  - EC2 instances (proxy + upstream)"
echo "  - VPC, subnets, NAT Gateway, Internet Gateway"
echo "  - Security Groups"
echo "  - VPC Endpoints"
echo "  - S3 bucket (and all binaries inside)"
echo "  - Secrets Manager secrets"
echo "  - KMS key (scheduled for deletion)"
echo "  - SSM Parameter"
echo "  - IAM roles and policies"
echo ""

# Double confirmation
read -p "Are you ABSOLUTELY SURE you want to destroy everything? (type 'yes' to confirm): " -r
echo ""
if [[ ! $REPLY =~ ^[Yy][Ee][Ss]$ ]]; then
  echo -e "${GREEN}Destruction cancelled. Your infrastructure is safe.${NC}"
  exit 0
fi

# Final warning
echo -e "${YELLOW}Last chance to cancel...${NC}"
read -p "Type 'destroy' to proceed: " -r
echo ""
if [[ $REPLY != "destroy" ]]; then
  echo -e "${GREEN}Destruction cancelled.${NC}"
  exit 0
fi

# Destroy
echo -e "${RED}Destroying infrastructure...${NC}"
echo ""

# Clean up SSM parameter (created by upstream script, not Terraform)
echo "Cleaning up SSM parameter..."
aws ssm delete-parameter --region eu-north-1 --name /mtls/upstream/ip 2>/dev/null || true

terraform destroy -auto-approve

echo ""
echo "========================================="
echo -e "${GREEN}  Infrastructure Destroyed${NC}"
echo "========================================="
echo ""
echo "All AWS resources have been deleted."
echo "Note: KMS key is scheduled for deletion (7-30 days wait period)"
echo ""
