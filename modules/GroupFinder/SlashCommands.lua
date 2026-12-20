-- /lfgmodern        opens or closes the window
-- /lfgmodern stock  opens Blizzard's own window instead (it has the Who list)
-- /lfgmodern reset  docks the window again after it has been dragged somewhere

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
	else
		ns.Toggle()
	end
end
