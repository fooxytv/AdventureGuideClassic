--[[
Copyright (C) 2023 FooxyTV (simon@fooxy.tv)
All rights reserved.

Programming by: FooxyTV
]]
select(2, ...).SetupGlobalFacade()

--[[
	What the on-screen dungeon tracker draws, and nothing about how it draws it:
	which instance the player is in, its bosses in journal order, and a listener
	list fired when defeat state changes.

	Kept free of frames so the smoke test can drive all of it headless.
]]
DungeonTrackerService = { }

local DEFAULT_PORTRAIT = "Interface/EncounterJournal/UI-EJ-BOSS-Default"

local previewName = nil
local listeners = { }

--[[
	Matched by exact name against what this client and season have, ignoring the
	journal's expansion browse filter: browsing TBC content only must not hide the
	dungeon the player is standing in. The SoD dungeon/raid twins still resolve to
	the season's one. Kill detection in EncounterObjectives walks the same client
	lists, so what the tracker finds is what ticks.
]]
local function FindInstanceByName(instanceName)
	return (InstanceService.FindClientInstance(instanceName))
end

--[[
	Test seam for the /run preview helper: pretend to be inside this instance.
	nil goes back to asking the client. A name this client does not show clears the
	preview rather than leaving the tracker blind to the real instance, and returns
	false so the helper can say so.
]]
function DungeonTrackerService.SetPreviewInstance(instanceName)
	local found = instanceName == nil or FindInstanceByName(instanceName) ~= nil
	previewName = found and instanceName or nil
	DungeonTrackerService.NotifyChanged()
	return found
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
	for _, encounter in ipairs(InstanceService.GetEncounters(instance)) do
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

--[[
	The wishlist items that drop from this boss, for the row's tooltip: the boss's
	loot, filtered for this client and difficulty by GetEncounterLoot, joined with
	the wishlist on item ID. Joined on the ID rather than the entry's sourceBoss,
	which was stored as "Unknown" by older versions and is only ever a name.

	Each is { itemID, name, link, quality, obtained }. name is never nil: the
	client's name if the item is cached, else the stored name, else the one in
	the stored link, else "Item <id>". link and quality are nil when unknown.

	A boss the player has not discovered returns nothing, so the tooltip cannot
	reveal its loot.
]]
local LOOT_KEYS = { "loot", "sharedLoot", "rareLoot", "veryRareLoot", "extremelyRareLoot" }

local function ItemDisplay(itemID, entry)
	local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	local name, link, quality
	if getInfo then
		name, link, quality = getInfo(itemID)
	end
	link = link or entry.itemLink
	if not name and entry.itemName and entry.itemName ~= "Unknown" then
		name = entry.itemName
	end
	if not name and type(link) == "string" then
		name = link:match("%[(.-)%]")
	end
	return name or ("Item " .. itemID), link, quality
end

--[[
	The loot difficulty ("normal"/"heroic") for the instance the player is really
	in, from the client's difficultyID: 2 is a heroic dungeon (TBC), anything else
	reads as normal, which only TBC's difficulty-tagged items care about. nil for a
	preview or any other instance, so the journal's selected difficulty applies.
]]
local HEROIC_DUNGEON_DIFFICULTY = 2

function DungeonTrackerService.GetLootDifficulty(instanceName)
	if previewName then return nil end
	local realName, instanceType, difficultyID = GetInstanceInfo()
	if instanceType ~= "party" and instanceType ~= "raid" then return nil end
	if realName ~= instanceName then return nil end
	return difficultyID == HEROIC_DUNGEON_DIFFICULTY and "heroic" or "normal"
end

function DungeonTrackerService.GetWishlistItems(instance, encounter)
	local items = { }
	local instanceName = type(instance) == "table" and instance.name or instance
	if type(encounter) ~= "table" or not instanceName then return items end
	if not DiscoveryService.IsDiscovered(instanceName, encounter) then return items end
	local loot = AdventureGuideNavigationService.GetEncounterLoot(encounter, instanceName,
		DungeonTrackerService.GetLootDifficulty(instanceName))
	local seen = { }
	for _, key in ipairs(LOOT_KEYS) do
		for _, itemID in ipairs(loot[key] or { }) do
			local entry = not seen[itemID] and WishlistService.IsOnWishlist(itemID)
			if entry then
				seen[itemID] = true
				local name, link, quality = ItemDisplay(itemID, entry)
				table.insert(items, {
					itemID = itemID,
					name = name,
					link = link,
					quality = quality,
					obtained = entry.obtainedDate ~= nil,
				})
			end
		end
	end
	return items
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

--[[
	The kill that just happened, for the tracker's defeat animation. A notify says
	only that something changed; this says a boss died just now, as opposed to
	being marked by the login hydrate, a bulk helper or a second detection event
	for the same death. Set by the kill path before it notifies, in memory only, so
	a /reload starts with none.

	{ id, instanceName, bossName, at } where id goes up by one per kill, so a reader
	can tell a new kill from one it has already handled, and at is GetTime().
]]
local lastKill = nil
local killCount = 0

function DungeonTrackerService.NoteKill(instanceName, bossName)
	if not instanceName or not bossName then return end
	killCount = killCount + 1
	lastKill = { id = killCount, instanceName = instanceName, bossName = bossName, at = GetTime() }
end

function DungeonTrackerService.GetLastKill()
	return lastKill
end

--[[
	The run clock: when the first pull in the tracked instance happened, the time
	from then to each boss's death, and when the last boss died.

	A run is { instanceName, startedAt, endedAt|nil, splits = { [bossName] = seconds } }.
	startedAt and endedAt are wall-clock seconds, not GetTime(), so a run survives
	/reload, a disconnect and a corpse run. At most one run is kept: starting one
	for an instance discards any other, which is how entering a different instance
	resets the clock.

	Per character and in memory first, mirrored into SavedVariables once it exists,
	as ProgressService does: services load before Main.lua binds SavedVariables.
]]
local runs = { }
local runsLoadedFrom = nil
-- A run changed while there was nowhere to save it (before SavedVariables is bound).
local runsUnsaved = false

local function Now()
	if GetServerTime then return GetServerTime() end
	return time()
end

local function GetCharacterKey()
	local name = UnitName("player")
	local realm = GetRealmName()
	if not name or not realm then return nil end
	return name .. "-" .. realm
end

local function InstanceNameOf(instance)
	if type(instance) == "table" then return instance.name end
	return instance
end

local function StoreRuns()
	local charKey = GetCharacterKey()
	if not (SavedVariables and runsLoadedFrom == SavedVariables and charKey) then
		runsUnsaved = true
		return
	end
	SavedVariables.TrackerRuns = SavedVariables.TrackerRuns or { }
	SavedVariables.TrackerRuns[charKey] = runs
end

--[[
	Read once per SavedVariables table, then stay authoritative in memory. Keyed on
	which table was read rather than a plain flag: a new SavedVariables table is a
	new session's saved state, and that is how the smoke test stands in for a
	/reload. A malformed saved run is dropped rather than trusted.

	A run begun before anything could be saved is newer than whatever is saved,
	so it is kept wholesale rather than read over (and keeps the one-run rule).
]]
local function LoadRuns()
	if SavedVariables and runsLoadedFrom == SavedVariables then return true end
	if not SavedVariables then return false end
	local charKey = GetCharacterKey()
	if not charKey then return false end
	local saved = SavedVariables.TrackerRuns and SavedVariables.TrackerRuns[charKey]
	if runsUnsaved then
		saved = nil
	else
		runs = { }
	end
	if type(saved) == "table" then
		for instanceName, run in pairs(saved) do
			if type(run) == "table" and type(run.startedAt) == "number" then
				run.instanceName = instanceName
				if type(run.splits) ~= "table" then run.splits = { } end
				if type(run.endedAt) ~= "number" then run.endedAt = nil end
				runs[instanceName] = run
			end
		end
	end
	runsLoadedFrom = SavedVariables
	runsUnsaved = false
	StoreRuns()
	return true
end

--[[
	A boss a clear has to include. Rare spawns ("Rare Elite": Stratholme's Skul,
	Hearthsinger Forresten, Timmy the Cruel, Stonespine) are often not up, so they
	do not hold a run open. Nor does a boss tagged `optional = true`: one that has
	to be summoned or sought out (Forever's Jarien and Sothos, Isalien), which a
	full clear routinely skips. Anything else, an unclassified boss included, counts.
]]
local function IsRequiredBoss(encounter)
	if encounter.optional == true then return false end
	local classification = encounter.classification
	return not (type(classification) == "string" and classification:lower():find("rare", 1, true))
end

-- Every required boss in the instance is down: the one definition of "cleared",
-- for the run's end and for the fresh run on re-entry. An instance this client
-- cannot find is never finished, so its clock is not stopped on a guess.
local function IsInstanceCleared(instanceName)
	local instance = FindInstanceByName(instanceName)
	if not instance then return false end
	local any = false
	for _, encounter in ipairs(InstanceService.GetEncounters(instance)) do
		if type(encounter) == "table" and encounter.name and IsRequiredBoss(encounter) then
			if encounter.defeated ~= 1 then return false end
			any = true
		end
	end
	return any
end

local function BeginRun(instanceName, now)
	runs = { }
	local run = { instanceName = instanceName, startedAt = now, splits = { } }
	runs[instanceName] = run
	return run
end

--[[
	The run for this instance (an instance table or its name), or nil. The table
	returned is the live one: read it, do not change it.
]]
function DungeonTrackerService.GetRun(instance)
	LoadRuns()
	local instanceName = InstanceNameOf(instance)
	return instanceName and runs[instanceName] or nil
end

--[[
	Start the clock for this instance now. A run that already exists for it, live
	or finished, is returned untouched, so every pull after the first is a no-op.
	Redraws only when a run is actually created.
]]
function DungeonTrackerService.StartRun(instance)
	LoadRuns()
	local instanceName = InstanceNameOf(instance)
	if not instanceName then return nil end
	local run = runs[instanceName]
	if run then return run end
	run = BeginRun(instanceName, Now())
	StoreRuns()
	DungeonTrackerService.NotifyChanged()
	return run
end

--[[
	A boss died. Records the time since the pull, keeping the first time if the
	boss is reported twice, and stops the clock once every boss is down. A kill with
	no run yet (a one-shot before combat registered, or a /run helper) starts the
	run at that moment, so its split is 0:00.

	Called after the defeat flag is set, so the clear check sees this kill. Does not
	notify: the kill path that calls it does.
]]
function DungeonTrackerService.RecordKill(instanceName, bossName)
	LoadRuns()
	if not instanceName or not bossName then return nil end
	local now = Now()
	local run = runs[instanceName] or BeginRun(instanceName, now)
	if not run.endedAt then
		if run.splits[bossName] == nil then
			run.splits[bossName] = math.max(now - run.startedAt, 0)
		end
		if IsInstanceCleared(instanceName) then
			run.endedAt = now
		end
	end
	StoreRuns()
	return run
end

--[[
	Forget the run for one instance, or every run with nil. Returns whether anything
	was removed. Does not notify: the reset paths that call it do.
]]
function DungeonTrackerService.ClearRun(instanceName)
	LoadRuns()
	local cleared = false
	if instanceName == nil then
		cleared = next(runs) ~= nil
		runs = { }
	elseif runs[instanceName] then
		runs[instanceName] = nil
		cleared = true
	end
	StoreRuns()
	return cleared
end

-- Seconds on the clock: up to now while live, frozen at the end once finished.
function DungeonTrackerService.GetElapsed(run, now)
	if type(run) ~= "table" or type(run.startedAt) ~= "number" then return 0 end
	local stop = run.endedAt or now or Now()
	return math.max(stop - run.startedAt, 0)
end

-- m:ss, or h:mm:ss from an hour up. Fractions round down; nil or negative is 0:00.
function DungeonTrackerService.FormatTime(seconds)
	seconds = math.floor(math.max(tonumber(seconds) or 0, 0))
	local hours = math.floor(seconds / 3600)
	local minutes = math.floor((seconds % 3600) / 60)
	local secs = seconds % 60
	if hours > 0 then
		return ("%d:%02d:%02d"):format(hours, minutes, secs)
	end
	return ("%d:%02d"):format(minutes, secs)
end

--[[
	The first pull inside the tracked instance starts the clock. A preview is not
	where the player is, so combat does nothing while one is active; use
	AGC_StartTrackerRun for that.

	A saved run that has a kill in it, or has finished, while no boss here is
	ticked cannot belong to this instance: it was reset without the reset message
	reaching us (the leader reset it while the player was outside). That run is
	replaced. A live run with no kills yet is a run in progress -- trash pulls --
	and keeps its start.
]]
local function AnyBossDefeated(instance)
	for _, encounter in ipairs(InstanceService.GetEncounters(instance)) do
		if type(encounter) == "table" and encounter.name and encounter.defeated == 1 then
			return true
		end
	end
	return false
end

--[[
	Walking back into a dungeon you fully cleared is a new run. The game resets a
	dungeon's bosses once everyone has left and it is re-entered (or the leader
	resets it), and we often do not see the reset message, so the old ticks would
	stand over live bosses.

	Entering from outside "arms" a fresh run; the first pull in that dungeon then
	checks the saved run. Ended, with every required boss ticked (rare spawns
	aside, see IsRequiredBoss): clear the ticks through the
	same reset path a reset message takes, and start again. Anything else -- a
	partial clear, a live run, no run -- is a run to come back to and is left alone.
	Either way the first pull disarms.

	Dungeons only: a raid's ticks follow the real lockout. Where the player is comes
	from the client, never the preview. A /reload inside is not entering; a login
	inside is. Where PLAYER_ENTERING_WORLD does not say which, an unknown previous
	location counts as not entering, so the doubtful case never clears ticks. Nor
	does walking back in dead or as a ghost: that is a corpse run.
]]
local lastLocation = nil -- instance name, false for outside, nil while unknown
local armedFor = nil

-- The tracked instance the player is really in (not the preview), and whether it
-- is a dungeon: the client says "party" and it came from the dungeon list.
local function RealInstance()
	local instanceName, instanceType = GetInstanceInfo()
	if instanceType ~= "party" and instanceType ~= "raid" then return nil, false end
	local instance, isRaid = InstanceService.FindClientInstance(instanceName)
	if not instance then return nil, false end
	return instance, instanceType == "party" and not isRaid
end

--[[
	A run whose clock started this long ago is not the one being walked back into:
	a partial clear left overnight would otherwise read 26:14:03 the next day.
]]
local STALE_RUN_SECONDS = 4 * 3600

--[[
	On entering a dungeon, a run started more than four hours ago is dropped --
	the run only, the ticks stay -- so the next pull starts a fresh clock. Not
	raids: a raid night runs long and is left and re-entered, and its run is kept.
	A run the fresh-run reset will take on the first pull (an ended full clear) is
	left for it, or that reset would find no run and leave the old ticks standing.
]]
local function DropStaleRun(instance, isDungeon)
	if not isDungeon then return end
	local run = DungeonTrackerService.GetRun(instance)
	if not run or Now() - run.startedAt <= STALE_RUN_SECONDS then return end
	if run.endedAt and IsInstanceCleared(instance.name) then return end
	DungeonTrackerService.ClearRun(instance.name)
	DungeonTrackerService.NotifyChanged()
end

local function OnLocationChanged(event, isInitialLogin, isReloadingUi)
	local instance, isDungeon = RealInstance()
	local here = instance and instance.name or false
	local entering
	if event == "PLAYER_ENTERING_WORLD" and isReloadingUi == true then
		entering = false
	elseif event == "PLAYER_ENTERING_WORLD" and isInitialLogin == true then
		entering = true
	else
		entering = lastLocation ~= nil and lastLocation ~= here
	end
	-- A corpse run is the same run coming back, not a fresh entry.
	if entering and UnitIsDeadOrGhost("player") then
		entering = false
	end
	if armedFor ~= here then armedFor = nil end
	if here and entering then
		if isDungeon then armedFor = here end
		DropStaleRun(instance, isDungeon)
	end
	lastLocation = here
end

local function StartFreshIfCleared(instance)
	local wasArmed = armedFor
	armedFor = nil
	if wasArmed ~= instance.name then return end
	local _, isDungeon = RealInstance()
	if not isDungeon then return end
	local run = DungeonTrackerService.GetRun(instance)
	if run and run.endedAt and IsInstanceCleared(instance.name) then
		-- Clears ticks, saved progress and the run, and notifies; no kill is announced.
		EncounterObjective.ResetEncountersForInstance(instance.name)
	end
end

local combatFrame = CreateFrame("Frame")
combatFrame:SetScript("OnEvent", function(_, event, ...)
	if event ~= "PLAYER_REGEN_DISABLED" then
		OnLocationChanged(event, ...)
		return
	end
	if previewName then return end
	local instance = DungeonTrackerService.GetCurrentInstance()
	if not instance then return end
	StartFreshIfCleared(instance)
	local run = DungeonTrackerService.GetRun(instance)
	if run and (run.endedAt or next(run.splits)) and not AnyBossDefeated(instance) then
		DungeonTrackerService.ClearRun(instance.name)
	end
	-- Notifies when it creates the run, which covers the replacement too.
	DungeonTrackerService.StartRun(instance)
end)
Compat.RegisterEvents(combatFrame,
	"PLAYER_REGEN_DISABLED",
	"PLAYER_ENTERING_WORLD",
	"ZONE_CHANGED_NEW_AREA")

--[[
	/run AGC_StartTrackerRun() starts the clock for the current instance, or the
	previewed one, without a pull.
]]
_G.AGC_StartTrackerRun = function()
	local instance = DungeonTrackerService.GetCurrentInstance()
	if not instance then
		print("|cffff9900[AGC]|r Not in a tracked instance; try AGC_PreviewTracker(\"The Deadmines\") first")
		return
	end
	local run = DungeonTrackerService.StartRun(instance)
	print(("|cff00ff00[AGC]|r Run clock for %s: %s")
		:format(instance.name, DungeonTrackerService.FormatTime(DungeonTrackerService.GetElapsed(run))))
end
