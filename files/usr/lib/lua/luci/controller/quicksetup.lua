-- LuCI (23.05, luci-compat) controller for the "Quicksetup" page.
-- Status (the dashboard) sits at menu order 10 and System at 20, so order 15
-- places Quicksetup directly below the dashboard in the sidebar.
module("luci.controller.quicksetup", package.seeall)

function index()
	local fs = require "nixio.fs"

	if not fs.access("/etc/config/Quicksetup") then
		return
	end

	entry({"admin", "quicksetup"}, firstchild(), _("Quicksetup"), 15).dependent = false
	entry({"admin", "quicksetup", "settings"}, cbi("quicksetup/main"), _("Quicksetup"), 1)
end
