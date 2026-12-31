#!/bin/sh
# Ledge portable CLI bootstrap installer (Linux & macOS)
#
# Usage:
#   curl -fsSL https://getledge.dev/install.sh | sh
#
# Environment overrides:
#   LEDGE_INSTALL_DIR   Install directory (default: ~/.local/bin)
#   LEDGE_BIN_NAME      Installed binary name (default: ledge)
#   LEDGE_REF           Git ref/tag/branch to build from (default: main)
#   LEDGE_DOWNLOAD_URL  Optional HTTPS URL to a prebuilt binary
#   LEDGE_CHECKSUM      Optional 64-hex SHA-256 digest for LEDGE_DOWNLOAD_URL

set -eu

REPO_URL="${LEDGE_REPO_URL:-https://github.com/getledge/ledge.git}"
REF="${LEDGE_REF:-main}"
BIN_DIR="${LEDGE_INSTALL_DIR:-$HOME/.local/bin}"
BIN_NAME="${LEDGE_BIN_NAME:-ledge}"
DOWNLOAD_URL="${LEDGE_DOWNLOAD_URL:-}"
CHECKSUM="${LEDGE_CHECKSUM:-}"

info() { printf '• %s\n' "$*"; }
ok()   { printf '✓ %s\n' "$*"; }
err()  { printf '✗ %s\n' "$*" >&2; }
die()  { err "$*"; exit 1; }

OS_RAW="$(uname -s)"
ARCH_RAW="$(uname -m)"

case "$OS_RAW" in
  Linux)  OS="linux" ;;
  Darwin) OS="darwin" ;;
  *) die "Unsupported OS: $OS_RAW (supported: Linux, macOS)" ;;
esac

case "$ARCH_RAW" in
  x86_64|amd64)  ARCH="amd64" ;;
  arm64|aarch64) ARCH="arm64" ;;
  *) die "Unsupported architecture: $ARCH_RAW (supported: amd64, arm64)" ;;
esac

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/ledge-install.XXXXXX")"
cleanup() { rm -rf "$TMP_DIR"; }
trap cleanup EXIT INT TERM

mkdir -p "$BIN_DIR"
DEST="$BIN_DIR/$BIN_NAME"

sha256_file() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | awk '{print $1}'
  else
    die "Neither sha256sum nor shasum is installed; cannot verify checksum"
  fi
}

if [ -n "$DOWNLOAD_URL" ]; then
  case "$DOWNLOAD_URL" in
    https://*) ;;
    *) die "LEDGE_DOWNLOAD_URL must use https://" ;;
  esac
  command -v curl >/dev/null 2>&1 || die "curl is required to download prebuilt binaries"
  info "Downloading Ledge binary from $DOWNLOAD_URL..."
  STAGED="$TMP_DIR/$BIN_NAME"
  curl -fsSL --proto '=https' --tlsv1.2 -o "$STAGED" "$DOWNLOAD_URL"
  if [ -n "$CHECKSUM" ]; then
    ACTUAL="$(sha256_file "$STAGED")"
    [ "$ACTUAL" = "$CHECKSUM" ] || die "SHA-256 mismatch: expected $CHECKSUM, got $ACTUAL"
    ok "Verified SHA-256 checksum"
  fi
  chmod 0755 "$STAGED"
  mv "$STAGED" "$DEST"
else
  command -v git >/dev/null 2>&1 || die "git is required to build from source (or set LEDGE_DOWNLOAD_URL)"
  command -v go >/dev/null 2>&1 || die "Go toolchain is required to build the portable CLI (https://go.dev/dl/)"

  info "Cloning github.com/getledge/ledge ($REF)..."
  git clone --depth 1 --branch "$REF" "$REPO_URL" "$TMP_DIR/src" >/dev/null 2>&1 || \
    git clone --depth 1 "$REPO_URL" "$TMP_DIR/src" >/dev/null 2>&1

  info "Building portable pure-Go CLI for ${OS}/${ARCH} (CGO_ENABLED=0)..."
  STAGED="$TMP_DIR/$BIN_NAME"
  (
    cd "$TMP_DIR/src"
    CGO_ENABLED=0 GOOS="$OS" GOARCH="$ARCH" go build -trimpath -o "$STAGED" ./cmd/ledge-cli
  )
  chmod 0755 "$STAGED"
  mv "$STAGED" "$DEST"
fi

ok "Installed $DEST"

case ":$PATH:" in
  *":$BIN_DIR:"*) ;;
  *)
    printf '\nAdd %s to your PATH:\n' "$BIN_DIR"
    printf '  export PATH="%s:$PATH"\n' "$BIN_DIR"
    ;;
esac

printf '\nNext steps:\n'
printf '  1. Create a read-only API token in Ledge (/admin/sources)\n'
printf '  2. Save it with 0600 permissions (e.g. ~/.config/ledge/read.token)\n'
printf '  3. Query logs or start MCP:\n'
printf '       %s query --url https://<PUBLIC_HOST> --token-file ~/.config/ledge/read.token --since 1h\n' "$BIN_NAME"
printf '       %s mcp   --url https://<PUBLIC_HOST> --token-file ~/.config/ledge/read.token\n' "$BIN_NAME"
printf '\nDocs: https://getledge.dev/docs\n'
