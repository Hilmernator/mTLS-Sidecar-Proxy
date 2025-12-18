# Minimal mTLS Sidecar Proxy (Rust)

> A zero‑trust, high‑performance sidecar proxy that terminates **mutual TLS (mTLS)** from external clients and re‑establishes (m)TLS to an upstream service. Written in **Rust** with `tokio`, `hyper`, and `rustls`, and delivered as Infrastructure‑as‑Code via **Terraform** on AWS.

![build](https://img.shields.io/badge/build-passing-brightgreen) ![license](https://img.shields.io/badge/license-MIT-blue)

---

## ✨ Features

* **mTLS on both sides** – full client & server certificate validation
* **HTTP/2 via ALPN** – modern transport with multiplexing
* **Asynchronous Rust** – built on `tokio`, scales with cores
* **YAML configuration** – single declarative file for runtime settings
* **Zero‑trust networking** – designed for private + public subnet topology
* **Production‑ready AWS deployment** – Full Terraform infrastructure with security hardening
* **RAM-only certificates** – Certs stored in tmpfs, never written to disk
* **Automated deployment** – One-command deploy and destroy scripts

---

## 🏗️ Architecture

### High-Level Overview

```
Internet
   │
   ├─> [Public Subnet] ─────────────────────────┐
   │      │                                      │
   │      └─> Proxy EC2 (0.0.0.0:443)           │
   │           • Terminates client mTLS         │
   │           • Runs as mtls-proxy user        │  VPC (10.0.0.0/16)
   │           • Certificates in tmpfs          │
   │           • Security: NoNewPrivileges      │
   │                │                            │
   │                └──> NAT Gateway            │
   │                          │                  │
   └────────────────────────┼──────────────────┘
                            │
   ┌────────────────────────┼──────────────────┐
   │                        │                   │
   │    [Private Subnet]    │                   │
   │           │            │                   │
   │           └─> Upstream EC2 (10.0.2.x:8443) │
   │                • Validates client mTLS     │
   │                • Runs as mtls-upstream     │
   │                • Publishes IP to SSM       │
   │                • Certificates in tmpfs     │
   └───────────────────────────────────────────┘
```

### Component Details

#### **1. Proxy Server (Public Subnet)**
- **Purpose**: Edge proxy that accepts external mTLS connections and forwards to upstream
- **Listen**: `0.0.0.0:443` (public internet)
- **Upstream**: Dynamic discovery via SSM Parameter Store (`/mtls/upstream/ip`)
- **Certificates**:
  - Server cert (for client validation)
  - Client cert (for upstream authentication)
  - CA cert (for upstream verification)
- **Security**:
  - Runs as unprivileged user (`mtls-proxy:mtls-proxy`)
  - Systemd hardening (NoNewPrivileges, PrivateTmp, ProtectSystem=strict)
  - Certificates in tmpfs (RAM-only, mode 0750)
  - CAP_NET_BIND_SERVICE for port 443

#### **2. Upstream Server (Private Subnet)**
- **Purpose**: Backend service that requires mTLS authentication
- **Listen**: `0.0.0.0:8443` (private subnet only)
- **Service Discovery**: Publishes private IP to SSM Parameter Store on boot
- **Certificates**:
  - Server cert (for proxy authentication)
  - CA cert (for client verification)
- **Security**:
  - Runs as unprivileged user (`mtls-upstream:mtls-upstream`)
  - Systemd hardening (same as proxy)
  - No internet access (private subnet with VPC endpoints)

#### **3. Infrastructure Components**

**Networking:**
- VPC: `10.0.0.0/16`
- Public Subnet: `10.0.1.0/24` (proxy)
- Private Subnet: `10.0.2.0/24` (upstream)
- Internet Gateway (IGW) for public subnet
- NAT Gateway for private subnet outbound (package updates)

**Security Groups:**
- Proxy SG:
  - Ingress: 443 from your IP only
  - Egress: 8443 to upstream SG, 443 to VPC endpoints
- Upstream SG:
  - Ingress: 8443 from proxy SG only
  - Egress: 443 to VPC endpoints (Secrets Manager, SSM)

**VPC Endpoints (Interface):**
- `secretsmanager` – Certificate distribution
- `ssm` – Service discovery and parameter storage
- `ec2messages`, `ssmmessages` – Session Manager access

**Secrets Management:**
- AWS Secrets Manager stores all certificates
- KMS encryption at rest
- IAM roles with least-privilege access
- Secrets fetched on boot and stored in tmpfs

**Service Discovery:**
- Upstream publishes private IP to SSM Parameter Store on boot
- Proxy reads IP from SSM and generates `proxy.yaml` dynamically
- Timer refreshes IP every 1 minute (handles upstream replacement)

---

## 🗂️ Project Layout

```
.
├── mtls-proxy/              # Main proxy crate
│   ├── Cargo.toml
│   ├── examples/
│   │   └── proxy.yaml       # Example YAML config
│   └── src/
│       ├── main.rs          # Entry point
│       ├── config.rs        # Clap + Serde YAML config loader
│       ├── proxy.rs         # Accept loop, TLS handling, piping
│       └── tls.rs           # Certificate loading and config
├── upstream-server/         # Minimal upstream server (also Rust)
│   ├── Cargo.toml
│   └── src/main.rs          # Handles incoming mTLS requests
├── mtls-certs/              # Local dev certificates (gitignored)
│   ├── ca.crt, server.crt, client.crt, etc.
├── infra/                   # Terraform Infrastructure-as-Code
│   ├── main.tf              # VPC, subnets, routing
│   ├── ec2.tf               # EC2 instances
│   ├── security.tf          # Security groups and rules
│   ├── iam.tf               # IAM roles and policies
│   ├── secrets.tf           # Secrets Manager resources
│   ├── vpc_endpoints.tf     # VPC endpoints for AWS services
│   ├── s3.tf                # S3 bucket for binaries
│   ├── kms.tf               # KMS key for encryption
│   ├── user_data/
│   │   ├── proxy.sh         # EC2 user data for proxy
│   │   └── upstream.sh      # EC2 user data for upstream
│   ├── seed/
│   │   ├── seed_binaries.sh # Upload Rust binaries to S3
│   │   └── seed_secrets.sh  # Upload certificates to Secrets Manager
│   ├── deploy.sh            # One-command deployment
│   └── destroy.sh           # One-command teardown
└── README.md
```

---

## 🚀 Quick‑start (Local Development)

### 1. Clone & Build

```bash
git clone https://github.com/YourUsername/mpc-mtls.git
cd mpc-mtls
cargo build --release --manifest-path mtls-proxy/Cargo.toml
cargo build --release --manifest-path upstream-server/Cargo.toml
```

### 2. Generate Dev Certificates

Use `mkcert` or OpenSSL to generate a CA and certificates:

```bash
# Install mkcert (macOS)
brew install mkcert
mkcert -install

# Generate certificates
mkdir -p mtls-certs
cd mtls-certs

# CA
mkcert -cert-file ca.crt -key-file ca.key localhost 127.0.0.1

# Server cert (for proxy)
mkcert -cert-file server.crt -key-file server.key localhost 127.0.0.1

# Client cert (for testing)
mkcert -cert-file client.crt -key-file client.key localhost 127.0.0.1

# Upstream cert
mkcert -cert-file upstream.crt -key-file upstream.key localhost 127.0.0.1
```

### 3. Configure

Edit `mtls-proxy/examples/proxy.yaml`:

```yaml
listen: "127.0.0.1:8443"
upstream: "127.0.0.1:9443"

tls:
  ca_file: "mtls-certs/ca.crt"
  server_cert: "mtls-certs/server.crt"
  server_key: "mtls-certs/server.key"
  client_cert: "mtls-certs/client.crt"
  client_key: "mtls-certs/client.key"
```

### 4. Start the Upstream Server

```bash
cargo run --release --manifest-path upstream-server/Cargo.toml
```

### 5. Start the Proxy

```bash
cargo run --release --manifest-path mtls-proxy/Cargo.toml -- \
  --config mtls-proxy/examples/proxy.yaml
```

### 6. Test with cURL

```bash
curl --http2 -v \
  --cert mtls-certs/client.crt \
  --key  mtls-certs/client.key \
  --cacert mtls-certs/ca.crt \
  https://127.0.0.1:8443
```

Expected output:
```
Hello from upstream
```

---

## ☁️ AWS Deployment

### Prerequisites

1. **AWS CLI configured** with credentials
2. **Terraform installed** (v1.0+)
3. **Rust toolchain** with cross-compilation support
4. **Generated certificates** (see local dev section)

### Prepare Binaries for AWS

```bash
# Install cross-compilation target for Linux x86_64
rustup target add x86_64-unknown-linux-musl

# Install musl cross-compiler (macOS)
brew install filosottile/musl-cross/musl-cross

# Build for Linux x86_64
export CC_x86_64_unknown_linux_musl=x86_64-linux-musl-gcc
export CARGO_TARGET_X86_64_UNKNOWN_LINUX_MUSL_LINKER=x86_64-linux-musl-gcc

cargo build --release --target x86_64-unknown-linux-musl --manifest-path mtls-proxy/Cargo.toml
cargo build --release --target x86_64-unknown-linux-musl --manifest-path upstream-server/Cargo.toml

# Copy binaries to infra directory
cp mtls-proxy/target/x86_64-unknown-linux-musl/release/mtls-proxy ./mtls-proxy-binary
cp upstream-server/target/x86_64-unknown-linux-musl/release/upstream-server ./mtls-upstream-binary
```

### Deploy to AWS

```bash
cd infra

# Deploy everything
./deploy.sh
```

This will:
1. Check prerequisites (Terraform, AWS CLI, binaries, certificates)
2. Upload binaries to S3
3. Upload certificates to Secrets Manager
4. Deploy VPC, subnets, EC2 instances, and all infrastructure
5. Output the proxy public IP

### Test AWS Deployment

```bash
# Get proxy IP from Terraform output
PROXY_IP=$(terraform output -raw proxy_public_ip)

# Test the proxy
curl --http2 -v -k \
  --cert ../mtls-certs/client.crt \
  --key  ../mtls-certs/client.key \
  --cacert ../mtls-certs/ca.crt \
  https://$PROXY_IP
```

### Destroy Infrastructure

```bash
cd infra
./destroy.sh
```

This will:
1. Delete the SSM parameter
2. Destroy all Terraform resources
3. Schedule KMS key for deletion

---

## ⚙️ Configuration

### Proxy Configuration (`proxy.yaml`)

```yaml
listen: "0.0.0.0:443"                      # Listen address
upstream: "https://10.0.2.32:8443"         # Upstream URL (supports https:// prefix)

tls:
  ca_file: "/etc/mtls-certs/ca.crt"              # CA for verification
  server_cert: "/etc/mtls-certs/server.crt"     # Server cert (client-facing)
  server_key: "/etc/mtls-certs/server.key"      # Server key
  client_cert: "/etc/mtls-certs/client.crt"     # Client cert (upstream-facing)
  client_key: "/etc/mtls-certs/client.key"      # Client key
```

### Environment Variables

- `RUST_LOG=info` – Set log level (debug, info, warn, error)

---

## 🔒 Security Features

### Certificate Management
- **RAM-only storage**: Certificates stored in tmpfs, never written to disk
- **Encrypted at rest**: Secrets Manager with KMS encryption
- **Least-privilege IAM**: Role-based access with minimal permissions
- **Automatic rotation**: Systemd timers refresh certificates every 6 hours

### Network Security
- **Private subnet isolation**: Upstream has no internet access
- **Security group rules**: Minimal ingress/egress, source SG references
- **VPC endpoints**: AWS API access without internet gateway
- **No SSH keys**: Session Manager for instance access

### Application Security
- **Unprivileged users**: Services run as non-root with dedicated users
- **Systemd hardening**: NoNewPrivileges, PrivateTmp, ProtectSystem, etc.
- **Capability dropping**: Only CAP_NET_BIND_SERVICE retained for proxy
- **Memory protection**: MemoryDenyWriteExecute prevents code injection

---

## 🛣️ Roadmap

* [x] End‑to‑end local mTLS (proxy ↔ upstream)
* [x] Terraform infrastructure automation
* [x] Secrets Manager integration
* [x] Service discovery via SSM Parameter Store
* [x] Systemd hardening and security
* [x] Cross-compilation for AWS deployment
* [ ] Certificate rotation without restart
* [ ] Health checks and monitoring (CloudWatch)
* [ ] Auto-scaling groups
* [ ] GitHub Actions: build, CodeQL, release binaries
* [ ] Terraform modules for reusability

---

## 🤝 Contributing

PRs are welcome! Please open an issue first to discuss substantial changes.

### Development Scripts

```bash
cargo fmt          # Format code
cargo clippy       # Run lints
cargo test         # Run tests (coming soon)
cargo build        # Build for local development
```

---

## 📜 License

Licensed under the **MIT License** – see [`LICENSE`](LICENSE) for details.

---

## 🙏 Acknowledgements

* [rustls](https://github.com/rustls/rustls) – Modern TLS for Rust
* [tokio](https://github.com/tokio-rs/tokio) – Async runtime
* [hyper](https://github.com/hyperium/hyper) – HTTP/2 server/client
* [terraform](https://www.terraform.io/) – Infrastructure as Code
* [AWS](https://aws.amazon.com/) – Cloud infrastructure

---

## 🐛 Known Issues

* Certificate hostname verification requires SANs matching EC2 private IPs (workaround: use internal DNS or disable verification for testing)

---

## 📚 Additional Resources

* [Rust mTLS Guide](https://docs.rs/rustls/latest/rustls/)
* [AWS VPC Best Practices](https://docs.aws.amazon.com/vpc/latest/userguide/vpc-security-best-practices.html)
* [Systemd Security Hardening](https://www.freedesktop.org/software/systemd/man/systemd.exec.html)
