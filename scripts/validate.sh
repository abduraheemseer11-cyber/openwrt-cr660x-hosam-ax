#!/usr/bin/env bash
# Static validation: Lua, shell, JSON, YAML, JS and UCI files.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 1
fail=0
note() { printf '== %s\n' "$*"; }
bad()  { printf 'FAIL: %s\n' "$*" >&2; fail=1; }

note "Lua (luac5.1 -p)"
if command -v luac5.1 >/dev/null; then LUAC=luac5.1; elif command -v luac >/dev/null; then LUAC=luac; else LUAC=""; fi
if [ -n "$LUAC" ]; then
  while IFS= read -r f; do "$LUAC" -p "$f" || bad "$f"; done < <(find files -name '*.lua')
else bad "luac5.1 not installed"; fi

note "Shell (shellcheck)"
if command -v shellcheck >/dev/null; then
  mapfile -t SH < <(
    { find scripts files -type f \( -name '*.sh' \) ;
      grep -rlE '^#!(/usr/bin/env bash|/bin/sh|/bin/ash)' files/etc/uci-defaults files/etc/init.d files/etc/rc.button 2>/dev/null ; } | sort -u)
  for f in "${SH[@]}"; do shellcheck -x -S warning "$f" || bad "$f"; done
else bad "shellcheck not installed"; fi

note "JSON"
while IFS= read -r f; do python3 -m json.tool "$f" >/dev/null || bad "$f"; done < <(find . -name '*.json' -not -path './build/*' -not -path './.git/*')

note "YAML"
python3 - <<'PY' || fail=1
import glob, sys, yaml
rc = 0
for f in glob.glob('.github/workflows/*.yml'):
    try: yaml.safe_load(open(f))
    except Exception as e: print('FAIL', f, e); rc = 1
sys.exit(rc)
PY

note "JavaScript (node --check)"
if command -v node >/dev/null; then
  while IFS= read -r f; do node --check "$f" || bad "$f"; done < <(find files -name '*.js')
fi

note "UCI configs"
mapfile -t UCI < <(find files/etc/config -type f)
python3 scripts/check-uci.py "${UCI[@]}" || fail=1

[ "$fail" = 0 ] && echo "ALL CHECKS PASSED" || { echo "VALIDATION FAILED" >&2; exit 1; }
