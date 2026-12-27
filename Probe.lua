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

_G.AGC_ProbeWaypoint = ProbeWaypoint

_G.AGC_Probe = Probe

_G.SLASH_AGCPROBE1 = "/agcprobe"
SlashCmdList["AGCPROBE"] = Probe

-- Kept for muscle memory; /agctest was the original name.
_G.SLASH_AGCTEST1 = "/agctest"
SlashCmdList["AGCTEST"] = Probe
