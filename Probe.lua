--[[
Copyright (C) 2023 FooxyTV (simon@fooxy.tv)
All rights reserved.

Programming by: FooxyTV
]]
select(2, ...).SetupGlobalFacade()

--[[
	Client diagnostic, /agcprobe.

	Written for the Forever port: a handful of things about that client cannot be
	settled from outside the game -- which .toc it loads, whether the Encounter
	Journal functions answer, and which instances it actually has. This prints all of
	it in one go so a single login settles them.
]]

local function Line(label, value)
	print("  |cffffd100" .. label .. ":|r", tostring(value))
end

local function Header(text)
	print("|cffff9900[AGC]|r |cffffffff" .. text .. "|r")
end

local function DescribeToc()
	if not (C_AddOns and C_AddOns.GetAddOnMetadata) then return "unknown" end
	return C_AddOns.GetAddOnMetadata(addonName, "X-TocFlavor") or "untagged"
end

--[[
	Reads the journal, then wakes it up and reads it again.

	Blizzard's UI calls C_EncounterJournal.OnOpen() when the frame is shown. That UI
	does not load on Forever, so on a first read the journal is cold and reports
	nothing. This shows both states so it is clear which one we are looking at, and
	rechecks a few seconds later because the data may come from the server.
]]
local function CountInstances()
	local dungeons, raids, sample = 0, 0, { }
	for _, kind in ipairs({ { false, "dungeon" }, { true, "raid" } }) do
		local isRaid = kind[1]
		for index = 1, 250 do
			local ok, instanceID, name = pcall(EJ_GetInstanceByIndex, index, isRaid)
			if not ok or not instanceID then break end
			if isRaid then raids = raids + 1 else dungeons = dungeons + 1 end
			if #sample < 40 then
				table.insert(sample, tostring(instanceID) .. ":" .. tostring(name))
			end
		end
	end
	return dungeons, raids, sample
end

local function ReportJournal(label)
	local numTiers = "n/a"
	if type(EJ_GetNumTiers) == "function" then
		local ok, tiers = pcall(EJ_GetNumTiers)
		numTiers = ok and tostring(tiers) or ("error: " .. tostring(tiers))
	end
	local dungeons, raids, sample = CountInstances()
	Line(label .. "EJ_GetNumTiers()", numTiers)
	Line(label .. "dungeons / raids", dungeons .. " / " .. raids)
	if #sample > 0 then
		print("    " .. table.concat(sample, ", "))
	end
	return dungeons + raids
end

local function ProbeJournal()
	Line("C_EncounterJournal", C_EncounterJournal and "present" or "absent")
	if type(EJ_GetInstanceByIndex) ~= "function" then
		Line("EJ_GetInstanceByIndex", "absent")
		return
	end

	ReportJournal("")

	if C_EncounterJournal and C_EncounterJournal.InstanceHasLoot then
		local gotFirst, firstID = pcall(EJ_GetInstanceByIndex, 1, false)
		if gotFirst and firstID then
			local ok, hasLoot = pcall(C_EncounterJournal.InstanceHasLoot, firstID)
			Line("InstanceHasLoot(" .. tostring(firstID) .. ")",
				ok and tostring(hasLoot) or ("error: " .. tostring(hasLoot)))
		end
	end

	-- Journal data can arrive from the server, so look again shortly.
	C_Timer.After(3, function()
		Header("Encounter Journal API, 3s later")
		local later = ReportJournal("delayed: ")
		if later > 0 then
			print("  |cff00ff00The journal has data; content gating can use it.|r")
		else
			print("  |cffff5555The journal is empty on this client; the fallback list is carrying it.|r")
		end
	end)
end

--[[
	The three things Suggested Content's next reasons depend on and nobody can read
	from outside the game: raid lockouts, professions and item level. Each section says
	which of the candidate APIs exist and what they return, so one login on each client
	decides which branch Compat takes there.

	Raw reads through _G on purpose -- this is the file that asks the client directly,
	and an API that is missing has to read as "absent" rather than error.
]]
local function Presence(value)
	return value ~= nil and "present" or "absent"
end

-- An API call that may not behave on a beta client. A thrown error is reported as
-- the answer rather than ending the probe half-way: ok, then the results or the error.
local Try = pcall

local function ListSavedInstances(label)
	local ok, count = Try(_G.GetNumSavedInstances)
	if not ok then
		Line(label .. "saved instances", "error: " .. tostring(count))
		return
	end
	Line(label .. "saved instances", count)
	if type(_G.GetSavedInstanceInfo) ~= "function" then return end
	for index = 1, tonumber(count) or 0 do
		local gotInfo, name, _, reset, _, locked, _, _, isRaid = Try(_G.GetSavedInstanceInfo, index)
		if gotInfo then
			print(("    %s -- locked %s, raid %s, resets in %ss"):format(
				tostring(name), tostring(locked), tostring(isRaid), tostring(reset)))
		else
			print("    " .. index .. ": error: " .. tostring(name))
		end
	end
end

local function ProbeLockouts()
	Line("GetNumSavedInstances", Presence(_G.GetNumSavedInstances))
	Line("GetSavedInstanceInfo", Presence(_G.GetSavedInstanceInfo))
	Line("RequestRaidInfo", Presence(_G.RequestRaidInfo))
	if type(_G.GetNumSavedInstances) ~= "function" then return end
	ListSavedInstances("")
	-- The list is only fresh once the server has answered RequestRaidInfo, which
	-- arrives as UPDATE_INSTANCE_INFO. Ask, then read it again shortly.
	if type(_G.RequestRaidInfo) == "function" then
		Try(_G.RequestRaidInfo)
		C_Timer.After(3, function()
			Header("Saved instances, 3s after RequestRaidInfo")
			ListSavedInstances("delayed: ")
		end)
	end
end

local function ProbeProfessions()
	Line("GetNumSkillLines", Presence(_G.GetNumSkillLines))
	Line("GetSkillLineInfo", Presence(_G.GetSkillLineInfo))
	Line("GetProfessions", Presence(_G.GetProfessions))
	Line("GetProfessionInfo", Presence(_G.GetProfessionInfo))
	Line("C_TradeSkillUI", Presence(_G.C_TradeSkillUI))

	-- The Classic skill list: header rows ("Professions", "Secondary Skills") with
	-- the skills beneath. A collapsed header hides its rows, so a short list here
	-- may only mean a header is folded in the skills pane.
	if type(_G.GetNumSkillLines) == "function" and type(_G.GetSkillLineInfo) == "function" then
		local ok, count = Try(_G.GetNumSkillLines)
		Line("skill lines", ok and count or ("error: " .. tostring(count)))
		for index = 1, ok and (tonumber(count) or 0) or 0 do
			local gotLine, name, isHeader, _, rank, _, _, maxRank = Try(_G.GetSkillLineInfo, index)
			if gotLine and not isHeader then
				print(("    %s %s/%s"):format(tostring(name), tostring(rank), tostring(maxRank)))
			elseif not gotLine then
				print("    " .. index .. ": error: " .. tostring(name))
			end
		end
	end

	-- The mainline shape: up to six indices -- two professions, archaeology, fishing,
	-- cooking, first aid -- any of them nil, each read through GetProfessionInfo.
	if type(_G.GetProfessions) == "function" and type(_G.GetProfessionInfo) == "function" then
		local results = { Try(_G.GetProfessions) }
		if not results[1] then
			Line("GetProfessions()", "error: " .. tostring(results[2]))
		else
			local any = false
			for slot = 2, 7 do
				local index = results[slot]
				if index then
					any = true
					local gotInfo, name, _, rank, maxRank = Try(_G.GetProfessionInfo, index)
					print(gotInfo
						and ("    %s %s/%s"):format(tostring(name), tostring(rank), tostring(maxRank))
						or ("    " .. tostring(index) .. ": error: " .. tostring(name)))
				end
			end
			if not any then Line("GetProfessions()", "none") end
		end
	end
end

-- An item that exists only on Forever, from our own loot tables, so the question
-- "does item level come back for Forever's custom items" has a real subject.
local function ForeverItemID()
	for _, instance in ipairs(InstanceService.GetAllInstances()) do
		for _, encounter in ipairs(instance) do
			for _, item in ipairs(encounter.loot or { }) do
				if (item.filter or item.seasonFilter) == "forever" then return item.id end
			end
		end
	end
	return nil
end

local function DescribeItemLevel(itemID)
	local parts = { }
	local getInfo = (_G.C_Item and _G.C_Item.GetItemInfo) or _G.GetItemInfo
	if getInfo then
		local ok, name, _, _, itemLevel, minLevel = Try(getInfo, itemID)
		if not ok then
			parts[#parts + 1] = "GetItemInfo error: " .. tostring(name)
		elseif name then
			parts[#parts + 1] = ("GetItemInfo ilvl %s, req %s"):format(tostring(itemLevel), tostring(minLevel))
		else
			parts[#parts + 1] = "GetItemInfo uncached"
		end
	end
	for _, source in ipairs({
		{ "C_Item.GetDetailedItemLevelInfo", _G.C_Item and _G.C_Item.GetDetailedItemLevelInfo },
		{ "GetDetailedItemLevelInfo", _G.GetDetailedItemLevelInfo },
	}) do
		if source[2] then
			local ok, level = Try(source[2], itemID)
			parts[#parts + 1] = source[1] .. " " .. (ok and tostring(level) or ("error: " .. tostring(level)))
		end
	end
	local instant = (_G.C_Item and _G.C_Item.GetItemInfoInstant) or _G.GetItemInfoInstant
	if instant then
		local ok, _, _, _, equipLoc, _, classID, subclassID = Try(instant, itemID)
		parts[#parts + 1] = ok
			and ("instant %s %s/%s"):format(tostring(equipLoc), tostring(classID), tostring(subclassID))
			or ("instant error: " .. tostring(equipLoc))
	end
	return table.concat(parts, "; ")
end

local MAIN_HAND_SLOT = 16

local function ReportItems(label)
	local mainHand = _G.GetInventoryItemID and _G.GetInventoryItemID("player", MAIN_HAND_SLOT)
	if mainHand then
		Line(label .. "main hand " .. mainHand, DescribeItemLevel(mainHand))
	else
		Line(label .. "main hand", "empty")
	end
	local foreverItem = ForeverItemID()
	if foreverItem then
		Line(label .. "Forever item " .. foreverItem, DescribeItemLevel(foreverItem))
	end
end

local function ProbeItemLevel()
	Line("GetItemInfo", Presence(_G.GetItemInfo))
	Line("C_Item.GetItemInfo", Presence(_G.C_Item and _G.C_Item.GetItemInfo))
	Line("GetItemInfoInstant", Presence(_G.GetItemInfoInstant))
	Line("C_Item.GetItemInfoInstant", Presence(_G.C_Item and _G.C_Item.GetItemInfoInstant))
	Line("GetDetailedItemLevelInfo", Presence(_G.GetDetailedItemLevelInfo))
	Line("C_Item.GetDetailedItemLevelInfo", Presence(_G.C_Item and _G.C_Item.GetDetailedItemLevelInfo))
	ReportItems("")
	-- The first read of an uncached item asks the server for it, so look again.
	C_Timer.After(3, function()
		Header("Item level, 3s later")
		ReportItems("delayed: ")
	end)
end

local function Probe()
	Header("Client")
	Line("addon version", (C_AddOns and C_AddOns.GetAddOnMetadata
		and C_AddOns.GetAddOnMetadata(addonName, "Version")) or "unknown")
	Line("flavor", Compat.flavor)
	Line("interface version", Compat.tocVersion)
	Line("loaded .toc", DescribeToc())
	-- Read now, versus what Compat read during load. If these differ, the metadata
	-- was not available while the addon was loading and detection could not use it.
	Line("toc flavor at load", Compat.tocFlavorAtLoad or "nil (unreadable at load)")
	if C_AddOns and C_AddOns.GetAddOnInfo then
		-- "reason" is INTERFACE_VERSION when the client rejects our declared number,
		-- which is the only way to tell 16001 was the right one to declare.
		local _, _, _, loadable, reason = C_AddOns.GetAddOnInfo(addonName)
		Line("loadable", tostring(loadable) .. (reason and (" (" .. tostring(reason) .. ")") or ""))
	end
	Line("WOW_PROJECT_ID", WOW_PROJECT_ID)
	Line("WOW_PROJECT_MAINLINE", WOW_PROJECT_MAINLINE)
	Line("WOW_PROJECT_CLASSIC", WOW_PROJECT_CLASSIC)
	local version, build = GetBuildInfo()
	Line("version", version)
	Line("build", build)
	Line("tab template", Compat.TabButtonTemplate)

	Header("Compat")
	Line("isForever", Compat.isForever)
	Line("isTBC", Compat.isTBC)
	Line("isClassicLine", Compat.isClassicLine)
	Line("isEraClient", Compat.isEraClient)
	Line("isVanillaLoot", Compat.isVanillaLoot)
	Line("C_Seasons", C_Seasons and "present" or "absent")
	Line("active season", Compat.GetActiveSeason())
	Line("IsSoD()", Compat.IsSoD())
	Line("IsEra()", Compat.IsEra())

	Header("Encounter Journal API")
	ProbeJournal()

	Header("Saved instances")
	ProbeLockouts()

	Header("Professions")
	ProbeProfessions()

	Header("Item level")
	ProbeItemLevel()

	Header("Events")
	local events = {
		"ENCOUNTER_END", "BOSS_KILL", "COMBAT_LOG_EVENT_UNFILTERED",
		"UPDATE_MOUSEOVER_UNIT", "CHAT_MSG_SYSTEM", "PLAYER_LEVEL_UP",
		"LOOT_OPENED", "PLAYER_EQUIPMENT_CHANGED",
	}
	local restricted = { }
	for _, event in ipairs(events) do
		if not Compat.IsEventAvailable(event) then table.insert(restricted, event) end
	end
	Line("restricted on this client", #restricted > 0 and table.concat(restricted, ", ") or "none")

	Header("Content")
	Line("expansion filter", InstanceService.GetExpansionFilter())
	Line("registered instances", #InstanceService.GetAllInstances())
	Line("dungeons shown", #InstanceService.GetDungeons())
	Line("raids shown", #InstanceService.GetRaids())

	if Compat.isForever then
		Line("journal trusted", ForeverContentService.IsJournalUsable())
		local unknown = ForeverContentService.GetUnknownInstanceIDs()
		Line("journal instances we have no data for", #unknown)
		if #unknown > 0 then
			print("    " .. table.concat(unknown, ", "))
		end
	end
end

--[[
	Which events this client refuses to let an addon register, /agcprobeevents.

	There is no way to ask in advance. Registering a restricted event raises
	ADDON_ACTION_FORBIDDEN rather than erroring, pcall does not stop it, and the error
	names the addon and "UNKNOWN()" rather than the event. The taint also arrives on the
	next event dispatch rather than inside the call, so it cannot be attributed by setting
	a flag around the registration either.

	So attempt one event per tick on a throwaway frame and watch for the taint in between:
	whatever arrives before the next tick belongs to the event just attempted. Forever is a
	beta and its restricted list moves between builds, so this exists to answer the question
	on the client rather than from a stale source checkout.

	Deliberately user-invoked. It raises one real error per restricted event, which is the
	price of finding out.
]]
local PROBE_EVENTS = {
	"ENCOUNTER_END",
	"BOSS_KILL",
	"COMBAT_LOG_EVENT_UNFILTERED",
	"UPDATE_MOUSEOVER_UNIT",
	"CHAT_MSG_SYSTEM",
	"QUEST_LOG_UPDATE",
	"GET_ITEM_INFO_RECEIVED",
	"PLAYER_ENTERING_WORLD",
	"PLAYER_LEVEL_UP",
	"ADDON_LOADED",
}

local function ProbeEvents(...)
	local events = { ... }
	if #events == 0 then
		events = PROBE_EVENTS
	end
	if type(C_Timer) ~= "table" or type(C_Timer.After) ~= "function" then
		Header("Event probe needs C_Timer, which this client does not have.")
		return
	end

	local target = CreateFrame("Frame")
	local watcher = CreateFrame("Frame")
	local restricted, pending = { }, nil

	watcher:RegisterEvent("ADDON_ACTION_FORBIDDEN")
	watcher:SetScript("OnEvent", function(_, _, blamedAddon)
		if blamedAddon == addonName and pending then
			restricted[pending] = true
		end
	end)

	Header(("Probing %d events, one per tick. Errors below are expected."):format(#events))

	local index = 0
	local function step()
		if pending then
			Line(pending, restricted[pending] and "|cffff2020RESTRICTED|r" or "ok")
			pcall(target.UnregisterEvent, target, pending)
		end
		index = index + 1
		if index > #events then
			watcher:UnregisterAllEvents()
			local found = { }
			for event in pairs(restricted) do
				found[#found + 1] = event
			end
			table.sort(found)
			if #found == 0 then
				Header("No restricted events found.")
			else
				Header("Restricted on this client: " .. table.concat(found, ", "))
				Header("Add these to RESTRICTED_EVENTS in Compat.lua.")
			end
			pending = nil
			return
		end
		pending = events[index]
		pcall(target.RegisterEvent, target, pending)
		C_Timer.After(0.2, step)
	end
	step()
end

--[[
	What this client offers for marking a place, /run AGC_ProbeWaypoint().

	Compat.SetWaypoint feature-detects the game's own waypoint and falls back to our map
	marker without it. Which clients have which calls cannot be told from outside the
	game, so this prints all of it at once: the calls, whether a waypoint may be set on
	the map the player is standing on and in a capital, the waypoint there is now, the
	route Compat would take, and the map canvas the marker is drawn on.

	It sets and clears nothing. The last lines arrive later: the arguments of the next
	QUEST_ACCEPTED and the next QUEST_TURNED_IN, once each, because where the quest id
	sits in them differs by client, and the next USER_WAYPOINT_UPDATED, if this client
	has that event at all.
]]
local function HasFunction(namespace, name)
	if type(namespace) ~= "table" then return "absent (no namespace)" end
	return type(namespace[name]) == "function" and "present" or "absent"
end

-- A call that may be missing or may raise, as text either way.
local function Ask(fn, ...)
	if type(fn) ~= "function" then return "n/a" end
	local ok, value = pcall(fn, ...)
	if not ok then return "error: " .. tostring(value) end
	return tostring(value)
end

-- A coordinate as text, and "absent" rather than a number that was never there.
local function Coordinate(value)
	if type(value) ~= "number" then return "absent" end
	return ("%.4f"):format(value)
end

--[[
	The waypoint on the map now, and the shape it is read back in.

	Compat.ClearWaypoint only removes a waypoint it can show is the one we set, which
	it does by reading point.uiMapID and point.position.x / .y. Whether a client hands
	the waypoint back in that shape is the question, so every piece is printed with its
	type, and the position is read both ways: as fields and through GetXY.

	With no waypoint there is nothing to read the shape of, and the last line says how
	to make one.
]]
local function ProbeCurrentWaypoint()
	if not (C_Map and C_Map.GetUserWaypoint) then
		Line("GetUserWaypoint()", "n/a: the call is absent, so a waypoint cannot be read back")
		return
	end
	local ok, point = pcall(C_Map.GetUserWaypoint)
	if not ok then
		Line("GetUserWaypoint()", "error: " .. tostring(point))
		return
	end
	Line("type(point)", type(point))
	if type(point) ~= "table" then
		Line("no waypoint to read", "place a map pin (Ctrl-click the world map, or however this"
			.. " client does it) and run /run AGC_ProbeWaypoint() again to see the shape it reads back in")
		return
	end
	Line("point.uiMapID", ("%s (%s)"):format(tostring(point.uiMapID), type(point.uiMapID)))
	local position = point.position
	Line("type(point.position)", type(position))
	if type(position) ~= "table" then return end
	Line("type(point.position.x)", type(position.x))
	Line("type(point.position.GetXY)", type(position.GetXY))
	Line("x, y as fields", Coordinate(position.x) .. ", " .. Coordinate(position.y))
	if type(position.GetXY) == "function" then
		local read, x, y = pcall(position.GetXY, position)
		Line("x, y from GetXY()", read and (Coordinate(x) .. ", " .. Coordinate(y)) or ("error: " .. tostring(x)))
	else
		Line("x, y from GetXY()", "absent")
	end
end

--[[
	Each argument with its type, and for a number what the quest log says of it as a
	quest id at that very moment.

	That second part is for the mark: it is cleared by asking whether its quest is in
	the log or flagged completed when one of these events fires. If the completed flag
	is not yet set when QUEST_TURNED_IN arrives, a hand-in mark waits for the next
	QUEST_LOG_UPDATE instead, and this is where that shows.
]]
local function DescribeArguments(...)
	local parts = { }
	for index = 1, select("#", ...) do
		local value = select(index, ...)
		local text = ("%d=%s (%s)"):format(index, tostring(value), type(value))
		if type(value) == "number" then
			text = text .. (" [IsOnQuest %s, IsQuestFlaggedCompleted %s]"):format(
				Ask(C_QuestLog and C_QuestLog.IsOnQuest, value),
				Ask(C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted, value))
		end
		parts[index] = text
	end
	return #parts > 0 and table.concat(parts, ", ") or "no arguments"
end

-- Stormwind and Orgrimmar under the classic line's map ids, then under mainline's.
-- Which pair this client knows is itself part of the answer.
local WAYPOINT_PROBE_CITIES = { 1453, 1454, 84, 85 }
-- USER_WAYPOINT_UPDATED is what lets a mark follow the game's pin; whether this client
-- has it is only known by trying to register it.
local WAYPOINT_PROBE_EVENTS = { "QUEST_ACCEPTED", "QUEST_TURNED_IN", "USER_WAYPOINT_UPDATED" }

local waypointEventFrame

local function ProbeWaypointEvents()
	waypointEventFrame = waypointEventFrame or CreateFrame("Frame")
	waypointEventFrame:SetScript("OnEvent", function(frame, event, ...)
		Header(event .. " arguments")
		Line(event, DescribeArguments(...))
		pcall(frame.UnregisterEvent, frame, event)
	end)
	local skipped = Compat.RegisterEvents(waypointEventFrame, unpack(WAYPOINT_PROBE_EVENTS))
	Line("waiting for", table.concat(WAYPOINT_PROBE_EVENTS, ", ")
		.. " -- accept a quest, hand one in, and place or remove a map pin")
	Line("USER_WAYPOINT_UPDATED registered",
		Ask(waypointEventFrame.IsEventRegistered, waypointEventFrame, "USER_WAYPOINT_UPDATED"))
	if skipped then
		Line("restricted, will not be seen", table.concat(skipped, ", "))
	end
end

local function ProbeWaypoint()
	Header("Waypoint API")
	Line("C_Map.SetUserWaypoint", HasFunction(C_Map, "SetUserWaypoint"))
	Line("C_Map.CanSetUserWaypointOnMap", HasFunction(C_Map, "CanSetUserWaypointOnMap"))
	Line("C_Map.GetUserWaypoint", HasFunction(C_Map, "GetUserWaypoint"))
	Line("C_Map.ClearUserWaypoint", HasFunction(C_Map, "ClearUserWaypoint"))
	Line("C_Map.HasUserWaypoint", HasFunction(C_Map, "HasUserWaypoint"))
	Line("UiMapPoint.CreateFromCoordinates", HasFunction(UiMapPoint, "CreateFromCoordinates"))
	Line("C_SuperTrack.SetSuperTrackedUserWaypoint", HasFunction(C_SuperTrack, "SetSuperTrackedUserWaypoint"))
	Line("C_SuperTrack.IsSuperTrackingUserWaypoint", HasFunction(C_SuperTrack, "IsSuperTrackingUserWaypoint"))
	Line("C_Navigation", type(C_Navigation) == "table" and "present" or "absent")

	Header("Waypoint now")
	Line("InCombatLockdown()", Ask(InCombatLockdown))
	Line("HasUserWaypoint()", Ask(C_Map and C_Map.HasUserWaypoint))
	Line("IsSuperTrackingUserWaypoint()", Ask(C_SuperTrack and C_SuperTrack.IsSuperTrackingUserWaypoint))
	ProbeCurrentWaypoint()

	Header("Waypoint by map")
	local here = C_Map and C_Map.GetBestMapForUnit and select(2, pcall(C_Map.GetBestMapForUnit, "player"))
	local maps = { }
	if type(here) == "number" then maps[#maps + 1] = here end
	for _, mapID in ipairs(WAYPOINT_PROBE_CITIES) do
		maps[#maps + 1] = mapID
	end
	Line("player's map", here)
	for index, mapID in ipairs(maps) do
		local label = (index == 1 and mapID == here) and "here" or "city"
		Line(("%s %d"):format(label, mapID), ("known %s, CanSetUserWaypointOnMap %s, PlanWaypoint %s"):format(
			tostring(Compat.IsMapUsable(mapID)),
			Ask(C_Map and C_Map.CanSetUserWaypointOnMap, mapID),
			tostring(Compat.PlanWaypoint(mapID))))
	end

	Header("Map canvas")
	local frame = WorldMapFrame
	Line("WorldMapFrame", frame and "present" or "absent")
	if frame then
		Line("WorldMapFrame.OnMapChanged", type(frame.OnMapChanged))
		Line("WorldMapFrame.GetCanvas", type(frame.GetCanvas))
		local ok, canvas = false, nil
		if type(frame.GetCanvas) == "function" then
			ok, canvas = pcall(frame.GetCanvas, frame)
		end
		if ok and canvas then
			Line("canvas size", Ask(canvas.GetWidth, canvas) .. " x " .. Ask(canvas.GetHeight, canvas))
			Line("canvas scale", Ask(canvas.GetScale, canvas))
		else
			Line("canvas", ok and "nil" or ("unavailable: " .. tostring(canvas)))
		end
	end

	Header("Quest events")
	ProbeWaypointEvents()
end

--[[
	Collects the ids Forever's data is missing, /agcids.

	encounterID is matched against the first argument of ENCOUNTER_END and BOSS_KILL,
	so the only way to read it is to kill the boss. npcs comes off the target.
]]

local collected = { }

local function Paste(text)
	print("    |cff00ff00" .. text .. "|r")
end

local function RecordKill(source, encounterID, encounterName)
	if not encounterID then return end
	local instanceName = GetInstanceInfo() or "unknown"
	collected[instanceName .. "|" .. tostring(encounterName)] = {
		id = encounterID, name = encounterName, instance = instanceName,
	}
	Header(source .. " in " .. instanceName)
	Paste("encounterID = " .. tostring(encounterID) .. ", -- " .. tostring(encounterName))
end

-- Creature-0-serverID-instanceID-zoneUID-npcID-spawnUID
local function TargetNpcId()
	local guid = UnitGUID("target")
	if not guid then return nil end
	local kind, _, _, _, _, npcID = strsplit("-", guid)
	if kind ~= "Creature" and kind ~= "Vehicle" then return nil end
	return tonumber(npcID)
end

local function ReportTarget()
	local npcID = TargetNpcId()
	if not npcID then
		print("  |cffff5555No creature targeted.|r")
		return
	end
	Header("Target")
	Paste("npcs = { " .. npcID .. " }, -- " .. tostring(UnitName("target")))
end

local function DumpCollected()
	local count = 0
	for _, entry in pairs(collected) do
		count = count + 1
		Header(entry.instance)
		Paste("encounterID = " .. tostring(entry.id) .. ", -- " .. tostring(entry.name))
	end
	if count == 0 then
		print("  |cffff5555Nothing collected yet. Kill a boss with this loaded.|r")
	end
end

local idFrame = CreateFrame("Frame")
idFrame:SetScript("OnEvent", function(_, event, ...)
	if event == "ENCOUNTER_END" then
		local encounterID, encounterName, _, _, success = ...
		if success and success ~= 0 then
			RecordKill("ENCOUNTER_END", encounterID, encounterName)
		end
	elseif event == "BOSS_KILL" then
		RecordKill("BOSS_KILL", ...)
	end
end)
Compat.RegisterEvents(idFrame, "ENCOUNTER_END", "BOSS_KILL")

local function ProbeIds(msg)
	if msg == "dump" then
		DumpCollected()
	else
		ReportTarget()
	end
end

_G.AGC_Ids = ProbeIds

_G.SLASH_AGCIDS1 = "/agcids"
SlashCmdList["AGCIDS"] = function(msg)
	ProbeIds(msg and msg:trim() or "")
end

_G.AGC_ProbeEvents = ProbeEvents

_G.SLASH_AGCPROBEEVENTS1 = "/agcprobeevents"
SlashCmdList["AGCPROBEEVENTS"] = function(msg)
	if msg and msg:trim() ~= "" then
		ProbeEvents(strsplit(" ", msg:trim()))
	else
		ProbeEvents()
	end
end

--[[
	The group finder, /run AGC_ProbeLFG() or AGC_ProbeLFG("Wailing Caverns").

	Compat.FindGroup is built on the documented Classic "LFGBrowse" UI; its comment
	says what an earlier paste of this settled on Forever. This prints every frame,
	function and member that code reads; the two frames' own table and function
	keys (where a list refresh would live); the Group Finder module and addons and
	the Browse strings; the categories, the first activities and the Dungeons
	category's; and Find group's match and plan for the instance named, or the one
	you are in. Raw reads, as for the rest of this file; nothing is opened, searched
	or clicked.
]]
local LFG_SAMPLE = 15
local LFG_MEMBER_CAP = 60
local LFG_DUNGEON_SAMPLE = 30
-- Forever's Dungeons category, as an earlier AGC_ProbeLFG printed it.
local LFG_DUNGEONS = 2

-- Items several to a line, indented, so a long list stays a short paste.
local function Rows(items, perLine)
	for first = 1, #items, perLine do
		print("    " .. table.concat(items, "  ", first, math.min(first + perLine - 1, #items)))
	end
end

--[[
	A frame's own keys that hold a table or a function, sorted, each with f or t: its
	child frames and the members Blizzard hung on it, which is where a refresh call
	would be. Methods from the widget metatable are not keys and do not show. The
	first `cap` of them, or all with no cap.
]]
local function ProbeFrameMembers(label, frame, cap)
	if type(frame) ~= "table" then return end
	cap = cap or math.huge
	local keys = { }
	for key, value in pairs(frame) do
		local kind = type(value)
		if type(key) == "string" and (kind == "table" or kind == "function") then
			keys[#keys + 1] = key .. (kind == "function" and "(f)" or "(t)")
		end
	end
	table.sort(keys)
	Line(label .. " members", #keys .. (#keys > cap and (", first " .. cap) or ""))
	for index = #keys, cap + 1, -1 do keys[index] = nil end
	Rows(keys, 6)
end

-- A value as its type and, where it is short, itself: a list as its items.
local function Described(value)
	if type(value) ~= "table" then return type(value) .. " " .. tostring(value) end
	local items = { }
	for index = 1, math.min(#value, LFG_SAMPLE) do items[index] = tostring(value[index]) end
	return ("table #%d {%s}"):format(#value, table.concat(items, ","))
end

--[[
	What Find group drives in the stock window: the globals that switch its tabs and
	which route Compat would take to Browse, then the Browse frame's selection state
	-- the members SetSelectedSearchActivities and LFGBrowse_DoSearch read and write.
]]
local function ProbeLFGSelection(browse)
	for _, name in ipairs({ "LFGParentFrameTab1_OnClick", "LFGParentFrameTab2_OnClick",
			"LFGParentFrameTab3_OnClick", "LFGVanilla_ShowFrame", "LFGListingFrame",
			"LFGWhoListFrame" }) do
		Line(name, Presence(_G[name]))
	end
	Line("LFGPARENT_BROWSING_TAB_INDEX", Described(_G.LFGPARENT_BROWSING_TAB_INDEX))
	local index, route = Compat.PlanLFGBrowseTab()
	Line("Browse tab route", ("tab %s by %s"):format(tostring(index), tostring(route)))
	if type(browse) ~= "table" then return end
	for _, member in ipairs({ "SetSelectedSearchActivities", "ShowSearchForActivities",
			"SearchActiveEntry", "RefreshDropdowns", "CategoryDropdown",
			"ActivityDropdown" }) do
		Line("LFGBrowseFrame." .. member, Presence(browse[member]))
	end
	Line("LFGBrowseFrame.searching", Described(browse.searching))
	local category, activity = browse.CategoryDropdown, browse.ActivityDropdown
	if type(category) == "table" then
		Line("CategoryDropdown.selectedCategoryID", Described(category.selectedCategoryID))
		for _, member in ipairs({ "GetValue", "SetValue" }) do
			Line("CategoryDropdown." .. member, Presence(category[member]))
		end
	end
	if type(activity) == "table" then
		Line("ActivityDropdown.selectedValues", Described(activity.selectedValues))
		for _, member in ipairs({ "ValueReset", "ValueSetSelected", "SetEnabled" }) do
			Line("ActivityDropdown." .. member, Presence(activity[member]))
		end
	end
end

-- The Dungeons category's activities: how many, and the first ones as "id name".
local function ProbeLFGDungeons(api)
	if type(api.GetAvailableActivities) ~= "function" then return end
	local ok, ids = Try(api.GetAvailableActivities, LFG_DUNGEONS)
	if not ok or type(ids) ~= "table" then
		Line("dungeon activities", "error: " .. tostring(ids))
		return
	end
	Line("dungeon activities (category " .. LFG_DUNGEONS .. ")", #ids)
	local items = { }
	for index = 1, math.min(#ids, LFG_DUNGEON_SAMPLE) do
		local name
		if type(api.GetActivityInfoTable) == "function" then
			local gotInfo, info = Try(api.GetActivityInfoTable, ids[index])
			name = gotInfo and type(info) == "table" and info.fullName or nil
		end
		items[#items + 1] = tostring(ids[index]) .. " " .. tostring(name)
	end
	Rows(items, 5)
end

-- The Group Finder module and the addons it may come as, and the Browse strings.
local function ProbeGroupFinderAddons()
	local module = _G.AdventureGuideClassic_GroupFinder
	Line("AdventureGuideClassic_GroupFinder", type(module) == "table"
		and ("present, apiVersion " .. tostring(module.apiVersion)) or Presence(module))
	local addons = _G.C_AddOns
	local info = type(addons) == "table" and addons.GetAddOnInfo or _G.GetAddOnInfo
	local loaded = type(addons) == "table" and addons.IsAddOnLoaded or _G.IsAddOnLoaded
	for _, name in ipairs({ "AdventureGuideClassic_GroupFinder", "LFGModern" }) do
		local text = "no GetAddOnInfo"
		if type(info) == "function" then
			-- ok, then name, title, notes, loadable, reason; or false and the error.
			local got = { Try(info, name) }
			text = got[1] and ("title %s, loadable %s, reason %s"):format(tostring(got[3]),
				tostring(got[5]), tostring(got[6])) or ("error: " .. tostring(got[2]))
		end
		if type(loaded) == "function" then
			local ok, isLoaded = Try(loaded, name)
			text = text .. ", loaded " .. (ok and tostring(isLoaded) or "error")
		end
		Line("addon " .. name, text)
	end
	for _, name in ipairs({ "LFG_LIST_BROWSE", "BROWSE", "LFG_BROWSE" }) do
		local value = _G[name]
		Line(name, type(value) == "string" and ("\"" .. value .. "\"") or Presence(value))
	end
end

local function ProbeLFG(instanceName)
	Header("Looking For Group")
	local parent, browse, api = _G.LFGParentFrame, _G.LFGBrowseFrame, _G.C_LFGList
	Line("LFGParentFrame", Presence(parent))
	Line("LFGBrowseFrame", Presence(browse))
	Line("ToggleLFGParentFrame", Presence(_G.ToggleLFGParentFrame))
	Line("ShowUIPanel", Presence(_G.ShowUIPanel))
	Line("InCombatLockdown", Presence(_G.InCombatLockdown))
	Line("ChatFrame_OpenChat", Presence(_G.ChatFrame_OpenChat))
	Line("ChatFrameUtil.OpenChat", Presence(type(_G.ChatFrameUtil) == "table"
		and _G.ChatFrameUtil.OpenChat or nil))
	Line("ChatEdit_ActivateChat", Presence(_G.ChatEdit_ActivateChat))
	Line("ChatEdit_ChooseBoxForSend", Presence(_G.ChatEdit_ChooseBoxForSend))

	if type(parent) == "table" then
		Line("LFGParentFrame shown", type(parent.IsShown) == "function" and tostring(parent:IsShown()) or "no IsShown")
		Line("LFGParentFrame.numTabs", parent.numTabs)
		Line("LFGParentFrame.Tabs", Presence(parent.Tabs))
		Line("LFGParentFrame.selectedTab", parent.selectedTab)
		local count = math.max(tonumber(parent.numTabs) or 0, 4)
		for index = 1, count do
			local tab = _G["LFGParentFrameTab" .. index]
			if tab then
				local text = type(tab.GetText) == "function" and tab:GetText() or "?"
				Line("LFGParentFrameTab" .. index, ("%s, Click %s"):format(tostring(text),
					Presence(tab.Click)))
			end
		end
	end
	if type(browse) == "table" then
		Line("LFGBrowseFrame shown", type(browse.IsShown) == "function" and tostring(browse:IsShown()) or "no IsShown")
		for _, member in ipairs({ "CategoryDropDown", "ActivityDropDown", "SearchButton",
				"RefreshButton", "DoSearch", "UpdateResultList", "ScrollBox" }) do
			Line("LFGBrowseFrame." .. member, Presence(browse[member]))
		end
	end
	for _, name in ipairs({ "LFGBrowse_DoSearch", "LFGParentFrame_SelectTab",
			"PanelTemplates_SetTab" }) do
		Line(name, Presence(_G[name]))
	end
	ProbeLFGSelection(browse)
	ProbeFrameMembers("LFGParentFrame", parent, LFG_MEMBER_CAP)
	-- Every member: an earlier paste stopped at 60 of 71.
	ProbeFrameMembers("LFGBrowseFrame", browse)
	ProbeGroupFinderAddons()

	Line("C_LFGList", Presence(api))
	if type(api) ~= "table" then return end
	for _, member in ipairs({ "Search", "GetAvailableCategories", "GetAvailableActivities",
			"GetActivityInfoTable", "GetLfgCategoryInfo", "GetCategoryInfo",
			"GetSearchResults" }) do
		Line("C_LFGList." .. member, Presence(api[member]))
	end

	if type(api.GetAvailableCategories) == "function" then
		local ok, categories = Try(api.GetAvailableCategories)
		if not ok then
			Line("categories", "error: " .. tostring(categories))
		elseif type(categories) == "table" then
			for _, categoryID in ipairs(categories) do
				local name
				if type(api.GetLfgCategoryInfo) == "function" then
					local gotInfo, info = Try(api.GetLfgCategoryInfo, categoryID)
					name = gotInfo and type(info) == "table" and info.name or nil
				end
				if not name and type(api.GetCategoryInfo) == "function" then
					local gotInfo, info = Try(api.GetCategoryInfo, categoryID)
					name = gotInfo and (type(info) == "table" and info.name or info) or nil
				end
				print(("    category %s: %s"):format(tostring(categoryID), tostring(name)))
			end
		end
	end

	-- The list Compat matches against, read the way Compat reads it.
	local activities = Compat.GetLFGActivities()
	if not activities then
		Line("activities", "unreadable (no GetAvailableActivities or GetActivityInfoTable)")
		return
	end
	Line("activities", #activities)
	for index = 1, math.min(#activities, LFG_SAMPLE) do
		local row = activities[index]
		print(("    %s  %s (%s) category %s"):format(tostring(row.id), tostring(row.fullName),
			tostring(row.shortName), tostring(row.categoryID)))
	end
	ProbeLFGDungeons(api)

	-- What FindGroup would do for the instance named, or else the one you are in.
	local name = instanceName
	if type(name) ~= "string" or name == "" then
		name = GetInstanceInfo and GetInstanceInfo() or nil
	end
	if name then
		local names = { }
		for _, row in ipairs(activities) do names[row.id] = row.fullName end
		local ids, categoryID, kind = Compat.MatchLFGInstance(name)
		local matched = { }
		for _, id in ipairs(ids) do matched[#matched + 1] = id .. " " .. tostring(names[id]) end
		Line("Find group match for " .. name, ("%s, category %s: %s"):format(tostring(kind),
			tostring(categoryID), #matched > 0 and table.concat(matched, ", ") or "none"))
		local how, planIDs, planCategory = Compat.PlanFindGroup(name)
		Line("Find group plan", tostring(how) .. (planIDs and (" " .. table.concat(planIDs, "+")
			.. " @" .. tostring(planCategory)) or ""))
	end
end

_G.AGC_ProbeLFG = ProbeLFG
_G.AGC_ProbeWaypoint = ProbeWaypoint

_G.AGC_Probe = Probe

_G.SLASH_AGCPROBE1 = "/agcprobe"
SlashCmdList["AGCPROBE"] = Probe

-- Kept for muscle memory; /agctest was the original name.
_G.SLASH_AGCTEST1 = "/agctest"
SlashCmdList["AGCTEST"] = Probe
