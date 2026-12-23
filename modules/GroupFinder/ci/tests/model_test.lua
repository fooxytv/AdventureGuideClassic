-- Runs Model.lua against a stubbed client. Model is the part of the addon with no
-- frames in it, so it is the part that can be checked without the game:
--
--     lua ci/tests/model_test.lua        (from the repo root)
--
-- Frames, textures and layout are not covered here. Those need a look in game.

---------------------------------------------------------------------------
-- Stub client
---------------------------------------------------------------------------
local world

local function reset()
	world = {
		level = 20,
		filterOff = false,
		inGroup = false,
		isLeader = false,
		groupSize = 0,
		activeEntry = nil,
		calls = {},
		categories = { 2, 114, 120 },
		categoryInfo = {
			[2] = { name = "Dungeons", autoChooseActivity = false },
			[114] = { name = "Raids", autoChooseActivity = false },
			[120] = { name = "Custom", autoChooseActivity = true },
		},
		groups = {
			[10] = { "Classic Dungeons", 1 },
			[11] = { "Outland Dungeons", 2 },
			[20] = { "Classic Raids", 1 },
		},
		activities = {
			[101] = { fullName = "The Deadmines", shortName = "Deadmines", categoryID = 2, groupFinderActivityGroupID = 10, minLevelSuggestion = 17, maxLevelSuggestion = 26, maxNumPlayers = 5, orderIndex = 0 },
			[102] = { fullName = "Wailing Caverns", shortName = "", categoryID = 2, groupFinderActivityGroupID = 10, minLevelSuggestion = 17, maxLevelSuggestion = 24, maxNumPlayers = 5, orderIndex = 0 },
			[103] = { fullName = "Stratholme", shortName = "", categoryID = 2, groupFinderActivityGroupID = 10, minLevelSuggestion = 58, maxLevelSuggestion = 60, maxNumPlayers = 5, orderIndex = 0 },
			[110] = { fullName = "Hellfire Ramparts", shortName = "", categoryID = 2, groupFinderActivityGroupID = 11, minLevelSuggestion = 59, maxLevelSuggestion = 62, maxNumPlayers = 5, orderIndex = 0 },
			[150] = { fullName = "Any Dungeon", shortName = "", categoryID = 2, groupFinderActivityGroupID = 0, minLevelSuggestion = 0, maxLevelSuggestion = 0, maxNumPlayers = 5, orderIndex = 0 },
			[201] = { fullName = "Molten Core", shortName = "", categoryID = 114, groupFinderActivityGroupID = 20, minLevelSuggestion = 60, maxLevelSuggestion = 60, maxNumPlayers = 40, orderIndex = 0 },
			[301] = { fullName = "Custom", shortName = "", categoryID = 120, groupFinderActivityGroupID = 0, minLevelSuggestion = 0, maxLevelSuggestion = 0, maxNumPlayers = 0, orderIndex = 0 },
		},
		results = {},
		leaders = {},
		members = {},
	}
end

local function record(name, ...)
	world.calls[#world.calls + 1] = { name = name, args = { ... } }
end

local function lastCall(name)
	for i = #world.calls, 1, -1 do
		if world.calls[i].name == name then
			return world.calls[i]
		end
	end
end

LE_PARTY_CATEGORY_HOME = 1
LFGBROWSE_ACTIVITY_COUNT = "%d activities"
LFG_LIST_ONLY_LEADER_CREATE = "ONLY_LEADER_CREATE"
LFG_LIST_ONLY_LEADER_UPDATE = "ONLY_LEADER_UPDATE"
LFG_LIST_TOO_MANY_ACTIVITIES_SELECTED = "TOO_MANY"
LFG_LIST_TOO_MANY_FOR_ACTIVITY = "TOO_MANY_FOR_%d"
Constants = { LFGConstsExposed = { GROUP_FINDER_MAX_ACTIVITY_CAPACITY = 3 } }

function UnitLevel() return world.level end
function IsInGroup() return world.inGroup end
function UnitIsGroupLeader() return world.isLeader end
function UnitIsGroupAssistant() return false end
function GetNumGroupMembers() return world.groupSize end
function strcmputf8i(a, b)
	a, b = a:lower(), b:lower()
	return a < b and -1 or (a > b and 1 or 0)
end

C_CVar = {
	GetCVarBool = function(name)
		assert(name == "disableSuggestedLevelActivityFilter")
		return world.filterOff
	end,
	SetCVar = function(name, value)
		assert(name == "disableSuggestedLevelActivityFilter")
		world.filterOff = value == "1"
	end,
}

C_LFGList = {
	GetAvailableCategories = function() return world.categories end,
	GetLfgCategoryInfo = function(id) return world.categoryInfo[id] end,
	GetActivityInfoTable = function(id) return world.activities[id] end,
	GetActivityGroupInfo = function(id)
		local g = world.groups[id]
		return g[1], g[2]
	end,
	GetAvailableActivityGroups = function(categoryID)
		local seen, out = {}, {}
		for _, info in pairs(world.activities) do
			local g = info.groupFinderActivityGroupID
			if info.categoryID == categoryID and g ~= 0 and not seen[g] then
				seen[g] = true
				out[#out + 1] = g
			end
		end
		table.sort(out)
		return out
	end,
	GetAvailableActivities = function(categoryID, groupID)
		local out = {}
		for id, info in pairs(world.activities) do
			if info.categoryID == categoryID and (groupID == nil or info.groupFinderActivityGroupID == groupID) then
				out[#out + 1] = id
			end
		end
		table.sort(out)
		return out
	end,
	CanCreateQuestGroup = function(questID) return world.questGroups ~= nil and world.questGroups[questID] == true end,
	HasActiveEntryInfo = function() return world.activeEntry ~= nil end,
	GetActiveEntryInfo = function() return world.activeEntry end,
	CreateListing = function(data) record("CreateListing", data) return true end,
	UpdateListing = function(data) record("UpdateListing", data) return true end,
	RemoveListing = function() record("RemoveListing") end,
	Search = function(...) record("Search", ...) end,
	GetSearchResultInfo = function(id) return world.results[id] end,
	GetSearchResultLeaderInfo = function(id) return world.leaders[id] end,
	GetSearchResultPlayerInfo = function(id, index)
		if world.members[id] then
			return world.members[id][index]
		end
		return world.leaders[id]
	end,
}

---------------------------------------------------------------------------
-- Harness
---------------------------------------------------------------------------
local ns = {}
assert(loadfile("services/Model.lua"))("LFGModern", ns)
assert(loadfile("services/Quest.lua"))("LFGModern", ns)
local Model, Quest = ns.Model, ns.Quest

local failures, count = 0, 0

local function show(v)
	if type(v) ~= "table" then
		return tostring(v)
	end
	local parts = {}
	for i = 1, #v do
		parts[i] = show(v[i])
	end
	return "{" .. table.concat(parts, ",") .. "}"
end

local function eq(got, want, what)
	count = count + 1
	if show(got) ~= show(want) then
		failures = failures + 1
		print(("FAIL %s: got %s, want %s"):format(what, show(got), show(want)))
	end
end

local function ids(list, key)
	local out = {}
	for i, item in ipairs(list) do
		out[i] = item[key]
	end
	return out
end

---------------------------------------------------------------------------
-- Categories
---------------------------------------------------------------------------
reset()
local cats = Model.GetCategories()
eq(ids(cats, "id"), { 2, 120 }, "categories with nothing for this level are hidden")
eq(cats[1].name, "Dungeons", "category name")
eq(cats[1].atlas, "groupfinder-button-dungeons", "known category artwork")
eq(cats[2].autoChoose, true, "custom category picks its activities for you")

world.filterOff = true
eq(ids(Model.GetCategories(), "id"), { 2, 114, 120 }, "level filter off shows every category")

reset()
eq(Model.IgnoresSuggestedLevel(), false, "suggested levels are respected to begin with")
Model.SetIgnoreSuggestedLevel(true)
eq(Model.IgnoresSuggestedLevel(), true, "ignoring suggested levels is saved in the game's setting")
eq(ids(Model.GetCategories(), "id"), { 2, 114, 120 }, "and shows every category")
Model.SetIgnoreSuggestedLevel(false)
eq(Model.IgnoresSuggestedLevel(), false, "and can be switched back")

reset()
world.categories = { 2, 999 }
world.categoryInfo[999] = { name = "New", autoChooseActivity = false }
world.activities[900] = { fullName = "New thing", shortName = "", categoryID = 999, groupFinderActivityGroupID = 0, minLevelSuggestion = 0, maxLevelSuggestion = 0, maxNumPlayers = 5, orderIndex = 0 }
eq(Model.GetCategories()[2].atlas, "groupfinder-button-questing", "unknown category gets default artwork")

---------------------------------------------------------------------------
-- Activity filtering
---------------------------------------------------------------------------
reset()
eq(Model.GetFilteredActivities(2), { 101, 102, 150 }, "activities outside the level range are dropped")
world.activeEntry = { activityIDs = { 103 } }
eq(Model.GetFilteredActivities(2), { 101, 102, 103, 150 }, "an activity you are listed for is never dropped")

---------------------------------------------------------------------------
-- Activity rows
---------------------------------------------------------------------------
reset()
local rows = Model.GetActivityRows(2, {})
eq(ids(rows, "kind"), { "activity", "group", "activity", "activity" }, "ungrouped first, then the group and its activities")
eq(rows[1].activityID, 150, "ungrouped activity")
eq(rows[2].name, "Classic Dungeons", "group header")
eq(rows[2].activityIDs, { 101, 102 }, "group header knows its activities")
eq(rows[2].canCollapse, true, "collapsible when the category has several groups, as the stock finder counts them")
eq(rows[3].name, "Deadmines", "short name wins when there is one")
eq({ rows[3].activityID, rows[4].activityID }, { 101, 102 }, "higher max level sorts first")

world.filterOff = true
rows = Model.GetActivityRows(2, {})
eq(ids(rows, "kind"), { "activity", "group", "activity", "activity", "activity", "group" }, "a group with nothing at your level starts collapsed")
eq(rows[6].collapsed, true, "collapsed flag on the header")
eq(rows[2].canCollapse, true, "several groups can be collapsed")
rows = Model.GetActivityRows(2, { [10] = true, [11] = false })
eq(ids(rows, "kind"), { "activity", "group", "group", "activity" }, "the player's own collapse choices win")

reset()
world.activities[110] = nil
eq(Model.GetActivityRows(2, {})[2].canCollapse, false, "a category with one group cannot be collapsed")

---------------------------------------------------------------------------
-- Selection
---------------------------------------------------------------------------
reset()
local sel = {}
eq(Model.GroupState({ 101, 102 }, sel), "none", "nothing ticked")
sel[101] = true
eq(Model.GroupState({ 101, 102 }, sel), "some", "one ticked")
Model.SetMany(sel, { 101, 102 }, true)
eq(Model.GroupState({ 101, 102 }, sel), "all", "all ticked")
eq(Model.SelectedList(sel), { 101, 102 }, "selected list is sorted")
Model.SetMany(sel, { 101, 102 }, false)
eq(Model.SelectedList(sel), {}, "unticking clears")

eq(Model.SelectedList(Model.InitialSelection(2)), {}, "a normal category starts empty")
eq(Model.SelectedList(Model.InitialSelection(120)), { 301 }, "an auto-choose category starts with everything")
world.activeEntry = { activityIDs = { 102 } }
eq(Model.SelectedList(Model.InitialSelection(2)), { 102 }, "editing starts from the current listing")
eq(Model.GetActiveCategory(), 2, "category of the current listing")

---------------------------------------------------------------------------
-- Can I list?
---------------------------------------------------------------------------
reset()
local ok, reason = Model.CanList({}, "", false)
eq(ok, false, "nothing selected")
eq(reason, nil, "nothing selected needs no explanation")

eq(Model.CanList({ [101] = true }, "", false), true, "one activity, solo")
eq(Model.CanList({ [301] = true }, "", true), false, "comment required but empty")
eq(Model.CanList({ [301] = true }, "hello", true), true, "comment required and given")

ok, reason = Model.CanList({ [101] = true, [102] = true, [150] = true, [103] = true }, "", false)
eq({ ok, reason }, { false, "TOO_MANY" }, "over the activity limit")

world.inGroup, world.isLeader, world.groupSize = true, false, 3
ok, reason = Model.CanList({ [101] = true }, "", false)
eq({ ok, reason }, { false, "ONLY_LEADER_CREATE" }, "group member cannot list")
world.activeEntry = { activityIDs = { 101 } }
ok, reason = Model.CanList({ [101] = true }, "", false)
eq({ ok, reason }, { false, "ONLY_LEADER_UPDATE" }, "group member cannot update")

world.activeEntry = nil
world.isLeader, world.groupSize = true, 5
ok, reason = Model.CanList({ [101] = true }, "", false)
eq({ ok, reason }, { false, "TOO_MANY_FOR_5" }, "group already full for the activity")
world.groupSize = 4
eq(Model.CanList({ [101] = true }, "", false), true, "leader with room")
eq(Model.CanList({ [301] = true }, "x", true), true, "no player cap means no size check")

world.activeEntry = { activityIDs = { 101 } }
eq(Model.CanList({}, "", false), true, "with a listing, an empty selection is allowed (it delists)")

---------------------------------------------------------------------------
-- Submit
---------------------------------------------------------------------------
reset()
eq(Model.Submit({}, false), nil, "nothing to submit")
eq(#world.calls, 0, "and nothing sent")

eq(Model.Submit({ [102] = true, [101] = true }, true), "create", "create")
local call = lastCall("CreateListing")
eq(call.args[1].activityIDs, { 101, 102 }, "create sends the activities")
eq(call.args[1].newPlayerFriendly, true, "create sends the new player flag")

world.activeEntry = { activityIDs = { 101 } }
eq(Model.Submit({ [102] = true }, false), "update", "update")
eq(lastCall("UpdateListing").args[1].activityIDs, { 102 }, "update sends the activities")
eq(Model.Submit({}, false), "remove", "empty selection with a listing delists")
eq(lastCall("RemoveListing") ~= nil, true, "remove sent")

reset()
-- The server silently drops a listing that carries a quest it has no quest
-- groups for, so the quest only goes along when the game says it may.
eq(Model.Submit({ [101] = true }, false, 4242), "create", "create for a quest")
eq(lastCall("CreateListing").args[1].questID, nil, "a quest the game has no groups for is left off the listing")
eq(lastCall("CreateListing").args[1].activityIDs, { 101 }, "which is still listed for its zone")

reset()
world.questGroups = { [4242] = true }
eq(Model.Submit({ [101] = true }, false, 4242), "create", "create for a quest the game has groups for")
eq(lastCall("CreateListing").args[1].questID, 4242, "that quest's id is passed through")

---------------------------------------------------------------------------
-- Playstyle
---------------------------------------------------------------------------
reset()
Model.Submit({ [101] = true }, false)
eq(lastCall("CreateListing").args[1].generalPlaystyle, nil, "no playstyle chosen, none sent")
Model.Submit({ [101] = true }, false, nil, 0)
eq(lastCall("CreateListing").args[1].generalPlaystyle, nil, "playstyle 'none' is not sent either")
Model.Submit({ [101] = true }, false, nil, 3)
eq(lastCall("CreateListing").args[1].generalPlaystyle, 3, "a chosen playstyle is sent")

eq(Model.PlaystyleName(1), "Learning", "playstyle name falls back when the client has no text")
GROUP_FINDER_GENERAL_PLAYSTYLE1 = "Apprendre"
eq(Model.PlaystyleName(1), "Apprendre", "the client's own text wins")
GROUP_FINDER_GENERAL_PLAYSTYLE1 = nil
eq(Model.PlaystyleName(0), nil, "none has no name")
eq(Model.PlaystyleName(nil), nil, "missing has no name")

eq(Model.GetActivePlaystyle(), nil, "no listing, no playstyle")
world.activeEntry = { activityIDs = { 101 }, generalPlaystyle = 4 }
eq(Model.GetActivePlaystyle(), 4, "playstyle of the current listing")
world.activeEntry.generalPlaystyle = 0
eq(Model.GetActivePlaystyle(), nil, "a listing with none")

world.results[1] = { leaderName = "A", numMembers = 2, activityIDs = { 101 }, generalPlaystyle = 2 }
world.leaders[1] = { classFilename = "MAGE" }
eq(Model.DescribeResult(1).playstyle, "Fun (Relaxed)", "a result carries its playstyle text")
world.results[1].generalPlaystyle = nil
eq(Model.DescribeResult(1).playstyle, nil, "or none")

world.results[1].generalPlaystyle = 1
world.results[2] = { leaderName = "B", numMembers = 2, activityIDs = { 101 }, generalPlaystyle = 4 }
world.results[3] = { leaderName = "C", numMembers = 1, activityIDs = { 101 } }
world.results[4] = { leaderName = "D", numMembers = 2, activityIDs = { 101 }, generalPlaystyle = 0 }
eq(Model.FilterByPlaystyle({ 1, 2, 3, 4 }, {}), { 1, 2, 3, 4 }, "nothing ticked shows everything")
eq(Model.FilterByPlaystyle({ 1, 2, 3, 4 }, { [1] = true }), { 1, 3, 4 }, "ticking one hides other playstyles but keeps listings with none")
eq(Model.FilterByPlaystyle({ 1, 2, 3, 4 }, { [1] = true, [4] = true }), { 1, 2, 3, 4 }, "ticking two keeps both")
eq(Model.FilterByPlaystyle({ 2, 99 }, { [1] = true }), {}, "a result that has gone is dropped")

---------------------------------------------------------------------------
-- Search
---------------------------------------------------------------------------
reset()
eq(Model.Search(2, {}), true, "search runs")
call = lastCall("Search")
eq(call.args[1], 2, "search category")
eq(call.args[7], { 101, 102, 150 }, "no filter searches everything in the category")
Model.Search(2, { [102] = true })
eq(lastCall("Search").args[7], { 102 }, "filter narrows the search")
eq(Model.Search(nil, {}), false, "no category, no search")

---------------------------------------------------------------------------
-- Results
---------------------------------------------------------------------------
reset()
world.results[1] = { leaderName = "Tanky", numMembers = 1, activityIDs = { 101 }, comment = "lf dm", isDelisted = false, hasSelf = false, newPlayerFriendly = true }
world.leaders[1] = { classFilename = "WARRIOR", level = 19, lfgRoles = { tank = true } }
world.results[2] = { leaderName = "Leader", numMembers = 3, activityIDs = { 101, 102 }, comment = "", isDelisted = false, hasSelf = false }
world.leaders[2] = { classFilename = "PRIEST" }

local d = Model.DescribeResult(1)
eq({ d.leaderName, d.isSolo, d.activityText, d.comment, d.classFilename, d.level }, { "Tanky", true, "Deadmines", "lf dm", "WARRIOR", 19 }, "solo result")
eq(Model.ResultAction(d), "invite", "a solo player can be invited")

d = Model.DescribeResult(2)
eq({ d.isSolo, d.activityText, d.classFilename }, { false, "2 activities", "PRIEST" }, "group result")
eq(Model.ResultAction(d), nil, "a group cannot be invited")
eq(Model.DescribeResult(99), nil, "unknown result")

world.inGroup, world.isLeader = true, false
eq(Model.ResultAction(Model.DescribeResult(1)), nil, "a group member cannot invite")
world.isLeader = true
eq(Model.ResultAction(Model.DescribeResult(1)), "invite", "a leader can")

world.results[1].isDelisted = true
eq(Model.ResultAction(Model.DescribeResult(1)), nil, "a delisted player cannot be invited")

---------------------------------------------------------------------------
-- Where people are, and who is in a group
---------------------------------------------------------------------------
reset()
world.results[1] = { leaderName = "Tanky", numMembers = 1, activityIDs = { 101 } }
world.leaders[1] = { classFilename = "WARRIOR", level = 19, areaName = "Westfall" }
eq(Model.DescribeResult(1).area, "Westfall", "a result knows where its leader is")
world.leaders[1].areaName = ""
eq(Model.DescribeResult(1).area, nil, "an empty location is no location")

world.results[2] = { leaderName = "Leader", numMembers = 4, activityIDs = { 101 } }
world.leaders[2] = { classFilename = "PRIEST", areaName = "Stormwind City" }
world.members[2] = {
	{ name = "Stabby", level = 18, classFilename = "ROGUE", assignedRole = "DAMAGER", areaName = "Elwynn Forest" },
	{ name = "Leader", level = 20, classFilename = "PRIEST", assignedRole = "HEALER", areaName = "Stormwind City", isLeader = true },
	{ name = "Shield", level = 19, classFilename = "WARRIOR", assignedRole = "TANK", areaName = "" },
	{ name = "Zappy", level = 17, classFilename = "MAGE", assignedRole = "DAMAGER" },
}
local members = Model.GetResultMembers(2)
eq(ids(members, "name"), { "Shield", "Leader", "Stabby", "Zappy" }, "members come tank, healer, damage")
eq(ids(members, "role"), { "TANK", "HEALER", "DAMAGER", "DAMAGER" }, "each with their role")
eq({ members[1].area, members[2].area, members[3].area }, { nil, "Stormwind City", "Elwynn Forest" }, "and where they are, when known")
eq(members[2].isLeader, true, "the leader is marked")
eq(#Model.GetResultMembers(99), 0, "a result that has gone has no members")

---------------------------------------------------------------------------
-- Role filter
---------------------------------------------------------------------------
reset()
world.results[1] = { leaderName = "Tank", numMembers = 1, activityIDs = { 101 } }
world.members[1] = { { name = "Tank", lfgRoles = { tank = true, dps = true } } }
world.results[2] = { leaderName = "Heal", numMembers = 1, activityIDs = { 101 } }
world.members[2] = { { name = "Heal", lfgRoles = { healer = true } } }
world.results[3] = { leaderName = "NeedsTank", numMembers = 3, activityIDs = { 101 } }
world.results[4] = { leaderName = "NeedsHeal", numMembers = 4, activityIDs = { 101 } }
world.results[5] = { leaderName = "OldServer", numMembers = 2, activityIDs = { 101 } }
world.counts = {
	[3] = { TANK = 0, HEALER = 1, DAMAGER = 2, TANK_REMAINING = 1, HEALER_REMAINING = 0, DAMAGER_REMAINING = 1 },
	[4] = { TANK = 1, HEALER = 0, DAMAGER = 3, TANK_REMAINING = 0, HEALER_REMAINING = 1, DAMAGER_REMAINING = 0 },
	[5] = { TANK = 1, HEALER = 1, DAMAGER = 0 },
}
C_LFGList.GetSearchResultMemberCounts = function(id) return world.counts[id] end
local all = { 1, 2, 3, 4, 5 }
eq(Model.FilterByRole(all, {}, false), all, "no role ticked shows everything")
eq(Model.FilterByRole(all, { TANK = true }, false), { 1, 3 }, "Tank: players who can tank and groups with room for one")
eq(Model.FilterByRole(all, { HEALER = true }, false), { 2, 4 }, "Healer: likewise")
eq(Model.FilterByRole(all, { DAMAGER = true }, false), { 1, 3, 5 }, "Damage: counts what is left when the server does not say")
eq(Model.FilterByRole(all, { TANK = true, HEALER = true }, false), { 1, 2, 3, 4 }, "two roles: either will do")
eq(Model.FilterByRole(all, { TANK = true }, true), { 1 }, "players only drops the groups")
eq(Model.FilterByRole(all, {}, true), { 1, 2 }, "players only on its own lists every lone player")
eq(Model.FilterByRole({ 1, 99 }, { TANK = true }, false), { 1 }, "a result that has gone is dropped")

---------------------------------------------------------------------------
-- Nearby: only results in the zone the player is in
---------------------------------------------------------------------------
world.results[21] = { leaderName = "Near", numMembers = 2, activityIDs = { 101 } }
world.leaders[21] = { areaName = "Westfall" }
world.results[22] = { leaderName = "Far", numMembers = 2, activityIDs = { 101 } }
world.leaders[22] = { areaName = "Duskwood" }
world.results[23] = { leaderName = "Unknown", numMembers = 2, activityIDs = { 101 } }
world.leaders[23] = { areaName = "" }
world.results[24] = { leaderName = "Me", numMembers = 2, activityIDs = { 101 }, hasSelf = true }
world.leaders[24] = { areaName = "Duskwood" }
world.results[25] = { leaderName = "Loner", numMembers = 1, activityIDs = { 101 } }
world.members[25] = { { areaName = "westfall" } }
local everywhere = { 21, 22, 23, 24, 25, 99 }
eq(Model.FilterByArea(everywhere, "Westfall"), { 21, 24, 25 }, "nearby keeps results in your zone, a lone player's included, and your own listing wherever it says you are")
eq(Model.FilterByArea(everywhere, nil), everywhere, "with no zone to compare with, nothing is narrowed")
eq(Model.FilterByArea(everywhere, ""), everywhere, "nor with an empty one")
eq(Model.FilterByArea({ 22, 23 }, "Westfall"), {}, "somewhere else, or nowhere known, is not nearby")

---------------------------------------------------------------------------
-- Quest groups
---------------------------------------------------------------------------
reset()
local quests = {
	[900] = { title = "The Defias Brotherhood", groupSize = 5 },
	[901] = { title = "Wanted: Hogger", tagID = 1 },
	[902] = { title = "Kobold Candles", tagID = 81 },
	[903] = { title = "" },
}
Enum = { QuestTag = { Group = 1, Dungeon = 81 } }
C_QuestLog = {
	GetSuggestedGroupSize = function(id) return quests[id] and quests[id].groupSize or 0 end,
	GetQuestTagInfo = function(id) return quests[id] and quests[id].tagID and { tagID = quests[id].tagID } or nil end,
	GetTitleForQuestID = function(id) return quests[id] and quests[id].title end,
}
eq(Quest.IsGroupQuest(900), true, "a quest that suggests several players is a group quest")
eq(Quest.IsGroupQuest(901), true, "so is one tagged Group")
eq(Quest.IsGroupQuest(902), false, "a dungeon quest is not: that is what the Dungeons category is for")
eq(Quest.IsGroupQuest(999), false, "nor an unknown quest")
eq(Quest.IsGroupQuest(nil), false, "nor no quest at all")
eq(Quest.Title(900), "The Defias Brotherhood", "a quest has its title")
eq(Quest.Title(903), nil, "an empty title is no title")
eq(Quest.Title(nil), nil, "no quest, no title")

eq(Quest.GetCategory(), nil, "no Questing category on offer, no quest groups")
world.categories = { 2, 116 }
eq(Quest.GetCategory(), 116, "quest groups go under Questing")

world.results[1] = { leaderName = "A", numMembers = 2, activityIDs = { 101 }, questID = 900 }
world.results[2] = { leaderName = "B", numMembers = 2, activityIDs = { 101 }, questID = 901 }
world.results[3] = { leaderName = "C", numMembers = 2, activityIDs = { 101 }, questID = 0 }
world.results[4] = { leaderName = "D", numMembers = 2, activityIDs = { 101 } }
eq(Quest.FilterResults({ 1, 2, 3, 4, 99 }, 900), { 1 }, "a quest search keeps only groups listed for that quest")
eq(Quest.FilterResults({ 1, 2, 3, 4 }, nil), { 1, 2, 3, 4 }, "with no quest nothing is narrowed")

-- Most quests cannot be put on a listing at all, so a quest search also takes
-- a note that names the quest, and then anyone listed for the zone.
world.results[5] = { leaderName = "E", numMembers = 1, activityIDs = { 101 }, comment = "LF2M the DEFIAS brotherhood" }
world.results[6] = { leaderName = "F", numMembers = 1, activityIDs = { 102 }, comment = "anything" }
world.results[7] = { leaderName = "G", numMembers = 1, activityIDs = { 101 }, comment = "anything" }
eq(Quest.FilterResults({ 7, 5, 6, 1 }, 900), { 5, 1 }, "a note that names the quest counts as listed for it")
eq(Quest.FilterResults({ 7, 6, 5, 1 }, 900, { [102] = true }), { 5, 1, 6 }, "then come those listed for the zone, after the ones for the quest")
eq(Quest.FilterResults({ 6, 7 }, 903, { [102] = true }), { 6 }, "a quest with no title is matched on the zone alone")
eq(select(2, Quest.FilterResults({ 7, 6, 5, 1 }, 900, { [102] = true })), 2, "and it says how many are for the quest itself")
eq(select(2, Quest.FilterResults({ 6, 7 }, 900, { [102] = true })), 0, "none, when only the zone matched")

-- The title has to be there as whole words.
eq(("lfg the hunter quest"):find(Quest.TitlePattern("The Hunt")), nil, "a title is not found inside a longer word")
eq(("anyone for the hunt?"):find(Quest.TitlePattern("The Hunt")) ~= nil, true, "but is found as words of its own")
eq(("tank wanted! for dm"):find(Quest.TitlePattern("Wanted!")) ~= nil, true, "a title ending in punctuation still matches")
eq(("unwanted! guest"):find(Quest.TitlePattern("Wanted!")), nil, "though not as the tail of another word")
eq(("need 1 for a.m.e. (test)"):find(Quest.TitlePattern("A.M.E. (Test)")) ~= nil, true, "punctuation in a title is taken literally")
eq(Quest.TitlePattern(""), nil, "no title, no pattern")
eq(Model.DescribeResult(1).questID, 900, "a result knows the quest it was listed for")
eq(Model.DescribeResult(3).questID, nil, "quest 0 is no quest")

eq(Model.SelectedList(Quest.ZoneSelection(2, "wailing caverns")), { 102 }, "the zone you are in is ticked, whatever its capitals")
eq(Model.SelectedList(Quest.ZoneSelection(2, "Nowhere")), {}, "an unlisted zone ticks nothing")
eq(Model.SelectedList(Quest.ZoneSelection(2, nil)), {}, "nor does no zone")

---------------------------------------------------------------------------
-- Requests: whispers to a listed leader, kept as a list
---------------------------------------------------------------------------
reset()
local grouped, classes = {}, { ["guid-anna"] = "MAGE", ["guid-bob"] = "PRIEST" }
Ambiguate = function(name) return (name:gsub("%-.*$", "")) end
UnitName = function() return "Me" end
UnitInParty = function(name) return grouped[name] == true end
UnitInRaid = function() return false end
UnitIsGroupAssistant = function() return false end
GetPlayerInfoByGUID = function(guid) return "Class", classes[guid] end
assert(loadfile("services/Requests.lua"))("LFGModern", ns)
local Requests = ns.Requests

eq(Requests.Add("Anna", "guid-anna", "inv pls", 10), nil, "with no listing up a whisper is just a whisper")
eq(Requests.Count(), 0, "and nothing is kept")

world.activeEntry = { activityIDs = { 101 } }
eq(Requests.Add("Anna", "guid-anna", "inv pls", 10), "new", "listed: a whisper is a new request")
eq(Requests.Add("Bob-OtherRealm", "guid-bob", "healer here", 20), "new", "so is one from another realm")
eq(Requests.Count(), 2, "two requests")
eq(Requests.List()[1].name, "Bob-OtherRealm", "newest first, with the realm kept for inviting")
eq(Requests.List()[1].classFile, "PRIEST", "the class comes from the whisper")
eq(Requests.List()[2].message, "inv pls", "the message is kept")

eq(Requests.Add("anna", "guid-anna", "still there?", 30), "updated", "a second whisper updates the same request")
eq(Requests.Count(), 2, "without adding a row")
eq(Requests.List()[1].message, "still there?", "and moves it to the top with the new message")
eq(Requests.List()[1].name, "Anna", "under the name first seen")

eq(Requests.Add("Me", nil, "note to self", 40), nil, "your own whisper is not a request")
grouped.Carl = true
eq(Requests.Add("Carl", nil, "omw", 41), nil, "nor one from someone already in the group")
eq(Requests.Add("", nil, "?", 42), nil, "nor one with no sender")
eq(Requests.Add("Dana", nil, "hi", 43), "new", "a sender whose class is unknown still counts")
eq(Requests.Get("Dana").classFile, nil, "with no class")
eq(Requests.Get("dana").message, "hi", "and is found whatever the capitals")

-- A role named in the whisper is taken as the role they are offering.
eq(Requests.RolesIn("inv"), nil, "a bare 'inv' names no role")
eq(Requests.RolesIn("inv tank"), { tank = true }, "'inv tank' offers a tank")
eq(Requests.RolesIn("Invite please, TANK here"), { tank = true }, "whatever the capitals or punctuation")
eq(Requests.RolesIn("healer or dps, whichever"), { healer = true, dps = true }, "more than one role can be offered")
eq(Requests.RolesIn("can heal"), { healer = true }, "'heal' counts")
eq(Requests.RolesIn("dd lf group"), { dps = true }, "so does 'dd'")
eq(Requests.RolesIn("thanks, on my way"), nil, "a role inside another word does not count")
eq(Requests.RolesIn(nil), nil, "no message, no role")
eq(Requests.Get("Dana").roles, nil, "a request that named no role has none")
Requests.Add("Dana", nil, "tank btw", 44)
eq(Requests.Details(Requests.Get("Dana")).roles, { tank = true }, "a role named in a later whisper is added")
Requests.Add("Dana", nil, "hi", 43)
eq(Requests.Get("Dana").roles, { tank = true }, "and is not taken back by a message that names none")
eq(Requests.Get("Dana").message, "hi", "(Dana's last message is still 'hi')")
Requests.MarkInvited("Dana")
eq(Requests.Get("Dana").invited, true, "an invited player is marked so")
Requests.Add("Dana", nil, "ok inv now", 45)
eq(Requests.Get("Dana").invited, nil, "and asking again after that offers Invite again")
Requests.Add("Dana", nil, "hi", 43)

-- The client may not know a sender's class when the whisper arrives.
eq(Requests.Add("Eve", "guid-eve", "hey", 44), "new", "a sender the client has not seen yet")
eq(Requests.List()[1].classFile, nil, "has no class at first")
classes["guid-eve"] = "ROGUE"
eq(Requests.Get("Eve").classFile, "ROGUE", "and gets one once the client knows it")
Requests.Remove("Eve")

-- Looking requesters up with a who search.
eq(Requests.NextToLookUp().name, "Dana", "the newest request is the first to look up")
eq(Requests.MarkAsked("Dana"), true, "asking about someone is noted")
eq(Requests.NextToLookUp().name, "Anna", "so the next lookup moves on, answer or not")
eq(Requests.Learn({ { name = "Stranger", level = 5 } }), false, "a who result for nobody on the list changes nothing")
eq(Requests.Learn({
	{ name = "Stranger", level = 5 },
	{ name = "dana", level = 22, race = "Gnome", class = "Mage", classFile = "MAGE", area = "Westfall", guild = "" },
}), true, "one for a requester is kept")
local dana = Requests.Details(Requests.Get("Dana"))
eq({ dana.level, dana.race, dana.class, dana.classFile, dana.area }, { 22, "Gnome", "Mage", "MAGE", "Westfall" }, "giving level, race, class and zone")
eq(dana.guild, nil, "and no guild when they have none")
local anna = Requests.Details(Requests.Get("Anna"))
eq({ anna.classFile, anna.class }, { "MAGE", "Class" }, "someone not looked up has what their whisper gave: class")
eq(anna.level, nil, "and no level")
Requests.MarkAsked("Anna")
Requests.MarkAsked("Bob-OtherRealm")
eq(Requests.NextToLookUp(), nil, "nobody is asked about twice")
Requests.MarkAsked("Anna", 100)
eq(Requests.NextToLookUp(110), nil, "a search that has only just gone is given time to answer")
Requests.Get("Anna").asked = 1
eq(Requests.NextToLookUp(125).name, "Anna", "one that went unanswered gets one more go")
Requests.MarkAsked("Anna", 125)
eq(Requests.NextToLookUp(500), nil, "and then is left alone")

eq(Requests.MarkInvited("dana"), true, "an invite is noted on the request")
eq(Requests.Get("Dana").invited, true, "which stays, as invited")
eq(Requests.MarkInvited("Nobody"), false, "there is nothing to note for someone who never asked")
eq(Requests.Remove("Dana"), true, "declining removes the request")
eq(Requests.Remove("Dana"), false, "once")
eq(Requests.Count(), 2, "leaving the others")

eq(Requests.Prune(), false, "nothing to tidy while nobody has joined")
grouped.Bob = true
eq(Requests.Prune(), true, "a player who joins")
eq(Requests.Get("Bob-OtherRealm"), nil, "is no longer a request, realm or not")
eq(Requests.Count(), 1, "the rest stay")

-- Anna also has a solo listing in the results: that says her level and roles.
world.results[1] = { leaderName = "Anna", numMembers = 1, activityIDs = { 101 } }
world.leaders[1] = { classFilename = "MAGE", level = 21, lfgRoles = { dps = true }, areaName = "Westfall" }
world.results[2] = { leaderName = "Anna", numMembers = 3, activityIDs = { 101 } }
local described = Requests.Describe(Requests.Get("Anna"), { 2, 1 })
eq(described and described.level, 21, "a request is matched to that player's own listing for level")
eq(described and described.roles.dps, true, "and roles")
eq(described and described.area, "Westfall", "and where they are")
eq(Requests.Describe(Requests.Get("Anna"), { 2 }), nil, "a group led by the same name is not that")
eq(Requests.Describe(Requests.Get("Anna"), nil), nil, "no results, nothing known")

eq(Requests.CanInvite(), true, "alone, you can invite")
world.inGroup = true
eq(Requests.CanInvite(), false, "in someone else's group, you cannot")
world.isLeader = true
eq(Requests.CanInvite(), true, "leading it, you can")

world.activeEntry = nil
eq(Requests.Prune(), true, "taking the listing down")
eq(Requests.Count(), 0, "clears every request")

---------------------------------------------------------------------------
-- Your own listing and group, for the "your group" screen
---------------------------------------------------------------------------
reset()
eq(Model.DescribeActiveEntry(), nil, "nothing listed, nothing to describe")
world.activeEntry = { activityIDs = { 101 }, comment = "need a healer", generalPlaystyle = 1 }
eq(Model.DescribeActiveEntry().title, "Deadmines", "one activity: the listing is titled with it")
eq(Model.DescribeActiveEntry().comment, "need a healer", "with its note")
eq(Model.DescribeActiveEntry().playstyle, Model.PlaystyleName(1), "and its playstyle")
world.activeEntry = { activityIDs = { 101, 102 } }
eq(Model.DescribeActiveEntry().title, "2 activities", "several activities: how many")
eq(Model.DescribeActiveEntry().comment, "", "no note is an empty note")
world.activeEntry = { activityIDs = { 101 }, questID = 900 }
eq(Model.DescribeActiveEntry().title, "The Defias Brotherhood", "a quest group is titled with the quest")

local units = { player = "DAMAGER" }
UnitExists = function(unit) return units[unit] ~= nil end
UnitGroupRolesAssigned = function(unit) return units[unit] end
IsInRaid = function() return world.inRaid == true end
eq(Model.MyGroupCounts(), { TANK = 0, HEALER = 0, DAMAGER = 1, total = 1 }, "alone, the group is you")
units = { player = "TANK", party1 = "HEALER", party2 = "NONE" }
eq(Model.MyGroupCounts(), { TANK = 1, HEALER = 1, DAMAGER = 0, total = 3 }, "a party is counted by role, with unassigned players in the total")

local unitClasses = { player = "WARRIOR", party1 = "PRIEST", party2 = "MAGE", party3 = "DRUID" }
UnitClass = function(unit) return "Class", unitClasses[unit] end
units = { player = "DAMAGER", party1 = "NONE", party2 = "HEALER", party3 = "TANK" }
local mine = Model.MyGroupMembers()
eq(ids(mine, "classFilename"), { "DRUID", "MAGE", "WARRIOR", "PRIEST" }, "a party is listed member by member: tank, healer, damage, then no role")
eq(ids(mine, "role"), { "TANK", "HEALER", "DAMAGER", "NONE" }, "each with their role")
C_LFGListRoles = { GetRoles = function() return { tank = true, healer = false, dps = true } end }
eq(ids(Model.MySoloMembers(), "role"), { "TANK", "DAMAGER" }, "on your own, one entry for each role you are listed as")
eq(Model.MySoloMembers()[1].classFilename, "WARRIOR", "in your own class")
C_LFGListRoles.GetRoles = function() return {} end
eq(ids(Model.SoloMembers("PRIEST", { healer = true, dps = true }), "role"), { "HEALER", "DAMAGER" }, "any lone player: one entry for each role they list")
eq(Model.SoloMembers("PRIEST", { healer = true })[1].classFilename, "PRIEST", "in their class")
eq(#Model.SoloMembers("PRIEST", nil), 1, "and one with no role when they list none")
eq(#Model.MySoloMembers(), 1, "with no role ticked there is still you")
eq(Model.MySoloMembers()[1].role, nil, "with no role")

-- Taking up the role you listed as, once a group forms.
local savedRoles, nowGrouped, wasInGroup = { tank = true }, false, IsInGroup
C_LFGListRoles.GetSavedRoles = function() return savedRoles end
IsInGroup = function() return nowGrouped end
units = { player = "NONE" }
eq(Model.RoleToAssume(), nil, "on your own there is no group role to take up")
nowGrouped = true
eq(Model.RoleToAssume(), "TANK", "in a group with no role set, the one role you listed as is yours")
savedRoles = { tank = true, healer = true }
eq(Model.RoleToAssume(), nil, "listed as several, there is no telling which")
savedRoles = {}
eq(Model.RoleToAssume(), nil, "nor if you listed as none")
savedRoles = { dps = true }
units = { player = "HEALER" }
eq(Model.RoleToAssume(), nil, "a role you already have is left alone")
IsInGroup = wasInGroup
units = { player = "TANK", party1 = "HEALER", party2 = "NONE" }
world.inRaid, world.groupSize = true, 2
units = { raid1 = "TANK", raid2 = "DAMAGER", player = "TANK" }
eq(Model.MyGroupCounts(), { TANK = 1, HEALER = 0, DAMAGER = 1, total = 2 }, "a raid is counted by its own slots, not twice")
eq(#Model.MyGroupMembers(), 0, "and is too big to list member by member")

---------------------------------------------------------------------------
-- Who list
---------------------------------------------------------------------------
reset()
local whoFound, whoMatched, whoToUi = {}, 0, nil
C_FriendList = {
	SendWho = function(text, origin) record("SendWho", text, origin) end,
	SetWhoToUi = function(value) whoToUi = value end,
	GetNumWhoResults = function() return #whoFound, whoMatched end,
	GetWhoInfo = function(index) return whoFound[index] end,
}
Enum.SocialWhoOrigin = { Social = 2 }
assert(loadfile("services/Who.lua"))("LFGModern", ns)
local Who = ns.Who

Who.Search("z-\"Westfall\"")
eq(world.calls[#world.calls].args, { "z-\"Westfall\"", 2 }, "a who search is sent as typed")
Who.Search(nil)
eq(world.calls[#world.calls].args[1], "", "no text is the game's default search")
Who.SetListening(true)
eq(whoToUi, true, "results are asked for in the window")
Who.SetListening(nil)
eq(whoToUi, false, "and handed back to chat")
Who.Lookup("Zed")
eq(world.calls[#world.calls].args[1], "n-\"Zed\"", "one player is looked up by exact name")
eq(whoToUi, true, "with the answer kept out of chat")

local found, matched = Who.Results()
eq(#found, 0, "no search yet, no results")
eq(matched, 0, "and none matched")
whoFound = {
	{ fullName = "Zed", fullGuildName = "Night Shift", level = 24, raceStr = "Dwarf", classStr = "Priest", area = "Redridge Mountains", filename = "PRIEST" },
	{ fullName = "", level = 1 },
	{ fullName = "Yara", level = 25 },
}
whoMatched = 60
found, matched = Who.Results()
eq(ids(found, "name"), { "Zed", "Yara" }, "results keep the server's order, without nameless entries")
eq(found[1].classFile, "PRIEST", "with the class")
eq(found[1].guild, "Night Shift", "and guild")
eq(found[2].area, "", "missing details are empty, not missing")
eq(matched, 60, "and how many matched in all")

---------------------------------------------------------------------------
print(("%d checks, %d failed"):format(count, failures))
os.exit(failures == 0 and 0 or 1)
