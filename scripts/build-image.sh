#!/usr/bin/env bash
# Build the sysupgrade image with the OpenWrt ImageBuilder.
#
# Required env: PROFILE, IB_DIR (extracted ImageBuilder), PKG_FILE, OUT_DIR
# Optional env: SOFTETHER (exclude|auto|include, default exclude),
#               SOFTETHER_PKG, SOFTETHER_MAX_BYTES, MAX_IMAGE_BYTES, TARGET_PATH
set -euo pipefail

: "${PROFILE:?}" "${IB_DIR:?}" "${PKG_FILE:?}" "${OUT_DIR:?}"
SOFTETHER="${SOFTETHER:-exclude}"
SOFTETHER_PKG="${SOFTETHER_PKG:-softethervpn5-client}"
SOFTETHER_MAX_BYTES="${SOFTETHER_MAX_BYTES:-15204352}"   # 14.5 MiB
MAX_IMAGE_BYTES="${MAX_IMAGE_BYTES:-16777216}"            # 16 MiB
TARGET_PATH="${TARGET_PATH:-bin/targets/ramips/mt7621}"

mkdir -p "$OUT_DIR"
OUT_DIR="$(cd "$OUT_DIR" && pwd)"
PKG_FILE="$(cd "$(dirname "$PKG_FILE")" && pwd)/$(basename "$PKG_FILE")"
cd "$IB_DIR"

BASE_PKGS="$(sed -e 's/#.*//' "$PKG_FILE" | tr -s ' \t\r\n' ' ' | sed -e 's/^ //' -e 's/ $//')"

if ! (make info 2>/dev/null || true) | grep -Eq "^[[:space:]]*${PROFILE}:"; then
	echo "ERROR: profile '${PROFILE}' is not known to this ImageBuilder. Available:" >&2
	(make info 2>/dev/null || true) | grep 'xiaomi' >&2 || true
	exit 1
fi

sysupgrade_file() { ls "$TARGET_PATH"/*"-${PROFILE}-"*sysupgrade.bin 2>/dev/null | head -n1; }

build() {
	local pkgs="$1"
	make clean >/dev/null 2>&1 || true
	echo "::group::make image (PACKAGES below)"
	echo "$pkgs" | fold -s -w 110
	make image PROFILE="$PROFILE" PACKAGES="$pkgs" FILES="files"
	echo "::endgroup::"
	[ -n "$(sysupgrade_file)" ]
}

size_of() { stat -c %s "$1"; }
softether_in="false"

case "$SOFTETHER" in
exclude)
	build "$BASE_PKGS"
	;;
include)
	build "$BASE_PKGS $SOFTETHER_PKG"
	softether_in="true"
	if [ "$(size_of "$(sysupgrade_file)")" -gt "$SOFTETHER_MAX_BYTES" ]; then
		echo "ERROR: image with ${SOFTETHER_PKG} exceeds ${SOFTETHER_MAX_BYTES} bytes; use softether=exclude or auto." >&2
		exit 1
	fi
	;;
auto)
	if build "$BASE_PKGS $SOFTETHER_PKG" &&
		[ "$(size_of "$(sysupgrade_file)")" -le "$SOFTETHER_MAX_BYTES" ]; then
		softether_in="true"
	else
		echo "::warning::SoftEther build failed or exceeded ${SOFTETHER_MAX_BYTES} bytes - rebuilding without it"
		build "$BASE_PKGS"
	fi
	;;
*)
	echo "ERROR: SOFTETHER must be exclude|auto|include (got '$SOFTETHER')" >&2
	exit 1
	;;
esac

img="$(sysupgrade_file)"
bytes="$(size_of "$img")"
if [ "$bytes" -gt "$MAX_IMAGE_BYTES" ]; then
	echo "ERROR: $(basename "$img") is $bytes bytes, over the $MAX_IMAGE_BYTES byte budget." >&2
	exit 1
fi

cp -v "$TARGET_PATH"/*"-${PROFILE}-"*sysupgrade.bin "$OUT_DIR"/
cp -v "$TARGET_PATH"/*"-${PROFILE}-"*initramfs-kernel.bin "$OUT_DIR"/ 2>/dev/null || true
cp -v "$TARGET_PATH"/*"-${PROFILE}"*.manifest "$OUT_DIR"/ 2>/dev/null || true

{
	echo "image=$(basename "$img")"
	echo "bytes=$bytes"
	echo "softether=$softether_in"
} >>"${GITHUB_OUTPUT:-/dev/null}"

printf 'OK: %s  %s bytes (%s MiB), SoftEther=%s\n' "$(basename "$img")" "$bytes" \
	"$(awk -v b="$bytes" 'BEGIN{printf "%.2f", b/1048576}')" "$softether_in"
