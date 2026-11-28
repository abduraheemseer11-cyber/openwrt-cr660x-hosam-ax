#!/bin/sh
# shellcheck disable=SC3043
# Default L2 access-point Wi-Fi profile for hosam.AX (idempotent).
. /usr/lib/hosam/common.sh

R2="$(find_radio 2g)"
R5="$(find_radio 5g)"

if ! uci -q get "wireless.${R2}" >/dev/null || ! uci -q get "wireless.${R5}" >/dev/null; then
	hosam_log "ap-wifi: radios not present yet"
	exit 1
fi

wifi_set_radio "$R2" HE20 5
wifi_set_radio "$R5" HE80 116

wifi_clear_ifaces
wifi_add_iface ap_2g "$R2" ap 'hossam-WIFI•6@' lan none ''
wifi_add_iface ap_5g "$R5" ap 'hossam-WIFI•6@5G' lan none ''

uci commit wireless
hosam_log "ap-wifi: default AP profile written (${R2}/${R5})"
exit 0
