#!/usr/bin/env python3
"""Repository validator: YAML, UCI, shell, Lua, JSON + spec assertions.

Uses real tools when installed (dash, shellcheck, luac5.1/luac) and falls back
to built-in structural checks otherwise. Exit status is non-zero on any error.
"""
import json
import re
import shlex
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
FILES = ROOT / "files"
errors, notes = [], []


def err(msg):
    errors.append(msg)
    print(f"  FAIL  {msg}")


def ok(msg):
    print(f"  ok    {msg}")


# ------------------------------------------------------------------ UCI
def parse_uci(path):
    """Strict-enough parser for /etc/config/* files. Returns list of sections."""
    sections, cur = [], None
    for n, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        try:
            tok = shlex.split(line, comments=True)
        except ValueError as e:
            raise ValueError(f"{path.name}:{n}: bad quoting ({e})")
        kw = tok[0]
        if kw == "config":
            if len(tok) not in (2, 3):
                raise ValueError(f"{path.name}:{n}: 'config <type> [name]' expected")
            cur = {"type": tok[1], "name": tok[2] if len(tok) == 3 else None, "opt": {}, "list": {}}
            sections.append(cur)
        elif kw in ("option", "list"):
            if cur is None:
                raise ValueError(f"{path.name}:{n}: {kw} outside a section")
            if len(tok) != 3:
                raise ValueError(f"{path.name}:{n}: '{kw} <name> <value>' expected: {line!r}")
            if not re.fullmatch(r"[A-Za-z0-9_]+", tok[1]):
                raise ValueError(f"{path.name}:{n}: invalid option name {tok[1]!r}")
            if kw == "option":
                cur["opt"][tok[1]] = tok[2]
            else:
                cur["list"].setdefault(tok[1], []).append(tok[2])
        else:
            raise ValueError(f"{path.name}:{n}: unknown keyword {kw!r}")
        if cur and cur["name"] and not re.fullmatch(r"[A-Za-z0-9_]+", cur["name"]):
            raise ValueError(f"{path.name}:{n}: invalid section name {cur['name']!r}")
    return sections


def sec(sections, typ, name=None):
    for s in sections:
        if s["type"] == typ and (name is None or s["name"] == name):
            return s
    raise KeyError(f"{typ} {name or ''}")


def check_uci():
    print("[UCI]")
    cfg = {}
    for f in sorted((FILES / "etc/config").iterdir()):
        try:
            cfg[f.name] = parse_uci(f)
            ok(f"{f.name}: {len(cfg[f.name])} sections")
        except Exception as e:  # noqa: BLE001
            err(str(e))
    if errors:
        return

    def expect(file, typ, name, opts=None, lists=None):
        try:
            s = sec(cfg[file], typ, name)
        except KeyError:
            return err(f"{file}: missing section {typ} {name or ''}")
        for k, v in (opts or {}).items():
            if s["opt"].get(k) != v:
                err(f"{file}: {typ} {name or ''}.{k} = {s['opt'].get(k)!r}, expected {v!r}")
        for k, v in (lists or {}).items():
            if s["list"].get(k) != v:
                err(f"{file}: {typ} {name or ''}.{k} = {s['list'].get(k)!r}, expected {v!r}")

    expect("system", "system", None, {"hostname": "hosam.AX", "zonename": "Asia/Aden",
           "timezone": "<+03>-3", "log_size": "64", "compat_version": "1.1"})
    expect("system", "timeserver", "ntp", {"enabled": "0"})
    expect("network", "globals", "globals", {"packet_steering": "1"})
    expect("network", "device", None, {"name": "br-lan", "type": "bridge", "ipv6": "0"},
           {"ports": ["lan1", "lan2", "lan3", "wan"]})
    expect("network", "interface", "lan", {"device": "br-lan", "proto": "static",
           "ipaddr": "192.168.1.20", "netmask": "255.255.255.0", "delegate": "0", "defaultroute": "0"})
    expect("dhcp", "dhcp", "lan", {"ignore": "1", "dynamicdhcp": "0"})
    expect("dhcp", "odhcpd", None, {"maindhcp": "0"})
    expect("firewall", "defaults", None, {"input": "ACCEPT", "output": "ACCEPT",
           "forward": "ACCEPT", "synflood_protect": "1"})
    for z in ("lan", "wan"):
        expect("firewall", "zone", None) if False else None
    zones = {s["opt"].get("name"): s for s in cfg["firewall"] if s["type"] == "zone"}
    for z in ("lan", "wan"):
        if z not in zones:
            err(f"firewall: zone {z} missing")
        else:
            for k in ("input", "output", "forward"):
                if zones[z]["opt"].get(k) != "ACCEPT":
                    err(f"firewall: zone {z}.{k} != ACCEPT")
    expect("luci", "core", "main", {"mediaurlbase": "/luci-static/argon", "lang": "en"})
    expect("luci", "internal", "sauth", {"sessiontime": "3600"})
    expect("luci", "internal", "themes", {"Argon": "/luci-static/argon"})
    expect("luci", "internal", "diag", {"host": "KR-Pro-775553170"})
    expect("uhttpd", "uhttpd", "main", {"redirect_https": "0", "rfc1918_filter": "1"})
    u = sec(cfg["uhttpd"], "uhttpd", "main")["list"]
    if not any(x.endswith(":80") for x in u.get("listen_http", [])):
        err("uhttpd: no HTTP :80 listener")
    if not any(x.endswith(":443") for x in u.get("listen_https", [])):
        err("uhttpd: no HTTPS :443 listener")
    expect("lldpd", "lldpd", "config", {"enabled": "1", "lldp_class": "4",
           "lldp_portidsubtype": "ifname", "lldp_agenttype": "nearest-bridge", "enable_cdp": "1",
           "enable_fdp": "1", "lldpmed_fast_start": "1", "force_lldp": "1"},
           {"interface": ["loopback", "lan"]})
    expect("eoip", "eoip", None, {"enabled": "0", "name": "0", "idtun": "123",
           "dst": "192.168.99.100", "dynamic": "1"})
    expect("Quicksetup", "quicksetup", "main", {"lan_ipaddr": "192.168.1.20",
           "lan_netmask": "255.255.255.0", "ghz_channel": "56"})
    ok("spec assertions") if not errors else None


# ------------------------------------------------------------ shell
def shell_files():
    out = [p for p in (FILES / "etc/init.d").glob("*")]
    out += list((FILES / "etc/uci-defaults").glob("*"))
    out += [FILES / "etc/rc.local"] + list((FILES / "usr/lib/hosam").glob("*.sh"))
    out += list((ROOT / "scripts").glob("*.sh"))
    return out


def check_shell():
    print("[Shell]")
    dash, sc = shutil.which("dash") or shutil.which("sh"), shutil.which("shellcheck")
    for f in shell_files():
        rel = f.relative_to(ROOT)
        is_bash = "bash" in f.read_text().splitlines()[0]
        sh = "bash" if is_bash else dash
        r = subprocess.run([sh, "-n", str(f)], capture_output=True, text=True)
        if r.returncode:
            err(f"{rel}: {r.stderr.strip()}")
        else:
            ok(f"{rel}: {Path(sh).name} -n")
        if is_bash is False and re.search(r"\[\[|\bfunction\s+\w+|<<<|\$\{[^}]*//|\bsource\b", f.read_text()):
            err(f"{rel}: bash-ism in a BusyBox ash script")
        if sc:
            shell = "bash" if is_bash else "sh"
            r = subprocess.run([sc, "-s", shell, "-S", "warning", "-e", "SC1090,SC1091,SC2034,SC2154", str(f)],
                               capture_output=True, text=True)
            if r.returncode:
                err(f"{rel}: shellcheck\n{r.stdout}")
    if not sc:
        notes.append("shellcheck not installed here (runs in CI)")


# -------------------------------------------------------------- Lua
def lua_structural(path):
    """Fallback when no Lua compiler exists: lex strings/comments, balance blocks."""
    s, i, n, depth, rep = path.read_text(encoding="utf-8"), 0, 0, 0, 0
    n = len(s)
    round_, curly, square = 0, 0, 0
    line = 1
    while i < n:
        c = s[i]
        if c == "\n":
            line += 1
        if s.startswith("--", i):
            m = re.match(r"--\[(=*)\[", s[i:])
            if m:
                end = s.find("]" + m.group(1) + "]", i)
                if end < 0:
                    return f"{path.name}: unterminated long comment"
                line += s[i:end].count("\n"); i = end + len(m.group(1)) + 2; continue
            j = s.find("\n", i); i = n if j < 0 else j; continue
        m = re.match(r"\[(=*)\[", s[i:])
        if m:
            end = s.find("]" + m.group(1) + "]", i)
            if end < 0:
                return f"{path.name}:{line}: unterminated long string"
            line += s[i:end].count("\n"); i = end + len(m.group(1)) + 2; continue
        if c in "\"'":
            j = i + 1
            while j < n and s[j] != c:
                if s[j] == "\\":
                    j += 1
                if s[j] == "\n":
                    return f"{path.name}:{line}: unterminated string"
                j += 1
            if j >= n:
                return f"{path.name}:{line}: unterminated string"
            i = j + 1; continue
        if c in "([{":
            {"(": 0, "[": 1, "{": 2}[c]
            round_ += c == "("; square += c == "["; curly += c == "{"
        elif c in ")]}":
            round_ -= c == ")"; square -= c == "]"; curly -= c == "}"
            if min(round_, square, curly) < 0:
                return f"{path.name}:{line}: unbalanced {c}"
        m = re.match(r"[A-Za-z_][A-Za-z_0-9]*", s[i:])
        if m:
            w = m.group(0)
            if w in ("function", "if", "do"):
                depth += 1
            elif w == "repeat":
                rep += 1
            elif w == "until":
                rep -= 1
            elif w == "end":
                depth -= 1
                if depth < 0:
                    return f"{path.name}:{line}: stray 'end'"
            i += len(w); continue
        i += 1
    if depth or rep or round_ or curly or square:
        return f"{path.name}: unbalanced blocks/brackets (depth={depth}, repeat={rep}, ()={round_}, {{}}={curly}, []={square})"
    return None


def check_lua():
    print("[Lua]")
    luac = shutil.which("luac5.1") or shutil.which("luac") or shutil.which("luajit")
    for f in sorted((FILES / "usr/lib/lua").rglob("*.lua")):
        rel = f.relative_to(ROOT)
        if luac and "luajit" not in luac:
            r = subprocess.run([luac, "-p", str(f)], capture_output=True, text=True)
            err(f"{rel}: {r.stderr.strip()}") if r.returncode else ok(f"{rel}: {Path(luac).name} -p")
        else:
            e = lua_structural(f)
            err(e) if e else ok(f"{rel}: structural check (no luac available)")
    if not luac:
        notes.append("no Lua compiler installed here: used structural check only (CI runs luac5.1 -p)")


# ----------------------------------------------------- JSON / YAML
def check_json():
    print("[JSON]")
    for f in (FILES / "usr/share/rpcd/acl.d").glob("*.json"):
        try:
            json.loads(f.read_text()); ok(f.name)
        except Exception as e:  # noqa: BLE001
            err(f"{f.name}: {e}")


def check_yaml():
    print("[YAML]")
    try:
        import yaml
    except ImportError:
        notes.append("PyYAML missing: YAML not validated"); return
    for f in sorted((ROOT / ".github/workflows").glob("*.yml")):
        try:
            d = yaml.safe_load(f.read_text())
        except yaml.YAMLError as e:
            err(f"{f.name}: {e}"); continue
        trig = d.get("on", d.get(True))  # PyYAML parses bare `on` as True
        if not trig or "jobs" not in d:
            err(f"{f.name}: missing on/jobs")
        for jn, job in d["jobs"].items():
            if "steps" in job and not all(("run" in s) ^ ("uses" in s) for s in job["steps"]):
                err(f"{f.name}: job {jn} has a step with neither/both run and uses")
        ok(f"{f.name}: jobs={list(d['jobs'])}")


def check_misc():
    print("[Misc]")
    for f in FILES.rglob("*"):
        if f.is_file():
            b = f.read_bytes()
            if b"\r\n" in b:
                err(f"{f.relative_to(ROOT)}: CRLF line endings")
            if b.startswith(b"\xef\xbb\xbf"):
                err(f"{f.relative_to(ROOT)}: UTF-8 BOM")
    pk = (ROOT / "config/packages.txt").read_text()
    toks = re.sub(r"#.*", "", pk).split()
    for need in ("luci", "luci-ssl-openssl", "luci-theme-argon", "luci-app-commands", "lldpd",
                 "luci-app-lldpd", "watchcat", "luci-app-watchcat", "eoip", "banip",
                 "luci-app-banip", "mwan3", "qos-scripts", "nft-qos", "xl2tpd", "mesh11sd",
                 "batctl-default", "kmod-batman-adv", "openwisp-config",
                 "-ppp", "-ppp-mod-pppoe", "-odhcp6c", "-ip6tables", "-kmod-ip6tables"):
        if need not in toks:
            err(f"packages.txt: missing {need}")
    ok("packages.txt covers the requested package set")
    ud = (FILES / "etc/uci-defaults/99-hosam-ap-setup").read_text()
    for needle in ("HE20", "HE80", "hossam-WIFI•6@", "Xiaomi CR6607 v7"):
        if needle not in (ud + (FILES / "usr/lib/hosam/ap-wifi.sh").read_text()):
            err(f"first-boot scripts missing {needle!r}")


if __name__ == "__main__":
    for step in (check_yaml, check_uci, check_shell, check_lua, check_json, check_misc):
        step()
    for n in notes:
        print(f"  note  {n}")
    print("\nRESULT:", "FAILED" if errors else "all checks passed")
    sys.exit(1 if errors else 0)
