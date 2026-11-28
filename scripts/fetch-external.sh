#!/usr/bin/env bash
# Fetch external .ipk files (Argon theme, optional upstream dashboard) into packages/.
# Never fails the build because of the dashboard: the native LuCI dashboard is the fallback.
set -euo pipefail
# shellcheck source=scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
load_env

OUT="${ROOT_DIR}/packages"
mkdir -p "$OUT"
AUTH=()
[ -n "${GITHUB_TOKEN:-}" ] && AUTH=(-H "Authorization: Bearer ${GITHUB_TOKEN}")

# gh_asset <owner/repo> <tag|latest> <regex>  -> prints "name<TAB>url" of first match
gh_asset() {
  local repo="$1" tag="$2" re="$3" url json
  if [ "$tag" = latest ]; then url="https://api.github.com/repos/${repo}/releases/latest"
  else url="https://api.github.com/repos/${repo}/releases/tags/${tag}"; fi
  json="$(curl -fsSL --retry 3 "${AUTH[@]}" -H 'Accept: application/vnd.github+json' "$url")" || return 1
  printf '%s' "$json" | python3 -c '
import json,re,sys
rx=re.compile(sys.argv[1]); d=json.load(sys.stdin)
for a in d.get("assets",[]):
    if rx.search(a["name"]):
        print(a["name"]+"\t"+a["browser_download_url"]); break
' "$re"
}

ipk_field() { # ipk_field <file> <Field>  (ipk = ar or tar.gz containing control.tar.gz)
  local f="$1" key="$2" tmp
  tmp="$(mktemp -d)"
  ( cd "$tmp" && { tar xzf "$f" 2>/dev/null || ar x "$f" 2>/dev/null; } && \
    tar xzf control.tar.gz ./control 2>/dev/null ) || { rm -rf "$tmp"; return 1; }
  sed -n "s/^${key}: *//p" "$tmp/control" | head -n1
  rm -rf "$tmp"
}

# ---------------------------------------------------------------- Argon theme
log "Fetching luci-theme-argon ${ARGON_VERSION}"
line="$(gh_asset jerrykuku/luci-theme-argon "${ARGON_VERSION}" '^luci-theme-argon.*\.ipk$')" \
  || die "Cannot query jerrykuku/luci-theme-argon release ${ARGON_VERSION}"
[ -n "$line" ] || die "No luci-theme-argon .ipk asset in release ${ARGON_VERSION}"
name="${line%%$'\t'*}"; url="${line##*$'\t'}"
curl -fsSL --retry 3 -o "${OUT}/${name}" "$url"
log "  -> ${name}"

# ------------------------------------------------------------------ Dashboard
mode="${DASHBOARD_MODE:-auto}"
enable_native_dashboard
if [ "$mode" != native ]; then
  log "Trying upstream luci-app-dashboard (mode=${mode})"
  got=0
  line="$(gh_asset sirpdboy/luci-app-dashboard latest '^luci-app-dashboard.*\.ipk$' 2>/dev/null || true)"
  if [ -n "$line" ]; then
    name="${line%%$'\t'*}"; url="${line##*$'\t'}"
    if curl -fsSL --retry 3 -o "${OUT}/${name}" "$url"; then
      arch="$(ipk_field "${OUT}/${name}" Architecture || true)"
      case "$arch" in
        all|"${OWRT_ARCH}") got=1; log "  -> ${name} (Architecture: ${arch})" ;;
        *) warn "  upstream dashboard architecture '${arch}' is not compatible"; rm -f "${OUT}/${name}" ;;
      esac
    fi
  fi
  if [ "$got" = 1 ]; then
    disable_native_dashboard
    log "Using upstream dashboard; native overlay disabled."
  elif [ "$mode" = upstream ]; then
    die "DASHBOARD_MODE=upstream but no usable upstream ipk was found"
  else
    warn "Upstream dashboard unavailable -> using the native LuCI JS dashboard."
  fi
fi
ls -l "$OUT"
