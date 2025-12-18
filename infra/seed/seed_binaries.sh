#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"

usage() {
  echo "Usage: $0 <region> <bucket> [proxy-path] [proxy-key] [upstream-path] [upstream-key]"
  echo "Defaults: proxy-path=${REPO_ROOT}/mtls-proxy-binary upstream-path=${REPO_ROOT}/mtls-upstream-binary"
}

REGION="${1:-}"; BUCKET="${2:-}"
PROXY_PATH="${3:-${REPO_ROOT}/mtls-proxy-binary}"
PROXY_KEY="${4:-mtls-proxy-binary}"
UPSTREAM_PATH="${5:-${REPO_ROOT}/mtls-upstream-binary}"
UPSTREAM_KEY="${6:-mtls-upstream-binary}"

[[ -z "$REGION" || -z "$BUCKET" ]] && { usage; exit 2; }

command -v aws >/dev/null || { echo "aws CLI not found"; exit 1; }

for f in "$PROXY_PATH" "$UPSTREAM_PATH"; do
  [[ -f "$f" ]] || { echo "File not found: $f"; exit 1; }
done

echo "Uploading binaries to s3://${BUCKET} (region ${REGION}) ..."
aws s3 cp "$PROXY_PATH"   "s3://${BUCKET}/${PROXY_KEY}"   --region "$REGION"
aws s3 cp "$UPSTREAM_PATH" "s3://${BUCKET}/${UPSTREAM_KEY}" --region "$REGION"

echo "Done."
