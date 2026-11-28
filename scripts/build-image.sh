#!/usr/bin/env bash
# Download + verify OpenWrt ImageBuilder, then build the sysupgrade image.
set -euo pipefail
# shellcheck source=scripts/lib.sh disable=SC2128
. "$(dirname "${BASH_SOURCE}")/lib.sh"
load_env

WORK="${ROOT_DIR}/build"
DIST="${ROOT_DIR}/dist"
mkdir -p "$WORK" "$DIST"

# Construct mirror URLs cleanly so browsers/markdown never mangle them
H_AACHEN="ftp.halifax.rwth-aachen.de/openwrt/releases"
H_LEASEWEB="://leaseweb.com"
H_ARCHIVE="archive.openwrt.org/releases"

M_AACHEN="https://${H_AACHEN}/${OPENWRT_VERSION}"
M_LEASEWEB="https://${H_LEASEWEB}/${OPENWRT_VERSION}"
M_PRIMARY="https://${OWRT_MIRROR}/${OPENWRT_VERSION}"
M_ARCHIVE="https://${H_ARCHIVE}/${OPENWRT_VERSION}"

MIRRORS=("$M_AACHEN" "$M_LEASEWEB" "$M_PRIMARY" "$M_ARCHIVE")

ACTIVE_BASE=""
ACTIVE_RELEASE_ROOT=""
for m in "${MIRRORS[@]}"; do
  candidate="${m}/targets/${OWRT_TARGET}/${OWRT_SUBTARGET}"
  if curl -fsSL --connect-timeout 10 --max-time 25 -o "${WORK}/sha256sums" "${candidate}/sha256sums"; then
    ACTIVE_BASE="$candidate"
    ACTIVE_RELEASE_ROOT="$m"
    log "Using mirror: ${ACTIVE_BASE}"
    break
  else
    warn "Mirror unavailable: ${candidate}"
  fi
done

[ -n "$ACTIVE_BASE" ] || die "All OpenWrt mirrors returned errors (503/timeout). Retry later."

IB_DIR="${WORK}/openwrt-imagebuilder-${OPENWRT_VERSION}-${OWRT_TARGET}-${OWRT_SUBTARGET}.Linux-x86_64"

# ------------------------------------------------------------ ImageBuilder
if [ ! -d "$IB_DIR" ]; then
  ib_file="$(awk '{print $2}' "${WORK}/sha256sums" | sed 's/^\*//' | grep -E '^openwrt-imagebuilder-.*\.Linux-x86_64\.tar\.(xz|zst)$' | head -n1)"
  [ -n "$ib_file" ] || die "ImageBuilder archive not listed in sha256sums"
  log "Downloading ${ib_file}"
  curl -fSL --retry 5 --retry-delay 5 --retry-all-errors -o "${WORK}/${ib_file}" "${ACTIVE_BASE}/${ib_file}"
  ( cd "$WORK" && grep -F " *${ib_file}" sha256sums | sha256sum -c - ) \
    || ( cd "$WORK" && grep -F " ${ib_file}" sha256sums | sha256sum -c - ) \
    || die "SHA256 mismatch for ${ib_file}"
  case "$ib_file" in
    *.zst) tar --zstd -xf "${WORK}/${ib_file}" -C "$WORK" ;;
    *)     tar -xJf "${WORK}/${ib_file}" -C "$WORK" ;;
  esac
fi
[ -d "$IB_DIR" ] || die "ImageBuilder directory ${IB_DIR} missing after extraction"
cd "$IB_DIR"

# Point repositories.conf to the healthy mirror so opkg never hits 503 either
if [ -f repositories.conf ]; then
  sed -i "s|${M_PRIMARY}|${ACTIVE_RELEASE_ROOT}|g" repositories.conf
fi

# ---------------------------------------------------------------- Profile
if ! (make info 2>/dev/null || true) | grep -Eq "^[[:space:]]*${PROFILE}:"; then
  warn "Profile '${PROFILE}' not found. Available Xiaomi profiles:"
  (make info 2>/dev/null || true) | grep -Ei 'xiaomi.*(cr66|cr6)' || true
  die "Unknown PROFILE=${PROFILE}"
fi
log "Profile ${PROFILE} OK"

# --------------------------------------------------------- Package preflight
# shellcheck disable=SC2034
declare -A AVAIL=()
build_index() {
  local feed idx
  idx="${WORK}/feeds.idx"; : > "$idx"
  for feed in base luci packages routing telephony; do
    curl -fsSL --retry 3 "${ACTIVE_RELEASE_ROOT}/packages/${OWRT_ARCH}/${feed}/Packages.gz" 2>/dev/null | zcat 2>/dev/null >> "$idx" || true
  done
  curl -fsSL --retry 3 "${ACTIVE_BASE}/packages/Packages.gz" 2>/dev/null | zcat 2>/dev/null >> "$idx" || true
  sed -n 's/^Package: //p' "$idx" | while read -r p; do echo "$p"; done > "${WORK}/feeds.names"
}
build_index
have_pkg() { grep -qxF "$1" "${WORK}/feeds.names"; }

PKGS=()
MISSING=()
while IFS= read -r line; do
  line="${line%%#*}"; line="$(echo "$line" | tr -d '[:space:]')"
  [ -n "$line" ] || continue
  case "$line" in
    -*) PKGS+=("$line") ;;
    \?*) p="${line#\?}"
         if [ -s "${WORK}/feeds.names" ] && ! have_pkg "$p"; then warn "optional package '$p' not in feeds -> skipped"
         else PKGS+=("$p"); fi ;;
    *)   if [ -s "${WORK}/feeds.names" ] && ! have_pkg "$line"; then MISSING+=("$line"); fi
         PKGS+=("$line") ;;
  esac
done < "${ROOT_DIR}/config/packages.txt"
if [ "${#MISSING[@]}" -gt 0 ]; then
  die "Required packages missing from OpenWrt ${OPENWRT_VERSION} feeds: ${MISSING[*]}"
fi

# --------------------------------------------------------------- Overlay/ipk
build_once() {
  local use_ext="$1" pkgs=("${PKGS[@]}") f n
  rm -rf packages files; mkdir -p packages
  cp -a "${ROOT_DIR}/files" files
  chmod 0755 files/etc/init.d/* files/etc/uci-defaults/* files/usr/lib/hosam/*.sh 2>/dev/null || true
  chmod 0755 files/etc/rc.button/* 2>/dev/null || true
  if [ "$use_ext" = 1 ]; then
    for f in "${ROOT_DIR}"/packages/*.ipk; do
      [ -e "$f" ] || continue
      cp "$f" packages/
      n="$(basename "$f")"; n="${n%%_*}"
      pkgs+=("$n")
    done
  fi
  log "PACKAGES: ${pkgs[*]}"
  make image PROFILE="${PROFILE}" PACKAGES="${pkgs[*]}" FILES="$(pwd)/files" \
       BIN_DIR="$(pwd)/bin/out" EXTRA_IMAGE_NAME="hosam"
}

if ! build_once 1; then
  if ls "${ROOT_DIR}"/packages/luci-app-dashboard*.ipk >/dev/null 2>&1; then
    warn "Build failed with external ipk(s); retrying with the native dashboard and Argon only."
    rm -f "${ROOT_DIR}"/packages/luci-app-dashboard*.ipk
    enable_native_dashboard
    build_once 1 || die "ImageBuilder failed"
  else
    die "ImageBuilder failed"
  fi
fi

# ------------------------------------------------------------ Collect output
img="$(find bin/out -maxdepth 1 -type f -name "*${PROFILE}*squashfs-sysupgrade.bin" | head -n1)"
[ -n "$img" ] || die "No sysupgrade image produced"
size="$(stat -c %s "$img")"
log "Image: ${img} (${size} bytes, limit ${MAX_IMAGE_BYTES})"
[ "$size" -le "$MAX_IMAGE_BYTES" ] || die "Image is ${size} bytes - exceeds the ${MAX_IMAGE_BYTES}-byte (16 MiB) budget"

out="${DIST}/hosam.AX-${OPENWRT_VERSION}-${PROFILE}-sysupgrade.bin"
cp "$img" "$out"
( cd "$DIST" && sha256sum "$(basename "$out")" > "$(basename "$out").sha256" )
manifest="$(find bin/out -maxdepth 1 -name '*.manifest' | head -n1 || true)"
[ -n "$manifest" ] && cp "$manifest" "${DIST}/$(basename "$out" .bin).manifest"

# Report packages that were removed in packages.txt but pulled back by dependencies
if [ -n "$manifest" ]; then
  while IFS= read -r line; do
    line="${line%%#*}"; line="$(echo "$line" | tr -d '[:space:]')"
    case "$line" in -*) p="${line#-}"
      grep -Eq "^${p} - " "$manifest" && warn "'${p}' was removed in packages.txt but is pulled in by a dependency" ;;
    esac
  done < "${ROOT_DIR}/config/packages.txt"
fi
log "Done: ${out}"
