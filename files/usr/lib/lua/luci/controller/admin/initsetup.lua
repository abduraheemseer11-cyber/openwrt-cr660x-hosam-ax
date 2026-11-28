module("luci.controller.admin.initsetup", package.seeall)

function index()
	-- Quicksetup: landing cards (no selectedMode) or the 4-tab CBI wizard
	local e = entry({"admin", "initsetup"}, cbi("Quicksetup"), _("Quicksetup"), 15)
	e.dependent = false
end
