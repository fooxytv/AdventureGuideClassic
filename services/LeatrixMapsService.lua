--[[
Copyright (C) 2023 FooxyTV (simon@fooxy.tv)
All rights reserved.

Programming by: FooxyTV
]]
select(2, ...).SetupGlobalFacade()

LeatrixMapsService = {}

--[[
	Forever ships no dungeon maps, and Leatrix Maps draws them. It has no public
	API, so this asks through its slash command: "/ltm dun <word>" previews the
	first dungeon whose name contains the word, and falls through to the next
	dungeon in its list when none does. So every word here has to be one that
	matches, which is why the list is spelled out rather than derived.
]]
local ADDON = "Leatrix_Maps"

--[[
	Keyed by our instance name; the word is matched against its English dungeon
	names, which it uses in every locale. Its list runs Ragefire Chasm, The
	Deadmines, ... in level order, then the raids, then Forever's dungeons, and the
	first name containing the word wins, so a word must not appear in any name
	before its own ("temple" finds Atal'Hakkar, "ruins" finds Ahn'Qiraj). One word
	only: it splits the command on spaces. A number is taken as a list index.
]]
local SEARCH_WORDS = {
	["Ragefire Chasm"] = "ragefire",
	["The Deadmines"] = "deadmines",
	["Wailing Caverns"] = "wailing",
	["Shadowfang Keep"] = "shadowfang",
	["Stormwind Stockade"] = "stockade",
	["Blackfathom Deeps"] = "blackfathom",
	["Gnomeregan"] = "gnomeregan",
	["Razorfen Kraul"] = "kraul",
	["Scarlet Monastery"] = "scarlet",
	["Razorfen Downs"] = "downs",
	["Uldaman"] = "uldaman",
	["Zul'Farrak"] = "zul'farrak",
	["Maraudon"] = "maraudon",
	["The Temple of Atal'hakkar"] = "atal'hakkar",
	["Blackrock Depths"] = "depths",
	["Blackrock Spire"] = "spire",
	["Molten Core"] = "molten",
	["Blackwing Lair"] = "blackwing",
	["Dire Maul"] = "dire",
	["Scholomance"] = "scholomance",
	["Stratholme"] = "stratholme",
	["Zul'Gurub"] = "zul'gurub",
	["Onyxia's Lair"] = "onyxia",
	["Ruins of Ahn'Qiraj"] = "ahn'qiraj",
	-- No word reaches it: "temple" and "ahn'qiraj" both stop at an earlier entry.
	["Temple of Ahn'Qiraj"] = "25",
	["Naxxramas"] = "naxxramas",
	["City of Dalaran"] = "dalaran",
	["Excavation Site: Wetlands"] = "wetlands",
	["Ruins of Lordaeron"] = "lordaeron",
	["The Hall of Thanes"] = "thanes",
	["The Drowned City"] = "drowned",
	["Krol'dok Stronghold"] = "krol'dok",
	["Alcaz Prison"] = "alcaz",
	["Blackmaw Hold"] = "blackmaw",
	["The Shaper's Terrace"] = "shaper",
}

-- The version dungeon maps arrived in; before it "dun" is an invalid command.
local MIN_VERSION = { 1, 60, 27 }

-- Maps added after that. Before its version the word matches nothing and Leatrix
-- falls through to whichever map is next, so it is refused rather than sent.
local SINCE_VERSION = {
	["Blackmaw Hold"] = { 1, 60, 33 },
}

-- unsupported: any client but Forever, where our own tiles are the only maps.
local MESSAGES = {
	unsupported = "There is no map for this instance.",
	missing = "Install Leatrix Maps to see this dungeon's map.",
	outdated = "Update Leatrix Maps to see this dungeon's map.",
	disabled = "Turn on \"Show dungeon maps\" in Leatrix Maps to see this dungeon's map.",
	nomap = "There is no map for this dungeon yet.",
}

local function IsLoaded()
	return C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded(ADDON)
		and type(SlashCmdList[ADDON]) == "function"
end

-- An unreadable version is let through: better a try than a refusal on a guess.
local function IsOutdated(required)
	local version = C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version")
	local parts = { string.match(tostring(version), "^(%d+)%.(%d+)%.(%d+)") }
	for i, minimum in ipairs(required) do
		local part = tonumber(parts[i])
		if not part then return false end
		if part ~= minimum then return part < minimum end
	end
	return false
end

-- "ok" and the search word, or why not: unsupported, nomap, missing, outdated, disabled.
function LeatrixMapsService.GetStatus(instanceName)
	if not Compat.isForever then return "unsupported" end
	local word = SEARCH_WORDS[instanceName]
	if not word then return "nomap" end
	if not IsLoaded() then return "missing" end
	if IsOutdated(SINCE_VERSION[instanceName] or MIN_VERSION) then return "outdated" end
	-- Unset until its first logout, and on by default, so only "Off" means off.
	if type(LeaMapsDB) == "table" and LeaMapsDB["ShowDungeonMaps"] == "Off" then
		return "disabled"
	end
	return "ok", word
end

--[[
	Whether the map button should go to Leatrix Maps for this instance, ahead of
	our own tiles. True on Forever for every instance it has a map of, installed or
	not: our tiles are Blizzard's world map art, which Forever does not ship, so
	they would draw blank, and the status message says what to install instead.
]]
function LeatrixMapsService.Covers(instanceName)
	return Compat.isForever and SEARCH_WORDS[instanceName] ~= nil or false
end

function LeatrixMapsService.GetMessage(status)
	return MESSAGES[status] or MESSAGES.nomap
end

-- Its preview needs the world map open first, and says so rather than opening it.
local function ShowWorldMap()
	local frame = WorldMapFrame
	if not frame then return false end
	if not frame:IsShown() then
		if type(ShowUIPanel) == "function" then
			ShowUIPanel(frame)
		else
			frame:Show()
		end
	end
	return frame:IsShown() and true or false
end

-- True when the map was asked for, else false and the status that stopped it.
function LeatrixMapsService.Open(instanceName)
	local status, word = LeatrixMapsService.GetStatus(instanceName)
	if status ~= "ok" then return false, status end
	if not ShowWorldMap() then return false, "nomap" end
	SlashCmdList[ADDON]("dun " .. word)
	return true
end
