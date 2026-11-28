# hosam.AX – OpenWrt 23.05.5 firmware for Xiaomi Mi Router CR660x

GitHub Actions repository that builds a custom **`sysupgrade.bin`** for the
Xiaomi Mi Router **CR6606 / CR6608** (`ramips/mt7621`) with the official OpenWrt
**ImageBuilder 23.05.5**. The result is a pre-configured IPv4 **Layer-2 access
point**: static management IP, no DHCP/NAT/firewall, open dual-band Wi-Fi 6,
Argon theme, a "Quicksetup" LuCI page, and `hosam.AX` branding.

## Repository layout

```
.github/workflows/build-firmware.yml   CI: build, artifacts, release
config/packages.txt                    ImageBuilder PACKAGES (edit here)
files/                                 overlay baked into the image (FILES=files)
  etc/config/{system,network,dhcp,firewall,luci,uhttpd,lldpd,eoip,Quicksetup}
  etc/uci-defaults/99-hosam-ap-setup   first-boot provisioning
  etc/init.d/hosam-model               persists the custom model string
  etc/rc.local                         secondary safeguard
  etc/banner                           hosam.AX ASCII banner
  usr/lib/hosam/ap-wifi.sh             shared Wi-Fi provisioning helper
  usr/lib/lua/luci/controller/quicksetup.lua
  usr/lib/lua/luci/model/cbi/quicksetup/main.lua
  usr/share/rpcd/acl.d/luci-app-quicksetup.json
scripts/
  fetch-argon.sh      newest luci-theme-argon .ipk -> ImageBuilder packages/
  prepare-files.sh    LF endings (dos2unix), BOM strip, chmod 755/644
  build-image.sh      make image + SoftEther size logic + 16 MiB gate
  validate.py         YAML / UCI / shell / Lua / JSON checks + spec assertions
```

## Using it

1. Push this repo to GitHub (default branch `main`).
2. **Actions → Build hosam.AX firmware → Run workflow**
   * `profile`: `xiaomi_mi-router-cr6608` (default) or `xiaomi_mi-router-cr6606`
   * `softether`: `exclude` (default) · `auto` (include only if image ≤ 14.5 MiB, otherwise rebuild without) · `include` (fail if larger)
   * `publish_release`: create a GitHub Release (a `v*` tag push also releases)
3. Download `*-sysupgrade.bin` from the run's artifacts or the Release.

Pushes to `main` build and upload artifacts only (no release).
Local run: `python3 scripts/validate.py` checks the repo without needing network.

## What the build does

* Downloads `openwrt-imagebuilder-23.05.5-ramips-mt7621` and verifies its SHA-256
  against OpenWrt's `sha256sums`.
* Fetches the newest non-prerelease `luci-theme-argon_*.ipk` from
  `jerrykuku/luci-theme-argon` into `packages/` (pin one with the `ARGON_TAG`
  env var in `scripts/fetch-argon.sh` if upstream changes break compatibility).
* Normalises `files/` (LF, no BOM, `755` scripts / `644` configs).
* `make image PROFILE=… PACKAGES="…" FILES=files`.
* Fails the job if the sysupgrade image exceeds **16 MiB** (`MAX_IMAGE_BYTES`).
  SoftEther is only kept if the image stays ≤ **14.5 MiB** (`SOFTETHER_MAX_BYTES`).

## First-boot behaviour (`99-hosam-ap-setup`)

* Wi-Fi: waits for the radios, runs `wifi config` if they are missing, then sets
  `radio0` HE20 / ch 5 and `radio1` HE80 / ch 116 (txpower 29, beacon 50,
  `isolate 1`, `disassoc_low_ack 0`, open encryption). If the radios are not
  ready the script exits non-zero so OpenWrt **retries it on the next boot**,
  and `rc.local` makes one more attempt once boot has finished.
* `/tmp/sysinfo/model` = `Xiaomi CR6607 v7`, recreated every boot by `/etc/init.d/hosam-model`.
* Disables (if present): dnsmasq, firewall, odhcpd, qos, nft-qos, mwan3, banip,
  xl2tpd, mesh11sd, batmand, openwisp_config, eoip.
* Root password stays empty (`passwd -d root`).

## Quicksetup page

*Quicksetup* appears in the sidebar at menu order 15 – directly after
*Status* (order 10) and before *System* (20). Saving with **Save & Apply**
writes `network.lan.ipaddr`, `network.lan.netmask` and `wireless.radio1.channel`
and then reloads network and Wi-Fi in the background. It needs `luci-compat`
(included in `config/packages.txt`) because 23.05 LuCI is JavaScript-based.

## Things you should know before flashing

* **Security:** the AP is open (no Wi-Fi encryption), root has no password and
  HTTP/HTTPS management is on. Set a root password right after first login.
* **Hardware match:** OpenWrt 23.05 has profiles for CR6606, CR6608 and CR6609 –
  there is no `cr6607` profile. The model string is cosmetic only. Flash only
  the profile that matches your unit's hardware.
* **Channel mismatch:** first boot sets 5 GHz channel **116**, while the
  Quicksetup default is **56** – 56 only takes effect once you save Quicksetup.
* **Regulatory domain:** no `country` is configured, so DFS channel 116 may not
  transmit until you set one (LuCI → Network → Wireless, or set
  `HOSAM_COUNTRY` in `files/usr/lib/hosam/ap-wifi.sh`).
* **Dead weight:** `qos-scripts`, `nft-qos`, `mwan3`, `banip`, … are installed
  but disabled on first boot, as specified. They cost flash; trim
  `config/packages.txt` if you do not need them. `qos-scripts` may pull in
  iptables-based dependencies despite `-ip6tables`; if the build log shows a
  dependency conflict, remove `qos-scripts` or the `-ip6tables`/`-kmod-ip6tables` entries.
* **SoftEther:** the 23.05 feed ships `softethervpn5-client`; change
  `SOFTETHER_PKG` in the workflow if you need another name.
* **OpenSSL stack:** `-libustream-mbedtls` avoids the file clash with
  `luci-ssl-openssl`; `wpad-mesh-wolfssl` replaces `wpad-basic-*` so `mesh11sd`
  has a mesh-capable supplicant.
* **initramfs:** ImageBuilder does not build initramfs images, so the workflow
  attaches the *stock* OpenWrt `…-initramfs-kernel.bin` for your profile (for
  first install / recovery); it contains none of your customisations.
* Keep a way to recover (UART / vendor recovery) before flashing custom firmware.

## Installing

Fresh from Xiaomi stock firmware, follow the OpenWrt wiki page for the CR660x
(`openwrt.org/toh/xiaomi/xiaomi_mi_router_cr6606`). On an existing OpenWrt
install: LuCI → System → Backup / Flash Firmware → upload the `sysupgrade.bin`
(or `sysupgrade -n image.bin`; `-n` discards old settings so the overlay config applies).
