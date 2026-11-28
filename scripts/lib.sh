#!/usr/bin/env bash
# Shared helpers for the build scripts.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export ROOT_DIR

# Load defaults without overriding values already exported by the workflow.
load_env() {
  local k v
  while IFS='=' read -r k v; do
    case "$k" in ''|'#'*) continue ;; esac
    if [ -z "${!k:-}" ]; then export "$k=$v"; fi
  done < "${ROOT_DIR}/config/build.env"
}

log()  { printf '\033[1;34m[+]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[!]\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31m[x]\033[0m %s\n' "$*" >&2; exit 1; }

mirror_base() {
  echo "https://${OWRT_MIRROR}/${OPENWRT_VERSION}/targets/${OWRT_TARGET}/${OWRT_SUBTARGET}"
}
packages_base() {
  echo "https://${OWRT_MIRROR}/${OPENWRT_VERSION}/packages/${OWRT_ARCH}"
}

# Native dashboard overlay files (kept in files/, moved aside when upstream wins)
NATIVE_DASH_FILES=(
  "files/usr/share/luci/menu.d/luci-app-hosam-dashboard.json"
  "files/www/luci-static/resources/view/dashboard/index.js"
)
disable_native_dashboard() {
  local f
  mkdir -p "${ROOT_DIR}/.native-dashboard"
  for f in "${NATIVE_DASH_FILES[@]}"; do
    [ -f "${ROOT_DIR}/${f}" ] && mv "${ROOT_DIR}/${f}" "${ROOT_DIR}/.native-dashboard/$(basename "$f")"
  done
  return 0
}
enable_native_dashboard() {
  local f b
  for f in "${NATIVE_DASH_FILES[@]}"; do
    b="${ROOT_DIR}/.native-dashboard/$(basename "$f")"
    if [ -f "$b" ]; then mkdir -p "$(dirname "${ROOT_DIR}/${f}")"; mv "$b" "${ROOT_DIR}/${f}"; fi
  done
  return 0
}
