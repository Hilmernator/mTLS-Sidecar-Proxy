#!/usr/bin/env bash
# seed_secrets.sh - upload mTLS certs/keys to AWS Secrets Manager without exposing them in Terraform state.
# Modes:
#   --proxy   : seeds ca + proxy server + proxy client
#   --upstream: seeds ca + upstream server
#
# Example:
#   ./seed_secrets.sh --region eu-north-1 --proxy --secret mtls/proxy/materials
#   ./seed_secrets.sh --region eu-north-1 --upstream --secret mtls/upstream/materials

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"

MODE=""
REGION=""
SECRET_NAME=""

# parse args
while [[ $# -gt 0 ]]; do
  case "$1" in
    --proxy) MODE="proxy"; shift ;;
    --upstream) MODE="upstream"; shift ;;
    --region) REGION="$2"; shift 2 ;;
    --secret) SECRET_NAME="$2"; shift 2 ;;
    *) echo "Unknown arg: $1"; exit 2 ;;
  esac
done

[[ "$MODE" == "proxy" || "$MODE" == "upstream" ]] || { echo "ERROR: must use --proxy or --upstream"; exit 1; }
[[ -n "$REGION" ]] || { echo "ERROR: missing --region"; exit 1; }
[[ -n "$SECRET_NAME" ]] || { echo "ERROR: missing --secret"; exit 1; }

TMP_JSON="$(mktemp)"
trap 'rm -f "$TMP_JSON"' EXIT

if [[ "$MODE" == "proxy" ]]; then
  jq -n \
    --arg ca   "$(cat "${REPO_ROOT}/mtls-certs/ca.crt")" \
    --arg scrt "$(cat "${REPO_ROOT}/mtls-certs/server.crt")" \
    --arg skey "$(cat "${REPO_ROOT}/mtls-certs/server.key")" \
    --arg ccrt "$(cat "${REPO_ROOT}/mtls-certs/client.crt")" \
    --arg ckey "$(cat "${REPO_ROOT}/mtls-certs/client.key")" \
    '{ca_crt:$ca, server_crt:$scrt, server_key:$skey, client_crt:$ccrt, client_key:$ckey}' > "$TMP_JSON"
else
  jq -n \
    --arg ca   "$(cat "${REPO_ROOT}/mtls-certs/ca.crt")" \
    --arg scrt "$(cat "${REPO_ROOT}/mtls-certs/upstream.crt")" \
    --arg skey "$(cat "${REPO_ROOT}/mtls-certs/upstream.key")" \
    '{ca_crt:$ca, server_crt:$scrt, server_key:$skey}' > "$TMP_JSON"
fi

aws secretsmanager put-secret-value \
  --region "$REGION" \
  --secret-id "$SECRET_NAME" \
  --secret-string "file://$TMP_JSON" >/dev/null

echo "OK: seeded $MODE certs to secret '$SECRET_NAME' in region $REGION"
