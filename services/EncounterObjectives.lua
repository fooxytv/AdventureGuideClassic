select(2, ...).SetupGlobalFacade()

-- On the facade, so the tracker service can reach the reset path below.
--
-- Kill detection and resets walk the client lists (GetClientDungeons/Raids), not
-- the journal's: they are about where the player is, and browsing only TBC
-- content must not stop a Deadmines kill from ticking.
--
-- Detection and marking match only the bosses this client has
-- (InstanceService.GetEncounters), so a Forever-only boss cannot be ticked on
-- Era. Resets clear every boss: clearing one the client cannot see is harmless.
EncounterObjective = {}
AdventureGuideClassic_DebugEvents = AdventureGuideClassic_DebugEvents or false

local function DebugPrint(...)
    if AdventureGuideClassic_DebugEvents then
        print("|cffff9900[AGC]|r", ...)
    end
end

local recentlyDefeated = {}
local DEBOUNCE_TIME = 5 -- seconds

local function GetNpcIdFromGuid(guid)
    if not guid then return nil end
    local npcId = select(6, strsplit("-", guid))
    return npcId and tonumber(npcId)
end

local function IsCreatureGuid(guid)
    if not guid then return false end
    return guid:match("^Creature%-") ~= nil
end

--[[
	NPC ID -> encounter, for the combat log's UNIT_DIED. An encounter ID is not an
	NPC ID (Gahz'rilla is encounter 594 and NPC 7273), so this is built from each
	boss's `npcs`, never from the encounter-ID table ENCOUNTER_END and BOSS_KILL read.

	Only a boss whose `npcs` is exactly one ID, listed by no other boss in the
	instance, is matched that way. A group fight (Ring of Law, The Seven, The Four
	Horsemen, Opera Hall) lists several creatures, and one of them dying is not the
	fight won; many Era bosses also still share the placeholder list
	{ 2135, 12456, 12314 }. Every other boss keeps the old behaviour: its encounter
	ID, which in Era's data is the boss's NPC ID, unless a single-NPC boss owns it.
]]
local function IndexNpcIds(byNpcId, encounters)
    local listedBy = {}
    for _, encounter in ipairs(encounters) do
        if type(encounter) == "table" and encounter.name and type(encounter.npcs) == "table" then
            for _, npcId in ipairs(encounter.npcs) do
                listedBy[npcId] = (listedBy[npcId] or 0) + 1
            end
        end
    end
    local hasOwnId = {}
    for _, encounter in ipairs(encounters) do
        if type(encounter) == "table" and encounter.name and type(encounter.npcs) == "table"
            and #encounter.npcs == 1 and listedBy[encounter.npcs[1]] == 1 then
            byNpcId[encounter.npcs[1]] = encounter
            hasOwnId[encounter] = true
        end
    end
    for _, encounter in ipairs(encounters) do
        if type(encounter) == "table" and encounter.name and encounter.encounterID
            and not hasOwnId[encounter] and byNpcId[encounter.encounterID] == nil then
            byNpcId[encounter.encounterID] = encounter
        end
    end
end

-- By encounter ID and by name, plus the NPC ID table above as a second result.
local function BuildNpcLookup(dungeonName)
    local lookup = {}
    local byNpcId = {}

    local instanceDungeons = InstanceService.GetClientDungeons()
    for _, dungeon in ipairs(instanceDungeons) do
        if dungeon.name == dungeonName then
            local encounters = InstanceService.GetEncounters(dungeon)
            for i, encounter in ipairs(encounters) do
                if type(encounter) == "table" and encounter.name then
                    if encounter.encounterID then
                        lookup[encounter.encounterID] = encounter
                    end
                    lookup[encounter.name] = encounter
                end
            end
            IndexNpcIds(byNpcId, encounters)
            break
        end
    end

    local instanceRaids = InstanceService.GetClientRaids()
    for _, raid in ipairs(instanceRaids) do
        if raid.name == dungeonName then
            local encounters = InstanceService.GetEncounters(raid)
            for i, encounter in ipairs(encounters) do
                if type(encounter) == "table" and encounter.name then
                    if encounter.encounterID then
                        lookup[encounter.encounterID] = encounter
                    end
                    lookup[encounter.name] = encounter
                end
            end
            IndexNpcIds(byNpcId, encounters)
            break
        end
    end

    return lookup, byNpcId
end

function EncounterObjective.GetDungeonEncounters(dungeonName)
    local dungeons = InstanceService.GetClientDungeons()
    local filteredEncounters = {}
    for _, dungeon in ipairs(dungeons) do
        if dungeon.name == dungeonName then
            for _, encounter in ipairs(InstanceService.GetEncounters(dungeon)) do
                if type(encounter) == "table" and encounter.name then
                    table.insert(filteredEncounters, {
                        name = encounter.name,
                        defeated = encounter.defeated
                    })
                end
            end
            break
        end
    end
    return filteredEncounters
end

function EncounterObjective.CheckEncounterDefeated(bossName)
    if not bossName then return end
    local dungeonName = GetInstanceInfo()

    local dungeons = InstanceService.GetClientDungeons()
    for _, dungeon in ipairs(dungeons) do
        if dungeon.name == dungeonName then
            for i, encounter in ipairs(InstanceService.GetEncounters(dungeon)) do
                if type(encounter) == "table" and encounter.name == bossName then
                    EncounterObjective.MarkEncounterAsDefeated(dungeonName, bossName)
                    return
                end
            end
        end
    end

    local raids = InstanceService.GetClientRaids()
    for _, raid in ipairs(raids) do
        if raid.name == dungeonName then
            for i, encounter in ipairs(InstanceService.GetEncounters(raid)) do
                if type(encounter) == "table" and encounter.name == bossName then
                    EncounterObjective.MarkEncounterAsDefeated(dungeonName, bossName)
                    return
                end
            end
        end
    end
end

function EncounterObjective.MarkEncounterAsDefeated(dungeonName, bossName)
    if not dungeonName or not bossName then
        return
    end

    -- Reached on every kill through TriggerDefeatNotification, normally after
    -- MarkEncounterDefeatedInInstanceData has already set the flag and notified,
    -- so the tracker is told only when this actually changes something.
    local changed = false

    local instanceDungeons = InstanceService.GetClientDungeons()
    for _, dungeon in ipairs(instanceDungeons) do
        if dungeon.name == dungeonName then
            for i, encounter in ipairs(InstanceService.GetEncounters(dungeon)) do
                if type(encounter) == "table" and encounter.name == bossName then
                    if encounter.defeated ~= 1 then changed = true end
                    encounter.defeated = 1
                end
            end
            break
        end
    end

    local instanceRaids = InstanceService.GetClientRaids()
    for _, raid in ipairs(instanceRaids) do
        if raid.name == dungeonName then
            for i, encounter in ipairs(InstanceService.GetEncounters(raid)) do
                if type(encounter) == "table" and encounter.name == bossName then
                    if encounter.defeated ~= 1 then changed = true end
                    encounter.defeated = 1
                end
            end
            break
        end
    end

    if changed then
        DungeonTrackerService.NotifyChanged()
    end
end

local function TriggerDefeatNotification(encounterName)
    DebugPrint("TriggerDefeatNotification called for:", encounterName)

    -- Check debounce
    local now = GetTime()
    if recentlyDefeated[encounterName] and (now - recentlyDefeated[encounterName]) < DEBOUNCE_TIME then
        DebugPrint("Debounced, skipping")
        return false
    end
    recentlyDefeated[encounterName] = now

    PlaySoundFile("Interface\\AddOns\\AdventureGuideClassic\\sounds\\UIEJBossDefeated.ogg", "Dialog")
    EncounterObjective.CheckEncounterDefeated(encounterName)
    if AdventureGuideClassicEventToastManager then
        AdventureGuideClassicEventToastManager:ShowEncounterDefeatedToast(encounterName, "Has been defeated!")
    end
    return true
end

--[[
    quiet is for bulk marking (AGC_MarkInstanceDefeated): the record is the same,
    but no kill is announced to the tracker, so seven bosses do not all animate at
    once. A boss that was already marked is not announced either, which is what
    stops ENCOUNTER_END, BOSS_KILL and the combat log announcing one kill three
    times.
]]
local function MarkEncounterDefeatedInInstanceData(dungeonName, encounterName, quiet)
    local instanceDungeons = InstanceService.GetClientDungeons()
    for _, dungeon in ipairs(instanceDungeons) do
        if dungeon.name == dungeonName then
            for _, enc in ipairs(InstanceService.GetEncounters(dungeon)) do
                if type(enc) == "table" and enc.name == encounterName then
                    local fresh = enc.defeated ~= 1
                    enc.defeated = 1
                    ProgressService.MarkDefeated(dungeon.name, enc)
                    DungeonTrackerService.RecordKill(dungeon.name, enc.name)
                    if fresh and not quiet then
                        DungeonTrackerService.NoteKill(dungeon.name, enc.name)
                    end
                    DebugPrint("Marked defeated in dungeon data:", encounterName)
                    DungeonTrackerService.NotifyChanged()
                    return true
                end
            end
        end
    end

    local instanceRaids = InstanceService.GetClientRaids()
    for _, raid in ipairs(instanceRaids) do
        if raid.name == dungeonName then
            for _, enc in ipairs(InstanceService.GetEncounters(raid)) do
                if type(enc) == "table" and enc.name == encounterName then
                    local fresh = enc.defeated ~= 1
                    enc.defeated = 1
                    ProgressService.MarkDefeated(raid.name, enc)
                    DungeonTrackerService.RecordKill(raid.name, enc.name)
                    if fresh and not quiet then
                        DungeonTrackerService.NoteKill(raid.name, enc.name)
                    end
                    DebugPrint("Marked defeated in raid data:", encounterName)
                    DungeonTrackerService.NotifyChanged()
                    return true
                end
            end
        end
    end

    return false
end

--[[
    What every detection path does once it has matched a boss: record the kill (the
    flag, saved progress, the run split and the tracker redraw), flag the journal for
    a refresh, then the toast and sound.

    Only the toast is debounced, inside TriggerDefeatNotification. The record is
    not: marking twice is harmless and RecordKill keeps the first split.

    Returns whether the boss was found in the data and whether the toast fired.
]]
local function HandleKill(dungeonName, encounterName)
    local marked = MarkEncounterDefeatedInInstanceData(dungeonName, encounterName)
    _G.AdventureGuideClassic_UI_Encounters_Refresh = true
    local notified = TriggerDefeatNotification(encounterName)
    return marked, notified
end

local function OnEncounterEnd(encounterID, encounterName, difficultyID, groupSize, success)
    if not success or success == 0 then
        return
    end

    local dungeonName = GetInstanceInfo()

    DebugPrint("ENCOUNTER_END:", encounterName, "ID:", encounterID, "Instance:", dungeonName)

    local npcLookup = BuildNpcLookup(dungeonName)
    local encounter = nil
    if encounterID and npcLookup[encounterID] then
        encounter = npcLookup[encounterID]
    elseif encounterName and npcLookup[encounterName] then
        encounter = npcLookup[encounterName]
    end

    if encounter then
        HandleKill(dungeonName, encounter.name)
    end
end

local function OnBossKill(encounterID, encounterName)
    local dungeonName = GetInstanceInfo()

    DebugPrint("BOSS_KILL:", encounterName, "ID:", encounterID, "Instance:", dungeonName)

    local npcLookup = BuildNpcLookup(dungeonName)
    local encounter = nil

    if encounterID and npcLookup[encounterID] then
        encounter = npcLookup[encounterID]
    elseif encounterName and npcLookup[encounterName] then
        encounter = npcLookup[encounterName]
    end

    if encounter then
        HandleKill(dungeonName, encounter.name)
    end
end

local function OnUnitDied(destGUID, destName)
    if not IsCreatureGuid(destGUID) then
        return
    end

    local dungeonName = GetInstanceInfo()
    if not dungeonName or dungeonName == "" then
        return
    end

    local npcId = GetNpcIdFromGuid(destGUID)

    DebugPrint("UNIT_DIED:", destName, "NPC ID:", npcId or "nil", "Instance:", dungeonName)

    local npcLookup, byNpcId = BuildNpcLookup(dungeonName)
    local encounter = nil

    if npcId and byNpcId[npcId] then
        encounter = byNpcId[npcId]
        DebugPrint("Found by NPC ID:", encounter.name)
    elseif destName and npcLookup[destName] then
        encounter = npcLookup[destName]
        DebugPrint("Found by name:", encounter.name)
    end

    if encounter then
        HandleKill(dungeonName, encounter.name)
    else
        DebugPrint("No encounter match found for:", destName)
    end
end

local function DebugPrintMouseoverNpcId()
    if not AdventureGuideClassic_DebugEvents then return end
    local guid = UnitGUID("mouseover")
    if guid and IsCreatureGuid(guid) then
        local npcId = GetNpcIdFromGuid(guid)
        local name = UnitName("mouseover")
        if npcId then
            DebugPrint(string.format("%s - NPC ID: %d", name or "Unknown", npcId))
        end
    end
end

local function ResetEncountersForInstance(instanceName)
    local found = false
    local instanceDungeons = InstanceService.GetClientDungeons()
    for _, dungeon in ipairs(instanceDungeons) do
        if dungeon.name == instanceName then
            for i = 1, #dungeon do
                local enc = dungeon[i]
                if type(enc) == "table" and enc.defeated ~= nil then
                    enc.defeated = 0
                    found = true
                end
            end
            break
        end
    end

    local instanceRaids = InstanceService.GetClientRaids()
    for _, raid in ipairs(instanceRaids) do
        if raid.name == instanceName then
            for i = 1, #raid do
                local enc = raid[i]
                if type(enc) == "table" and enc.defeated ~= nil then
                    enc.defeated = 0
                    found = true
                end
            end
            break
        end
    end

    --[[
        Unconditionally, not inside `if found`. A stored defeat with no live
        counterpart -- the instance filtered out for this client, or the table
        rebuilt without it -- would otherwise be unreachable, and Hydrate would put
        it back on the next login.
    ]]
    local cleared = ProgressService.ClearInstance(instanceName)
    -- A run with nothing killed yet still has a clock to clear.
    local runCleared = DungeonTrackerService.ClearRun(instanceName)
    if found or cleared or runCleared then
        _G.AdventureGuideClassic_UI_Encounters_Refresh = true
        DungeonTrackerService.NotifyChanged()
        DebugPrint("Reset encounters for:", instanceName)
    end

    return found or cleared
end

--[[
    The same reset an instance-reset message triggers, for the tracker's fresh run
    on re-entering a cleared dungeon: ticks, saved progress and the run all go, and
    the tracker redraws. Nothing here announces a kill.
]]
EncounterObjective.ResetEncountersForInstance = ResetEncountersForInstance

local function ResetAllEncounters()
    local instanceDungeons = InstanceService.GetClientDungeons()
    for _, dungeon in ipairs(instanceDungeons) do
        for i = 1, #dungeon do
            local enc = dungeon[i]
            if type(enc) == "table" and enc.defeated ~= nil then
                enc.defeated = 0
            end
        end
    end

    local instanceRaids = InstanceService.GetClientRaids()
    for _, raid in ipairs(instanceRaids) do
        for i = 1, #raid do
            local enc = raid[i]
            if type(enc) == "table" and enc.defeated ~= nil then
                enc.defeated = 0
            end
        end
    end

    ProgressService.ClearAll()
    DungeonTrackerService.ClearRun(nil)
    _G.AdventureGuideClassic_UI_Encounters_Refresh = true
    DungeonTrackerService.NotifyChanged()
    DebugPrint("All instance encounters have been reset")
end

--[[
    "Deadmines has been reset." names one instance, so only that instance's defeats
    should go. The name is pulled out with a pattern built from Blizzard's own string
    where it exists, falling back to the English form this handler used to match
    literally.
]]
local function GetResetInstanceName(message)
    if not message then return nil end
    local template = INSTANCE_RESET_SUCCESS
    if type(template) == "string" then
        local pattern = "^" .. template:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1")
            :gsub("%%%%s", "(.+)") .. "$"
        local name = message:match(pattern)
        if name then
            return name
        end
    end
    return message:match("^(.+) ha[sv]e? been reset%.?$")
end

--[[
    Resetting instances does not clear a lockout you are saved to: the trash goes, the
    bosses already dead stay dead. So a reset naming a saved instance must leave its
    defeats alone, or clearing a dungeon throws away a raid night's progress. Era
    dungeons are never saved, which is why they always clear.
]]
local function IsInstanceSaved(instanceName)
    if not instanceName or not GetNumSavedInstances or not GetSavedInstanceInfo then
        return false
    end
    for i = 1, GetNumSavedInstances() do
        local name, _, _, _, locked, extended = GetSavedInstanceInfo(i)
        if name == instanceName and (locked or extended) then
            return true
        end
    end
    return false
end

local function OnSystemMessage(message)
    local instanceName = GetResetInstanceName(message)
    if instanceName then
        if IsInstanceSaved(instanceName) then
            DebugPrint("Ignoring reset of saved instance:", instanceName)
            return
        end
        DebugPrint("Detected instance reset:", instanceName)
        --[[
            The game's name for an instance is not always the one the data uses, and
            a reset that matches nothing clears nothing while looking like it worked.
            Say so rather than failing quietly; the name printed here is what the data
            would have to match.
        ]]
        if not ResetEncountersForInstance(instanceName) then
            DebugPrint("Reset matched no tracked instance:", instanceName)
        end
    end
end

--[[
	COMBAT_LOG_EVENT_UNFILTERED is restricted on Forever, so it is skipped there.
	Losing it costs the UNIT_DIED path only; ENCOUNTER_END and BOSS_KILL both fire on
	that client and cover boss detection between them. The combat log is the fallback
	for Era, where those two do not fire.
]]
local eventFrame = CreateFrame("Frame")
Compat.RegisterEvents(eventFrame,
	"ENCOUNTER_END",
	"BOSS_KILL",
	"COMBAT_LOG_EVENT_UNFILTERED",
	"UPDATE_MOUSEOVER_UNIT",
	"CHAT_MSG_SYSTEM")

eventFrame:SetScript("OnEvent", function(self, event, ...)
    if event == "ENCOUNTER_END" then
        DebugPrint("ENCOUNTER_END event received")
        OnEncounterEnd(...)
    elseif event == "BOSS_KILL" then
        DebugPrint("BOSS_KILL event received")
        OnBossKill(...)
    elseif event == "COMBAT_LOG_EVENT_UNFILTERED" then
        local GetEventInfo = CombatLogGetCurrentEventInfo
            or (C_CombatLog and C_CombatLog.GetCurrentEventInfo)
        if not GetEventInfo then return end
        local _, subEvent, _, _, _, _, _, destGUID, destName = GetEventInfo()
        if subEvent == "UNIT_DIED" then
            DebugPrint("UNIT_DIED:", destName)
            OnUnitDied(destGUID, destName)
        end
    elseif event == "CHAT_MSG_SYSTEM" then
        local message = ...
        OnSystemMessage(message)
    elseif event == "UPDATE_MOUSEOVER_UNIT" then
        DebugPrintMouseoverNpcId()
    end
end)

_G.AGC_ToggleDebug = function()
    AdventureGuideClassic_DebugEvents = not AdventureGuideClassic_DebugEvents
    if AdventureGuideClassic_DebugEvents then
        print("|cffff9900[AGC]|r Debug output ENABLED")
    else
        print("|cffff9900[AGC]|r Debug output DISABLED")
    end
end

_G.AGC_ResetAllEncounters = function()
    ResetAllEncounters()
end

--[[
    Mark a boss beaten without beating it. Goes through the same function the three
    detection paths do, so it records and persists exactly as a real kill would --
    which is the point, for checking that progress survives a reload.
]]
_G.AGC_MarkDefeated = function(instanceName, bossName)
    if not instanceName or not bossName then
        print("|cffff9900[AGC]|r Usage: AGC_MarkDefeated(\"Instance\", \"Boss\")")
        return
    end
    if MarkEncounterDefeatedInInstanceData(instanceName, bossName) then
        _G.AdventureGuideClassic_UI_Encounters_Refresh = true
        print(("|cff00ff00[AGC]|r Marked %s in %s as defeated"):format(bossName, instanceName))
    else
        print(("|cffff5555[AGC]|r No boss named %s in %s"):format(bossName, instanceName))
    end
end

--[[
    A kill without the fight: the whole sequence a real one runs, toast and sound
    included, where AGC_MarkDefeated records quietly. The boss is matched the way
    the detection paths match it, through BuildNpcLookup, so a name they would
    not find is not found here either.

    The toast is debounced as a real kill's is: the same boss again within
    DEBOUNCE_TIME is recorded but not announced, which is what keeps the three
    detection paths from toasting one kill three times. Simulating that is part of
    the point, so it is left in and said.
]]
_G.AGC_SimulateKill = function(instanceName, bossName)
    if not instanceName or not bossName then
        print("|cffff9900[AGC]|r Usage: AGC_SimulateKill(\"Instance\", \"Boss\")")
        return
    end
    local encounter = BuildNpcLookup(instanceName)[bossName]
    if not encounter then
        print(("|cffff5555[AGC]|r No boss named %s in %s"):format(tostring(bossName), instanceName))
        return
    end
    local _, notified = HandleKill(instanceName, encounter.name)
    if notified then
        print(("|cff00ff00[AGC]|r Simulated a kill of %s in %s"):format(encounter.name, instanceName))
    else
        print(("|cff00ff00[AGC]|r Simulated a kill of %s in %s; toast debounced (same boss within %ds)")
            :format(encounter.name, instanceName, DEBOUNCE_TIME))
    end
end

_G.AGC_MarkInstanceDefeated = function(instanceName)
    local instance = instanceName and InstanceService.GetInstanceByName(instanceName)
    if not instance then
        print("|cffff9900[AGC]|r Usage: AGC_MarkInstanceDefeated(\"Instance\")")
        return
    end
    local marked = 0
    local encounters = InstanceService.GetEncounters(instance)
    for _, encounter in ipairs(encounters) do
        if encounter.name and MarkEncounterDefeatedInInstanceData(instance.name, encounter.name, true) then
            marked = marked + 1
        end
    end
    _G.AdventureGuideClassic_UI_Encounters_Refresh = true
    print(("|cff00ff00[AGC]|r Marked %d of %d in %s as defeated")
        :format(marked, #encounters, instance.name))
end

--[[
    Clear every dungeon's defeats and leave the raids alone.

    A saved raid is a real lockout: those bosses stay dead until the server says
    otherwise, so clearing our record of them would only make the journal disagree
    with the game. Asked through GetSavedInstanceInfo rather than assuming "raids are
    saved and dungeons are not", which is right for a raid nobody is saved to as well
    as for a dungeon that somehow is.
]]
_G.AGC_ResetAllDungeons = function()
    local cleared, skipped = 0, 0
    for _, dungeon in ipairs(InstanceService.GetClientDungeons()) do
        if dungeon.name then
            if IsInstanceSaved(dungeon.name) then
                skipped = skipped + 1
            elseif ResetEncountersForInstance(dungeon.name) then
                cleared = cleared + 1
            end
        end
    end
    print(("|cff00ff00[AGC]|r Cleared %d dungeon(s); left %d saved instance(s) alone")
        :format(cleared, skipped))
end

_G.AGC_ResetInstance = function(instanceName)
    if instanceName then
        ResetEncountersForInstance(instanceName)
    else
        print("|cffff9900[AGC]|r Usage: AGC_ResetInstance(\"Instance Name\")")
    end
end

C_Timer.NewTicker(30, function()
    local now = GetTime()
    for name, time in pairs(recentlyDefeated) do
        if (now - time) > DEBOUNCE_TIME * 2 then
            recentlyDefeated[name] = nil
        end
    end
end)

return EncounterObjective
