-- Adventure Guide's, not upstream's. Decides whether this copy of LFGModern runs.
-- Loads straight after Compat.lua (see GroupFinder.xml), before Core.lua takes its
-- copy of ns.Compat.IsForever.
--
-- A standalone LFGModern enabled as well would wrap the same game functions, own
-- the same slash command and share LFGModernDB. So when it is there this copy
-- stands down: IsForever answers false, and every upstream handler returns early.

local _, ns = ...

local STANDALONE = "LFGModern"

local function StandaloneLoaded()
	return C_AddOns ~= nil and C_AddOns.IsAddOnLoaded(STANDALONE) and true or false
end

-- GetAddOnInfo's fourth return is whether the addon can load: installed, enabled
-- and not out of date.
local function LoadableFromInfo(ok, ...)
	return ok and select(4, ...) and true or false
end

-- Installed and enabled but not loaded yet: the usual case, since addons without
-- dependencies load in folder order and ours sorts first. Older clients raise for
-- an addon that is not installed. This is not a protected call, so pcall is safe.
local function StandaloneLoadable()
	if C_AddOns == nil or C_AddOns.GetAddOnInfo == nil then
		return false
	end
	return LoadableFromInfo(pcall(C_AddOns.GetAddOnInfo, STANDALONE))
end

local loadedFirst = StandaloneLoaded()

local agc = { standingDown = loadedFirst or StandaloneLoadable() }
ns.agc = agc

if loadedFirst then
	-- Our SlashCommands.lua and our saved variables are about to replace these.
	-- agc/Export.lua puts them back.
	agc.theirSlash = SlashCmdList.LFGMODERN
	agc.theirDB = LFGModernDB
end

if agc.standingDown then
	ns.Compat.IsForever = function()
		return false
	end
end
