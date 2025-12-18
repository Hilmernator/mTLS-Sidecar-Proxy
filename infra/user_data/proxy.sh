#!/bin/bash
set -euo pipefail

# ========= CONFIG =========
REGION="auto"
SECRET_ID="mtls/proxy/materials"      # JSON: {ca_crt, server_crt, server_key, client_crt, client_key}
UPSTREAM_PARAM="/mtls/upstream/ip"    # SSM-parameter som upstream skriver
APP_USER="mtls-proxy"
APP_GROUP="$APP_USER"
CERT_DIR="/etc/mtls-certs"            
CONF_DIR="/etc/mtls-proxy"
CONFIG_PATH="${CONF_DIR}/proxy.yaml"
BIN_PATH="/usr/local/bin/mtls-proxy"
BIN_URL="s3://demo-mtls-proxy-s3/mtls-proxy-binary"                            

# ========= DEPS =========
dnf -y upgrade --security
dnf -y install jq awscli coreutils
# Note: curl-minimal is pre-installed on Amazon Linux 2023, no need to install curl

# ========= RESOLVE REGION  IMDSv2  =========
TOKEN="$(curl -sX PUT -H "X-aws-ec2-metadata-token-ttl-seconds:21600" http://169.254.169.254/latest/api/token || true)"
if [ "${REGION}" = "auto" ]; then
  if [ -n "$TOKEN" ]; then
    AZ="$(curl -s -H "X-aws-ec2-metadata-token:${TOKEN}" http://169.254.169.254/latest/meta-data/placement/availability-zone || true)"
  else
    AZ="$(curl -s http://169.254.169.254/latest/meta-data/placement/availability-zone || true)"
  fi
  if [ -n "${AZ}" ]; then
    REGION="${AZ::-1}"
  else
    echo "WARN: kunde inte läsa region via IMDS, fallback eu-north-1"
    REGION="eu-north-1"
  fi
fi

# ========= USER/GROUP =========
getent group "$APP_GROUP" >/dev/null 2>&1 || groupadd --system "$APP_GROUP"
id -u "$APP_USER" >/dev/null 2>&1 || useradd --system --no-create-home --shell /usr/sbin/nologin -g "$APP_GROUP" "$APP_USER"

# ========= CERTS ON TMPFS (RAM) =========
mkdir -p "$CERT_DIR"
chown root:"$APP_GROUP" "$CERT_DIR"
chmod 750 "$CERT_DIR"
GID="$(getent group "$APP_GROUP" | cut -d: -f3)"
if ! grep -qE "^tmpfs\\s+$CERT_DIR\\s+tmpfs" /etc/fstab; then
  echo "tmpfs  $CERT_DIR  tmpfs  defaults,size=8M,mode=0750,uid=0,gid=${GID}  0 0" >> /etc/fstab
fi
mount "$CERT_DIR" || mount -a

# ========= CONFIG DIR =========
mkdir -p "$CONF_DIR"
chown root:"$APP_GROUP" "$CONF_DIR"
chmod 750 "$CONF_DIR"

# ========= SCRIPT: REFRESH SECRETS =========
cat >/usr/local/bin/refresh-proxy-secrets.sh <<EOF
#!/bin/bash
set -euo pipefail
REGION="${REGION}"
SECRET_ID="${SECRET_ID}"
CERT_DIR="${CERT_DIR}"
APP_GROUP="${APP_GROUP}"

# retry fetch (hanterar tidig boot/IAM/route)
for i in {1..10}; do
  if JSON=\$(aws secretsmanager get-secret-value --region "\$REGION" --secret-id "\$SECRET_ID" --query SecretString --output text 2>/dev/null); then
    break
  fi
  sleep \$((i*2))
done
[ -n "\${JSON:-}" ] || { echo "ERROR: failed to fetch \$SECRET_ID"; exit 1; }

echo "\$JSON" | jq -r '.ca_crt'      > "\$CERT_DIR/ca.crt"
echo "\$JSON" | jq -r '.server_crt'  > "\$CERT_DIR/server.crt"
echo "\$JSON" | jq -r '.server_key'  > "\$CERT_DIR/server.key"
echo "\$JSON" | jq -r '.client_crt'  > "\$CERT_DIR/client.crt"
echo "\$JSON" | jq -r '.client_key'  > "\$CERT_DIR/client.key"

chown root:\${APP_GROUP} "\$CERT_DIR"/*
chmod 640 "\$CERT_DIR/ca.crt" "\$CERT_DIR/server.crt" "\$CERT_DIR/client.crt" "\$CERT_DIR/server.key" "\$CERT_DIR/client.key"
EOF
chmod 0755 /usr/local/bin/refresh-proxy-secrets.sh

# ========= SCRIPT: REFRESH UPSTREAM IP + (RE)WRITE proxy.yaml =========
cat >/usr/local/bin/refresh-upstream-ip.sh <<EOF
#!/bin/bash
set -euo pipefail
REGION="${REGION}"
UPSTREAM_PARAM="${UPSTREAM_PARAM}"
CERT_DIR="${CERT_DIR}"
CONFIG_PATH="${CONFIG_PATH}"
APP_GROUP="${APP_GROUP}"

# hämta IP m. retry
for i in {1..10}; do
  if UP_IP=\$(aws ssm get-parameter --region "\$REGION" --name "\$UPSTREAM_PARAM" --query "Parameter.Value" --output text 2>/dev/null); then
    if [ -n "\$UP_IP" ] && [ "\$UP_IP" != "None" ]; then break; fi
  fi
  sleep \$((i*2))
done
[ -n "\${UP_IP:-}" ] || UP_IP="upstream.local"

TMP="\$(mktemp)"
cat >"\$TMP" <<YAML
listen: "0.0.0.0:443"
upstream: "https://\${UP_IP}:8443"

tls:
  ca_file: "\${CERT_DIR}/ca.crt"
  server_cert: "\${CERT_DIR}/server.crt"
  server_key: "\${CERT_DIR}/server.key"
  client_cert: "\${CERT_DIR}/client.crt"
  client_key: "\${CERT_DIR}/client.key"
YAML

# skriv endast om ändrat
if [ ! -f "\$CONFIG_PATH" ] || ! cmp -s "\$TMP" "\$CONFIG_PATH"; then
  mv "\$TMP" "\$CONFIG_PATH"
  chown root:"\${APP_GROUP}" "\$CONFIG_PATH"
  chmod 640 "\$CONFIG_PATH"
  # restart proxy om den redan kör
  systemctl try-restart mtls-proxy || true
else
  rm -f "\$TMP"
fi
EOF
chmod 0755 /usr/local/bin/refresh-upstream-ip.sh

# ========= DOWNLOAD BINARY FROM S3 =========
if [ -n "$BIN_URL" ]; then
  # Retry logic for S3 download (handles early boot timing)
  for i in {1..10}; do
    if aws s3 cp "$BIN_URL" "$BIN_PATH" --region "$REGION" 2>/dev/null; then
      break
    fi
    sleep $((i*2))
  done

  if [ -f "$BIN_PATH" ]; then
    if [ -n "${BIN_SHA256:-}" ]; then
      echo "${BIN_SHA256}  ${BIN_PATH}" | sha256sum -c -
    fi
    chown root:"$APP_GROUP" "$BIN_PATH"
    chmod 0755 "$BIN_PATH"
  else
    echo "ERROR: Failed to download binary from $BIN_URL"
  fi
fi

# ========= SYSTEMD UNIT (PROXY) =========
cat >/etc/systemd/system/mtls-proxy.service <<'UNIT'
[Unit]
Description=mTLS Sidecar Proxy (public subnet, RAM-only certs)
After=network-online.target
Wants=network-online.target
RequiresMountsFor=/etc/mtls-certs

[Service]
Type=simple
User=mtls-proxy
Group=mtls-proxy
UMask=027
Environment=RUST_LOG=info

# Hämta hemligheter och upstream-IP inför start (kör som root för att kunna skriva certs)
ExecStartPre=+/usr/local/bin/refresh-proxy-secrets.sh
ExecStartPre=+/usr/local/bin/refresh-upstream-ip.sh

# Kör binären med explicit config
ExecStart=/usr/local/bin/mtls-proxy --config /etc/mtls-proxy/proxy.yaml --log-level info
Restart=on-failure
RestartSec=2s
LimitNOFILE=8192

# Behöver binda port 443
CapabilityBoundingSet=CAP_NET_BIND_SERVICE
AmbientCapabilities=CAP_NET_BIND_SERVICE

# Hardening
NoNewPrivileges=yes
PrivateTmp=yes
PrivateDevices=yes
ProtectHome=yes
ProtectSystem=strict
ReadWritePaths=/etc/mtls-certs /etc/mtls-proxy
RestrictAddressFamilies=AF_INET AF_INET6
RestrictSUIDSGID=yes
LockPersonality=yes
MemoryDenyWriteExecute=yes
SystemCallArchitectures=native
ProtectKernelTunables=yes
ProtectKernelModules=yes
ProtectClock=yes
ProtectControlGroups=yes
ProtectHostname=yes
ProcSubset=pid
ProtectProc=invisible

[Install]
WantedBy=multi-user.target
UNIT

# ========= SYSTEMD: SECRET ROTATION  =========
cat >/etc/systemd/system/mtls-proxy-refresh.service <<'UNIT'
[Unit]
Description=Refresh mTLS secrets for mtls-proxy

[Service]
Type=oneshot
ExecStart=/usr/local/bin/refresh-proxy-secrets.sh
ExecStartPost=/bin/systemctl try-restart mtls-proxy
UNIT

cat >/etc/systemd/system/mtls-proxy-refresh.timer <<'UNIT'
[Unit]
Description=Rotate/refresh mTLS secrets every 6h

[Timer]
OnBootSec=5m
OnUnitActiveSec=6h
Persistent=true

[Install]
WantedBy=timers.target
UNIT

# ========= SYSTEMD: UPSTREAM IP SYNC =========
cat >/etc/systemd/system/mtls-proxy-upstream-sync.service <<'UNIT'
[Unit]
Description=Sync upstream IP from SSM and update proxy.yaml if changed

[Service]
Type=oneshot
ExecStart=/usr/local/bin/refresh-upstream-ip.sh
UNIT

cat >/etc/systemd/system/mtls-proxy-upstream-sync.timer <<'UNIT'
[Unit]
Description=Periodically sync upstream IP

[Timer]
OnBootSec=1m
OnUnitActiveSec=1m
Persistent=true

[Install]
WantedBy=timers.target
UNIT

# ========= ENABLE & START =========
systemctl daemon-reload
systemctl enable mtls-proxy mtls-proxy-refresh.timer mtls-proxy-upstream-sync.timer
# start timers now
systemctl start mtls-proxy-refresh.timer mtls-proxy-upstream-sync.timer

if [ -x "$BIN_PATH" ]; then
  systemctl start mtls-proxy
fi


