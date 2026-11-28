#!/bin/sh
# shellcheck disable=SC3043
# hosam.AX reset-button handler (installed as /etc/rc.button/reset).
# Behaviour is driven by Quicksetup.default.{min_reboot,reset_timer}.
[ "${ACTION}" = "released" ] || exit 0

timer="$(uci -q get Quicksetup.default.reset_timer)"
min="$(uci -q get Quicksetup.default.min_reboot)"
case "$timer" in
	''|*[!0-9]*) timer=15 ;;
esac
[ "$min" = "1" ] || timer=5

logger -t hosam "reset button released after ${SEEN:-0}s (format threshold ${timer}s)"
if [ "${SEEN:-0}" -lt 1 ]; then
	sync
	reboot
elif [ "${SEEN:-0}" -ge "$timer" ]; then
	jffs2reset -y && reboot &
fi
exit 0
