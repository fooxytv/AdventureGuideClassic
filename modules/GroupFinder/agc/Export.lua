-- Adventure Guide's, not upstream's. Loads last (see GroupFinder.xml), so the
-- whole module exists by now.
--
-- Running: adds /agcgroup next to /lfgmodern.
-- Standing down (see agc/Guard.lua): undoes the two things our files did to a
-- standalone LFGModern that loaded first, and says once why this one is off.

local addonName, ns = ...
local agc = ns.agc

if not agc.standingDown then
	_G.SLASH_LFGMODERN2 = "/agcgroup"
	return
end

-- Our SlashCommands.lua replaced its handler.
if agc.theirSlash then
	SlashCmdList.LFGMODERN = agc.theirSlash
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function(self, event, name)
	if event == "ADDON_LOADED" then
		if name == addonName then
			-- Our saved variables have just replaced its LFGModernDB.
			if agc.theirDB ~= nil then
				LFGModernDB = agc.theirDB
			end
			self:UnregisterEvent("ADDON_LOADED")
		end
	elseif event == "PLAYER_LOGIN" then
		print("Adventure Guide: Group Finder is off because LFGModern is enabled. Disable one of them.")
		self:UnregisterEvent("PLAYER_LOGIN")
	end
end)
