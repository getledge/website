#!/bin/sh
# Ledge portable CLI bootstrap installer (Linux & macOS)
#
# Downloads and SHA-256 verifies a prebuilt pure-Go Ledge CLI binary from
# GitHub Releases by default (no Go toolchain or git required on the target).
#
# Usage:
#   curl -fsSL https://getledge.dev/install.sh | sh
#
# To install a full Ledge server (systemd + Caddy auto-HTTPS) on Linux amd64:
#   curl -fsSL https://getledge.dev/install-server.sh | sudo sh
#
# Environment overrides:
#   LEDGE_VERSION       Release tag to install (default: latest GitHub Release)
#   LEDGE_INSTALL_DIR   Install directory (default: ~/.local/bin)
#   LEDGE_BIN_NAME      Installed binary name (default: ledge)
#   LEDGE_REPO_SLUG     GitHub owner/repo (default: getledge/ledge)
#   LEDGE_DOWNLOAD_URL  Optional HTTPS URL to a prebuilt binary
#   LEDGE_CHECKSUM      Optional 64-hex SHA-256 digest for LEDGE_DOWNLOAD_URL
#   LEDGE_FROM_SOURCE   Set to 1 to build ./cmd/ledge-cli from source (needs git & go)
#   LEDGE_REF           Git ref/tag/branch when LEDGE_FROM_SOURCE=1 (default: main)

set -eu

REPO_SLUG="${LEDGE_REPO_SLUG:-getledge/ledge}"
REPO_URL="${LEDGE_REPO_URL:-https://github.com/${REPO_SLUG}.git}"
VERSION="${LEDGE_VERSION:-}"
REF="${LEDGE_REF:-main}"
BIN_DIR="${LEDGE_INSTALL_DIR:-$HOME/.local/bin}"
BIN_NAME="${LEDGE_BIN_NAME:-ledge}"
DOWNLOAD_URL="${LEDGE_DOWNLOAD_URL:-}"
CHECKSUM="${LEDGE_CHECKSUM:-}"
FROM_SOURCE="${LEDGE_FROM_SOURCE:-0}"

info() { printf '• %s\n' "$*"; }
ok()   { printf '✓ %s\n' "$*"; }
err()  { printf '✗ %s\n' "$*" >&2; }
die()  { err "$*"; exit 1; }

case "$BIN_NAME" in
  ""|*/*|*" "*) die "Invalid LEDGE_BIN_NAME: $BIN_NAME" ;;
esac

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
DEST_TMP=""
cleanup() {
  rm -rf "$TMP_DIR"
  if [ -n "$DEST_TMP" ] && [ -e "$DEST_TMP" ]; then
    rm -f "$DEST_TMP"
  fi
}
trap cleanup EXIT INT TERM

mkdir -p "$BIN_DIR"
DEST="$BIN_DIR/$BIN_NAME"
STAGED="$TMP_DIR/$BIN_NAME"

atomic_install_dest() {
  DEST_TMP="${BIN_DIR}/.${BIN_NAME}.tmp.$$"
  cp "$1" "$DEST_TMP"
  chmod 0755 "$DEST_TMP"
  mv -f "$DEST_TMP" "$DEST"
  DEST_TMP=""
}

sha256_file() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | awk '{print $1}'
  else
    die "Neither sha256sum nor shasum is installed; cannot verify checksum"
  fi
}

resolve_latest_version() {
  effective_url="$(curl -fsSL --proto '=https' --tlsv1.2 -o /dev/null -w '%{url_effective}' "https://github.com/${REPO_SLUG}/releases/latest")" || \
    die "Failed to query latest release from https://github.com/${REPO_SLUG}/releases/latest"
  case "$effective_url" in
    */releases/tag/*)
      printf '%s' "${effective_url##*/releases/tag/}"
      ;;
    *)
      die "No published Ledge GitHub Release found yet. Set LEDGE_DOWNLOAD_URL=<https-url> or LEDGE_FROM_SOURCE=1 (requires git and Go)."
      ;;
  esac
}

if [ -n "$DOWNLOAD_URL" ]; then
  case "$DOWNLOAD_URL" in
    https://*) ;;
    *) die "LEDGE_DOWNLOAD_URL must use https://" ;;
  esac
  command -v curl >/dev/null 2>&1 || die "curl is required to download prebuilt binaries"
  info "Downloading Ledge binary from $DOWNLOAD_URL..."
  curl -fsSL --proto '=https' --tlsv1.2 -o "$STAGED" "$DOWNLOAD_URL"
  if [ -n "$CHECKSUM" ]; then
    ACTUAL="$(sha256_file "$STAGED")"
    [ "$ACTUAL" = "$CHECKSUM" ] || die "SHA-256 mismatch: expected $CHECKSUM, got $ACTUAL"
    ok "Verified SHA-256 checksum"
  fi
  chmod 0755 "$STAGED"
  atomic_install_dest "$STAGED"
elif [ "$FROM_SOURCE" = "1" ]; then
  command -v git >/dev/null 2>&1 || die "git is required when LEDGE_FROM_SOURCE=1"
  command -v go >/dev/null 2>&1 || die "Go toolchain is required when LEDGE_FROM_SOURCE=1 (https://go.dev/dl/)"

  info "Cloning ${REPO_URL} ($REF)..."
  git clone --depth 1 --branch "$REF" "$REPO_URL" "$TMP_DIR/src" >/dev/null 2>&1 || \
    git clone --depth 1 "$REPO_URL" "$TMP_DIR/src" >/dev/null 2>&1

  info "Building portable pure-Go CLI for ${OS}/${ARCH} (CGO_ENABLED=0)..."
  (
    cd "$TMP_DIR/src"
    CGO_ENABLED=0 GOOS="$OS" GOARCH="$ARCH" go build -trimpath -o "$STAGED" ./cmd/ledge-cli
  )
  chmod 0755 "$STAGED"
  atomic_install_dest "$STAGED"
else
  command -v curl >/dev/null 2>&1 || die "curl is required to download prebuilt binaries"

  if [ -z "$VERSION" ]; then
    info "Resolving latest Ledge release from github.com/${REPO_SLUG}..."
    VERSION="$(resolve_latest_version)"
  fi

  case "$VERSION" in
    *[!A-Za-z0-9._+-]*|"") die "Invalid LEDGE_VERSION: $VERSION" ;;
  esac

  ASSET="ledge-cli-${VERSION}-${OS}-${ARCH}"
  BASE_URL="https://github.com/${REPO_SLUG}/releases/download/${VERSION}"
  SUMS_FILE="$TMP_DIR/SHA256SUMS"

  info "Downloading ${ASSET} (${VERSION})..."
  curl -fsSL --proto '=https' --tlsv1.2 -o "$SUMS_FILE" "${BASE_URL}/SHA256SUMS" || \
    die "Failed to download ${BASE_URL}/SHA256SUMS"
  curl -fsSL --proto '=https' --tlsv1.2 -o "$STAGED" "${BASE_URL}/${ASSET}" || \
    die "Failed to download ${BASE_URL}/${ASSET}"

  EXPECTED="$(awk -v name="$ASSET" '$2 == name || $2 == "*" name { print $1; exit }' "$SUMS_FILE")"
  [ -n "$EXPECTED" ] || die "SHA256SUMS does not contain an entry for ${ASSET}"

  ACTUAL="$(sha256_file "$STAGED")"
  [ "$ACTUAL" = "$EXPECTED" ] || die "SHA-256 mismatch for ${ASSET}: expected ${EXPECTED}, got ${ACTUAL}"
  ok "Verified SHA-256 checksum (${VERSION})"

  chmod 0755 "$STAGED"
  "$STAGED" version >/dev/null 2>&1 || die "Downloaded binary failed version self-check"
  atomic_install_dest "$STAGED"
fi

ok "Installed portable Ledge CLI to $DEST"

case ":$PATH:" in
  *":$BIN_DIR:"*) ;;
  *)
    printf '\nAdd %s to your PATH:\n' "$BIN_DIR"
    printf '  export PATH="%s:$PATH"\n' "$BIN_DIR"
    ;;
esac

printf '\nNext steps:\n'
printf '  1. Create a read-only API token in Ledge (/admin/tokens)\n'
printf '  2. Save it with 0600 permissions (e.g. ~/.config/ledge/read.token)\n'
printf '  3. Query logs or start MCP:\n'
printf '       %s query --url https://<PUBLIC_HOST> --token-file ~/.config/ledge/read.token --since 1h\n' "$BIN_NAME"
printf '       %s mcp   --url https://<PUBLIC_HOST> --token-file ~/.config/ledge/read.token\n' "$BIN_NAME"
printf '\nSetting up a new Ledge server on a Linux VPS?\n'
printf '  curl -fsSL https://getledge.dev/install-server.sh | sudo sh\n'
printf '\nDocs: https://getledge.dev/docs\n'
