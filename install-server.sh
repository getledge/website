#!/bin/sh
# Ledge Single-Node Server Installer (Linux amd64 + systemd + Caddy Auto-HTTPS)
#
# Installs a verified prebuilt Ledge server binary (bundled SQLite 3.54.1 + FTS5),
# creates the nonprivileged `ledge` user and 0700 state/backup/config directories,
# configures hardened systemd units (`ledge.service` + hourly `ledge-backup.timer`),
# installs and configures Caddy with automatic HTTPS for either:
#   - a custom DNS domain (standard Let's Encrypt cert + WebAuthn passkey 2FA), or
#   - a public IP address (Let's Encrypt `shortlived` IP cert + TOTP authenticator 2FA),
# and prints the one-time owner setup link.
#
# Usage:
#   curl -fsSL https://getledge.dev/install-server.sh | sudo sh
#   curl -fsSL https://getledge.dev/install-server.sh | sudo sh -s -- --domain logs.example.com --username admin --yes
#   curl -fsSL https://getledge.dev/install-server.sh | sudo sh -s -- --ip 203.0.113.10 --username admin --yes
#   curl -fsSL https://getledge.dev/install-server.sh | sudo sh -s -- --ip auto --username admin --yes

set -eu

REPO_SLUG="${LEDGE_REPO_SLUG:-getledge/ledge}"
VERSION="${LEDGE_VERSION:-}"
DOMAIN="${LEDGE_DOMAIN:-}"
IP_ADDR="${LEDGE_IP:-}"
ACME_EMAIL="${LEDGE_ACME_EMAIL:-}"
USERNAME="${LEDGE_USERNAME:-admin}"
WORKSPACE="${LEDGE_WORKSPACE:-ws_prod}"
LISTEN_ADDR="${LEDGE_LISTEN:-127.0.0.1:8787}"
BINARY_PATH="${LEDGE_BINARY:-}"
DOWNLOAD_URL="${LEDGE_DOWNLOAD_URL:-}"
CHECKSUM="${LEDGE_CHECKSUM:-}"
NO_CADDY="${LEDGE_NO_CADDY:-0}"
NO_BACKUP_TIMER="${LEDGE_NO_BACKUP_TIMER:-0}"
CADDY_STAGING="${LEDGE_CADDY_STAGING:-0}"
RESET_2FA="${LEDGE_RESET_2FA:-0}"
NON_INTERACTIVE="${LEDGE_NON_INTERACTIVE:-0}"

SERVICE_USER="ledge"
INSTALL_BIN="/usr/local/bin/ledge"
STATE_DIR="/var/lib/ledge"
BACKUP_DIR="/var/backups/ledge"
CONFIG_DIR="/etc/ledge"
BACKUP_KEY_FILE="${CONFIG_DIR}/backup.key"
CADDYFILE="/etc/caddy/Caddyfile"

info() { printf '• %s\n' "$*"; }
ok()   { printf '✓ %s\n' "$*"; }
warn() { printf '! %s\n' "$*" >&2; }
err()  { printf '✗ %s\n' "$*" >&2; }
die()  { err "$*"; exit 1; }

print_usage() {
  cat <<'EOF'
Ledge Single-Node Server Installer (Linux amd64 + systemd + Caddy Auto-HTTPS)

USAGE
  install-server.sh [OPTIONS]

TARGET OPTIONS (choose one, or leave blank for interactive prompt)
  --domain <FQDN>         Custom DNS domain (Caddy auto-HTTPS + passkey 2FA)
                          [env: LEDGE_DOMAIN]
  --ip <PUBLIC_IP|auto>   Public IPv4/IPv6 address (or "auto" to detect) for
                          Caddy Let's Encrypt short-lived IP cert + TOTP 2FA
                          [env: LEDGE_IP]
  --email <EMAIL>         Optional ACME email for Let's Encrypt notifications
                          [env: LEDGE_ACME_EMAIL]

OWNER & SERVICE OPTIONS
  --username <NAME>       Owner account username (default: admin) [env: LEDGE_USERNAME]
  --workspace <ID>        Workspace ID (default: ws_prod) [env: LEDGE_WORKSPACE]
  --listen <ADDR>         Loopback listen address behind Caddy (default: 127.0.0.1:8787)
                          [env: LEDGE_LISTEN]
  --reset-2fa             Reset existing passkeys/TOTP and revoke owner sessions

RELEASE & BINARY OPTIONS
  --version <TAG>         Release tag to install (default: latest GitHub Release)
                          [env: LEDGE_VERSION]
  --binary <PATH>         Install from a local prebuilt ledge linux/amd64 binary
                          [env: LEDGE_BINARY]
  --download-url <URL>    Download prebuilt ledge linux/amd64 binary from HTTPS URL
                          [env: LEDGE_DOWNLOAD_URL]
  --checksum <SHA256>     Expected 64-hex SHA-256 digest for --binary/--download-url
                          [env: LEDGE_CHECKSUM]

COMPONENT OPTIONS
  --no-caddy              Skip installing/configuring Caddy (Ledge still runs with
                          -trust-tls-proxy on loopback for your own TLS proxy)
  --no-backup-timer       Skip installing hourly encrypted ledge-backup.timer
  --caddy-staging         Use Let's Encrypt staging ACME directory (for dry-run tests)
  -y, --yes, --non-interactive
                          Never prompt (auto-detects public IP if neither --domain
                          nor --ip is provided) [env: LEDGE_NON_INTERACTIVE=1]
  -h, --help              Show this help message
EOF
}

require_val() {
  [ "$2" -ge 2 ] || die "Missing value for $1"
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --domain) require_val "$1" "$#"; DOMAIN="$2"; IP_ADDR=""; shift 2 ;;
    --domain=*) DOMAIN="${1#*=}"; IP_ADDR=""; shift ;;
    --ip) require_val "$1" "$#"; IP_ADDR="$2"; DOMAIN=""; shift 2 ;;
    --ip=*) IP_ADDR="${1#*=}"; DOMAIN=""; shift ;;
    --email) require_val "$1" "$#"; ACME_EMAIL="$2"; shift 2 ;;
    --email=*) ACME_EMAIL="${1#*=}"; shift ;;
    --username) require_val "$1" "$#"; USERNAME="$2"; shift 2 ;;
    --username=*) USERNAME="${1#*=}"; shift ;;
    --workspace) require_val "$1" "$#"; WORKSPACE="$2"; shift 2 ;;
    --workspace=*) WORKSPACE="${1#*=}"; shift ;;
    --listen) require_val "$1" "$#"; LISTEN_ADDR="$2"; shift 2 ;;
    --listen=*) LISTEN_ADDR="${1#*=}"; shift ;;
    --version) require_val "$1" "$#"; VERSION="$2"; shift 2 ;;
    --version=*) VERSION="${1#*=}"; shift ;;
    --binary) require_val "$1" "$#"; BINARY_PATH="$2"; DOWNLOAD_URL=""; shift 2 ;;
    --binary=*) BINARY_PATH="${1#*=}"; DOWNLOAD_URL=""; shift ;;
    --download-url) require_val "$1" "$#"; DOWNLOAD_URL="$2"; BINARY_PATH=""; shift 2 ;;
    --download-url=*) DOWNLOAD_URL="${1#*=}"; BINARY_PATH=""; shift ;;
    --checksum) require_val "$1" "$#"; CHECKSUM="$2"; shift 2 ;;
    --checksum=*) CHECKSUM="${1#*=}"; shift ;;
    --no-caddy) NO_CADDY="1"; shift ;;
    --no-backup-timer) NO_BACKUP_TIMER="1"; shift ;;
    --caddy-staging) CADDY_STAGING="1"; shift ;;
    --reset-2fa) RESET_2FA="1"; shift ;;
    -y|--yes|--non-interactive) NON_INTERACTIVE="1"; shift ;;
    -h|--help) print_usage; exit 0 ;;
    *) die "Unknown option: $1 (run with --help for usage)" ;;
  esac
done

# ---------------------------------------------------------------------------
# Preflight checks
# ---------------------------------------------------------------------------

[ "$(id -u)" -eq 0 ] || die "This installer must be run as root (use sudo)"

OS_RAW="$(uname -s)"
ARCH_RAW="$(uname -m)"
[ "$OS_RAW" = "Linux" ] || die "Ledge server binary currently supports Linux linux/amd64 only (detected: $OS_RAW)"
case "$ARCH_RAW" in
  x86_64|amd64) ;;
  *) die "Ledge server binary currently supports linux/amd64 only (detected: $ARCH_RAW). For remote CLI on other platforms use https://getledge.dev/install.sh" ;;
esac

command -v curl >/dev/null 2>&1 || die "curl is required"
command -v sha256sum >/dev/null 2>&1 || die "sha256sum is required"
command -v systemctl >/dev/null 2>&1 || die "systemd (systemctl) is required for server installation"

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/ledge-server-install.XXXXXX")"
cleanup() { rm -rf "$TMP_DIR"; }
trap cleanup EXIT INT TERM

# ---------------------------------------------------------------------------
# Validation helpers
# ---------------------------------------------------------------------------

has_newline_or_cr() {
  case "$1" in
    *"
"*|*"$(printf '\r')"*) return 0 ;;
    *) return 1 ;;
  esac
}

is_ipv4() {
  has_newline_or_cr "$1" && return 1
  printf '%s' "$1" | grep -Eq '^([0-9]{1,3}\.){3}[0-9]{1,3}$' || return 1
  old_ifs="$IFS"
  IFS=.
  set -- $1
  IFS="$old_ifs"
  for octet in "$1" "$2" "$3" "$4"; do
    case "$octet" in
      ""|*[!0-9]*) return 1 ;;
    esac
    [ "$octet" -ge 0 ] && [ "$octet" -le 255 ] || return 1
  done
  return 0
}

is_private_or_reserved_ipv4() {
  case "$1" in
    0.*|10.*|127.*|169.254.*|192.168.*|100.64.*|100.65.*|100.66.*|100.67.*|100.68.*|100.69.*|100.7[0-9].*|100.8[0-9].*|100.9[0-9].*|100.1[0-1][0-9].*|100.12[0-7].*|172.1[6-9].*|172.2[0-9].*|172.3[0-1].*|224.*|240.*|255.*)
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

is_ipv6() {
  has_newline_or_cr "$1" && return 1
  # Basic IPv6 literal check (must contain at least two colons and only hex/colons)
  case "$1" in
    *:*:*)
      printf '%s' "$1" | grep -Eq '^[0-9A-Fa-f:]+$'
      return $?
      ;;
    *)
      return 1
      ;;
  esac
}

is_private_or_reserved_ipv6() {
  lower="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')"
  case "$lower" in
    ::|::1|fe80:*|fc*|fd*) return 0 ;;
    *) return 1 ;;
  esac
}

is_valid_domain() {
  d="$1"
  [ -n "$d" ] || return 1
  has_newline_or_cr "$d" && return 1
  case "$d" in
    */*|*" "*|*:*|*@*|.*|*.) return 1 ;;
  esac
  # Must contain at least one dot and only valid DNS label characters
  printf '%s' "$d" | grep -Eq '^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?)+$' || return 1
  ! is_ipv4 "$d"
}

validate_loopback_listen() {
  has_newline_or_cr "$1" && return 1
  case "$1" in
    127.0.0.1:*|\[::1\]:*)
      p="${1##*:}"
      printf '%s' "$p" | grep -Eq '^[1-9][0-9]{0,4}$' && [ "$p" -ge 1 ] && [ "$p" -le 65535 ]
      return $?
      ;;
    *)
      return 1
      ;;
  esac
}

detect_public_ip() {
  # 1. Check local non-private global IPv4 on host interfaces first
  if command -v ip >/dev/null 2>&1; then
    for cand in $(ip -4 -o addr show scope global 2>/dev/null | awk '{print $4}' | cut -d/ -f1); do
      if is_ipv4 "$cand" && ! is_private_or_reserved_ipv4 "$cand"; then
        printf '%s' "$cand"
        return 0
      fi
    done
  fi
  # 2. Fallback to public IP echo endpoints (for NAT'd cloud VMs)
  for ep in "https://api.ipify.org" "https://icanhazip.com" "https://ifconfig.me/ip"; do
    cand="$(curl -4 -fsSL --proto '=https' --tlsv1.2 --max-time 5 "$ep" 2>/dev/null | tr -d '[:space:]' || true)"
    if is_ipv4 "$cand" && ! is_private_or_reserved_ipv4 "$cand"; then
      printf '%s' "$cand"
      return 0
    fi
  done
  return 1
}

prompt_tty() {
  prompt_label="$1"
  prompt_default="$2"
  if [ -n "$prompt_default" ]; then
    printf '%s [%s]: ' "$prompt_label" "$prompt_default" >/dev/tty
  else
    printf '%s: ' "$prompt_label" >/dev/tty
  fi
  IFS= read -r reply </dev/tty || reply=""
  reply="$(printf '%s' "$reply" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
  if [ -z "$reply" ]; then
    printf '%s' "$prompt_default"
  else
    printf '%s' "$reply"
  fi
}

# ---------------------------------------------------------------------------
# Target & account configuration (interactive if TTY available and omitted)
# ---------------------------------------------------------------------------

CAN_PROMPT="0"
if [ "$NON_INTERACTIVE" != "1" ] && (: </dev/tty >/dev/tty) 2>/dev/null; then
  CAN_PROMPT="1"
fi

if [ -z "$DOMAIN" ] && [ -z "$IP_ADDR" ]; then
  if [ "$CAN_PROMPT" = "1" ]; then
    printf '\nLedge Server Setup (with Caddy Auto-HTTPS)\n' >/dev/tty
    printf 'Enter your DNS domain (e.g. logs.example.com), or press Enter to use\n' >/dev/tty
    printf 'a public Let'\''s Encrypt IP address certificate on this server'\''s IP.\n\n' >/dev/tty
    DOMAIN="$(prompt_tty "Domain name (leave blank for IP address cert)" "")"
    if [ -z "$DOMAIN" ]; then
      DETECTED_IP="$(detect_public_ip || true)"
      IP_ADDR="$(prompt_tty "Public IP address for HTTPS certificate" "$DETECTED_IP")"
    fi
    USERNAME="$(prompt_tty "Owner username" "$USERNAME")"
    if [ "$NO_CADDY" != "1" ]; then
      ACME_EMAIL="$(prompt_tty "ACME email for Let's Encrypt notices (optional)" "$ACME_EMAIL")"
    fi
  else
    IP_ADDR="auto"
  fi
fi

if [ "$IP_ADDR" = "auto" ]; then
  info "Detecting public IPv4 address..."
  IP_ADDR="$(detect_public_ip || true)"
  [ -n "$IP_ADDR" ] || die "Could not auto-detect a public IP address. Pass --domain <fqdn> or --ip <public-ip>."
  ok "Detected public IP: ${IP_ADDR}"
fi

if [ -n "$DOMAIN" ] && [ -n "$IP_ADDR" ]; then
  die "Specify either --domain or --ip, not both"
fi

# Strip accidental https:// prefix or trailing slash if user pasted a URL
if [ -n "$DOMAIN" ]; then
  has_newline_or_cr "$DOMAIN" && die "Invalid domain name"
  DOMAIN="$(printf '%s' "$DOMAIN" | sed 's#^https\?://##; s#/*$##' | tr '[:upper:]' '[:lower:]')"
  if is_ipv4 "$DOMAIN" || is_ipv6 "$DOMAIN"; then
    IP_ADDR="$DOMAIN"
    DOMAIN=""
  fi
fi
if [ -n "$IP_ADDR" ]; then
  has_newline_or_cr "$IP_ADDR" && die "Invalid IP address"
  IP_ADDR="$(printf '%s' "$IP_ADDR" | sed 's#^https\?://##; s#/*$##; s#^\[##; s#\]$##')"
fi

TLS_MODE=""
HOST_HEADER=""
ORIGIN=""
CADDY_SITE=""

if [ -n "$DOMAIN" ]; then
  is_valid_domain "$DOMAIN" || die "Invalid domain name: $DOMAIN"
  TLS_MODE="domain"
  HOST_HEADER="$DOMAIN"
  ORIGIN="https://${DOMAIN}"
  CADDY_SITE="$DOMAIN"
elif [ -n "$IP_ADDR" ]; then
  if is_ipv4 "$IP_ADDR"; then
    if [ "$NO_CADDY" != "1" ] && is_private_or_reserved_ipv4 "$IP_ADDR"; then
      die "IP address ${IP_ADDR} is private/reserved; Let's Encrypt IP certificates require a publicly routable IPv4/IPv6 address."
    fi
    TLS_MODE="ip"
    HOST_HEADER="$IP_ADDR"
    ORIGIN="https://${IP_ADDR}"
    CADDY_SITE="https://${IP_ADDR}"
  elif is_ipv6 "$IP_ADDR"; then
    if [ "$NO_CADDY" != "1" ] && is_private_or_reserved_ipv6 "$IP_ADDR"; then
      die "IPv6 address ${IP_ADDR} is private/reserved; Let's Encrypt IP certificates require a publicly routable IPv6 address."
    fi
    TLS_MODE="ip"
    HOST_HEADER="[${IP_ADDR}]"
    ORIGIN="https://[${IP_ADDR}]"
    CADDY_SITE="https://[${IP_ADDR}]"
  else
    die "Invalid IP address: $IP_ADDR"
  fi
else
  die "Either --domain <fqdn> or --ip <public-ip|auto> is required"
fi

! has_newline_or_cr "$USERNAME" && printf '%s' "$USERNAME" | grep -Eq '^[A-Za-z0-9][A-Za-z0-9._@-]{0,63}$' || die "Invalid --username: $USERNAME"
! has_newline_or_cr "$WORKSPACE" && printf '%s' "$WORKSPACE" | grep -Eq '^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$' || die "Invalid --workspace: $WORKSPACE"
validate_loopback_listen "$LISTEN_ADDR" || die "--listen must be a loopback address with port (e.g. 127.0.0.1:8787)"
if [ -n "$ACME_EMAIL" ]; then
  ! has_newline_or_cr "$ACME_EMAIL" && printf '%s' "$ACME_EMAIL" | grep -Eq '^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$' || die "Invalid --email: $ACME_EMAIL"
fi

# ---------------------------------------------------------------------------
# Step 1: Download & verify Ledge server binary (linux/amd64)
# ---------------------------------------------------------------------------

resolve_latest_version() {
  effective_url="$(curl -fsSL --proto '=https' --tlsv1.2 -o /dev/null -w '%{url_effective}' "https://github.com/${REPO_SLUG}/releases/latest")" || \
    die "Failed to query latest release from https://github.com/${REPO_SLUG}/releases/latest"
  case "$effective_url" in
    */releases/tag/*) printf '%s' "${effective_url##*/releases/tag/}" ;;
    *) die "No published Ledge GitHub Release found yet. Build with scripts/build-release.sh or pass --binary / --download-url." ;;
  esac
}

STAGED_BIN="$TMP_DIR/ledge"

if [ -n "$BINARY_PATH" ]; then
  [ -f "$BINARY_PATH" ] || die "Binary not found: $BINARY_PATH"
  info "Staging local Ledge binary from ${BINARY_PATH}..."
  cp "$BINARY_PATH" "$STAGED_BIN"
  if [ -n "$CHECKSUM" ]; then
    ACTUAL="$(sha256sum "$STAGED_BIN" | awk '{print $1}')"
    [ "$ACTUAL" = "$CHECKSUM" ] || die "SHA-256 mismatch: expected ${CHECKSUM}, got ${ACTUAL}"
    ok "Verified SHA-256 checksum"
  fi
elif [ -n "$DOWNLOAD_URL" ]; then
  case "$DOWNLOAD_URL" in
    https://*) ;;
    *) die "--download-url must use https://" ;;
  esac
  info "Downloading Ledge server binary from ${DOWNLOAD_URL}..."
  curl -fsSL --proto '=https' --tlsv1.2 -o "$STAGED_BIN" "$DOWNLOAD_URL"
  if [ -n "$CHECKSUM" ]; then
    ACTUAL="$(sha256sum "$STAGED_BIN" | awk '{print $1}')"
    [ "$ACTUAL" = "$CHECKSUM" ] || die "SHA-256 mismatch: expected ${CHECKSUM}, got ${ACTUAL}"
    ok "Verified SHA-256 checksum"
  fi
else
  if [ -z "$VERSION" ]; then
    info "Resolving latest Ledge release from github.com/${REPO_SLUG}..."
    VERSION="$(resolve_latest_version)"
  fi
  case "$VERSION" in
    *[!A-Za-z0-9._+-]*|"") die "Invalid --version: $VERSION" ;;
  esac

  ASSET="ledge-${VERSION}-linux-amd64"
  BASE_URL="https://github.com/${REPO_SLUG}/releases/download/${VERSION}"
  SUMS_FILE="$TMP_DIR/SHA256SUMS"

  info "Downloading ${ASSET} and SHA256SUMS (${VERSION})..."
  curl -fsSL --proto '=https' --tlsv1.2 -o "$SUMS_FILE" "${BASE_URL}/SHA256SUMS" || \
    die "Failed to download ${BASE_URL}/SHA256SUMS"
  curl -fsSL --proto '=https' --tlsv1.2 -o "$STAGED_BIN" "${BASE_URL}/${ASSET}" || \
    die "Failed to download ${BASE_URL}/${ASSET}"

  EXPECTED="$(awk -v name="$ASSET" '$2 == name || $2 == "*" name { print $1; exit }' "$SUMS_FILE")"
  [ -n "$EXPECTED" ] || die "SHA256SUMS does not contain an entry for ${ASSET}"
  ACTUAL="$(sha256sum "$STAGED_BIN" | awk '{print $1}')"
  [ "$ACTUAL" = "$EXPECTED" ] || die "SHA-256 mismatch for ${ASSET}: expected ${EXPECTED}, got ${ACTUAL}"
  ok "Verified SHA-256 checksum for ${ASSET}"
fi

chmod 0755 "$STAGED_BIN"

if command -v ldd >/dev/null 2>&1; then
  LDD_OUT="$(ldd "$STAGED_BIN" 2>&1 || true)"
  if printf '%s' "$LDD_OUT" | grep -q 'not found'; then
    err "Shared library check failed for Ledge server binary:"
    printf '%s\n' "$LDD_OUT" >&2
    die "This host's glibc/runtime does not satisfy the Ledge binary's dynamic libraries"
  fi
fi

VER_JSON="$("$STAGED_BIN" version 2>&1)" || die "Ledge binary failed 'ledge version' probe: ${VER_JSON}"
printf '%s' "$VER_JSON" | grep -q '"cgo_enabled": true' || die "Binary is not the full CGO server build (did you pass ledge-cli instead of ledge?)"
printf '%s' "$VER_JSON" | grep -q '"fts5_enabled": true' || die "Binary failed SQLite FTS5 probe"
printf '%s' "$VER_JSON" | grep -q '"json_enabled": true' || die "Binary failed SQLite JSON probe"
ok "Verified Ledge server binary (bundled SQLite + FTS5 + JSON)"

# ---------------------------------------------------------------------------
# Step 2: Provision service user, 0700 directories, and binary
# ---------------------------------------------------------------------------

if systemctl is-active --quiet ledge.service 2>/dev/null; then
  info "Stopping existing ledge.service for safe update..."
  systemctl stop ledge.service
fi

install -m 0755 "$STAGED_BIN" "$INSTALL_BIN"
ok "Installed ${INSTALL_BIN}"

if ! id -u "$SERVICE_USER" >/dev/null 2>&1; then
  info "Creating system user '${SERVICE_USER}'..."
  useradd --system --home-dir /nonexistent --shell /usr/sbin/nologin "$SERVICE_USER"
fi

install -d -m 0700 -o "$SERVICE_USER" -g "$SERVICE_USER" "$STATE_DIR" "$BACKUP_DIR" "$CONFIG_DIR"

if [ ! -f "$BACKUP_KEY_FILE" ]; then
  info "Generating 256-bit backup encryption key (${BACKUP_KEY_FILE})..."
  if command -v openssl >/dev/null 2>&1; then
    (umask 0077; openssl rand -hex 32 > "$BACKUP_KEY_FILE")
  elif command -v od >/dev/null 2>&1; then
    (umask 0077; od -An -tx1 -N32 /dev/urandom | tr -d ' \n' > "$BACKUP_KEY_FILE"; printf '\n' >> "$BACKUP_KEY_FILE")
  else
    die "Neither openssl nor od is available to generate ${BACKUP_KEY_FILE}"
  fi
  chown "${SERVICE_USER}:${SERVICE_USER}" "$BACKUP_KEY_FILE"
  chmod 0600 "$BACKUP_KEY_FILE"
  ok "Created private backup key at ${BACKUP_KEY_FILE} (0600)"
fi

# ---------------------------------------------------------------------------
# Step 3: Bootstrap owner account (while ledge.service is stopped so flock is free)
# ---------------------------------------------------------------------------

info "Bootstrapping owner account '${USERNAME}' (workspace '${WORKSPACE}')..."
if command -v runuser >/dev/null 2>&1; then
  if [ "$RESET_2FA" = "1" ]; then
    SETUP_JSON="$(runuser -u "$SERVICE_USER" -- "$INSTALL_BIN" setup-owner -state "$STATE_DIR" -username "$USERNAME" -workspace "$WORKSPACE" -origin "$ORIGIN" -reset-passkeys)" || \
      die "ledge setup-owner failed"
  else
    SETUP_JSON="$(runuser -u "$SERVICE_USER" -- "$INSTALL_BIN" setup-owner -state "$STATE_DIR" -username "$USERNAME" -workspace "$WORKSPACE" -origin "$ORIGIN")" || \
      die "ledge setup-owner failed"
  fi
else
  if [ "$RESET_2FA" = "1" ]; then
    SETUP_JSON="$(su -s /bin/sh "$SERVICE_USER" -c 'exec "$0" setup-owner -state "$1" -username "$2" -workspace "$3" -origin "$4" -reset-passkeys' "$INSTALL_BIN" "$STATE_DIR" "$USERNAME" "$WORKSPACE" "$ORIGIN")" || \
      die "ledge setup-owner failed"
  else
    SETUP_JSON="$(su -s /bin/sh "$SERVICE_USER" -c 'exec "$0" setup-owner -state "$1" -username "$2" -workspace "$3" -origin "$4"' "$INSTALL_BIN" "$STATE_DIR" "$USERNAME" "$WORKSPACE" "$ORIGIN")" || \
      die "ledge setup-owner failed"
  fi
fi

SETUP_URL="$(printf '%s\n' "$SETUP_JSON" | sed -n 's/^[[:space:]]*"setup_url"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)"
[ -n "$SETUP_URL" ] || die "Failed to parse setup_url from ledge setup-owner output"
ok "Generated one-time 15-minute owner setup link"

# ---------------------------------------------------------------------------
# Step 4: Install systemd units and start ledge.service
# ---------------------------------------------------------------------------

info "Writing /etc/systemd/system/ledge.service..."
cat > /etc/systemd/system/ledge.service <<EOF
[Unit]
Description=Ledge Structured Log Investigation Service
After=network-online.target local-fs.target
Wants=network-online.target

[Service]
Type=simple
User=${SERVICE_USER}
Group=${SERVICE_USER}
ExecStart=${INSTALL_BIN} serve \\
  -state ${STATE_DIR} \\
  -listen ${LISTEN_ADDR} \\
  -origin ${ORIGIN} \\
  -trust-tls-proxy \\
  -owner-auth \\
  -disk-reserve-bytes 104857600 \\
  -disk-reserve-percent 20
Restart=on-failure
RestartSec=5s
TimeoutStopSec=15s
UMask=0077
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ReadWritePaths=${STATE_DIR}

[Install]
WantedBy=multi-user.target
EOF

if [ "$NO_BACKUP_TIMER" != "1" ]; then
  info "Writing hourly encrypted backup systemd unit and timer..."
  cat > /etc/systemd/system/ledge-backup.service <<EOF
[Unit]
Description=Ledge Encrypted Online Backup
After=ledge.service

[Service]
Type=oneshot
User=${SERVICE_USER}
Group=${SERVICE_USER}
ExecStart=${INSTALL_BIN} backup \\
  -state ${STATE_DIR} \\
  -dest ${BACKUP_DIR} \\
  -key-file ${BACKUP_KEY_FILE} \\
  -timeout 5m
UMask=0077
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ReadWritePaths=${STATE_DIR} ${BACKUP_DIR}
EOF

  cat > /etc/systemd/system/ledge-backup.timer <<'EOF'
[Unit]
Description=Hourly Ledge Encrypted Online Backup

[Timer]
OnCalendar=hourly
RandomizedDelaySec=120
Persistent=true

[Install]
WantedBy=timers.target
EOF
fi

systemctl daemon-reload
systemctl enable --now ledge.service
if [ "$NO_BACKUP_TIMER" != "1" ]; then
  systemctl enable --now ledge-backup.timer
fi

info "Waiting for Ledge loopback readiness (${LISTEN_ADDR}/health)..."
READY="0"
i=0
while [ "$i" -lt 20 ]; do
  if curl -fsS --max-time 2 -H "Host: ${HOST_HEADER}" "http://${LISTEN_ADDR}/health" 2>/dev/null | grep -qx 'ok'; then
    READY="1"
    break
  fi
  i=$((i + 1))
  sleep 0.5
done
[ "$READY" = "1" ] || die "ledge.service did not become ready on http://${LISTEN_ADDR}/health (check: journalctl -u ledge.service -n 50)"
ok "ledge.service is active and healthy on ${LISTEN_ADDR}"

# ---------------------------------------------------------------------------
# Step 5: Install & configure Caddy Auto-HTTPS (domain or Let's Encrypt IP cert)
# ---------------------------------------------------------------------------

caddy_version_ge_2_10() {
  ver="$(caddy version 2>/dev/null | awk '{print $1}' | sed 's/^v//')"
  maj="$(printf '%s' "$ver" | cut -d. -f1)"
  min="$(printf '%s' "$ver" | cut -d. -f2)"
  case "$maj" in ""|*[!0-9]*) return 1 ;; esac
  case "$min" in ""|*[!0-9]*) return 1 ;; esac
  if [ "$maj" -gt 2 ]; then return 0; fi
  if [ "$maj" -eq 2 ] && [ "$min" -ge 10 ]; then return 0; fi
  return 1
}

install_caddy() {
  if command -v apt-get >/dev/null 2>&1; then
    info "Installing official Caddy package via apt..."
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -qq
    apt-get install -y -qq debian-keyring debian-archive-keyring apt-transport-https curl gnupg >/dev/null
    curl -fsSL --proto '=https' --tlsv1.2 'https://dl.cloudsmith.io/public/caddy/stable/gpg.key' | gpg --dearmor --yes -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
    curl -fsSL --proto '=https' --tlsv1.2 'https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt' > /etc/apt/sources.list.d/caddy-stable.list
    chmod 0644 /usr/share/keyrings/caddy-stable-archive-keyring.gpg /etc/apt/sources.list.d/caddy-stable.list
    apt-get update -qq
    apt-get install -y -qq caddy >/dev/null
  elif command -v dnf >/dev/null 2>&1; then
    info "Installing official Caddy package via dnf Copr..."
    dnf install -y -q 'dnf-command(copr)' >/dev/null
    dnf copr enable -y @caddy/caddy >/dev/null
    dnf install -y -q caddy >/dev/null
  else
    die "Automatic Caddy installation supports Debian/Ubuntu (apt) and Fedora/RHEL/Rocky/Alma (dnf). Install Caddy >= 2.10 manually and re-run with --no-caddy."
  fi
}

if [ "$NO_CADDY" != "1" ]; then
  NEED_CADDY_INSTALL="0"
  if ! command -v caddy >/dev/null 2>&1; then
    NEED_CADDY_INSTALL="1"
  elif [ "$TLS_MODE" = "ip" ] && ! caddy_version_ge_2_10; then
    warn "Installed Caddy ($(caddy version 2>/dev/null || echo unknown)) is older than 2.10; upgrading for Let's Encrypt shortlived IP certificate support..."
    NEED_CADDY_INSTALL="1"
  fi

  if [ "$NEED_CADDY_INSTALL" = "1" ]; then
    install_caddy
  fi

  if [ "$TLS_MODE" = "ip" ] && ! caddy_version_ge_2_10; then
    die "Caddy >= 2.10 is required for Let's Encrypt IP address certificates (found: $(caddy version 2>/dev/null || echo unknown))."
  fi
  ok "Caddy ready ($(caddy version 2>/dev/null | awk '{print $1}'))"

  ACME_DIR="https://acme-v02.api.letsencrypt.org/directory"
  if [ "$CADDY_STAGING" = "1" ]; then
    ACME_DIR="https://acme-staging-v02.api.letsencrypt.org/directory"
  fi

  TMP_CADDY="${TMP_DIR}/Caddyfile"
  info "Generating and validating Caddyfile (${TLS_MODE} mode: ${CADDY_SITE})..."
  {
    printf '# Managed by Ledge install-server.sh\n'
    if [ -n "$ACME_EMAIL" ] || [ "$CADDY_STAGING" = "1" ]; then
      printf '{\n'
      if [ -n "$ACME_EMAIL" ]; then
        printf '    email %s\n' "$ACME_EMAIL"
      fi
      if [ "$CADDY_STAGING" = "1" ] && [ "$TLS_MODE" = "domain" ]; then
        printf '    acme_ca %s\n' "$ACME_DIR"
      fi
      printf '}\n\n'
    fi

    if [ "$TLS_MODE" = "ip" ]; then
      printf '%s {\n' "$CADDY_SITE"
      printf '    tls {\n'
      printf '        issuer acme {\n'
      printf '            dir %s\n' "$ACME_DIR"
      printf '            profile shortlived\n'
      if [ -n "$ACME_EMAIL" ]; then
        printf '            email %s\n' "$ACME_EMAIL"
      fi
      printf '        }\n'
      printf '    }\n'
      printf '    reverse_proxy %s {\n' "$LISTEN_ADDR"
      printf '        header_up X-Real-IP {remote_host}\n'
      printf '    }\n'
      printf '}\n'
    else
      cat <<EOF
${CADDY_SITE} {
    reverse_proxy ${LISTEN_ADDR} {
        header_up X-Real-IP {remote_host}
    }
}
EOF
    fi
  } > "$TMP_CADDY"

  caddy validate --config "$TMP_CADDY" --adapter caddyfile >/dev/null || \
    die "Generated Caddyfile failed validation (existing ${CADDYFILE} untouched)"

  mkdir -p /etc/caddy
  if [ -f "$CADDYFILE" ]; then
    BACKUP_CADDY="${CADDYFILE}.bak.$(date -u +%Y%m%dT%H%M%SZ)"
    cp "$CADDYFILE" "$BACKUP_CADDY"
    info "Backed up existing ${CADDYFILE} to ${BACKUP_CADDY}"
  fi
  install -m 0644 "$TMP_CADDY" "$CADDYFILE"

  systemctl enable --now caddy.service
  systemctl restart caddy.service
  ok "Caddy is running and managing automatic HTTPS for ${ORIGIN}"
fi

# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------

printf '\n'
ok "Ledge server installation complete!"
printf '\n'
printf '  URL:            %s\n' "$ORIGIN"
printf '  Owner user:     %s (workspace: %s)\n' "$USERNAME" "$WORKSPACE"
if [ "$TLS_MODE" = "ip" ]; then
  printf '  HTTPS cert:     Let'\''s Encrypt short-lived IP certificate (via Caddy)\n'
  printf '  Owner 2FA:      Password + Authenticator App (TOTP)\n'
else
  printf '  HTTPS cert:     Let'\''s Encrypt domain certificate (via Caddy)\n'
  printf '  Owner 2FA:      Password + WebAuthn Passkey\n'
fi
printf '  State dir:      %s (0700)\n' "$STATE_DIR"
printf '  Backup key:     %s (0600 — back up this key off-host!)\n' "$BACKUP_KEY_FILE"
printf '\n'
printf '  One-time setup link (valid for 15 minutes):\n'
printf '    %s\n' "$SETUP_URL"
printf '\n'
if [ "$NO_CADDY" != "1" ]; then
  printf '  Important: ensure TCP ports 80 and 443 are open in your firewall / cloud security group\n'
  printf '  so Caddy can complete Let'\''s Encrypt ACME validation and serve HTTPS.\n'
  printf '\n'
fi
printf '  If the setup link expires before you use it, mint a new one with:\n'
printf '    sudo systemctl stop ledge.service\n'
printf '    sudo -u %s %s setup-owner -state %s -username %s -workspace %s -origin %s\n' \
  "$SERVICE_USER" "$INSTALL_BIN" "$STATE_DIR" "$USERNAME" "$WORKSPACE" "$ORIGIN"
printf '    sudo systemctl start ledge.service\n'
