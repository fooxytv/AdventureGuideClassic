--[[
Copyright (C) 2023 FooxyTV (simon@fooxy.tv)
All rights reserved.

Programming by: FooxyTV
]]
select(2, ...).SetupGlobalFacade()

--[[
	What the on-screen dungeon tracker draws, and nothing about how it draws it:
	which instance the player is in, its bosses in journal order, whether a unit
	should get a skull, and a listener list fired when defeat state changes.

	Kept free of frames so the smoke test can drive all of it headless.
]]
DungeonTrackerService = { }

local DEFAULT_PORTRAIT = "Interface/EncounterJournal/UI-EJ-BOSS-Default"

-- The skull. Raid target indices run 1 (star) to 8 (skull).
DungeonTrackerService.SKULL = 8

local previewName = nil
local listeners = { }
-- NPC id -> encounter, built once per instance table. Weak keys so a rebuilt
-- instance table is not kept alive by its stale map.
local npcMaps = setmetatable({ }, { __mode = "k" })

--[[
	Matched by exact name against the filtered lists, as
	AdventureGuideNavigationService.AutoNavigateToCurrentInstance does. The filtered
	lists are also what kill detection marks, so an instance found any other way
	would never tick.
]]
local function FindInstanceByName(instanceName)
	if not instanceName then return nil end
	for _, dungeon in ipairs(InstanceService.GetDungeons()) do
		if dungeon.name == instanceName then return dungeon end
	end
	for _, raid in ipairs(InstanceService.GetRaids()) do
		if raid.name == instanceName then return raid end
	end
	return nil
end

--[[
	Test seam for the /run preview helper: pretend to be inside this instance.
	nil goes back to asking the client.
]]
function DungeonTrackerService.SetPreviewInstance(instanceName)
	previewName = instanceName
	DungeonTrackerService.NotifyChanged()
end

function DungeonTrackerService.GetCurrentInstance()
	if previewName then
		return FindInstanceByName(previewName)
	end
	local instanceName, instanceType = GetInstanceInfo()
	if instanceType ~= "party" and instanceType ~= "raid" then
		return nil
	end
	return FindInstanceByName(instanceName)
end

--[[
	One row per boss, in journal order. A boss the player has not discovered gets
	the journal's own "???" and default portrait here, so no consumer can reveal it
	by accident.
]]
function DungeonTrackerService.GetRows(instance)
	local rows = { }
	local defeatedCount = 0
	if not instance then return rows, 0, 0 end
	for _, encounter in ipairs(instance) do
		if type(encounter) == "table" and encounter.name then
			local discovered = DiscoveryService.IsDiscovered(instance.name, encounter) and true or false
			local defeated = encounter.defeated == 1
			if defeated then defeatedCount = defeatedCount + 1 end
			table.insert(rows, {
				encounter = encounter,
				name = discovered and encounter.name or DiscoveryService.UNKNOWN_NAME,
				portrait = (discovered and encounter.portrait) or DEFAULT_PORTRAIT,
				defeated = defeated,
				discovered = discovered,
			})
		end
	end
	return rows, defeatedCount, #rows
end

local function GetNpcMap(instance)
	local map = npcMaps[instance]
	if map then return map end
	map = { }
	for _, encounter in ipairs(instance) do
		if type(encounter) == "table" and type(encounter.npcs) == "table" then
			for _, npcId in ipairs(encounter.npcs) do
				if map[npcId] == nil then map[npcId] = encounter end
			end
		end
	end
	npcMaps[instance] = map
	return map
end

--[[
	Bosses are found by encounter.npcs only. encounterID is not unique and is not an
	NPC id on Forever, so it cannot stand in.
]]
function DungeonTrackerService.FindEncounterByGuid(instance, guid)
	if not instance or type(guid) ~= "string" then return nil end
	local unitType, _, _, _, _, npcIdText = strsplit("-", guid)
	if unitType ~= "Creature" and unitType ~= "Vehicle" then return nil end
	local npcId = tonumber(npcIdText)
	if not npcId then return nil end
	return GetNpcMap(instance)[npcId]
end

local function CanMarkInGroup()
	if not IsInRaid() then return true end
	return (UnitIsGroupLeader("player") or UnitIsGroupAssistant("player")) and true or false
end

--[[
	Encounters auto-marked this run, encounter table -> instance name. Each boss is
	skulled at most once, so a skull a player takes off stays off. Forgotten when the
	player turns up in a different instance, or when the instance is reset; leaving
	and coming back to the same one (a corpse run) keeps it.
]]
local autoMarked = { }
local autoMarkInstance = nil

function DungeonTrackerService.ForgetAutoMarks(instanceName)
	for encounter, name in pairs(autoMarked) do
		if instanceName == nil or name == instanceName then
			autoMarked[encounter] = nil
		end
	end
end

--[[
	The units this player can see, other than the boss itself: their own target,
	mouseover and focus, and each group member's target. SetRaidTarget moves a
	marker that is already on another unit, so a skull seen on any of these is
	taken. Best effort: a skull on something nobody is looking at is invisible.
]]
local function SkullInUseElsewhere(bossGuid)
	local function skulledOther(token)
		return UnitExists(token)
			and GetRaidTargetIndex(token) == DungeonTrackerService.SKULL
			and UnitGUID(token) ~= bossGuid
	end
	if skulledOther("target") or skulledOther("mouseover") or skulledOther("focus") then
		return true
	end
	local members = GetNumGroupMembers() or 0
	if IsInRaid() then
		for index = 1, members do
			if skulledOther("raid" .. index .. "target") then return true end
		end
	else
		-- A party's tokens run party1..party(N-1); the player is the Nth.
		for index = 1, members - 1 do
			if skulledOther("party" .. index .. "target") then return true end
		end
	end
	return false
end

--[[
	Whether to put a skull on this unit. Never overwrites a marker someone else
	set, never takes a skull that is already on another unit, never marks the same
	boss twice in a run, never marks a dead or beaten boss, never marks from a
	preview, and never tries in a raid where the game would refuse it.
]]
function DungeonTrackerService.ShouldMark(unit)
	if not SettingsService.GetDungeonTrackerAutoMarkEnabled() then return false end
	-- A preview is the player looking at the tracker somewhere else; the unit in
	-- front of them is not in that instance.
	if previewName then return false end
	local instance = DungeonTrackerService.GetCurrentInstance()
	if not instance then return false end
	if instance ~= autoMarkInstance then
		DungeonTrackerService.ForgetAutoMarks()
		autoMarkInstance = instance
	end
	if not unit or not UnitExists(unit) or UnitIsDead(unit) then return false end
	local guid = UnitGUID(unit)
	local encounter = DungeonTrackerService.FindEncounterByGuid(instance, guid)
	if not encounter or encounter.defeated == 1 then return false end
	if autoMarked[encounter] then return false end
	local marker = GetRaidTargetIndex(unit)
	if marker and marker ~= 0 then return false end
	if not CanMarkInGroup() then return false end
	return not SkullInUseElsewhere(guid)
end

--[[
	Skull this unit if ShouldMark agrees, and remember the boss so it is not marked
	again this run. Returns whether it marked.
]]
function DungeonTrackerService.MarkUnit(unit)
	if not DungeonTrackerService.ShouldMark(unit) then return false end
	local encounter = DungeonTrackerService.FindEncounterByGuid(autoMarkInstance, UnitGUID(unit))
	autoMarked[encounter] = autoMarkInstance.name or true
	SetRaidTarget(unit, DungeonTrackerService.SKULL)
	return true
end

function DungeonTrackerService.RegisterListener(fn)
	if type(fn) == "function" then
		table.insert(listeners, fn)
	end
end

--[[
	Defeat state changed somewhere: a kill, an instance reset, a reset of
	everything, the login hydrate, or discovery mode switching.

	Called from inside the kill handlers, so a listener's error must not escape:
	it would skip the rest of the kill path (the toast, the journal's refresh
	flag) and every listener after it. Each call is pcall'd and a failure is
	handed to the client's error handler, so it still surfaces as a Lua error
	popup rather than being swallowed.
]]
function DungeonTrackerService.NotifyChanged()
	for _, fn in ipairs(listeners) do
		local ok, err = pcall(fn)
		if not ok then
			local handler = geterrorhandler and geterrorhandler()
			if handler then handler(err) end
		end
	end
end
