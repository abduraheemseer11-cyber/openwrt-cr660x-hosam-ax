#!/usr/bin/env bash
# Download the newest luci-theme-argon .ipk from jerrykuku/luci-theme-argon
# releases into the given directory (ImageBuilder's packages/).
# Env: ARGON_TAG (optional, pin a release tag), GITHUB_TOKEN (optional).
set -euo pipefail

dest="${1:?usage: fetch-argon.sh <dest-dir>}"
mkdir -p "$dest"

auth=()
[ -n "${GITHUB_TOKEN:-}" ] && auth=(-H "Authorization: Bearer ${GITHUB_TOKEN}")

api="https://api.github.com/repos/jerrykuku/luci-theme-argon/releases?per_page=30"
json="$(curl -fsSL ${auth[@]+"${auth[@]}"} -H 'Accept: application/vnd.github+json' "$api")"

url="$(jq -r --arg tag "${ARGON_TAG:-}" '
  [ .[]
    | select(.draft == false and .prerelease == false)
    | select($tag == "" or .tag_name == $tag)
    | .assets[]?
    | select(.name | test("^luci-theme-argon[_-].*\\.ipk$")) ]
  | first | .browser_download_url // empty' <<<"$json")"

if [ -z "$url" ]; then
	echo "ERROR: no luci-theme-argon .ipk asset found in jerrykuku/luci-theme-argon releases." >&2
	echo "       Pin a known-good release with ARGON_TAG, or drop a .ipk into '$dest' manually." >&2
	exit 1
fi

file="$dest/$(basename "$url")"
echo "Downloading $url"
curl -fsSL -o "$file" "$url"

# An .ipk is either a gzip'd tar or an 'ar' archive.
if ! tar -tzf "$file" >/dev/null 2>&1 && ! ar t "$file" >/dev/null 2>&1; then
	echo "ERROR: $file is not a valid ipk archive" >&2
	exit 1
fi
echo "Argon package ready: $file"
