# hosam.AX – OpenWrt 23.05.5 firmware for Xiaomi CR660x (ramips/mt7621)

GitHub Actions + OpenWrt ImageBuilder build of a branded L2 access-point firmware
(Argon theme, Dashboard, multi-mode **Quicksetup** wizard, Wi-Fi 6, 802.11s/WDS).

## Use
1. Push this repo to GitHub (the Actions tab builds on every push / PR).
2. *Actions → Build hosam.AX firmware → Run workflow*; pick the profile:
   `xiaomi_mi-router-cr6606`, `cr6608` (default) or `cr6609`.
3. Download the `hosam.AX-…-sysupgrade.bin` artifact (+ `.sha256` and package manifest).
   Tag `v*` to publish it as a release asset.

## Layout
| Path | Purpose |
|---|---|
| `config/packages.txt` | package list (`-pkg` remove, `?pkg` optional) |
| `config/build.env` | version / target / profile / size limit defaults |
| `scripts/fetch-external.sh` | Argon v2.3.2 `.ipk` + upstream dashboard (native fallback) |
| `scripts/build-image.sh` | ImageBuilder download + sha256 check + build + size gate |
| `scripts/validate.sh` | luac / shellcheck / json / yml / js / uci checks |
| `files/` | rootfs overlay (UCI defaults, LuCI Lua + JS, branding) |
| `assets/argon.png` | original logo (installed as `argon.jpg`) |

## Notes you should know
* **Profile name.** Upstream has no `CR6607`; the CR660x profiles are `cr6606/6608/6609`.
  The model string is only spoofed in LuCI (`/tmp/sysinfo/model`).
* **Size gate.** `MAX_IMAGE_BYTES` = 16 MiB is enforced; the build fails if exceeded.
* **Removed packages can come back.** ImageBuilder `-pkg` only drops it from the explicit list;
  `luci` / `luci-ssl-openssl` depend on `luci-proto-ppp`, `luci-proto-ipv6` etc. The build prints
  a warning for every removed package that a dependency re-added (see the `.manifest`).
* **PPPoE mode** needs `ppp` + `ppp-mod-pppoe`. If they were really removed the wizard saves the
  settings but cannot dial (a warning is logged to syslog).
* **Quicksetup applies on “Save & Apply”** (`on_after_commit` → `quicksetup-apply.sh`,
  log: `/tmp/quicksetup-apply.log`). Wi-Fi SSID for 5 GHz = main SSID + `5G`;
  guests = `<ssid>_G<n>` / `<ssid>_G<n>_5G`; WDS and mesh links run on 5 GHz.
* `packet_steering` is set in `network.globals` (where netifd reads it).
* Menu hiding (Logs, Processes, Scheduled Tasks, Custom Commands) and the Status order
  override live in `files/usr/share/luci/menu.d/zz-hosam-menu.json` – verify on a device.
* Argon template patches (`90-hosam-branding`) are sed-based; check the login page after a build.
* Root password is empty on first boot (LuCI shows “No password set!”) – set it in Quicksetup.
