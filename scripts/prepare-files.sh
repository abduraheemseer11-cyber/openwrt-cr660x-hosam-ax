#!/usr/bin/env bash
# Normalise the files/ overlay: LF endings, no BOM, sane permissions.
set -euo pipefail
dir="${1:?usage: prepare-files.sh <files-dir>}"

# LF endings + strip UTF-8 BOM on every text file.
while IFS= read -r -d '' f; do
	if grep -Iq . "$f" 2>/dev/null; then
		if command -v dos2unix >/dev/null 2>&1; then
			dos2unix -q "$f"
		else
			sed -i 's/\r$//' "$f"
		fi
		sed -i '1s/^\xEF\xBB\xBF//' "$f"
	fi
done < <(find "$dir" -type f -print0)

find "$dir" -type d -exec chmod 755 {} +
find "$dir" -type f -exec chmod 644 {} +

# Executables: init scripts, uci-defaults, rc.local and shell helpers.
for pat in 'etc/init.d/*' 'etc/uci-defaults/*' 'etc/rc.local' 'usr/lib/hosam/*.sh'; do
	# shellcheck disable=SC2086
	for f in "$dir"/$pat; do
		[ -f "$f" ] && chmod 755 "$f"
	done
done

echo "files/ overlay prepared:"
find "$dir" -type f -printf '  %m  %p\n' | sort -k2
