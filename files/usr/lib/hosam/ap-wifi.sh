#!/bin/sh
# Shared helper, sourced by 99-hosam-ap-setup and rc.local (BusyBox ash safe).
# Provides hosam_wifi_apply: waits for radio hardware, creates the radio config
# if missing ("wifi config"), then applies the hosam.AX AP settings.

# Optional regulatory country (ISO 3166 alpha-2). Left empty = untouched.
# Channel 116 (DFS) normally requires a real country code to transmit.
HOSAM_COUNTRY="${HOSAM_COUNTRY:-}"

# Print the uci path ("@wifi-iface[N]") of the first iface bound to radio $1.
hosam_find_iface() {
	local i=0 dev
	while uci -q get "wireless.@wifi-iface[$i]" >/dev/null 2>&1; do
		dev="$(uci -q get "wireless.@wifi-iface[$i].device")"
		if [ "$dev" = "$1" ]; then
			echo "@wifi-iface[$i]"
			return 0
		fi
		i=$((i + 1))
	done
	return 1
}

# hosam_set_radio <radio> <htmode> <channel> <ssid>
hosam_set_radio() {
	local radio="$1" htmode="$2" channel="$3" ssid="$4" sec

	uci set "wireless.$radio.disabled=0"
	uci set "wireless.$radio.htmode=$htmode"
	uci set "wireless.$radio.channel=$channel"
	uci set "wireless.$radio.txpower=29"
	uci set "wireless.$radio.beacon_int=50"
	[ -n "$HOSAM_COUNTRY" ] && uci set "wireless.$radio.country=$HOSAM_COUNTRY"

	sec="$(hosam_find_iface "$radio")" || {
		sec="hosam_$radio"
		uci set "wireless.$sec=wifi-iface"
		uci set "wireless.$sec.device=$radio"
	}

	uci set "wireless.$sec.mode=ap"
	uci set "wireless.$sec.network=lan"
	uci set "wireless.$sec.ssid=$ssid"
	uci set "wireless.$sec.encryption=none"
	uci -q delete "wireless.$sec.key"
	uci -q delete "wireless.$sec.disabled"
	uci set "wireless.$sec.isolate=1"
	uci set "wireless.$sec.disassoc_low_ack=0"
}

hosam_have_radios() {
	uci -q get wireless.radio0 >/dev/null 2>&1 && uci -q get wireless.radio1 >/dev/null 2>&1
}

# Returns 0 when both radios were configured and committed, 1 otherwise.
hosam_wifi_apply() {
	local tries=0

	while [ "$tries" -lt 15 ]; do
		hosam_have_radios && break
		[ -x /sbin/wifi ] && /sbin/wifi config >/dev/null 2>&1
		hosam_have_radios && break
		tries=$((tries + 1))
		sleep 2
	done

	if ! hosam_have_radios; then
		logger -t hosam-ap "radio0/radio1 not detected yet; will retry"
		return 1
	fi

	hosam_set_radio radio0 HE20 5   'hossam-WIFI•6@'
	hosam_set_radio radio1 HE80 116 'hossam-WIFI•6@5G'

	uci commit wireless
	logger -t hosam-ap "wireless configured"
	return 0
}
