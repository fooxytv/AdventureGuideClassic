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
			-- An entry missing its id or its name cannot be asked about or shown.
			local whole = entry.id ~= nil and entry.name ~= nil
			if whole and not theirs then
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

local INSIDE = "inside the dungeon"

--[[
	Where a place is, in the words shown beside its name: its zone, or "inside the
	dungeon". nil when neither is known. `place` is what GetStart or GetTurnIn returns.

	Inside the dungeon is said in those words and nothing else. The source names a
	sub-area there ("Blackrock Depths Shadowforge City"), which reads as somewhere to
	travel to and helps nobody who is already through the door.

	One function because the Quests tab and the search results both say it, and the
	two should not come to word it differently.
]]
function QuestService.GetPlaceZone(place)
	if not place then return nil end
	if place.inside then return INSIDE end
	return place.zone
end

--[[
	A place in words: "Scout Riell, Westfall 56.7, 47.4". nil for a place with no
	name, which has nothing to say.

	An item has no place at all, so it is named as what it is. Inside the dungeon no
	point is given even if the data holds one: instance spawns are recorded without
	real coordinates.

	Coordinates are shown whenever they are known, including on a client that cannot
	open the map they are on: the numbers are still worth reading.
]]
local function PlaceText(place)
	if not place.name then return nil end
	if place.kind == "item" then return place.name .. " (item)" end
	if place.inside then return place.name .. ", " .. INSIDE end
	local text = place.name
	if place.zone then text = text .. ", " .. place.zone end
	if place.x and place.y then
		local point = ("%.1f, %.1f"):format(place.x * 100, place.y * 100)
		text = text .. (place.zone and " " or ", ") .. point
	end
	return text
end

--[[
	A line can be pinned only where there is both a map to open and a point on it,
	and never inside the dungeon. nil when the place has no name to show.
]]
local function PlaceLine(kind, label, role, place)
	local text = place and PlaceText(place)
	if not text then return nil end
	local pinned = not place.inside and place.mapID and place.x and place.y
	return {
		kind = kind,
		label = label,
		text = text,
		role = pinned and role or nil,
		mapID = pinned and place.mapID or nil,
		zone = place.zone,
	}
end

--[[
	The lines of an open row. The start is worth a line only when it says more than
	the closed row does -- a point, or that it is inside -- or when there is something
	else to show it beside. A giver and a zone alone are not a detail.
]]
local function DetailLines(quest)
	local lines = { }
	if not quest then return lines end

	if quest.objective then
		table.insert(lines, { kind = "objective", text = quest.objective })
	end

	local start = QuestService.GetStart(quest)
	local startLine = PlaceLine("start", "Start", "start", start)
	local startIndex = #lines + 1

	local turnIn = PlaceLine("turnin", "Hand in", "turnin", QuestService.GetTurnIn(quest))
	if turnIn then table.insert(lines, turnIn) end

	local anyOne, anyDone = { }, false
	local prerequisites = QuestService.GetPrerequisites(quest)
	for _, entry in ipairs(prerequisites) do
		if not entry.all then
			table.insert(anyOne, entry.name)
			anyDone = anyDone or entry.done
		end
	end
	if #anyOne > 0 then
		table.insert(lines, { kind = "requires", label = "First",
			text = table.concat(anyOne, " or "), done = anyDone })
	end
	for _, entry in ipairs(prerequisites) do
		if entry.all then
			table.insert(lines, { kind = "requires", label = "First", text = entry.name, done = entry.done })
		end
	end

	if startLine and (#lines > 0 or start.inside or (start.x and start.y)) then
		table.insert(lines, startIndex, startLine)
	end
	return lines
end

--[[
	Whether opening a quest's row would show anything the closed row does not: an
	objective, a hand-in, a point or "inside the dungeon" for the start, or something
	to do first.

	Answered by building the lines, so a row can never offer to open and then be
	empty, and never offers to open on a point that belongs to the other faction's
	giver.
]]
function QuestService.HasDetails(quest)
	return #DetailLines(quest) > 0
end

--[[
	What an open row draws, top to bottom, as data so it can be checked without the
	game. Empty when HasDetails is false.

	  { kind = "objective", text }
	  { kind = "start",    label = "Start",   text, role = "start"  | nil, mapID, zone }
	  { kind = "turnin",   label = "Hand in", text, role = "turnin" | nil, mapID, zone }
	  { kind = "requires", label = "First",   text, done }

	`role` is set where the place can be pinned, and `mapID` with it. Quests of which
	any one will do share a single line, joined with "or" and done when one of them
	is; a quest that must be done whatever else is has a line to itself.
]]
function QuestService.GetDetailLines(quest)
	return DetailLines(quest)
end

--[[
	The mark: the one place currently pinned, { questID, role, mapID, x, y, title,
	waypoint }.

	`role` is "start" or "turnin" and says which end of the quest the place is; both it
	and `questID` are nil for a mark made by SetMarkAt, which belongs to no quest.
	`x` and `y` are 0..1 on `mapID`, `title` is the place's name, and `waypoint` is what
	Compat.SetWaypoint answered, which decides who draws the mark:

	  "native"  the game's own waypoint was set, and its pin is the mark. We draw
	            nothing, and the mark lasts only as long as that pin is ours.
	  "marker"  there was no waypoint to set, or setting it failed: our own marker
	            is the mark (ui/MapMarker.lua).

	The word is to be relied on: Compat.SetWaypoint answers "native" only once the
	client's call to set the waypoint has returned without raising.

	Not saved. After a reload the mark is forgotten, and a waypoint we set stays where
	it is until the player clears it.
]]
local mark
local markListeners = { }

function QuestService.RegisterMarkListener(listener)
	table.insert(markListeners, listener)
end

local function NotifyMarkChanged()
	for _, listener in ipairs(markListeners) do
		listener()
	end
end

-- The only caller of Compat.ClearWaypoint: a waypoint goes when its mark does, and at
-- no other time -- provided it can still be shown to be the one we set. Where it cannot
-- (the player has placed their own since, or the client cannot read a waypoint back),
-- the mark goes and the waypoint stays. Says nothing to the listeners; the callers do,
-- once each.
local function DropMark()
	if not mark then return false end
	mark = nil
	Compat.ClearWaypoint()
	return true
end

-- The old mark is dropped before the new waypoint is set, so a new place that cannot
-- take a waypoint does not leave the old one behind.
local function PlaceMark(questID, role, mapID, x, y, title)
	if type(x) ~= "number" or type(y) ~= "number" then return nil end
	if not Compat.PlanWaypoint(mapID) then return nil end
	DropMark()
	mark = {
		questID = questID, role = role, mapID = mapID, x = x, y = y, title = title,
		waypoint = Compat.SetWaypoint(mapID, x, y),
	}
	NotifyMarkChanged()
	return mark
end

--[[
	Whether that end of a quest is still worth marking: where it starts until the quest
	is taken, where it is handed in until it is done.

	The other side of ReconcileMark, further down, and asked of the game in the same
	way rather than through GetState. A mark that would be cleared again the next time
	the quest log stirs is not one to offer, and a previewed state must not offer it.
]]
function QuestService.CanMark(quest, role)
	if not quest or not quest.id then return false end
	if IsCompleted(quest.id) then return false end
	if role == "start" then return not IsOnQuest(quest.id) end
	return role == "turnin"
end

--[[
	Marks where a quest starts (`role` "start") or is handed in ("turnin"), replacing
	any mark there was, and returns the new mark.

	nil, with the old mark left exactly as it was, when that place has no point, is on
	a map this client does not know, or is an end of the quest already behind the
	player (see CanMark): there is nothing to pin.
]]
function QuestService.SetMark(quest, role)
	if not QuestService.CanMark(quest, role) then return nil end
	local place
	if role == "start" then
		place = QuestService.GetStart(quest)
	elseif role == "turnin" then
		place = QuestService.GetTurnIn(quest)
	end
	if not place or not place.mapID then return nil end
	return PlaceMark(quest.id, role, place.mapID, place.x, place.y, place.name)
end

-- A mark that belongs to no quest, for the AGC_Waypoint helper. Refused on the same
-- terms, and never cleared by a quest being accepted or handed in.
function QuestService.SetMarkAt(mapID, x, y, title)
	return PlaceMark(nil, nil, mapID, x, y, title)
end

--[[
	A mark carried by the game's pin goes when that pin does: the player removed it
	from the map, or put their own somewhere else. Their pin is not touched -- DropMark
	only ever clears a waypoint that is still ours, and this one is not.

	Run when the client says the waypoint changed, and again whenever the mark is asked
	for, so a client without that event still catches up the next time a quest row or
	the map looks. Setting and clearing our own waypoint also raise the event; by then
	the waypoint reads back as ours, or there is no mark, and nothing happens.
]]
local function FollowWaypoint()
	if not mark or mark.waypoint ~= "native" then return end
	if not Compat.IsWaypointLost() then return end
	DropMark()
	NotifyMarkChanged()
end

function QuestService.GetMark()
	FollowWaypoint()
	return mark
end

-- The mark when our own marker is what shows it, else nil: one the game's pin
-- carries is not ours to draw.
function QuestService.GetMarker()
	local current = QuestService.GetMark()
	if current and current.waypoint ~= "native" then return current end
	return nil
end

-- That marker when it is on this map, else nil: what ui/MapMarker.lua draws.
function QuestService.GetMarkOn(mapID)
	local marker = QuestService.GetMarker()
	if marker and mapID and marker.mapID == mapID then return marker end
	return nil
end

-- Forgets the mark and takes our waypoint with it. true when there was one.
function QuestService.ClearMark()
	if not DropMark() then return false end
	NotifyMarkChanged()
	return true
end

--[[
	A mark has done its job once the player has done what it pointed at: accepted the
	quest for a `start` mark, handed it in for a `turnin` mark.

	The events only say "look again". Their arguments are not read, because where the
	quest id sits differs by client (/run AGC_ProbeWaypoint() prints what this one
	sends); the mark's own quest is asked about instead. The game is asked directly
	rather than through GetState, so previewing quest states cannot clear a mark.
]]
local function ReconcileMark()
	if not mark or not mark.questID then return end
	local done = IsCompleted(mark.questID)
	if mark.role == "start" then
		done = done or IsOnQuest(mark.questID)
	end
	if done then QuestService.ClearMark() end
end

-- USER_WAYPOINT_UPDATED is the game saying its waypoint was set, moved or removed. A
-- client without the event refuses the registration, which Compat.RegisterEvents
-- swallows, and the mark is then followed only when it is asked for.
local markFrame = CreateFrame("Frame")
markFrame:SetScript("OnEvent", function()
	FollowWaypoint()
	ReconcileMark()
end)
Compat.RegisterEvents(markFrame, "QUEST_ACCEPTED", "QUEST_TURNED_IN", "QUEST_LOG_UPDATE",
	"USER_WAYPOINT_UPDATED")

function QuestService.HasQuests(instanceName)
	if not instanceName then return false end
	local quests = byInstance[instanceName]
	if not quests then return false end

	for _, quest in ipairs(quests) do
		if PassesFaction(quest) then return true end
	end
	return false
end
