#!/usr/bin/env python3
"""Minimal UCI syntax checker: every line must be config/option/list or a comment."""
import re, shlex, sys

TOK = re.compile(r"^(config|option|list)\s+")
bad = 0
for path in sys.argv[1:]:
    with open(path, encoding="utf-8") as fh:
        for n, raw in enumerate(fh, 1):
            line = raw.strip()
            if not line or line.startswith("#"):
                continue
            if not TOK.match(line):
                print(f"{path}:{n}: unexpected statement: {line}"); bad += 1; continue
            try:
                parts = shlex.split(line, comments=True)
            except ValueError as e:
                print(f"{path}:{n}: {e}"); bad += 1; continue
            kind = parts[0]
            if kind == "config" and not 2 <= len(parts) <= 3:
                print(f"{path}:{n}: config needs type [name]"); bad += 1
            if kind in ("option", "list") and len(parts) != 3:
                print(f"{path}:{n}: {kind} needs name and ONE value"); bad += 1
sys.exit(1 if bad else 0)
