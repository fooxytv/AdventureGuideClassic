-- /lfgmodern          opens or closes the window
-- /lfgmodern stock    opens Blizzard's own window instead (it has the Who list)
-- /lfgmodern reset    docks the window again after it has been dragged somewhere
-- /lfgmodern options  opens the addon's options page
-- /lfgmodern autoaccept  turns accepting invites from groups signed up to on or off
-- /lfgmodern test [n]    adds n made-up requests (8 unless said, 40 at most) to
--                        your listing, to try the list without real players

local _, ns = ...

SLASH_LFGMODERN1 = "/lfgmodern"
SlashCmdList["LFGMODERN"] = function(message)
	local command = message and message:lower() or ""
	if command:match("^%s*stock") then
		ns.OpenBlizzardWindow()
	elseif command:match("^%s*reset") then
		if not ns.UI.ResetPosition() then
			print(ns.L("ERR_NOT_IN_COMBAT", "You can't do that while in combat."))
		end
	elseif command:match("^%s*options") then
		if not ns.UI.OpenOptions() then
			-- No options page on this client: the one setting is changed here.
			local on = not ns.Options.Get("oneClickSignUp")
			ns.Options.Set("oneClickSignUp", on)
			print(("LFGModern: %s: %s"):format(ns.L("LFGMODERN_ONE_CLICK", "Sign up with one click"),
				on and ns.L("ENABLED", "Enabled") or ns.L("DISABLED", "Disabled")))
		end
	elseif command:match("^%s*autoaccept") then
		local on = not ns.Options.Get("autoAcceptInvites")
		ns.Options.Set("autoAcceptInvites", on)
		print(("LFGModern: %s: %s"):format(ns.L("LFGMODERN_AUTO_ACCEPT", "Accept invites from groups I signed up to"),
			on and ns.L("ENABLED", "Enabled") or ns.L("DISABLED", "Disabled")))
	elseif command:match("^%s*test") then
		local added = ns.UI.AddTestRequests(command:match("^%s*test%s+(%d+)"))
		if added then
			print(ns.L("LFGMODERN_TEST_ADDED",
				"LFGModern: added %d made-up requests to your list. They are not real players, so inviting one fails."):format(added))
		else
			print(ns.L("LFGMODERN_TEST_NEEDS_LISTING",
				"LFGModern: list a group first, then /lfgmodern test adds made-up requests to it."))
		end
	else
		ns.Toggle()
	end
end
