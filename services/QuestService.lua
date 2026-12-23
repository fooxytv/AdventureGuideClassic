--[[
Copyright (C) 2023 FooxyTV (simon@fooxy.tv)
All rights reserved.

Programming by: FooxyTV
]]
select(2, ...).SetupGlobalFacade()

QuestService = { }

local byInstance = { }

--[[
	Registered from data/Quests/<flavour>/<Dungeon>.lua, which tools/gen_dungeon_quests.py
	generates from a Questie checkout. Keyed on the instance name because that is what
	the data files and the UI both already have to hand.
]]
function QuestService.Register(instanceName, quests)
	byInstance[instanceName] = quests
end

--[[
	Whether the player has this quest in their log.

	C_QuestLog.IsOnQuest is the direct answer and is present on Era, SoD, TBC and
	Forever alike. The log-index fallback is there for a client that has the namespace
	without that particular call rather than for any one we know of.
]]
local function IsOnQuest(questID)
	if not C_QuestLog then return false end
	if C_QuestLog.IsOnQuest then
		return C_QuestLog.IsOnQuest(questID) == true
	end
	if C_QuestLog.GetLogIndexForQuestID then
		return C_QuestLog.GetLogIndexForQuestID(questID) ~= nil
	end
	return false
end

local function IsCompleted(questID)
	if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then
		return C_QuestLog.IsQuestFlaggedCompleted(questID) == true
	end
	return false
end

--[[
	"completed", "active" or "available".

	Completed is checked first: a repeatable quest can be both flagged complete and
	sitting in the log, and the tick is the more useful thing to say about it.
]]
--[[
	A state forced for previewing. Seeing how a row is drawn in progress or handed in
	otherwise means finding, accepting and completing a real quest for each one.

	nil is the normal case and means ask the game, so nothing but an explicit call
	changes what a player sees.
]]
local previewState

local VALID_STATES = { available = true, active = true, completed = true }

function QuestService.SetPreviewState(state)
	if state ~= nil and not VALID_STATES[state] then return false end
	previewState = state
	return true
end

function QuestService.GetPreviewState()
	return previewState
end

function QuestService.GetState(questID)
	if previewState then return previewState end
	if not questID then return "available" end
	if IsCompleted(questID) then return "completed" end
	if IsOnQuest(questID) then return "active" end
	return "available"
end

--[[
	A quest's own faction, or nil when either side can take it. The generator only
	writes the field when the quest is restricted, so nil is the common case.
]]
local function PassesFaction(quest)
	if not quest.side then return true end
	return quest.side == UnitFactionGroup("player")
end

function QuestService.GetQuests(instanceName)
	local quests = byInstance[instanceName]
	if not quests then return { } end

	local result = { }
	for _, quest in ipairs(quests) do
		if PassesFaction(quest) then
			table.insert(result, quest)
		end
	end
	return result
end

--[[
	The marker for a quest's state: an exclamation mark for one going spare, a question
	mark for one in the log, a tick for one done.

	Here rather than in the Quests tab because the search results show the same thing,
	and two copies of this table would drift.
]]
local STATE_ICON = {
	available = "Interface/GossipFrame/AvailableQuestIcon",
	active    = "Interface/GossipFrame/ActiveQuestIcon",
	completed = "Interface/RaidFrame/ReadyCheck-Ready",
}

function QuestService.GetStateIcon(questID)
	return STATE_ICON[QuestService.GetState(questID)] or STATE_ICON.available
end

--[[
	Every quest the addon knows about, paired with the instance it belongs to, faction
	filtered the same way the tab is. For the search box, which has no instance in hand
	to ask about.
]]
function QuestService.GetAllQuests()
	local all = { }
	for instanceName, quests in pairs(byInstance) do
		for _, quest in ipairs(quests) do
			if PassesFaction(quest) then
				table.insert(all, { quest = quest, instanceName = instanceName })
			end
		end
	end
	return all
end

--[[
	A quest by its id, and the instance it is registered under. Not faction filtered:
	a prerequisite can be asked about whichever side it belongs to.

	The index is rebuilt from what is registered now, so a list registered again or
	taken away is not remembered. A quest filed under two instances answers with the
	first by name, so the answer does not depend on the order `pairs` walks in.
]]
function QuestService.GetByID(questID)
	if not questID then return nil end
	local found, where
	for instanceName, quests in pairs(byInstance) do
		for _, quest in ipairs(quests) do
			if quest.id == questID and (not where or instanceName < where) then
				found, where = quest, instanceName
			end
		end
	end
	return found, where
end

local function PlayerFaction()
	local faction = UnitFactionGroup("player")
	if faction == "Alliance" or faction == "Horde" then return faction end
	return nil
end

--[[
	Which of a quest's givers to send this player to: the quest itself, or one of its
	`otherStarts`.

	The data names the first giver the source lists and says which faction it serves.
	That first one is often the other side's -- Tabetha's Task is given in Undercity,
	Ironforge, Stormwind and Orgrimmar, and Undercity comes first. So when the first
	is the other faction's, the first of the rest that is ours or anyone's is used
	instead. When none fits, or the client does not say which side the player is on,
	the first stands: a giver that may be wrong is more use than none.
]]
local function PickStart(quest)
	local faction = PlayerFaction()
	if not faction or not quest.startSide or quest.startSide == faction then return quest end
	for _, other in ipairs(quest.otherStarts or { }) do
		if not other.startSide or other.startSide == faction then return other end
	end
	return quest
end

--[[
	A place as the UI wants it. The data holds percentages beside a map id; a marker
	wants fractions, and the map id only where this client knows the map.

	Without a usable map the point is still returned, so the coordinates can be shown
	as text, but nothing should be pinned on a map that cannot be opened.
]]
local function Place(name, kind, zone, mapID, at, inside)
	return {
		name = name,
		kind = kind or "npc",
		zone = zone,
		mapID = Compat.IsMapUsable(mapID) and mapID or nil,
		x = at and at[1] / 100 or nil,
		y = at and at[2] / 100 or nil,
		inside = inside == true,
	}
end

--[[
	Where a quest starts, for this player's faction: nil when no starter is recorded,
	else { name, kind, zone, mapID, x, y, inside, id, display, side }.

	`kind` is "npc", "object" or "item". `x` and `y` are 0..1, nil when there is no
	point. `inside` is true when the starter is in the quest's own dungeon. `id` and
	`display` are the NPC and its model, nil for an object or item. `side` is the
	faction this giver serves, nil when it serves both or that is not known.
]]
function QuestService.GetStart(quest)
	if not quest or not quest.startedBy then return nil end
	local start = PickStart(quest)
	local place = Place(start.startedBy, start.startKind, start.startZone, start.startZoneMap,
		start.startAt, start.startsInside)
	place.id = start.startedById
	place.display = start.startedByDisplay
	place.side = start.startSide
	return place
end

--[[
	Where a quest is handed in: nil when that is not recorded, else
	{ name, kind, zone, mapID, x, y, inside }, as GetStart. `kind` is "npc" or "object".
]]
function QuestService.GetTurnIn(quest)
	if not quest or not quest.endedBy then return nil end
	return Place(quest.endedBy, quest.endKind, quest.endZone, quest.endZoneMap,
		quest.endAt, quest.endsInside)
end

--[[
	What has to be done first: an array of { id, name, done, all }, empty when nothing.
	`requires` comes first with `all` false -- any one of those will do -- then
	`requiresAll` with `all` true.

	Two things are tidied, each within its own list. A quest we know to be the other
	faction's is left out, which is knowable only when it is one of ours and carries a
	`side`. And quests of one name are one line: the two factions often have their own
	copy of the same step, under two ids, and neither says whose it is. The line keeps
	the first id and is done when any of the copies is.

	`done` asks the game directly rather than GetState, so previewing quest states
	does not colour the prerequisites.
]]
function QuestService.GetPrerequisites(quest)
	local result = { }
	if not quest then return result end
	local faction = PlayerFaction()

	local function add(list, all)
		local byName = { }
		for _, entry in ipairs(list or { }) do
			local known = QuestService.GetByID(entry.id)
			local theirs = faction and known and known.side and known.side ~= faction
			if not theirs then
				local done = IsCompleted(entry.id)
				local line = byName[entry.name]
				if line then
					line.done = line.done or done
				else
					line = { id = entry.id, name = entry.name, done = done, all = all }
					byName[entry.name] = line
					table.insert(result, line)
				end
			end
		end
	end

	add(quest.requires, false)
	add(quest.requiresAll, true)
	return result
end

function QuestService.HasQuests(instanceName)
	if not instanceName then return false end
	local quests = byInstance[instanceName]
	if not quests then return false end

	for _, quest in ipairs(quests) do
		if PassesFaction(quest) then return true end
	end
	return false
end
