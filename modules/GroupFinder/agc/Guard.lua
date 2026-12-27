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
-- Never our own folder. Older clients raise for an addon that is not installed.
-- These are not protected calls, so pcall is safe.
--
-- Our TOCs name LFGModern in OptionalDeps, so an enabled copy in its own folder has
-- loaded by the time this runs, and "loaded" settles it. A copy in a renamed folder
-- has not: OptionalDeps goes by folder name, addons otherwise load in folder order
-- and ours sorts first. For that one "will it load" has to be worked out, and most
-- of the API answers for the account, not for the character logged in.
--
-- Recorded in game on Forever (interface 16001), with LFGModern unticked for this
-- character, ticked on others, and not loaded:
--     C_AddOns.GetAddOnInfo("LFGModern")                           loadable true, reason ""
--     C_AddOns.GetAddOnEnableState("LFGModern")                    1  (some characters)
--     C_AddOns.GetAddOnEnableState("LFGModern", UnitName("player")) 2  (wrong)
--     C_AddOns.GetAddOnEnableState("LFGModern", UnitGUID("player")) 0  (right)
--     C_AddOns.IsAddOnLoadable("LFGModern")                        true
--     C_AddOns.IsAddOnLoadable("LFGModern", UnitName("player"))    true
--     C_AddOns.IsAddOnLoadable("LFGModern", UnitGUID("player"))    false (right)
-- So only the GUID gets a per-character answer, and a character name is worse than
-- no character at all. Standing down on loadable alone, and then on the state asked
-- by name, each left the player with no group finder for an addon that never loaded.
--
-- "Will load" therefore needs all of:
--   GetAddOnInfo's loadable: installed and not out of date. A ticked addon whose
--     reason is MISSING, INTERFACE_VERSION or DEP_MISSING never loads.
--   GetAddOnEnableState(name, guid) above 0: ticked for this character.
--   IsAddOnLoadable(name, guid) true, where the client has it.
-- An answer the client cannot give is left out rather than guessed.
local function IsLoaded(name)
	return C_AddOns.IsAddOnLoaded ~= nil and C_AddOns.IsAddOnLoaded(name) and true or false
end

local function Plain(title)
	return (tostring(title or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- UnitGUID and the old GetAddOnEnableState are read through _G because upstream's
-- .luacheckrc, which we do not edit, does not list them.

-- The logged-in character's GUID, or nil while the client does not know it yet.
local function PlayerGUID()
	local guid = _G.UnitGUID ~= nil and _G.UnitGUID("player") or nil
	if type(guid) ~= "string" or guid == "" then
		return nil
	end
	return guid
end

-- The logged-in character's name, or nil while the client does not know it yet.
-- Only for the old global GetAddOnEnableState, which predates GUIDs.
local function PlayerName()
	local name = UnitName ~= nil and UnitName("player") or nil
	if type(name) ~= "string" or name == "" or name == _G.UNKNOWNOBJECT then
		return nil
	end
	return name
end

-- The addon's enable state for this character: 0 off, 2 on, or nil when the client
-- cannot say. With no character to ask about the question becomes "for anyone",
-- where 1 means some characters; that counts as ticked, since two copies running
-- is worse than none. The old global takes the character first.
local function EnableState(name, guid)
	local ok, state
	if C_AddOns.GetAddOnEnableState ~= nil then
		-- The GUID or nothing. Never the name: see above.
		ok, state = pcall(C_AddOns.GetAddOnEnableState, name, guid)
	elseif _G.GetAddOnEnableState ~= nil then
		ok, state = pcall(_G.GetAddOnEnableState, PlayerName(), name)
	end
	if ok and type(state) == "number" then
		return state
	end
	return nil
end

-- IsAddOnLoadable for this character: true, false, or nil when there is no GUID, no
-- such function, or it raises or answers something other than a boolean.
local function LoadableForCharacter(name, guid)
	if guid == nil or C_AddOns.IsAddOnLoadable == nil then
		return nil
	end
	local ok, loadable = pcall(C_AddOns.IsAddOnLoadable, name, guid)
	if ok and type(loadable) == "boolean" then
		return loadable
	end
	return nil
end

-- Everything read about the standalone copy in folder `name`, kept on ns.agc.saw so
-- that a wrong decision can be diagnosed from what /agcgroup prints (agc/Export.lua).
-- matched is how the folder was found: "folder" by its name, "title" by its TOC title.
-- guid is whether the GUID was known, never the GUID itself.
local function Look(name, matched, loadable, reason)
	local guid = PlayerGUID()
	local saw = {
		name = name,
		matched = matched,
		loaded = IsLoaded(name),
		loadable = loadable and true or false,
		reason = reason,
		guid = guid ~= nil,
		state = EnableState(name, guid),
		charLoadable = LoadableForCharacter(name, guid),
	}
	-- Not loaded yet, but going to be. state and charLoadable only count when the
	-- client gave them; with neither, loadable decides by itself as it used to.
	saw.willLoad = saw.loadable
		and (saw.state == nil or saw.state > 0)
		and saw.charLoadable ~= false
	return saw
end

-- Returns what Look saw of the standalone copy, whichever folder it is in, or nil
-- when it is not installed.
local function FindStandalone()
	if C_AddOns == nil or C_AddOns.GetAddOnInfo == nil then
		return nil
	end
	if ownName ~= STANDALONE then
		local ok, name, _, _, loadable, reason = pcall(C_AddOns.GetAddOnInfo, STANDALONE)
		if ok and name ~= nil then
			return Look(STANDALONE, "folder", loadable, reason)
		end
	end
	if C_AddOns.GetNumAddOns ~= nil then
		local okCount, count = pcall(C_AddOns.GetNumAddOns)
		for index = 1, okCount and tonumber(count) or 0 do
			local ok, name, title, _, loadable, reason = pcall(C_AddOns.GetAddOnInfo, index)
			if ok and name ~= nil and name ~= ownName and Plain(title) == STANDALONE then
				return Look(name, "title", loadable, reason)
			end
		end
	end
	return nil
end

-- Loaded first, or not loaded yet but ticked for this character and able to load.
local saw = FindStandalone()
local loadedFirst = saw ~= nil and saw.loaded
local willLoad = saw ~= nil and saw.willLoad

local agc = { standingDown = loadedFirst or willLoad, saw = saw }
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
