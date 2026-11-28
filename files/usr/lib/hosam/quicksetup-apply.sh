#!/bin/sh
# shellcheck disable=SC3043
# Apply /etc/config/Quicksetup to network / wireless / dhcp / services.
# Called from the LuCI Quicksetup on_after_commit hook (detached).
. /usr/lib/hosam/common.sh

Q="Quicksetup.default"
get() { uci -q get "${Q}.$1"; }
flag() { [ "$(get "$1")" = "1" ]; }
len() { printf '%s' "$1" | wc -c; }

mode="$(get set_Settings)"
[ -n "$mode" ] || mode="owifi_Vlan"

lan_ip="$(get lan_ipaddr)";  [ -n "$lan_ip" ]  || lan_ip="192.168.1.20"
lan_mask="$(get lan_netmask)"; [ -n "$lan_mask" ] || lan_mask="255.255.255.0"
ssid="$(get wifi_ssid)";     [ -n "$ssid" ]    || ssid='hossam-WIFI•6@'
ch2="$(get radio0_channel)"; [ -n "$ch2" ] || ch2=5
ch5="$(get radio1_channel)"; [ -n "$ch5" ] || ch5=116
guests="$(get num_guest_ssids)"; [ -n "$guests" ] || guests=0

R2="$(find_radio 2g)"
R5="$(find_radio 5g)"

hosam_log "quicksetup-apply: mode=${mode} lan=${lan_ip}"

# ------------------------------------------------------------ encryption
main_key=""
main_enc="none"
if flag wifi_key_nVlan; then
	main_key="$(get wifi_key)"
	if [ "$(len "$main_key")" -ge 8 ]; then main_enc="psk2+ccmp"; else main_key=""; fi
fi

# ------------------------------------------------------------ LAN address
uci set network.lan.ipaddr="$lan_ip"
uci set network.lan.netmask="$lan_mask"

# ------------------------------------------------------------ VLAN selection
vid=""
case "$mode" in
	owifi_Vlan) flag wifi_flag_Vlan && vid="$(get wifi_Vlan)" ;;
	sender_wds) [ "$(get sender_Vlan)" = "Wvlan" ] && vid="$(get sender_wifi_Vlan)" ;;
	sender_mesh) [ "$(get mesh_Vlan)" = "mWvlan" ] && vid="$(get mesh_wifi_Vlan)" ;;
esac
case "$vid" in
	''|*[!0-9]*) vid="" ;;
	*) if [ "$vid" -lt 1 ] || [ "$vid" -gt 4094 ]; then vid=""; fi ;;
esac

uci -q delete network.qs_vlan
uci -q delete network.qs_vlan_dev
wnet="lan"
if [ -n "$vid" ]; then
	# bridge on top of a tagged sub-interface of br-lan -> Wi-Fi clients live in VLAN $vid
	uci set network.qs_vlan_dev=device
	uci set network.qs_vlan_dev.name="br-vlan${vid}"
	uci set network.qs_vlan_dev.type="bridge"
	uci add_list network.qs_vlan_dev.ports="br-lan.${vid}"
	uci set network.qs_vlan=interface
	uci set network.qs_vlan.proto="none"
	uci set network.qs_vlan.device="br-vlan${vid}"
	wnet="qs_vlan"
fi

# ------------------------------------------------------------ bridge / WAN
uci -q delete network.br_lan.ports
uci add_list network.br_lan.ports="lan1"
uci add_list network.br_lan.ports="lan2"
uci add_list network.br_lan.ports="lan3"
uci -q delete network.wan
uci -q delete network.wan6

if [ "$mode" = "pppoe_dial" ]; then
	wan_dev="$(get wan_interface)"; [ -n "$wan_dev" ] || wan_dev="wan"
	# the chosen WAN device must not stay in the LAN bridge
	uci -q del_list network.br_lan.ports="$wan_dev"
	uci set network.wan=interface
	uci set network.wan.proto="pppoe"
	uci set network.wan.device="$wan_dev"
	uci set network.wan.username="$(get wan_pppoe_user)"
	uci set network.wan.password="$(get wan_pppoe_pass)"
	uci set network.wan.peerdns="0"
	uci set network.wan.ipv6="$(flag ipv6 && echo auto || echo 0)"
	uci -q delete network.wan.dns
	for d in $(uci -q get "${Q}.wan_dns"); do uci add_list network.wan.dns="$d"; done
	if [ -z "$(uci -q get network.wan.dns)" ]; then
		uci add_list network.wan.dns="8.8.8.8"
		uci add_list network.wan.dns="1.1.1.1"
	fi
	if ! command -v pppd >/dev/null 2>&1; then
		hosam_log "WARNING: pppd/ppp-mod-pppoe not installed in this image - PPPoE cannot dial"
	fi
	# PPPoE needs a routed LAN: DHCP + firewall (+ optional DHCP-off switch)
	if flag lan_dhcp; then uci set dhcp.lan.ignore="1"; else uci -q delete dhcp.lan.ignore; fi
else
	uci add_list network.br_lan.ports="wan"
fi
if [ "$mode" = "sender_mesh" ]; then
	uci set network.br_lan.stp="1"
else
	uci -q delete network.br_lan.stp
fi

# ------------------------------------------------------------ radios
wifi_set_radio "$R2" HE20 "$ch2"
wifi_set_radio "$R5" HE80 "$ch5"
wifi_clear_ifaces

ap_enc="$main_enc"; ap_key="$main_key"; ap_hidden=0
if [ "$mode" = "owifi_Vlan" ] && [ -n "$vid" ] && flag Vlan_normal_pass; then
	ap_hidden=1
	vkey="$(get Vlan_normal_key)"
	if [ "$(len "$vkey")" -ge 8 ]; then ap_enc="psk2+ccmp"; ap_key="$vkey"; fi
fi

wifi_add_iface ap_2g "$R2" ap "$ssid" "$wnet" "$ap_enc" "$ap_key"
wifi_add_iface ap_5g "$R5" ap "${ssid}5G" "$wnet" "$ap_enc" "$ap_key"
if [ "$ap_hidden" = "1" ]; then
	uci set wireless.ap_2g.hidden="1"
	uci set wireless.ap_5g.hidden="1"
fi

# guest SSIDs (same key, separate names, always on the plain LAN)
i=1
while [ "$i" -le "$guests" ] && [ "$i" -le 3 ]; do
	wifi_add_iface "guest_2g_${i}" "$R2" ap "${ssid}_G${i}" lan "$main_enc" "$main_key"
	wifi_add_iface "guest_5g_${i}" "$R5" ap "${ssid}_G${i}_5G" lan "$main_enc" "$main_key"
	i=$((i + 1))
done

# ------------------------------------------------------------ WDS / MESH links (5 GHz)
case "$mode" in
	sender_wds)
		wtype="$(get wds_type)"
		hp="$(get wds_sender_hide_or)"
		wkey="$(get sender_key)"
		wenc="none"
		if [ "$hp" = "passResndvlan" ] && [ "$(len "$wkey")" -ge 8 ]; then wenc="psk2+ccmp"; else wkey=""; fi
		if [ "$wtype" = "Resndvlan" ]; then
			wifi_add_iface wds_sta "$R5" sta "$(get ssid_wds_in)" "$wnet" "$wenc" "$wkey"
			uci set wireless.wds_sta.wds="1"
		else
			wifi_add_iface wds_ap "$R5" ap "$(get ssid_wds_out)" "$wnet" "$wenc" "$wkey"
			uci set wireless.wds_ap.wds="1"
			uci set wireless.wds_ap.isolate="0"
			[ "$hp" = "hideSendvlan" ] && uci set wireless.wds_ap.hidden="1"
		fi
		;;
	sender_mesh)
		mid="$(get Mesh_wifi_ssid)"; [ -n "$mid" ] || mid="hosam-mesh"
		mkey="$(get mesh_key)"
		menc="none"
		if [ "$(get mesh_sender_hide_or)" = "passResndmesh" ] && [ "$(len "$mkey")" -ge 8 ]; then
			menc="sae"
		else
			mkey=""
		fi
		uci set wireless.mesh0=wifi-iface
		uci set wireless.mesh0.device="$R5"
		uci set wireless.mesh0.mode="mesh"
		uci set wireless.mesh0.network="$wnet"
		uci set wireless.mesh0.mesh_id="$mid"
		uci set wireless.mesh0.encryption="$menc"
		[ -n "$mkey" ] && uci set wireless.mesh0.key="$mkey"
		uci set wireless.mesh0.mesh_fwding="1"
		uci set wireless.mesh0.mesh_rssi_threshold="0"
		;;
esac

# ------------------------------------------------------------ reset button
if [ -f /usr/lib/hosam/reset-button.sh ]; then
	cp /usr/lib/hosam/reset-button.sh /etc/rc.button/reset
fi
if flag n_reset; then
	chmod 0644 /etc/rc.button/reset 2>/dev/null   # Theft Protection: handler disabled
else
	chmod 0755 /etc/rc.button/reset 2>/dev/null
fi

# ------------------------------------------------------------ commit
uci commit network
uci commit wireless
uci commit dhcp

# ------------------------------------------------------------ services
(
	sleep 2
	if [ "$mode" = "pppoe_dial" ]; then
		for s in dnsmasq odhcpd firewall; do
			[ -x "/etc/init.d/$s" ] && /etc/init.d/"$s" enable
		done
	else
		for s in dnsmasq odhcpd firewall; do
			[ -x "/etc/init.d/$s" ] && { /etc/init.d/"$s" disable; /etc/init.d/"$s" stop; }
		done
	fi
	/etc/init.d/network restart
	if [ "$mode" = "pppoe_dial" ]; then
		for s in dnsmasq odhcpd firewall; do
			[ -x "/etc/init.d/$s" ] && /etc/init.d/"$s" restart
		done
	fi
	wifi reload
) >/dev/null 2>&1 &
exit 0
