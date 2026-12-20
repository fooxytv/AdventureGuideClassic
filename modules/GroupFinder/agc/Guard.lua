-- Adventure Guide's, not upstream's. Decides whether this copy of LFGModern runs.
-- Loads straight after Compat.lua (see GroupFinder.xml), before Core.lua takes its
-- copy of ns.Compat.IsForever.
--
-- A standalone LFGModern enabled as well would wrap the same game functions, own
-- the same slash command and share LFGModernDB. So when it is there this copy
-- stands down: IsForever answers false, and every upstream handler returns early.

local ownName, ns = ...

local STANDALONE = "LFGModern"

-- The standalone copy is found by folder name, and also by its TOC title: a GitHub
-- zip unpacks as "LFGModern-role-filter", and then the folder name matches nothing.
-- Never our own folder. GetAddOnInfo's fourth return is whether the addon can load:
-- installed, enabled and not out of date. Older clients raise for an addon that is
-- not installed. These are not protected calls, so pcall is safe.
local function IsLoaded(name)
	return C_AddOns.IsAddOnLoaded ~= nil and C_AddOns.IsAddOnLoaded(name) and true or false
end

local function Plain(title)
	return (tostring(title or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- Returns loaded, loadable for the standalone copy, whichever folder it is in.
local function FindStandalone()
	if C_AddOns == nil or C_AddOns.GetAddOnInfo == nil then
		return false, false
	end
	if ownName ~= STANDALONE then
		local ok, name, _, _, loadable = pcall(C_AddOns.GetAddOnInfo, STANDALONE)
		if ok and name ~= nil then
			return IsLoaded(STANDALONE), loadable and true or false
		end
	end
	if C_AddOns.GetNumAddOns ~= nil then
		local okCount, count = pcall(C_AddOns.GetNumAddOns)
		for index = 1, okCount and tonumber(count) or 0 do
			local ok, name, title, _, loadable = pcall(C_AddOns.GetAddOnInfo, index)
			if ok and name ~= nil and name ~= ownName and Plain(title) == STANDALONE then
				return IsLoaded(name), loadable and true or false
			end
		end
	end
	return false, false
end

-- Loaded first, or installed and enabled but not loaded yet: the usual case, since
-- addons without dependencies load in folder order and ours sorts first.
local loadedFirst, loadable = FindStandalone()

local agc = { standingDown = loadedFirst or loadable }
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
