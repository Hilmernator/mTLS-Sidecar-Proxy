#!/bin/bash
set -euo pipefail

# ========= CONFIG =========
REGION="eu-north-1"                        
SECRET_NAME="mtls/upstream/materials" # JSON: {ca_crt, server_crt, server_key}
PARAM_NAME="/mtls/upstream/ip"
APP_USER="mtls-upstream"
APP_GROUP="$APP_USER"
CERT_DIR="/etc/mtls-certs"           
BIN_URL="s3://demo-mtls-proxy-s3/mtls-upstream-binary"
BIN_PATH="/usr/local/bin/mtls-upstream"

# ========= DEPS =========
dnf -y upgrade --security
dnf -y install jq awscli coreutils
# Note: curl-minimal is pre-installed on Amazon Linux 2023, no need to install curl



# ========= USER/GROUP =========
getent group "$APP_GROUP" >/dev/null 2>&1 || groupadd --system "$APP_GROUP"
id -u "$APP_USER" >/dev/null 2>&1 || useradd --system --no-create-home --shell /usr/sbin/nologin -g "$APP_GROUP" "$APP_USER"

# ========= CERTS ON TMPFS (RAM) =========
mkdir -p "$CERT_DIR"
chown root:"$APP_GROUP" "$CERT_DIR"
chmod 750 "$CERT_DIR"

GID="$(getent group "$APP_GROUP" | cut -d: -f3)"
if ! grep -qE "^tmpfs\\s+$CERT_DIR\\s+tmpfs" /etc/fstab; then
  echo "tmpfs  $CERT_DIR  tmpfs  defaults,size=4M,mode=0750,uid=0,gid=${GID}  0 0" >> /etc/fstab
fi
mount "$CERT_DIR" || mount -a

# ========= SCRIPT: REFRESH SECRETS =========
cat >/usr/local/bin/refresh-mtls-secrets.sh <<EOF
#!/bin/bash
set -euo pipefail
REGION="${REGION}"
SECRET_NAME="${SECRET_NAME}"
CERT_DIR="${CERT_DIR}"
APP_GROUP="${APP_GROUP}"

for i in {1..10}; do
  if JSON=\$(aws secretsmanager get-secret-value --region "\$REGION" --secret-id "\$SECRET_NAME" --query SecretString --output text 2>/dev/null); then
    break
  fi
  sleep \$((i*2))
done
[ -n "\${JSON:-}" ] || { echo "ERROR: failed to fetch \$SECRET_NAME"; exit 1; }

echo "\$JSON" | jq -r '.ca_crt'     > "\$CERT_DIR/ca.crt"
echo "\$JSON" | jq -r '.server_crt' > "\$CERT_DIR/upstream.crt"
echo "\$JSON" | jq -r '.server_key' > "\$CERT_DIR/upstream.key"

chown root:\$APP_GROUP "\$CERT_DIR"/*
chmod 640 "\$CERT_DIR/ca.crt" "\$CERT_DIR/upstream.crt" "\$CERT_DIR/upstream.key"
EOF
chmod 0755 /usr/local/bin/refresh-mtls-secrets.sh

# ========= SCRIPT: PUBLISH IP TO SSM =========
cat >/usr/local/bin/publish-upstream-ip.sh <<EOF
#!/bin/bash
set -euo pipefail
REGION="${REGION}"
PARAM_NAME="${PARAM_NAME}"

TOKEN=\$(curl -sX PUT -H "X-aws-ec2-metadata-token-ttl-seconds:21600" http://169.254.169.254/latest/api/token || true)
if [ -n "\$TOKEN" ]; then
  LOCAL_IP=\$(curl -s -H "X-aws-ec2-metadata-token: \${TOKEN}" http://169.254.169.254/latest/meta-data/local-ipv4 || true)
else
  LOCAL_IP=\$(curl -s http://169.254.169.254/latest/meta-data/local-ipv4 || true)
fi
[ -n "\$LOCAL_IP" ] || { echo "ERROR: could not read local-ipv4"; exit 1; }

aws ssm put-parameter --region "\$REGION" --name "\$PARAM_NAME" --type String --overwrite --value "\$LOCAL_IP"
EOF
chmod 0755 /usr/local/bin/publish-upstream-ip.sh

# ========= SCRIPT: DEREGISTER ON STOP (best effort) =========
cat >/usr/local/bin/ssm-deregister.sh <<EOF
#!/bin/bash
set -euo pipefail
REGION="${REGION}"
PARAM_NAME="${PARAM_NAME}"
aws ssm delete-parameter --region "\$REGION" --name "\$PARAM_NAME" || true
EOF
chmod 0755 /usr/local/bin/ssm-deregister.sh

# ========= Get binary from  S3 =========
for i in {1..10}; do
  if aws s3 cp "$BIN_URL" "$BIN_PATH" --region "$REGION" 2>/dev/null; then
    break
  fi
  sleep $((i*2))
done

if [ -f "$BIN_PATH" ]; then
  chown root:"$APP_GROUP" "$BIN_PATH"
  chmod 0755 "$BIN_PATH"
else
  echo "WARN: kunde inte hämta $BIN_URL – mtls-upstream startas inte ännu."
fi

# ========= SYSTEMD UNIT =========
cat >/etc/systemd/system/mtls-upstream.service <<'UNIT'
[Unit]
Description=mTLS Upstream (private, RAM-only certs)
After=network-online.target
Wants=network-online.target
RequiresMountsFor=/etc/mtls-certs

[Service]
Type=simple
User=mtls-upstream
Group=mtls-upstream
UMask=027
Environment=RUST_LOG=info
# Hämta cert vid varje start (tmpfs töms vid reboot) - kör som root för att kunna skriva certs
ExecStartPre=+/usr/local/bin/refresh-mtls-secrets.sh
# Publicera IP före/vid start (också körd via timer separat) - kör som root för AWS API-anrop
ExecStartPre=+/usr/local/bin/publish-upstream-ip.sh
# Kör din binär (läggs dit efter boot)
ExecStart=/usr/local/bin/mtls-upstream
Restart=on-failure
RestartSec=2s
LimitNOFILE=8192

# Hardening
NoNewPrivileges=yes
PrivateTmp=yes
PrivateDevices=yes
ProtectHome=yes
ProtectSystem=strict
ReadWritePaths=/etc/mtls-certs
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

# Best-effort städning av /mtls/upstream/ip
ExecStopPost=/usr/local/bin/ssm-deregister.sh

[Install]
WantedBy=multi-user.target
UNIT

# ========= SECRET ROTATION  =========
cat >/etc/systemd/system/mtls-upstream-refresh.service <<'UNIT'
[Unit]
Description=Refresh upstream mTLS secrets

[Service]
Type=oneshot
ExecStart=/usr/local/bin/refresh-mtls-secrets.sh
ExecStartPost=/bin/systemctl try-restart mtls-upstream
UNIT

cat >/etc/systemd/system/mtls-upstream-refresh.timer <<'UNIT'
[Unit]
Description=Rotate upstream secrets every 6h

[Timer]
OnBootSec=5m
OnUnitActiveSec=6h
Persistent=true

[Install]
WantedBy=timers.target
UNIT

# ========= SSM IP REPUBLISH TIMER  =========
cat >/etc/systemd/system/mtls-upstream-publish-ip.service <<'UNIT'
[Unit]
Description=Publish upstream private IP to SSM

[Service]
Type=oneshot
ExecStart=/usr/local/bin/publish-upstream-ip.sh
UNIT

cat >/etc/systemd/system/mtls-upstream-publish-ip.timer <<'UNIT'
[Unit]
Description=Republish upstream IP to SSM every 10m

[Timer]
OnBootSec=1m
OnUnitActiveSec=10m
Persistent=true

[Install]
WantedBy=timers.target
UNIT

# ========= ENABLE & START =========
systemctl daemon-reload
systemctl enable mtls-upstream mtls-upstream-refresh.timer mtls-upstream-publish-ip.timer
# start timers
systemctl start mtls-upstream-refresh.timer mtls-upstream-publish-ip.timer

# Start the upstream service if binary exists
if [ -f "$BIN_PATH" ]; then
  systemctl start mtls-upstream
fi






