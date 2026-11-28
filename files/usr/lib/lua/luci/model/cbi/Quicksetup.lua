-- hosam.AX Quicksetup wizard (LuCI CBI, requires luci-compat)
local http = require "luci.http"
local sys  = require "luci.sys"
local fs   = require "nixio.fs"
local uci  = require("luci.model.uci").cursor()
local disp = require "luci.dispatcher"

local LANDING = disp.build_url("admin", "initsetup")

local MODES = {
	pppoe_dial  = { title = "PPPoE Dial-up", color = "#fa5252", grad = "#ff6b6b,#fa5252", tab = "wansetup",
		desc = "Router mode: dial PPPoE on the WAN port and share the connection." },
	owifi_Vlan  = { title = "Access Point", color = "#37b24d", grad = "#51cf66,#37b24d", tab = "wifisetup",
		desc = "Layer-2 access point bridged to the LAN, with optional VLAN and guest SSIDs." },
	sender_wds  = { title = "WDS Bridge", color = "#1c7ed6", grad = "#339af0,#1c7ed6", tab = "wifisetup",
		desc = "Wireless distribution system link (sender or receiver) on 5 GHz." },
	sender_mesh = { title = "MESH System", color = "#ae3ec9", grad = "#da77f2,#ae3ec9", tab = "wifisetup",
		desc = "802.11s mesh node on 5 GHz bridged to the LAN." },
}

local sel = http.formvalue("selectedMode")
local want_tab = http.formvalue("tab")

---------------------------------------------------------------------------
-- Landing screen
---------------------------------------------------------------------------
if not sel or not MODES[sel] then
	local f = SimpleForm("qs_landing")
	f.template = "hosam/quicksetup_landing"
	f.reset = false
	f.submit = false
	return f
end

---------------------------------------------------------------------------
-- Make sure /etc/config/Quicksetup and its 'default' section exist
---------------------------------------------------------------------------
if not fs.access("/etc/config/Quicksetup") then
	fs.writefile("/etc/config/Quicksetup", "")
end
if not uci:get("Quicksetup", "default") then
	uci:section("Quicksetup", "settings", "default", {})
	uci:save("Quicksetup")
	uci:commit("Quicksetup")
end

local function esc(s)
	return (tostring(s or ""):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"):gsub('"', "&quot;"))
end

local function banner(mode)
	local d = MODES[mode] or MODES.owifi_Vlan
	return string.format(
		'<div style="border-radius:12px;padding:14px 18px;color:#fff;font-weight:700;' ..
		'background:linear-gradient(135deg,%s);margin:4px 0 10px 0">%s</div>',
		d.grad, esc(d.title))
end

local function current_mode()
	local c = require("luci.model.uci").cursor()
	local v = c:get("Quicksetup", "default", "set_Settings")
	if v and MODES[v] then return v end
	return sel
end

-- Picking a card on the landing screen stores the mode (GET only; the network
-- itself is only touched later by "Save & Apply").
if http.getenv("REQUEST_METHOD") == "GET" and
		uci:get("Quicksetup", "default", "set_Settings") ~= sel then
	uci:set("Quicksetup", "default", "set_Settings", sel)
	uci:save("Quicksetup")
	uci:commit("Quicksetup")
end

---------------------------------------------------------------------------
-- Map
---------------------------------------------------------------------------
m = Map("Quicksetup", translate("Quicksetup"))
m.redirect = nil

local s = m:section(NamedSection, "default", "settings")
s.addremove = false
s.anonymous = true

s:tab("modesetup", translate("Current Mode"))
s:tab("wansetup",  translate("WAN Settings"))
s:tab("wifisetup", translate("Wireless Settings"))
s:tab("lansetup",  translate("More Settings"))

local function T(tab, class, name, title, desc)
	return s:taboption(tab, class, name, title, desc)
end

---------------------------------------------------------------------------
-- Tab 1: Current Mode
---------------------------------------------------------------------------
local cm = T("modesetup", DummyValue, "current_mode_display", translate("Current Mode"))
cm.rawhtml = true
function cm.cfgvalue(self, section)
	local mode = current_mode()
	local d = MODES[mode]
	local btn_tab = (mode == "pppoe_dial") and "wansetup" or "wifisetup"
	local btn_lbl = (mode == "pppoe_dial") and "WAN Settings" or "Wireless Settings"
	local btn_url = string.format("%s?selectedMode=%s&tab=%s", LANDING, mode, btn_tab)
	return string.format(
		'<div style="display:flex;flex-wrap:wrap;align-items:center;gap:12px">' ..
		'<span style="background:%s;color:#fff;border-radius:999px;padding:6px 16px;font-weight:700">%s</span>' ..
		'<span style="opacity:.8">%s</span></div>' ..
		'<div style="margin-top:12px;display:flex;gap:10px;flex-wrap:wrap">' ..
		'<a class="cbi-button cbi-button-action" href="%s">⚙️ Go to %s</a>' ..
		'<a class="cbi-button cbi-button-negative" style="background:#e03131;border-color:#e03131;color:#fff" ' ..
		'href="%s">↻ Change Mode</a></div>',
		d.color, esc(d.title), esc(d.desc), esc(btn_url), esc(btn_lbl), esc(LANDING))
end

local ss = T("modesetup", ListValue, "set_Settings", translate("Operation Mode"))
ss:value("pppoe_dial",  "PPPoE Dial-up")
ss:value("owifi_Vlan",  "Access Point")
ss:value("sender_wds",  "WDS")
ss:value("sender_mesh", "MESH")
ss.default = "owifi_Vlan"
ss.rmempty = false

---------------------------------------------------------------------------
-- Tab 2: WAN Settings (PPPoE)
---------------------------------------------------------------------------
local wb = T("wansetup", DummyValue, "wan_banner", " ")
wb.rawhtml = true
wb:depends("set_Settings", "pppoe_dial")
function wb.cfgvalue() return banner("pppoe_dial") end

local wi = T("wansetup", ListValue, "wan_interface", translate("WAN Interface"))
wi:depends("set_Settings", "pppoe_dial")
wi.default = "wan"
for _, dev in ipairs(sys.net.devices()) do
	if dev ~= "lo" and not dev:match("^br%-") and not dev:match("^wlan") and not dev:match("^phy") then
		wi:value(dev)
	end
end

local pu = T("wansetup", Value, "wan_pppoe_user", translate("PPPoE Username"))
pu:depends("set_Settings", "pppoe_dial")

local pp = T("wansetup", Value, "wan_pppoe_pass", translate("PPPoE Password"))
pp:depends("set_Settings", "pppoe_dial")
pp.password = true

local wd = T("wansetup", DynamicList, "wan_dns", translate("DNS Servers"))
wd:depends("set_Settings", "pppoe_dial")
wd.default = { "8.8.8.8", "1.1.1.1" }
wd.datatype = "ipaddr"

local v6 = T("wansetup", Flag, "ipv6", translate("IPv6"))
v6:depends("set_Settings", "pppoe_dial")
v6.default = "0"
v6.rmempty = false

local ld = T("wansetup", Flag, "lan_dhcp", translate("Disable DHCP Server"))
ld:depends("set_Settings", "pppoe_dial")
ld.default = "0"
ld.rmempty = false

---------------------------------------------------------------------------
-- Tab 3: Wireless Settings
---------------------------------------------------------------------------
local wf = T("wifisetup", DummyValue, "wifi_banner", " ")
wf.rawhtml = true
function wf.cfgvalue()
	return '<div style="opacity:.75;margin-bottom:6px">All rights reserved to Al-Hussam Office 2022</div>' .. banner(current_mode())
end

local ip = T("wifisetup", Value, "lan_ipaddr", translate("IPv4 address"))
ip.datatype = "ip4addr"
ip.default = "192.168.1.20"
ip.rmempty = false

local nm = T("wifisetup", Value, "lan_netmask", translate("IPv4 netmask"))
nm.datatype = "ip4addr"
nm.default = "255.255.255.0"
nm.rmempty = false

local ws = T("wifisetup", Value, "wifi_ssid", translate("SSID"))
ws.datatype = "rangelength(1,32)"

local c0 = T("wifisetup", ListValue, "radio0_channel", translate("2.4 GHz Channel"))
c0:value("auto", "auto")
for i = 1, 11 do c0:value(tostring(i), tostring(i)) end
c0.default = "5"

local c1 = T("wifisetup", ListValue, "radio1_channel", translate("5 GHz Channel"))
c1:value("auto", "auto")
for _, ch in ipairs({ 36, 40, 44, 48, 52, 56, 60, 64, 100, 104, 108, 112, 116, 132, 136, 140,
		149, 153, 157, 161, 165 }) do
	c1:value(tostring(ch), tostring(ch))
end
c1.default = "116"

local ng = T("wifisetup", ListValue, "num_guest_ssids", translate("Guest SSIDs"),
	"سيتم إنشاء نقاط بث إضافية على الترددين 2.4 / ستستخدم نفس كلمة مرور الشبكة الرئيسية (إذا تم تعيينها) ولكن بأسماء منفصلة .")
ng:value("0", "0 - لا يوجد")
ng:value("1", "1")
ng:value("2", "2")
ng:value("3", "3")
ng.default = "0"

local kf = T("wifisetup", Flag, "wifi_key_nVlan", translate("Wifi-Password Protection"))
kf.default = "0"
kf.rmempty = false

local wk = T("wifisetup", Value, "wifi_key", translate("Wifi-Password"))
wk:depends("wifi_key_nVlan", "1")
wk.password = true
wk.datatype = "wpakey"

-- WDS ---------------------------------------------------------------
local wt = T("wifisetup", ListValue, "wds_type", translate("WDS Type"))
wt:depends("set_Settings", "sender_wds")
wt:value("Sendvlan", "Sender")
wt:value("Resndvlan", "Receiver")
wt.default = "Sendvlan"

local wo = T("wifisetup", Value, "ssid_wds_out", translate("WDS SSID (Sender)"))
wo:depends({ set_Settings = "sender_wds", wds_type = "Sendvlan" })
wo.datatype = "rangelength(1,32)"

local wn = T("wifisetup", Value, "ssid_wds_in", translate("WDS SSID (Receiver)"))
wn:depends({ set_Settings = "sender_wds", wds_type = "Resndvlan" })
wn.datatype = "rangelength(1,32)"

local wh = T("wifisetup", ListValue, "wds_sender_hide_or", translate("WDS Link Security"))
wh:depends("set_Settings", "sender_wds")
wh:value("hideSendvlan", "Hide")
wh:value("passResndvlan", "Password")
wh.default = "hideSendvlan"

local wsk = T("wifisetup", Value, "sender_key", translate("WDS Password"))
wsk:depends({ set_Settings = "sender_wds", wds_sender_hide_or = "passResndvlan" })
wsk.password = true
wsk.datatype = "wpakey"

local wv = T("wifisetup", ListValue, "sender_Vlan", translate("WDS VLAN"))
wv:depends("set_Settings", "sender_wds")
wv:value("Nvlan", "Without VLAN")
wv:value("Wvlan", "With VLAN")
wv.default = "Nvlan"

local wvi = T("wifisetup", Value, "sender_wifi_Vlan", translate("WDS VLAN ID"))
wvi:depends({ set_Settings = "sender_wds", sender_Vlan = "Wvlan" })
wvi.datatype = "range(1,4094)"

-- MESH --------------------------------------------------------------
local mi = T("wifisetup", Value, "Mesh_wifi_ssid", translate("Mesh ID"))
mi:depends("set_Settings", "sender_mesh")
mi.datatype = "rangelength(1,32)"

local mh = T("wifisetup", ListValue, "mesh_sender_hide_or", translate("Mesh Security"))
mh:depends("set_Settings", "sender_mesh")
mh:value("hideSendmesh", "None")
mh:value("passResndmesh", "Password")
mh.default = "hideSendmesh"

local mk = T("wifisetup", Value, "mesh_key", translate("Mesh Password"))
mk:depends({ set_Settings = "sender_mesh", mesh_sender_hide_or = "passResndmesh" })
mk.password = true
mk.datatype = "wpakey"

local mv = T("wifisetup", ListValue, "mesh_Vlan", translate("Mesh VLAN"))
mv:depends("set_Settings", "sender_mesh")
mv:value("mNvlan", "Without VLAN")
mv:value("mWvlan", "With VLAN")
mv.default = "mNvlan"

local mvi = T("wifisetup", Value, "mesh_wifi_Vlan", translate("Mesh VLAN ID"))
mvi:depends({ set_Settings = "sender_mesh", mesh_Vlan = "mWvlan" })
mvi.datatype = "range(1,4094)"

-- Access point VLAN -------------------------------------------------
local fv = T("wifisetup", Flag, "wifi_flag_Vlan", translate("Add VLAN"))
fv:depends("set_Settings", "owifi_Vlan")
fv.default = "0"
fv.rmempty = false

local vi = T("wifisetup", Value, "wifi_Vlan", translate("VLAN ID"))
vi:depends({ set_Settings = "owifi_Vlan", wifi_flag_Vlan = "1" })
vi.datatype = "range(1,4094)"

local vh = T("wifisetup", Flag, "Vlan_normal_pass", translate("Hide"))
vh:depends("set_Settings", "owifi_Vlan")
vh.default = "0"
vh.rmempty = false

local vk = T("wifisetup", Value, "Vlan_normal_key", translate("VLAN Password"))
vk:depends({ set_Settings = "owifi_Vlan", Vlan_normal_pass = "1" })
vk.password = true
vk.datatype = "wpakey"

---------------------------------------------------------------------------
-- Tab 4: More Settings
---------------------------------------------------------------------------
local nr = T("lansetup", Flag, "n_reset", translate("Theft Protection"),
	translate("Disable the physical reset-button handler (/etc/rc.button/reset)."))
nr.default = "0"
nr.rmempty = false

local mr = T("lansetup", Flag, "min_reboot", translate("Scheduled Format"),
	translate("Hold the reset button for the timer below to format; a short press reboots."))
mr.default = "1"
mr.rmempty = false

local rt = T("lansetup", Value, "reset_timer", translate("Format Timer (seconds)"))
rt.default = "15"
rt.datatype = "range(1,60)"

local rp = T("lansetup", Value, "root_password", translate("Set Router Password"))
rp.password = true
rp.rmempty = true

---------------------------------------------------------------------------
-- Jump to the requested tab (?tab=...)
---------------------------------------------------------------------------
local js = T("modesetup", DummyValue, "tab_jump", " ")
js.rawhtml = true
function js.cfgvalue()
	local t = (want_tab or ""):gsub("[^%w_]", "")
	if t == "" then return "" end
	return string.format([[<script type="text/javascript">
window.addEventListener('load', function () {
	setTimeout(function () {
		var li = document.querySelector('[data-tab="%s"]') ||
			document.querySelector('[id$=".%s"].cbi-tab, [id$=".%s"].cbi-tab-disabled');
		var a = li && (li.querySelector('a') || li);
		if (a) a.click();
	}, 50);
});
</script>]], t, t, t)
end

---------------------------------------------------------------------------
-- Hook: apply configuration after "Save & Apply"
---------------------------------------------------------------------------
function m.on_after_commit(self)
	local u = require("luci.model.uci").cursor()
	local pw = u:get("Quicksetup", "default", "root_password")
	if pw and #pw > 0 then
		sys.user.setpasswd("root", pw)
		u:delete("Quicksetup", "default", "root_password")
		u:commit("Quicksetup")
	end
	sys.call("/usr/lib/hosam/quicksetup-apply.sh >/tmp/quicksetup-apply.log 2>&1 &")
end

return m
