--[[
Copyright (C) 2023 FooxyTV (simon@fooxy.tv)
All rights reserved.

Programming by: FooxyTV
]]
select(2, ...).SetupGlobalFacade()

--[[
	Which client the addon is running on.

	Forever (1.60.x) is the reason this file exists. It reports
	WOW_PROJECT_ID == WOW_PROJECT_MAINLINE exactly as retail does, yet carries a
	vanilla-shaped interface version of 16001, so neither value identifies it alone --
	the pair does. Blizzard's own name for the client is "camelot", which is the token
	its TOC files gate on, but nothing in Lua exposes that, so the pair is what we get.

	Resolved once here so no call site has to reason about it. Nothing else in the
	addon should read GetBuildInfo or WOW_PROJECT_ID directly.
]]

Compat = { }

local tocVersion = select(4, GetBuildInfo())

local isMainlineProject = WOW_PROJECT_ID ~= nil
	and WOW_PROJECT_MAINLINE ~= nil
	and WOW_PROJECT_ID == WOW_PROJECT_MAINLINE

-- Retail's interface versions run to six digits (110000 and up). Forever's are five.
local RETAIL_MIN_TOC = 100000

--[[
	Which .toc the client chose to load, which is the client's own answer about what it is.

	Forever used to report WOW_PROJECT_MAINLINE, so that plus a five-digit interface
	version identified it. Build 1.60.1.70205 reports WOW_PROJECT_ID 18 instead -- neither
	mainline nor classic -- so the test failed and Forever was detected as Era, hiding its
	own instances and offering Era's.

	An unfamiliar project id will keep happening on a beta. The loaded .toc does not have
	that problem: the client matches our file suffixes itself, so only a camelot client
	loads AdventureGuideClassic_Camelot.toc. The project-id rule is kept underneath for
	older Forever builds and for any client where the metadata cannot be read.
]]
local function LoadedTocFlavor()
	if not (C_AddOns and C_AddOns.GetAddOnMetadata) then return nil end
	local ok, value = pcall(C_AddOns.GetAddOnMetadata, addonName, "X-TocFlavor")
	if ok then return value end
	return nil
end

local tocFlavor = LoadedTocFlavor()
local isForeverToc = (tocFlavor == "camelot")
	or (tocFlavor == "mainline" and tocVersion < RETAIL_MIN_TOC)

--[[
	A third signal, because the first two can both fail at once.

	The .toc test needs metadata that may not be readable while the addon is still
	loading, and the project-id test needs an id we have seen before. The interface
	version is readable from the first line of the file and belongs to nobody else:
	Forever's 1.60.x reports 16001, while Era is 115xx, TBC 205xx, Wrath 3xxxx, Cata
	4xxxx and retail 11xxxx. Nothing on the Classic line is anywhere near 16xxx.

	Excluded for a client reporting WOW_PROJECT_CLASSIC, so that if Era ever does reach
	1.60 it is not mistaken for Forever.
]]
local isClassicProject = WOW_PROJECT_ID ~= nil
	and WOW_PROJECT_CLASSIC ~= nil
	and WOW_PROJECT_ID == WOW_PROJECT_CLASSIC

local isForeverVersion = tocVersion >= 16000
	and tocVersion <= 16999
	and not isClassicProject

local flavor
if isForeverToc or isForeverVersion then
	flavor = "forever"
elseif isMainlineProject then
	flavor = (tocVersion < RETAIL_MIN_TOC) and "forever" or "retail"
elseif tocVersion >= 40000 then
	flavor = "cata"
elseif tocVersion >= 30000 then
	flavor = "wrath"
elseif tocVersion >= 20000 then
	flavor = "tbc"
else
	flavor = "era"
end

-- What LoadedTocFlavor() saw during load, kept so /agcprobe can show it. Metadata read
-- later may differ from metadata read while the addon is still loading, and that
-- difference is the first thing to check when detection looks wrong.
Compat.tocFlavorAtLoad = tocFlavor

Compat.tocVersion = tocVersion
Compat.flavor = flavor

Compat.isForever = (flavor == "forever")
Compat.isRetail = (flavor == "retail")
Compat.isTBC = (flavor == "tbc")

--[[
	The Classic progression line: Era, Season of Discovery, TBC, Wrath, Cata.

	Forever is excluded on purpose. Its interface version would pass for vanilla, but
	it is a separate content line with its own instance list, and treating it as Era
	offers the player raids that do not exist there.
]]
-- Era, SoD, TBC, Wrath, Cata. Derived from the resolved flavour rather than from the
-- project id, which said "not mainline" for Forever's new id and so counted it as Classic.
Compat.isClassicLine = (flavor == "era" or flavor == "tbc"
	or flavor == "wrath" or flavor == "cata")

--[[
	The 1.x Classic client specifically -- Era or SoD, but not TBC and not Forever.
	This is the distinction the loot and spell filters care about, since their data is
	authored against vanilla.
]]
Compat.isEraClient = Compat.isClassicLine and tocVersion < 20000

--[[
	C_Seasons is a Classic-line namespace and is absent on Forever, where reaching it
	unguarded is a hard error rather than a nil result. Every season read goes through
	here so a missing namespace can never reach a call site.
]]
function Compat.GetActiveSeason()
	if C_Seasons and C_Seasons.GetActiveSeason then
		return C_Seasons.GetActiveSeason() or 0
	end
	return 0
end

function Compat.HasActiveSeason()
	if C_Seasons and C_Seasons.HasActiveSeason then
		return C_Seasons.HasActiveSeason() == true
	end
	return false
end

--[[
	Clients whose loot tables are vanilla's: Era, SoD and Forever.

	Forever's instance list differs from Era's, but where it shares an instance it
	shares the item ids, so loot tagged "era" or "classic" is right there and loot
	tagged "tbc" is not. This is deliberately a wider set than isEraClient.
]]
Compat.isVanillaLoot = Compat.isEraClient or Compat.isForever

--[[
	Whether Druids can use polearms: from Wrath (3.0) on. Era, SoD, TBC and Forever
	are all before that. A function over the flavour rather than a flag, so the
	client tuner's pretend flavour reaches it without SetPretend having to know.
]]
local POLEARM_DRUID_FLAVORS = { wrath = true, cata = true, retail = true }

function Compat.DruidsUsePolearms()
	return POLEARM_DRUID_FLAVORS[Compat.flavor] == true
end

--[[
	A spell's name and icon.

	The GetSpellInfo global is gone on the mainline-family clients, Forever included,
	where calling it is a nil-value error. C_Spell.GetSpellInfo replaces it and returns
	a table rather than a list of values, so this is a real shim rather than an alias
	like the GetItemInfo ones dotted around the addon -- C_Item kept the old signature,
	C_Spell did not.

	Returns nil for an unknown spell on every client, so callers have one case to
	handle instead of two.
]]
function Compat.GetSpellInfo(spellID)
	if not spellID then return nil end

	if C_Spell and C_Spell.GetSpellInfo then
		local info = C_Spell.GetSpellInfo(spellID)
		if not info then return nil end
		return info.name, info.iconID
	end

	if _G.GetSpellInfo then
		local name, _, icon = _G.GetSpellInfo(spellID)
		return name, icon
	end

	return nil
end

--[[
	An item's icon texture, from static client data, so it answers at once for an item
	the client has never seen and needs no GET_ITEM_INFO_RECEIVED round trip.

	The GetItemIcon global does not exist on Forever (confirmed in game). Tried in
	order: C_Item.GetItemIconByID, the global, then the icon -- fifth return -- of
	GetItemInfoInstant, global or C_Item. Returns nil when none of them has one, so a
	caller has one case to handle.
]]
function Compat.GetItemIcon(itemID)
	if not itemID then return nil end

	if C_Item and C_Item.GetItemIconByID then
		local icon = C_Item.GetItemIconByID(itemID)
		if icon then return icon end
	end

	if _G.GetItemIcon then
		local icon = _G.GetItemIcon(itemID)
		if icon then return icon end
	end

	local instant = (C_Item and C_Item.GetItemInfoInstant) or _G.GetItemInfoInstant
	if instant then
		local _, _, _, _, icon = instant(itemID)
		if icon then return icon end
	end

	return nil
end

--[[
	An item's level, or nil when the client cannot say.

	Which item-level call each client carries is not settled -- /agcprobe reports it --
	so every candidate is tried in turn: GetDetailedItemLevelInfo from C_Item and as a
	global, then the fourth return of GetItemInfo, C_Item first. nil both for an item
	the client has not cached yet and for a client with none of these, so a caller
	treats "unknown" as unknown rather than as zero.
]]
function Compat.GetItemLevel(item)
	if not item then return nil end

	local detailed = (C_Item and C_Item.GetDetailedItemLevelInfo) or _G.GetDetailedItemLevelInfo
	if detailed then
		local level = detailed(item)
		if level and level > 0 then return level end
	end

	local getInfo = (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo
	if getInfo then
		local _, _, _, level = getInfo(item)
		if level and level > 0 then return level end
	end

	return nil
end

--[[
	The level a character needs to equip an item: GetItemInfo's fifth return, C_Item
	first. nil until the item is cached, like the item level beside it.
]]
function Compat.GetItemRequiredLevel(item)
	if not item then return nil end
	local getInfo = (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo
	if not getInfo then return nil end
	local name, _, _, _, minLevel = getInfo(item)
	if not name then return nil end
	return minLevel or 0
end

--[[
	An item's quality (0 poor ... 3 rare, 4 epic): GetItemInfo's third return, C_Item
	first. nil until the item is cached, like the two above.
]]
function Compat.GetItemQuality(item)
	if not item then return nil end
	local getInfo = (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo
	if not getInfo then return nil end
	local name, _, quality = getInfo(item)
	if not name then return nil end
	return quality
end

--[[
	Where an item goes and what kind it is: equipLoc ("INVTYPE_HEAD"), classID and
	subclassID, from GetItemInfoInstant -- static client data, so it answers for an
	item the client has never seen. C_Item's first, then the global. nil when neither
	exists or the item is unknown.
]]
function Compat.GetEquipLoc(item)
	if not item then return nil end
	local instant = (C_Item and C_Item.GetItemInfoInstant) or _G.GetItemInfoInstant
	if not instant then return nil end
	local _, _, _, equipLoc, _, classID, subclassID = instant(item)
	return equipLoc, classID, subclassID
end

--[[
	The instances this character is saved to, as
	{ { name, locked, resetsIn, isRaid, numEncounters, encounterProgress } }: the
	client's own name for each, whether the lockout still holds (an extended one
	counts), seconds until it resets, whether it is a raid, and how many bosses it
	has and how many are down this lockout -- GetSavedInstanceInfo's 11th and 12th
	returns, nil where a client does not give them, which a caller reads as
	unknown. nil when the client has no saved-instance API, which is
	not known for Forever -- /agcprobe reports it -- so a caller treats nil as "cannot
	say", never as "saved to nothing".

	The list is the client's last answer from the server; RequestSavedInstances asks
	for a fresh one, which arrives as UPDATE_INSTANCE_INFO.
]]
function Compat.GetSavedInstances()
	local getCount, getInfo = _G.GetNumSavedInstances, _G.GetSavedInstanceInfo
	if not (getCount and getInfo) then return nil end
	local list = { }
	for index = 1, getCount() or 0 do
		local name, _, resetsIn, _, locked, extended, _, isRaid, _, _,
			numEncounters, encounterProgress = getInfo(index)
		if name then
			list[#list + 1] = {
				name = name,
				locked = (locked or extended) and true or false,
				resetsIn = resetsIn or 0,
				isRaid = isRaid and true or false,
				numEncounters = type(numEncounters) == "number" and numEncounters or nil,
				encounterProgress = type(encounterProgress) == "number" and encounterProgress or nil,
			}
		end
	end
	return list
end

--[[
	The character's skills by name, { [name] = rank }: professions, and on the
	Classic line every other skill line too (weapons, languages), which a caller
	looking up a profession simply never asks about.

	Two APIs, and which one a client has is not settled for Forever -- /agcprobe
	reports it -- so both are read where present: the skill-line list (the Classic
	line), then GetProfessions (the mainline family), whose answer wins. Empty when
	neither exists, so a caller finds no profession rather than an error.

	The names are the client's own, localised strings.

	A skill line under a collapsed header in the character's skill pane is not listed
	by GetSkillLineInfo, so a blacksmith who had collapsed "Professions" read as
	having no professions at all. Where the skill-line list is the only source, each
	collapsed header is opened, the list read, and the header closed again, so the
	pane is left as the player had it. Three things keep that from being a nuisance:

	- Opening and closing a header raises SKILL_LINES_CHANGED for every addon that
	  listens, so it is done at most once every SKILL_REOPEN_INTERVAL seconds; a read
	  in between reuses the last one for the hidden lines and reads the visible ones
	  fresh. A rank gained under a collapsed header is seen that much late.
	- A read made while the headers are being opened -- by anything that answers
	  that event at once -- reads what is visible and opens nothing, so this cannot
	  re-enter itself.
	- Where GetProfessions exists nothing is opened: it does not depend on the pane.

	Without ExpandSkillHeader and CollapseSkillHeader a hidden line stays unseen, as
	before.
]]
local SKILL_REOPEN_INTERVAL = 10
local openingHeaders = false
local openedRanks, openedAt

-- The lines the pane lists into `ranks`; true when a collapsed header hides some.
local function ReadSkillLines(getCount, getLine, ranks)
	local hidden = false
	for index = 1, getCount() or 0 do
		local name, isHeader, isExpanded, rank = getLine(index)
		if name and isHeader then
			if not isExpanded then hidden = true end
		elseif name and rank then
			ranks[name] = rank
		end
	end
	return hidden
end

--[[
	Every line, the hidden ones included. Opening a header moves every line below
	it down, so the walk goes top to bottom re-reading the count, and the headers are
	closed again by name from the bottom up, where closing one moves nothing still to
	be visited.
]]
local function ReadThroughCollapsedHeaders(getCount, getLine, expand, collapse)
	local closed = { }
	local index = 1
	while index <= (getCount() or 0) do
		local name, isHeader, isExpanded = getLine(index)
		if name and isHeader and not isExpanded then
			closed[name] = true
			expand(index)
		end
		index = index + 1
	end

	local ranks = { }
	ReadSkillLines(getCount, getLine, ranks)

	for line = getCount() or 0, 1, -1 do
		local name, isHeader, isExpanded = getLine(line)
		if name and isHeader and isExpanded and closed[name] then
			collapse(line)
		end
	end
	return ranks
end

function Compat.GetProfessions()
	local ranks = { }

	local getList, getInfo = _G.GetProfessions, _G.GetProfessionInfo
	local getCount, getLine = _G.GetNumSkillLines, _G.GetSkillLineInfo
	if getCount and getLine then
		local hidden = ReadSkillLines(getCount, getLine, ranks)
		local expand, collapse = _G.ExpandSkillHeader, _G.CollapseSkillHeader
		if hidden and expand and collapse and not openingHeaders
			and not (getList and getInfo) then
			local now = GetTime()
			if not openedAt or now - openedAt >= SKILL_REOPEN_INTERVAL then
				openingHeaders = true
				local ok, all = pcall(ReadThroughCollapsedHeaders, getCount, getLine,
					expand, collapse)
				openingHeaders = false
				openedRanks, openedAt = ok and all or nil, now
			end
			-- The fresh visible read wins over the remembered one.
			for name, rank in pairs(openedRanks or { }) do
				if ranks[name] == nil then ranks[name] = rank end
			end
		end
	end

	if getList and getInfo then
		-- prof1, prof2, archaeology, fishing, cooking, with nils for the ones missing.
		local list = { getList() }
		for slot = 1, 5 do
			local index = list[slot]
			if index then
				local name, _, rank = getInfo(index)
				if name and rank then ranks[name] = rank end
			end
		end
	end

	return ranks
end

-- Ask the server for the saved list again. False when the client cannot.
function Compat.RequestSavedInstances()
	if not _G.RequestRaidInfo then return false end
	_G.RequestRaidInfo()
	return true
end

--[[
	The spell's own description text, which is what the Abilities tab falls back to
	when an ability carries no written body.

	C_Spell on the mainline family, the global elsewhere. Returns nil rather than the
	empty string the client gives before spell data has loaded, so callers have one
	case to handle.
]]
function Compat.GetSpellDescription(spellID)
	if not spellID then return nil end

	local text
	if C_Spell and C_Spell.GetSpellDescription then
		text = C_Spell.GetSpellDescription(spellID)
	elseif _G.GetSpellDescription then
		text = _G.GetSpellDescription(spellID)
	end

	if text and text ~= "" then return text end
	return nil
end

--[[
	Ask the client to load a spell it has not cached yet.

	Core spells are there from the start, but a Forever-only id comes back with an
	empty description until this has been called and SPELL_DATA_LOAD_RESULT has
	fired. Absent on the Classic clients, where the description is already there.
]]
function Compat.RequestSpellData(spellID)
	if not spellID then return false end
	if C_Spell and C_Spell.RequestLoadSpellData then
		C_Spell.RequestLoadSpellData(spellID)
		return true
	end
	return false
end

--[[
	The quest log, read the same way on every client.

	The log is the one place that records where a character has been questing, which
	is what the suggested-content reminder needs: its header rows are zone names and
	the quests beneath each one are in that zone.

	C_QuestLog.GetInfo returns a table on the mainline family, where the
	GetQuestLogTitle global was removed outright; the classic clients still have the
	global and hand the same facts back as a list, in a different order. Both
	namespace functions are tested together rather than separately, so a client that
	has only one of them is not read through half of each API.

	Returns a table with the four fields the addon cares about, or nil past the end
	of the log, so callers have one shape to handle.
]]
local function HasModernQuestLog()
	return not not (C_QuestLog and C_QuestLog.GetInfo
			and C_QuestLog.GetNumQuestLogEntries)
end

function Compat.GetNumQuestLogEntries()
	if HasModernQuestLog() then
		return C_QuestLog.GetNumQuestLogEntries() or 0
	end
	if GetNumQuestLogEntries then
		-- Two returns on the classic clients: entries, then quests. Entries counts
		-- the zone headers, and walking them is the point of this.
		return (GetNumQuestLogEntries()) or 0
	end
	return 0
end

function Compat.GetQuestLogEntry(index)
	if not index then return nil end

	if HasModernQuestLog() then
		local info = C_QuestLog.GetInfo(index)
		if not info then return nil end
		return {
			title = info.title,
			isHeader = info.isHeader,
			level = info.level,
			questID = info.questID,
		}
	end

	if GetQuestLogTitle then
		local title, level, _, isHeader, _, _, _, questID = GetQuestLogTitle(index)
		if not title then return nil end
		return { title = title, isHeader = isHeader, level = level, questID = questID }
	end

	return nil
end

--[[
Whether this client's map database actually knows a map id.

A start zone inside a dungeon carries the modern uiMapID of the instance -- Blackrock
Depths is 243 -- and not every client has those. Forever does not, and `SetMapID` does
not validate: it takes the id, and then Blizzard's own world quest data provider indexes
`GetMapInfo(243)` on each refresh and errors. Fifty times over, from inside Blizzard's
files, long after our `pcall` around `SetMapID` has returned.

So the id has to be rejected before it is offered rather than caught afterwards, which
is not possible once Blizzard's own refresh loop owns the error. The zone name still
shows; it simply stops being clickable where the click would go nowhere.

Asked fresh every time rather than cached. Forever is a beta and its map data is not
all present yet, so a nil answer is a statement about this client right now and not a
permanent fact. When the data arrives the link starts working on its own, with no
change here -- which a cached "no" held for the session would quietly prevent. The call
is a C lookup, and the whole of Blackrock Depths is forty-one of them.

`GetMapInfo` is asked inside `pcall` because API on these clients has raised where it
was expected to return nil -- `C_Texture.GetAtlasInfo` did exactly that.
]]
function Compat.IsMapUsable(mapID)
	if not mapID then return false end
	if not (C_Map and C_Map.GetMapInfo) then return false end
	local ok, info = pcall(C_Map.GetMapInfo, mapID)
	return (ok and info ~= nil) and true or false
end

--[[
	The game's own waypoint -- the pin a player drops on the map and the arrow that
	follows it -- for the clients that have one.

	Which clients do is not known from outside the game, so nothing here reads a client
	flag: each call is looked for when it is needed, so a client with half the API
	quietly gets our own map marker alone. /run AGC_ProbeWaypoint() says which of this a
	client has.

	Every call also goes through pcall. That covers one thing: a call that raises an
	ordinary Lua error, as API on these clients has done where it was expected to return
	nil. It does not cover the client refusing the call as a protected action. A blocked
	or forbidden action is not an error pcall can catch -- the game reports it whatever
	the call is wrapped in. Nothing says these calls are protected, and nothing here
	has been seen to be blocked. If the game ever does report a block from setting or
	clearing a waypoint in combat, the fix is for PlanWaypoint to answer "marker" while
	InCombatLockdown() is true, so the call is never made; it is not another pcall.

	PlanWaypoint answers without doing anything, so a tooltip can say what a click will
	do before it is clicked:

	  "native"  the waypoint can be set on this map, and the game's pin is the mark
	  "marker"  the map is usable, but there is no waypoint to set: our marker instead
	  nil       this client does not know the map; nothing can be marked on it
]]
local function CanSetNativeWaypoint(mapID)
	if not (C_Map and C_Map.SetUserWaypoint and C_Map.CanSetUserWaypointOnMap
		and C_Map.ClearUserWaypoint) then
		return false
	end
	if not (UiMapPoint and UiMapPoint.CreateFromCoordinates) then return false end
	local ok, can = pcall(C_Map.CanSetUserWaypointOnMap, mapID)
	return ok and can == true
end

function Compat.PlanWaypoint(mapID)
	if not Compat.IsMapUsable(mapID) then return nil end
	return CanSetNativeWaypoint(mapID) and "native" or "marker"
end

-- The waypoint we set, as { mapID, x, y }, so that clearing ours never removes one the
-- player placed afterwards. Not saved: after a reload a waypoint we set is simply the
-- player's.
local ourWaypoint

--[[
	Sets the waypoint at x, y (0..1) where PlanWaypoint says "native", and returns the
	word for what happened. This replaces whatever user waypoint the player had: the
	client holds only one.

	The arrow is switched on where C_SuperTrack has the call and skipped where not; a
	waypoint without it is still a waypoint. If setting it raises, the answer is
	"marker" and nothing is remembered as ours.
]]
function Compat.SetWaypoint(mapID, x, y)
	local plan = Compat.PlanWaypoint(mapID)
	if plan ~= "native" then return plan end

	local made, point = pcall(UiMapPoint.CreateFromCoordinates, mapID, x, y)
	if not made or not point then return "marker" end
	if not pcall(C_Map.SetUserWaypoint, point) then return "marker" end

	ourWaypoint = { mapID = mapID, x = x, y = y }
	if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
		pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true)
	end
	return "native"
end

-- Coordinates come back from the client as floats, so "the same place" is a tolerance.
local WAYPOINT_TOLERANCE = 0.001

--[[
	What has become of the waypoint we set, read back from the client:

	  "ours"     it is still where we put it
	  "gone"     there is none now, or the one there is somewhere else: the player
	             removed ours or placed their own
	  "unknown"  it cannot be read, or reads back in a shape we do not recognise

	"unknown" is neither of the others on purpose. Ours cannot be told from the
	player's there, so it is not cleared -- removing the player's is the worse mistake
	-- and it is not called lost either.
]]
local function ReadOurWaypoint()
	if not (C_Map and C_Map.GetUserWaypoint) then return "unknown" end
	local ok, point = pcall(C_Map.GetUserWaypoint)
	if not ok then return "unknown" end
	if point == nil then return "gone" end
	if type(point) ~= "table" then return "unknown" end
	local position = point.position
	if type(position) ~= "table" then return "unknown" end
	if type(position.x) ~= "number" or type(position.y) ~= "number" then return "unknown" end
	local same = point.uiMapID == ourWaypoint.mapID
		and math.abs(position.x - ourWaypoint.x) <= WAYPOINT_TOLERANCE
		and math.abs(position.y - ourWaypoint.y) <= WAYPOINT_TOLERANCE
	return same and "ours" or "gone"
end

--[[
	true when we set a waypoint and the client now shows it is no longer ours: the
	player has removed it, or put their own somewhere else. Changes nothing.

	This is how a mark carried by the game's pin follows that pin. false when we never
	set one, and false on a client that cannot read a waypoint back, where a waypoint
	we set is simply never noticed leaving.
]]
function Compat.IsWaypointLost()
	return ourWaypoint ~= nil and ReadOurWaypoint() == "gone"
end

--[[
	Removes the waypoint SetWaypoint set, and only that one: true when it did.

	false when we never set one, when the player has since removed it, or when the
	waypoint now on the map is somewhere else -- the player placed their own after
	ours, and it is theirs to keep. Either way ours is forgotten afterwards.

	Also false, with the waypoint left on the map, on a client that can set a waypoint
	but cannot read one back (no C_Map.GetUserWaypoint), or that reads it back in a
	shape we do not recognise. Ours cannot be told from the player's there, so a
	waypoint we set stays until the player removes it; only the mark goes.
]]
function Compat.ClearWaypoint()
	local ours = ourWaypoint ~= nil
	local cleared = false
	if ours and C_Map and C_Map.ClearUserWaypoint and ReadOurWaypoint() == "ours" then
		cleared = pcall(C_Map.ClearUserWaypoint) and true or false
	end
	ourWaypoint = nil
	return cleared
end

--[[
	The world map, for the one marker we draw on it (ui/MapMarker.lua) where the game's
	own waypoint could not be set.

	The marker is a frame of our own standing on the map's canvas -- the sheet that
	carries the map art and is scaled as the map zooms. Each piece of that is looked for
	here, because the world map is not the same frame on every client: without the
	frame, its canvas, or a size to place against, the answer is nil and the marker
	simply never shows. Nothing here adds to the map's own pins or providers.

	GetWorldMapCanvas returns the canvas, its width and height, and its scale. The
	scale is 1 where the client cannot say, which leaves the marker the size it was
	drawn at.
]]
function Compat.GetWorldMapCanvas()
	local frame = WorldMapFrame
	if not frame or type(frame.GetCanvas) ~= "function" then return nil end
	local ok, canvas = pcall(frame.GetCanvas, frame)
	if not ok or not canvas then return nil end
	if type(canvas.GetWidth) ~= "function" or type(canvas.GetHeight) ~= "function" then return nil end

	local sized, width, height = pcall(function() return canvas:GetWidth(), canvas:GetHeight() end)
	if not sized or type(width) ~= "number" or type(height) ~= "number" then return nil end
	if width <= 0 or height <= 0 then return nil end

	local scale = 1
	if type(canvas.GetScale) == "function" then
		local scaled, answer = pcall(canvas.GetScale, canvas)
		if scaled and type(answer) == "number" and answer > 0 then scale = answer end
	end
	return canvas, width, height, scale
end

-- The map the world map is showing, or nil when it cannot be asked.
function Compat.GetWorldMapID()
	local frame = WorldMapFrame
	if not frame or type(frame.GetMapID) ~= "function" then return nil end
	local ok, mapID = pcall(frame.GetMapID, frame)
	if ok and type(mapID) == "number" then return mapID end
	return nil
end

--[[
	Calls `callback`, with no arguments, whenever what the world map shows may have
	changed: another map, another zoom, another size, or the map being opened. true
	when at least one of those could be watched.

	After the fact and from outside, with hooksecurefunc and HookScript, so the map's
	own code runs exactly as it did. The caller installs this once; nothing here
	remembers.
]]
local WORLD_MAP_CHANGES = { "OnMapChanged", "OnCanvasScaleChanged", "OnCanvasSizeChanged" }

function Compat.HookWorldMap(callback)
	local frame = WorldMapFrame
	if not frame then return false end
	local function changed() callback() end

	local hooked = false
	if type(hooksecurefunc) == "function" then
		for _, method in ipairs(WORLD_MAP_CHANGES) do
			if type(frame[method]) == "function" and pcall(hooksecurefunc, frame, method, changed) then
				hooked = true
			end
		end
	end
	if type(frame.HookScript) == "function" and pcall(frame.HookScript, frame, "OnShow", changed) then
		hooked = true
	end
	return hooked
end

--[[
What to hand a scroll box's `SetDataProvider` so the list stays where it is scrolled to
instead of returning to the top: the client's own constant, or nil where it has none.

nil is a valid second argument and means "from the top", so a caller passes the answer
straight through and a client without the constant simply behaves as it always did.
]]
function Compat.RetainScrollPosition()
	return ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition or nil
end

--[[
	The tab button template differs by client.

	Era and TBC have CharacterFrameTabButtonTemplate. On Forever the file defining it
	is gated to the cata and mists game types, so it is absent, and the mainline
	family's PanelTabButtonTemplate is what exists instead. That one carries no
	*Disabled textures and names its pieces by parentKey rather than globally, so
	callers must not assume the old global texture names exist.

	This is the only Blizzard template the addon uses that is not on every client --
	the other nineteen were each checked against Forever's own TOC gating.
]]
Compat.TabButtonTemplate = Compat.isForever
	and "PanelTabButtonTemplate"
	or "CharacterFrameTabButtonTemplate"

--[[
	Events this client will not let an addon register.

	Forever's own API documentation marks COMBAT_LOG_EVENT_UNFILTERED with
	HasRestrictions = true, and registering it raises ADDON_ACTION_FORBIDDEN, which
	both spams the error log and stops the rest of that frame's registrations. It is
	the only event the addon uses that this applies to -- every other one was checked
	against the same documentation and is clear.
]]
--[[
	The combat log is wanted only on the Classic line, as the fallback for ENCOUNTER_END
	and BOSS_KILL not firing there. Asked as a positive test rather than "not Forever", so
	a client this file does not recognise is treated as not needing it rather than being
	handed an event it may refuse. Registering a restricted event raises
	ADDON_ACTION_FORBIDDEN, which pcall does not stop.
]]
local RESTRICTED_EVENTS = { }
if not Compat.isClassicLine then
	RESTRICTED_EVENTS.COMBAT_LOG_EVENT_UNFILTERED = true
end

function Compat.IsEventAvailable(event)
	return not RESTRICTED_EVENTS[event]
end

--[[
	Registers events one at a time, skipping any this client restricts and guarding
	the rest, so one refused event cannot take its neighbours down with it. Returns
	the list that was skipped, or nil.
]]
function Compat.RegisterEvents(frame, ...)
	local skipped
	for index = 1, select("#", ...) do
		local event = select(index, ...)
		if Compat.IsEventAvailable(event) then
			pcall(frame.RegisterEvent, frame, event)
		else
			skipped = skipped or { }
			table.insert(skipped, event)
		end
	end
	return skipped
end

local SEASON_OF_DISCOVERY = 2

function Compat.IsSoD()
	return Compat.isEraClient and Compat.GetActiveSeason() == SEASON_OF_DISCOVERY
end

function Compat.IsEra()
	return Compat.isEraClient and Compat.GetActiveSeason() ~= SEASON_OF_DISCOVERY
end

--[[
	Pretending to be a different client, for testing content this one cannot show.

	This works because of two things that are true elsewhere. Every flag above is
	read live -- some forty reads across the addon, not one of them cached into a
	local at file scope -- and ShouldIncludeInstance filters per query rather than
	at registration, with all five clients' data registered regardless. So the
	content is already in memory and merely filtered out, and changing these flags
	changes what the journal shows without a reload.

	Session only, and deliberately not in SavedVariables: a journal that quietly
	kept lying about the client after a reload is a bug report waiting to happen.
]]
local real = {
	flavor = Compat.flavor,
	tocVersion = Compat.tocVersion,
	isForever = Compat.isForever,
	isRetail = Compat.isRetail,
	isTBC = Compat.isTBC,
	isClassicLine = Compat.isClassicLine,
	isEraClient = Compat.isEraClient,
	isVanillaLoot = Compat.isVanillaLoot,
	GetActiveSeason = Compat.GetActiveSeason,
	HasActiveSeason = Compat.HasActiveSeason,
}

-- SoD is not a flavour of its own; it is Era with a season, which is exactly how
-- the real detection sees it.
local PRETEND = {
	era     = { flavor = "era",     tocVersion = 11509, season = 0 },
	sod     = { flavor = "era",     tocVersion = 11509, season = SEASON_OF_DISCOVERY },
	tbc     = { flavor = "tbc",     tocVersion = 20506, season = 0 },
	forever = { flavor = "forever", tocVersion = 16001, season = 0 },
}

function Compat.SetPretend(name)
	if not name then
		Compat.ClearPretend()
		return true
	end
	local want = PRETEND[name]
	if not want then return false end

	Compat.pretending = name
	Compat.flavor = want.flavor
	Compat.tocVersion = want.tocVersion
	Compat.isForever = (want.flavor == "forever")
	Compat.isRetail = false
	Compat.isTBC = (want.flavor == "tbc")
	Compat.isClassicLine = (want.flavor == "era" or want.flavor == "tbc")
	Compat.isEraClient = Compat.isClassicLine and want.tocVersion < 20000
	Compat.isVanillaLoot = Compat.isEraClient or Compat.isForever
	Compat.GetActiveSeason = function() return want.season end
	Compat.HasActiveSeason = function() return want.season ~= 0 end
	return true
end

function Compat.ClearPretend()
	Compat.pretending = nil
	for key, value in pairs(real) do
		Compat[key] = value
	end
end

--[[
	The player's level, so one override reaches every reader.

	Suggestions rank instances against it, so a pretend level is the only way to see
	what the Suggested Content tab offers someone else.
]]
local pretendLevel

function Compat.SetPretendLevel(level)
	pretendLevel = level
end

function Compat.GetPretendLevel()
	return pretendLevel
end

function Compat.GetPlayerLevel()
	if pretendLevel then return pretendLevel end
	return (UnitLevel and UnitLevel("player")) or 1
end

--[[
	The level cap, for "at the cap" on the Suggested Content page.

	The client's own GetMaxPlayerLevel on the Classic line, where its meaning is
	settled. Not on Forever: that client is mainline-derived and what its copy of the
	API answers has not been checked, while its cap is known to be vanilla's. Not
	while pretending either, because the pretend client's cap is the point. The
	flavour's cap stands in for all of those and for a client with no API.
]]
local MAX_LEVEL_BY_FLAVOR = { era = 60, forever = 60, tbc = 70, wrath = 80, cata = 85 }

function Compat.GetMaxPlayerLevel()
	if not Compat.pretending and Compat.isClassicLine and _G.GetMaxPlayerLevel then
		local level = _G.GetMaxPlayerLevel()
		if type(level) == "number" and level > 0 then return level end
	end
	return MAX_LEVEL_BY_FLAVOR[Compat.flavor] or 60
end

--[[
	Find group: open the client's own group finder on an instance, or failing that put
	a looking-for-group line in chat for the player to send.

	What is documented and what is assumed. Blizzard's Classic Era and TBC Classic
	"Looking For Group" UI (Blizzard_LookingForGroupUI) is LFGParentFrame, a panel
	with tabs, one of which shows LFGBrowseFrame. Its search is
	C_LFGList.Search(categoryID, activityIDs), and the activities come from
	C_LFGList.GetAvailableActivities and GetActivityInfoTable (fullName, shortName,
	categoryID). That much is the documented Classic API.

	Known from AGC_ProbeLFG in game on Forever (16001), stock UI:
	- ToggleLFGParentFrame is nil; ShowUIPanel and PanelTemplates_SetTab exist,
	  LFGParentFrame_SelectTab does not.
	- LFGParentFrame has numTabs 2, a Tabs array and selectedTab (1 while closed).
	  Its tabs read "Create Listing" and "Group Browser"; a third global,
	  LFGParentFrameTab3 "Who List", exists beyond numTabs. Each has Click.
	- LFGBrowseFrame:IsShown() is true while the window is closed: a child keeps its
	  own flag. Only IsVisible says it is on screen.
	- LFGBrowseFrame has RefreshButton, UpdateResultList and ScrollBox and no
	  CategoryDropDown, ActivityDropDown, SearchButton or DoSearch; the global
	  LFGBrowse_DoSearch exists.
	- C_LFGList has Search, GetAvailableCategories, GetAvailableActivities,
	  GetActivityInfoTable, GetLfgCategoryInfo and GetSearchResults, not
	  GetCategoryInfo. Categories 2 Dungeons, 114 Raids, 116 Quests & Zones,
	  118 Battlegrounds, 120 Custom; zones are activities in 116.
	- Clicking Find group for Wailing Caverns opened the window on Create Listing
	  and searched nothing: no tab matched the Browse globals exactly, so none was
	  clicked. FindBrowseTab below now finds "Group Browser".
	- LFGParentFrameTab2:Click() raised "attempt to call a nil value" at
	  Blizzard_GroupFinder_VanillaStyle/Mainline/Templates.lua:17. A tab is never
	  clicked from here now; see ShowLFGBrowseTab.
	- LFGBrowseFrame has CategoryDropdown and ActivityDropdown (lower-case d),
	  SetSelectedSearchActivities, SearchActiveEntry and RefreshDropdowns.

	Read from Blizzard's source for that addon (the public Gethe/wow-ui-source
	mirror, branch live; Forever loads its Mainline family), not recorded in game:
	- Templates.lua:17 is the tab mixin's OnClick calling
	  LFGParentFrame_SetActiveTab, which Blizzard_LFGVanilla_ParentFrame.lua
	  declares local, so from another file it is nil. The numbered tabs are hidden
	  in that style (UpdateTabs), so no player ever clicks one.
	- The globals that do switch are LFGParentFrameTab1_OnClick, ..2.., ..3.., each
	  calling that local: PanelTemplates_SetTab(LFGParentFrame, n), SetShown on
	  LFGListingFrame, LFGBrowseFrame and LFGWhoListFrame, LFGParentFrame:UpdateTabs().
	- LFGBrowseFrame:SetSelectedSearchActivities(activityIDs) takes an array of
	  activity ids, sets the category dropdown from the first one's categoryID
	  (CategoryDropdown:SetValue), selects each id in that category
	  (ActivityDropdown:ValueSetSelected(id, true), kept in .selectedValues), and
	  calls the global LFGBrowse_DoSearch() itself. That takes no arguments, reads
	  the two dropdowns, calls C_LFGList.Search(categoryID, 0, 0, nil, false, nil,
	  activityIDs) and marks the frame searching; it does nothing while
	  LFGBrowseFrame.searching is already true. The frame redraws by itself on
	  LFG_LIST_SEARCH_RESULTS_RECEIVED.

	Still assumed, each one a reason the chain below steps down rather than fails:
	- that Forever's copy of that addon matches the mirror where the probe did not
	  look; every member is checked for before it is used;
	- Search's arguments for our own call: see LFGSearch below. A shape the client
	  rejects is an ordinary Lua error, caught, and the window is left open
	  unfiltered;
	- that driving the frame from addon code does not break its invite and whisper
	  buttons: the selection it is left holding was written by us, so is tainted.
	The Classic Era and TBC shapes are the documented ones, not recordings.
	/run AGC_ProbeLFG() prints what a client really has.

	Ahead of all of it, the Group Finder module (the "Adventure Guide: Group Finder"
	addon shipped alongside, Forever only, possibly disabled): when its global
	AdventureGuideClassic_GroupFinder is there with apiVersion 1, it is asked first,
	and its own window searches. Read at the click, never cached, since either addon
	can load first. If it refuses or errors, the stock chain runs as if it were absent.

	The stock chain, each step feature-detected: the dungeon selected in the window's
	own dropdowns and searched by the window -> our own filtered search, the
	dropdowns untouched (the frame lacks those members) -> the window on Browse,
	unfiltered (no activity matched, or no way to search) -> the window as it opens
	(no Browse tab reached) -> a line in chat (no window) -> nothing.

	Out of combat only: the panel manager is not ours to drive in combat lockdown, and
	pcall does not suppress ADDON_ACTION_FORBIDDEN, so nothing is attempted in the hope
	of getting away with it. Nothing called here is protected. Search is restricted to
	a hardware event on the mainline family, which a button click is. The addon never
	sends a chat message: the line is left in the edit box.
]]

--[[
	A name as the matcher compares it: lower case, a bracketed difficulty dropped
	("Hellfire Ramparts (Heroic)"), punctuation dropped (so "Magisters' Terrace" and
	"Magister's Terrace" agree, and "Dire Maul - East" reads "dire maul east"), a
	leading "Heroic" or "Normal" and then a leading "The" dropped. The difficulty
	forms are a guess at how a client might spell them; dropping them costs nothing
	where it spells them some other way.
]]
local function NormalizeActivityName(name)
	if type(name) ~= "string" then return nil end
	local text = name:lower():gsub("%b()", " "):gsub("%p", ""):gsub("%s+", " ")
	text = text:gsub("^ ", ""):gsub(" $", "")
	text = text:gsub("^heroic ", ""):gsub("^normal ", "")
	text = text:gsub("^the ", "")
	if text == "" then return nil end
	return text
end

--[[
	Where our name for an instance is not the group finder's, keyed by our name as
	normalised above. From Blizzard's own names on the Classic line; not checked
	against Forever's list, which AGC_ProbeLFG prints (its Dungeons category).
]]
local LFG_ALIASES = {
	["stormwind stockade"] = { "The Stockade" },
	["temple of atalhakkar"] = { "Sunken Temple" },
	["blackrock spire"] = { "Lower Blackrock Spire", "Upper Blackrock Spire" },
	["eye"] = { "Tempest Keep" },
	["black morass"] = { "Opening of the Dark Portal" },
	["old hillsbrad foothills"] = { "Escape from Durnholde Keep" },
	["hyjal summit"] = { "The Battle for Mount Hyjal" },
	["battle for mount hyjal"] = { "Hyjal Summit" },
}

--[[
	The group finder's categories for instances, by our kind of instance. The ids are
	Forever's, as AGC_ProbeLFG printed them in game (2 Dungeons, 114 Raids, 116
	Quests & Zones, 118 Battlegrounds, 120 Custom), and are the same numbers the
	Classic line's LFG tool is documented with. Zones are activities too, in 116, so
	a dungeon's name can also be a zone's.
]]
local LFG_INSTANCE_CATEGORIES = {
	dungeon = { [2] = true },
	raid = { [114] = true },
	any = { [2] = true, [114] = true },
}

--[[
	The activities that are this instance, from a list of
	{ id, fullName, shortName, categoryID }: ids, categoryID. kind is "dungeon",
	"raid" or nil for not known.

	A match is either name, normalised, equal to ours or an alias of ours, so normal
	and heroic come back together. Failing any, an activity whose full name starts
	with ours as whole words: the wings, "Dire Maul - East" for Dire Maul. The prefix
	is only a fallback so that Karazhan does not pull in Karazhan Crypts. Search takes
	one category, so the ids are those in the first match's category. Only the
	instance categories above are looked in first -- the kind's, or both where the
	kind is not known -- and every category only when they have no match. Empty and
	nil for no match. Pure.
]]

-- The matching itself, among activities in these categories (a set; nil for any).
local function MatchIn(names, activities, categories)
	local exact, prefixed = { }, { }
	for _, activity in ipairs(activities) do
		if type(activity) == "table" and activity.id ~= nil
				and (categories == nil or categories[activity.categoryID]) then
			local full = NormalizeActivityName(activity.fullName)
			local short = NormalizeActivityName(activity.shortName)
			if (full and names[full]) or (short and names[short]) then
				exact[#exact + 1] = activity
			elseif full then
				for name in pairs(names) do
					if full:sub(1, #name + 1) == name .. " " then
						prefixed[#prefixed + 1] = activity
						break
					end
				end
			end
		end
	end

	local found = #exact > 0 and exact or prefixed
	local ids, categoryID = { }, nil
	for _, activity in ipairs(found) do
		if #ids == 0 then categoryID = activity.categoryID end
		if activity.categoryID == categoryID then ids[#ids + 1] = activity.id end
	end
	if #ids == 0 then return ids, nil end
	return ids, categoryID
end

function Compat.MatchLFGActivities(instanceName, activities, kind)
	local wanted = NormalizeActivityName(instanceName)
	if not wanted or type(activities) ~= "table" then return { }, nil end
	local names = { [wanted] = true }
	for _, alias in ipairs(LFG_ALIASES[wanted] or { }) do
		names[NormalizeActivityName(alias)] = true
	end
	local ids, categoryID = MatchIn(names, activities, LFG_INSTANCE_CATEGORIES[kind]
		or LFG_INSTANCE_CATEGORIES.any)
	if #ids == 0 then ids, categoryID = MatchIn(names, activities, nil) end
	return ids, categoryID
end

--[[
	The client's activities as { id, fullName, shortName, categoryID }, or nil without
	the API. Every activity at once where GetAvailableActivities() answers with no
	category, else category by category (on Forever, by either path, 80 activities,
	zones among them).
	Read fresh each time: it is only read on a
	hover or a click. The pcalls are for a call this client shapes differently -- an
	ordinary error -- not for anything forbidden.
]]
function Compat.GetLFGActivities()
	local api = _G.C_LFGList
	if type(api) ~= "table" or type(api.GetAvailableActivities) ~= "function"
			or type(api.GetActivityInfoTable) ~= "function" then
		return nil
	end
	local ids = { }
	local gotAll, all = pcall(api.GetAvailableActivities)
	if gotAll and type(all) == "table" then ids = all end
	if #ids == 0 and type(api.GetAvailableCategories) == "function" then
		local gotCategories, categories = pcall(api.GetAvailableCategories)
		if gotCategories and type(categories) == "table" then
			for _, categoryID in ipairs(categories) do
				local gotSome, some = pcall(api.GetAvailableActivities, categoryID)
				if gotSome and type(some) == "table" then
					for _, id in ipairs(some) do ids[#ids + 1] = id end
				end
			end
		end
	end
	local list = { }
	for _, id in ipairs(ids) do
		local gotInfo, info = pcall(api.GetActivityInfoTable, id)
		if gotInfo and type(info) == "table" then
			list[#list + 1] = { id = id, fullName = info.fullName, shortName = info.shortName,
				categoryID = info.categoryID }
		end
	end
	return list
end

local function FindGroupName(instance)
	local name = type(instance) == "table" and instance.name or instance
	if type(name) ~= "string" or name == "" then return nil end
	return name
end

--[[
	"dungeon", "raid" or nil, by which of our lists has an instance of this name.
	Instance tables carry no kind of their own. InstanceService loads after this
	file, so it is read at the call, through the facade; nil until it exists.
]]
local function FindGroupKind(name)
	local service = InstanceService
	if type(service) ~= "table" or type(service.ResolveInstance) ~= "function" then
		return nil
	end
	local found, isRaid = service.ResolveInstance(name)
	if not found then return nil end
	return isRaid and "raid" or "dungeon"
end

--[[
	MatchLFGActivities on the client's own list, for an instance name, as Find group
	matches it: ids, categoryID, and the kind it looked for. Public for AGC_ProbeLFG.
]]
function Compat.MatchLFGInstance(name)
	local kind = FindGroupKind(name)
	local ids, categoryID = Compat.MatchLFGActivities(name, Compat.GetLFGActivities(), kind)
	return ids, categoryID, kind
end

local MatchInstance = Compat.MatchLFGInstance

-- The window can be opened: the frame, and Blizzard's toggle or the panel manager.
local function CanOpenLFGWindow()
	local parent = _G.LFGParentFrame
	return type(parent) == "table" and type(parent.IsShown) == "function"
		and (type(_G.ToggleLFGParentFrame) == "function" or type(_G.ShowUIPanel) == "function")
end

-- A search can be started and has somewhere to show.
local function CanSearchLFG()
	local api, browse = _G.C_LFGList, _G.LFGBrowseFrame
	return type(api) == "table" and type(api.Search) == "function"
		and type(browse) == "table" and type(browse.IsShown) == "function"
end

--[[
	A function that leaves text in the chat edit box without sending it, or nil.
	The edit box is activated and filled by hand where it can be, since that writes
	nothing on it. Failing that, ChatFrame_OpenChat is the Classic line's and
	ChatFrameUtil.OpenChat is where the mainline family moved it.
]]
local function ChatOpener()
	-- First choice: activate the edit box and set its text, which writes no
	-- attributes on it (OpenChat sets some, which taints Blizzard's chat box).
	local activate = _G.ChatEdit_ActivateChat
	if type(activate) == "function" then
		local choose = _G.ChatEdit_ChooseBoxForSend
		local editBox = (type(choose) == "function" and choose())
			or (type(_G.DEFAULT_CHAT_FRAME) == "table" and _G.DEFAULT_CHAT_FRAME.editBox)
		if type(editBox) == "table" and type(editBox.SetText) == "function" then
			return function(text)
				activate(editBox)
				editBox:SetText(text)
			end
		end
	end
	if type(_G.ChatFrame_OpenChat) == "function" then return _G.ChatFrame_OpenChat end
	local util = _G.ChatFrameUtil
	if type(util) == "table" and type(util.OpenChat) == "function" then return util.OpenChat end
	return nil
end

--[[
	The Group Finder module's export, or nil: a table with apiVersion exactly 1 and a
	FindGroup function. Exactly 1, since a later version may change what FindGroup
	takes or returns and nothing here could know how. Read through _G each time.
]]
local function GroupFinderModule()
	local module = _G.AdventureGuideClassic_GroupFinder
	if type(module) == "table" and module.apiVersion == 1
			and type(module.FindGroup) == "function" then
		return module
	end
	return nil
end

--[[
	Whether this client's C_LFGList.Search takes the mainline argument list,
	Search(categoryID, filters, preferredFilters, languageFilter, crossFaction,
	advancedFilter, activityIDs), rather than the Classic Search(categoryID,
	activityIDs).

	Known: the Group Finder module, written for Forever only, calls the mainline form
	with 0, 0, nil, false, nil for the filters (its services/Model.lua, Model.Search).
	So Forever is taken to want it; how far that addon was tested in game is not
	recorded here. Assumed: retail wants it too, being the family that form comes
	from. Kept: the Classic form on Era, SoD and TBC, the documented Classic API.
]]
local LFG_SEARCH_TAKES_FILTERS = Compat.isForever or Compat.isRetail

-- Starts a search for these activities in the client's own shape. May raise.
local function LFGSearch(categoryID, ids)
	local search = _G.C_LFGList.Search
	if LFG_SEARCH_TAKES_FILTERS then
		search(categoryID, 0, 0, nil, false, nil, ids)
	else
		search(categoryID, ids)
	end
end

--[[
	Whether a Find group button would do anything here, cheaply: no activity list read.
	The module counts, though it can still refuse at the click (premade groups not
	allowed, say), and the stock chain then decides.
]]
function Compat.CanFindGroup()
	return GroupFinderModule() ~= nil or CanOpenLFGWindow() or ChatOpener() ~= nil
end

-- The stock chain's part of the plan, for a name already checked.
local function PlanStockFindGroup(name)
	if CanOpenLFGWindow() then
		if CanSearchLFG() then
			local ids, categoryID = MatchInstance(name)
			if #ids > 0 and categoryID ~= nil then return "search", ids, categoryID end
		end
		return "window"
	end
	if ChatOpener() then return "chat" end
	return nil
end

--[[
	What Compat.FindGroup would do for this instance, without doing it, for the
	button's tooltip: "module", ids, categoryID | "search", ids, categoryID |
	"window" | "chat" | nil. "module" is the Group Finder module, with the matched
	activities (empty ids and a nil category when none matched: it is then asked
	just to open). Combat is not considered; FindGroup refuses then. A search can
	still come out as "window" at the click, when the Browse tab cannot be
	identified or reached, or Search rejects its arguments, and "module" as the
	stock chain's result when the module refuses.
]]
function Compat.PlanFindGroup(instance)
	local name = FindGroupName(instance)
	if not name then return nil end
	if GroupFinderModule() then
		local ids, categoryID = MatchInstance(name)
		return "module", ids, categoryID
	end
	return PlanStockFindGroup(name)
end

--[[
	Global strings that may hold the client's word for Browse; read through _G so a
	missing one is nil, not a lint error. Which, if any, the tab uses is not known:
	on Forever the tab reads "Group Browser", which none of them is likely to be.
]]
local BROWSE_LABEL_GLOBALS = { "LFG_LIST_BROWSE", "BROWSE", "LFG_BROWSE" }

-- The one tab in the list that passes, or nil for none or several.
local function OnlyTab(tabs, passes)
	local found
	for index, tab in ipairs(tabs) do
		if passes(tab.text) then
			if found then return nil end
			found = index
		end
	end
	return found
end

--[[
	The window's Browse tab: its index and button, or nil. Only tabs 1 to numTabs
	count: Forever has numTabs 2 and a third global, LFGParentFrameTab3 "Who List",
	which is not one of them. Its text matched exactly against a defined Browse
	global first; failing that, the tab whose text has "brows" in it, any case, which
	covers "Browse" and Forever's "Group Browser". None, or more than one, is nil.
]]
local function FindBrowseTab(parent)
	local list = type(parent.Tabs) == "table" and parent.Tabs or nil
	local count = tonumber(parent.numTabs) or (list and #list) or 0
	local tabs = { }
	for index = 1, count do
		local tab = (list and list[index]) or _G["LFGParentFrameTab" .. index]
		local text = type(tab) == "table"
			and type(tab.GetText) == "function" and tab:GetText()
		tabs[index] = { tab = tab, text = type(text) == "string" and text or nil }
	end

	local labels = { }
	for _, name in ipairs(BROWSE_LABEL_GLOBALS) do
		local label = _G[name]
		if type(label) == "string" and label ~= "" then labels[label] = true end
	end
	local index = OnlyTab(tabs, function(text) return text ~= nil and labels[text] == true end)
		or OnlyTab(tabs, function(text)
			return text ~= nil and text:lower():find("brows", 1, true) ~= nil
		end)
	if not index then return nil end
	return index, tabs[index].tab
end

--[[
	The Browse frame is on screen: IsVisible, which needs its parent shown too. On
	Forever LFGBrowseFrame:IsShown() is true while the window is closed, since a child
	keeps its own flag, so IsShown alone says nothing.
]]
local function BrowseVisible(parent, browse)
	if type(browse.IsVisible) == "function" then return browse:IsVisible() == true end
	return parent:IsShown() == true and browse:IsShown() == true
end

--[[
	How tab `index` of the window would be selected, without selecting it: "handler"
	for Blizzard's own global LFGParentFrameTab<index>_OnClick, "panel" for doing its
	work by hand, or nil for no way. Never the tab button's Click: on Forever that
	runs a mixin OnClick which calls a function local to another file, and raises.
]]
local function LFGTabRoute(index)
	if type(_G["LFGParentFrameTab" .. index .. "_OnClick"]) == "function" then
		return "handler"
	end
	local browse = _G.LFGBrowseFrame
	if type(_G.PanelTemplates_SetTab) == "function"
			and type(browse) == "table" and type(browse.Show) == "function" then
		return "panel"
	end
	return nil
end

--[[
	The "panel" route: what Blizzard's local LFGParentFrame_SetActiveTab does, for
	the Browse tab. Each piece that is missing is skipped. May raise.
]]
local function SelectBrowseTabByHand(parent, browse, index)
	_G.PanelTemplates_SetTab(parent, index)
	local listing, who = _G.LFGListingFrame, _G.LFGWhoListFrame
	if type(listing) == "table" and type(listing.Hide) == "function" then listing:Hide() end
	if type(who) == "table" and type(who.Hide) == "function" then who:Hide() end
	browse:Show()
	if type(parent.UpdateTabs) == "function" then parent:UpdateTabs() end
end

-- The Browse tab's index and the route to it, or nil. Public for AGC_ProbeLFG.
function Compat.PlanLFGBrowseTab()
	local parent = _G.LFGParentFrame
	if type(parent) ~= "table" then return nil end
	local index = FindBrowseTab(parent)
	if not index then return nil end
	return index, LFGTabRoute(index)
end

--[[
	Brings LFGBrowseFrame up inside the open window. Nothing is done if it is already
	on screen and, where the window keeps a selectedTab (Forever does), the selected
	tab is Browse's: a Browse frame whose flag was left set does not count while
	another tab is selected. Otherwise the tab FindBrowseTab names is selected by
	LFGTabRoute's routes in turn, the second only if the first is missing, raises or
	leaves Browse off screen. With no tab identified or no route, nothing is done and
	the window stays as it opened. The pcalls are a second defence: every function
	called is checked for first.
]]
local function ShowLFGBrowseTab(parent)
	local browse = _G.LFGBrowseFrame
	if type(browse) ~= "table" or type(browse.IsShown) ~= "function" then return false end
	local index = FindBrowseTab(parent)
	local selected = tonumber(parent.selectedTab)
	if BrowseVisible(parent, browse)
			and (selected == nil or index == nil or selected == index) then
		return true
	end
	if not index then return false end

	local handler = _G["LFGParentFrameTab" .. index .. "_OnClick"]
	if type(handler) == "function" and pcall(handler) and BrowseVisible(parent, browse) then
		return true
	end
	if type(_G.PanelTemplates_SetTab) == "function" and type(browse.Show) == "function" then
		pcall(SelectBrowseTabByHand, parent, browse, index)
	end
	return BrowseVisible(parent, browse)
end

--[[
	Selects these activities in the stock Browse frame's own dropdowns and has the
	frame search, so its dropdown text and its results both say the dungeon: true
	when the frame then holds our category. False, with nothing called, unless every
	member SetSelectedSearchActivities uses is there -- without its dropdowns that
	method returns silently -- and false when it raises.

	LFGBrowseFrame:SetSelectedSearchActivities(activityIDs) searches by itself, by
	LFGBrowse_DoSearch(), which does nothing while a search is still in flight
	(LFGBrowseFrame.searching); the selection is made all the same and the frame's
	own Refresh button searches it.

	A second value says whether the frame's method was called at all. Where it was,
	the caller reads LFGBrowseFrame.searching before searching by itself: the frame
	sets that straight after its own C_LFGList.Search, so a failure later than that
	must not be answered with a second search. If the method raised, the search is
	only counted as ours when it started during this call and for our category.
]]
local function StockBrowseSearch(categoryID, ids)
	local browse = _G.LFGBrowseFrame
	if type(browse) ~= "table" or type(browse.SetSelectedSearchActivities) ~= "function"
			or type(_G.LFGBrowse_DoSearch) ~= "function" then
		return false
	end
	local category, activity = browse.CategoryDropdown, browse.ActivityDropdown
	if type(category) ~= "table" or type(category.GetValue) ~= "function"
			or type(category.SetValue) ~= "function"
			or type(activity) ~= "table" or type(activity.ValueReset) ~= "function"
			or type(activity.ValueSetSelected) ~= "function"
			or type(activity.SetEnabled) ~= "function" then
		return false
	end
	local wasSearching = browse.searching == true
	local ok = pcall(browse.SetSelectedSearchActivities, browse, ids)
	local held = category:GetValue() == categoryID
	if ok then return held, true end
	return held and not wasSearching and browse.searching == true, true
end

--[[
	Find a group for an instance (a table with a name, or the name): "module" (the
	Group Finder module took it), "search", "window", "chat", or nil when refused --
	in combat, or with nothing to do it with. Called from a button's click, which the
	module's FindGroup and the mainline Search both need.
]]
function Compat.FindGroup(instance)
	if InCombatLockdown() then return nil end
	local name = FindGroupName(instance)
	if not name then return nil end

	local module = GroupFinderModule()
	if module then
		local matched, matchedCategory = MatchInstance(name)
		if #matched == 0 or matchedCategory == nil then
			matched, matchedCategory = nil, nil
		end
		-- It sends nothing when it answers false; an error is treated the same.
		local ok, done = pcall(module.FindGroup, matchedCategory, matched)
		if ok and done == true then return "module" end
	end

	local how, ids, categoryID = PlanStockFindGroup(name)

	if how == "search" or how == "window" then
		local parent = _G.LFGParentFrame
		if not parent:IsShown() then
			if type(_G.ToggleLFGParentFrame) == "function" then
				_G.ToggleLFGParentFrame()
			else
				_G.ShowUIPanel(parent)
			end
		end
		if parent:IsShown() then
			local onBrowse = ShowLFGBrowseTab(parent)
			-- The frame's own selection and search first; ours only where the frame
			-- has no such members or did not get as far as searching, and never on
			-- top of a search the frame has under way.
			if how == "search" and onBrowse then
				local searched, asked = StockBrowseSearch(categoryID, ids)
				if searched then return "search" end
				if not (asked and _G.LFGBrowseFrame.searching == true)
						and pcall(LFGSearch, categoryID, ids) then
					return "search"
				end
			end
			return "window"
		end
		-- The window would not open: chat, as on a client without one.
	end

	local open = ChatOpener()
	if not open then return nil end
	open("LFG " .. name)
	return "chat"
end
