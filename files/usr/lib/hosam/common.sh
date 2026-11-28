#!/bin/sh
# shellcheck disable=SC3043
# Shared helpers for hosam.AX (sourced by ap-wifi.sh and quicksetup-apply.sh).

hosam_log() { logger -t hosam "$*"; }

# find_radio <2g|5g> : print the wifi-device section driving that band.
find_radio() {
	local want="$1" r band
	for r in $(uci -q show wireless | sed -n 's/^wireless\.\(radio[0-9]*\)=wifi-device$/\1/p'); do
		band="$(uci -q get "wireless.${r}.band")"
		if [ "$band" = "$want" ]; then
			echo "$r"
			return 0
		fi
	done
	case "$want" in
		2g) echo radio0 ;;
		*) echo radio1 ;;
	esac
}

# wifi_clear_ifaces : delete every wifi-iface section.
wifi_clear_ifaces() {
	local s
	for s in $(uci -q show wireless | sed -n 's/^wireless\.\([^.=]*\)=wifi-iface$/\1/p'); do
		uci -q delete "wireless.${s}"
	done
}

# wifi_add_iface <section> <radio> <mode> <ssid> <network> <encryption> <key>
wifi_add_iface() {
	local sec="$1" radio="$2" mode="$3" ssid="$4" net="$5" enc="$6" key="$7"
	uci set "wireless.${sec}=wifi-iface"
	uci set "wireless.${sec}.device=${radio}"
	uci set "wireless.${sec}.mode=${mode}"
	uci set "wireless.${sec}.network=${net}"
	uci set "wireless.${sec}.ssid=${ssid}"
	uci set "wireless.${sec}.encryption=${enc}"
	if [ "$enc" != "none" ] && [ -n "$key" ]; then
		uci set "wireless.${sec}.key=${key}"
	fi
	if [ "$mode" = "ap" ]; then
		uci set "wireless.${sec}.isolate=1"
		uci set "wireless.${sec}.disassoc_low_ack=0"
	fi
	return 0
}

# wifi_set_radio <radio> <htmode> <channel> : regulatory + tuned radio options.
wifi_set_radio() {
	local r="$1" ht="$2" ch="$3"
	uci set "wireless.${r}.country=US"
	uci set "wireless.${r}.htmode=${ht}"
	uci set "wireless.${r}.channel=${ch}"
	uci set "wireless.${r}.txpower=29"
	uci set "wireless.${r}.beacon_int=50"
	uci set "wireless.${r}.disabled=0"
}
