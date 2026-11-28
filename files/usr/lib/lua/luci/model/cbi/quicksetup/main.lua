-- Quicksetup CBI model (OpenWrt 23.05 / luci-compat).
-- Edits /etc/config/Quicksetup and, after "Save & Apply" commits it, pushes the
-- values into network.lan.ipaddr, network.lan.netmask and wireless.radio1.channel.
local uci = require "luci.model.uci"
local sys = require "luci.sys"

local m, s, o

local function valid_ip4(v)
	if type(v) ~= "string" then
		return false
	end
	local a, b, c, d = v:match("^(%d+)%.(%d+)%.(%d+)%.(%d+)$")
	if not a then
		return false
	end
	for _, n in ipairs({ a, b, c, d }) do
		if tonumber(n) > 255 then
			return false
		end
	end
	return true
end

m = Map("Quicksetup", translate("Quicksetup"),
	translate("Quick access-point settings. Saving applies the LAN address and netmask to the " ..
		"network configuration and the channel to the 5 GHz radio (radio1), then reloads " ..
		"network and Wi-Fi. If you change the IP address you must reconnect to the new address."))

s = m:section(NamedSection, "main", "quicksetup", translate("Access point"))
s.addremove = false

o = s:option(Value, "lan_ipaddr", translate("LAN IPv4 address"))
o.datatype = "ip4addr"
o.placeholder = "192.168.1.20"
o.rmempty = false

o = s:option(Value, "lan_netmask", translate("LAN IPv4 netmask"))
o.datatype = "ip4addr"
o.placeholder = "255.255.255.0"
o.rmempty = false

o = s:option(ListValue, "ghz_channel", translate("5 GHz channel (radio1)"))
for _, ch in ipairs({ 36, 40, 44, 48, 52, 56, 60, 64, 100, 104, 108, 112, 116, 120, 124,
		128, 132, 136, 140, 144, 149, 153, 157, 161, 165 }) do
	o:value(tostring(ch))
end
o.default = "56"
o.rmempty = false

-- Runs after Save & Apply has committed /etc/config/Quicksetup.
function m.on_after_commit(self)
	local c = uci.cursor()
	local ip   = c:get("Quicksetup", "main", "lan_ipaddr")
	local mask = c:get("Quicksetup", "main", "lan_netmask")
	local chan = tonumber(c:get("Quicksetup", "main", "ghz_channel"))

	local changed = false

	if valid_ip4(ip) and valid_ip4(mask) and c:get("network", "lan") then
		c:set("network", "lan", "ipaddr", ip)
		c:set("network", "lan", "netmask", mask)
		c:save("network")
		c:commit("network")
		changed = true
	end

	if chan and c:get("wireless", "radio1") then
		c:set("wireless", "radio1", "channel", tostring(chan))
		c:save("wireless")
		c:commit("wireless")
		changed = true
	end

	if changed then
		-- Detached and delayed so the HTTP response is delivered before the
		-- network (possibly the very address being browsed) is restarted.
		sys.call("(sleep 3; /etc/init.d/network reload; sleep 5; /sbin/wifi reload) >/dev/null 2>&1 &")
	end
end

return m
