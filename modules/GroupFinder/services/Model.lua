-- The part of the addon with no frames in it: what the group finder offers, what is
-- ticked, whether a listing may be posted, and what is sent to the server.
--
-- It mirrors the rules in Blizzard_GroupFinder_VanillaStyle (Forever's own finder)
-- so a listing made here behaves exactly like one made in the stock window. Kept
-- free of frames so ci/tests/model_test.lua can run it without the game.

local _, ns = ...

local Model = {}
ns.Model = Model

-- Same artwork retail's Premade Groups uses for each category.
local CATEGORY_ATLAS = {
	[2] = "groupfinder-button-dungeons",
	[114] = "groupfinder-button-raids-warlords",
	[116] = "groupfinder-button-questing",
	[118] = "groupfinder-button-battlegrounds",
	[120] = "groupfinder-button-custom-pve",
}
local CATEGORY_ATLAS_DEFAULT = "groupfinder-button-questing"

local function CanEdit()
	return not IsInGroup(LE_PARTY_CATEGORY_HOME) or UnitIsGroupLeader("player", LE_PARTY_CATEGORY_HOME)
end
Model.CanEdit = CanEdit

local function ActivityName(info)
	return info.shortName ~= "" and info.shortName or info.fullName
end
Model.ActivityName = ActivityName

---------------------------------------------------------------------------
-- What is on offer
---------------------------------------------------------------------------

-- The game's own setting, shared with the stock finder: when on, activities are
-- offered whatever level they suggest.
local LEVEL_FILTER_CVAR = "disableSuggestedLevelActivityFilter"

function Model.IgnoresSuggestedLevel()
	return C_CVar.GetCVarBool(LEVEL_FILTER_CVAR) and true or false
end

function Model.SetIgnoreSuggestedLevel(ignore)
	C_CVar.SetCVar(LEVEL_FILTER_CVAR, ignore and "1" or "0")
end

-- Activities in a category (optionally one activity group; 0 is "no group") that
-- suit the player's level. An activity the player is already listed for is always
-- kept, so an existing listing can be edited.
function Model.GetFilteredActivities(categoryID, groupID)
	local activities = C_LFGList.GetAvailableActivities(categoryID, groupID)
	if Model.IgnoresSuggestedLevel() then
		return activities
	end

	local listed = {}
	local entry = C_LFGList.GetActiveEntryInfo()
	if entry then
		for _, activityID in ipairs(entry.activityIDs) do
			listed[activityID] = true
		end
	end

	local level = UnitLevel("player")
	local out = {}
	for _, activityID in ipairs(activities) do
		local info = C_LFGList.GetActivityInfoTable(activityID)
		local tooHigh = info and info.minLevelSuggestion > 0 and info.minLevelSuggestion > level
		local tooLow = info and info.maxLevelSuggestion > 0 and info.maxLevelSuggestion < level
		if info and (listed[activityID] or not (tooHigh or tooLow)) then
			out[#out + 1] = activityID
		end
	end
	return out
end

-- Categories that have something to offer, in the server's order.
function Model.GetCategories()
	local out = {}
	for _, categoryID in ipairs(C_LFGList.GetAvailableCategories()) do
		local info = C_LFGList.GetLfgCategoryInfo(categoryID)
		if info and #Model.GetFilteredActivities(categoryID) > 0 then
			out[#out + 1] = {
				id = categoryID,
				name = info.name,
				atlas = CATEGORY_ATLAS[categoryID] or CATEGORY_ATLAS_DEFAULT,
				autoChoose = info.autoChooseActivity,
			}
		end
	end
	return out
end

local function ActivityRow(activityID, indent)
	local info = C_LFGList.GetActivityInfoTable(activityID)
	return {
		kind = "activity",
		activityID = activityID,
		name = ActivityName(info),
		minLevel = info.minLevelSuggestion,
		maxLevel = info.maxLevelSuggestion,
		orderIndex = info.orderIndex,
		indent = indent,
	}
end

local function ActivityBefore(a, b)
	if a.orderIndex ~= b.orderIndex then
		return a.orderIndex > b.orderIndex
	elseif a.maxLevel ~= b.maxLevel then
		if a.maxLevel == 0 or b.maxLevel == 0 then
			return a.maxLevel == 0
		end
		return a.maxLevel > b.maxLevel
	elseif a.minLevel ~= b.minLevel then
		return a.minLevel > b.minLevel
	end
	return strcmputf8i(a.name, b.name) < 0
end

local function GroupBefore(a, b)
	if a.orderIndex ~= b.orderIndex then
		return a.orderIndex < b.orderIndex
	end
	return strcmputf8i(a.name, b.name) < 0
end

-- The activity list for a category as flat rows, ready for a scrolling list:
-- ungrouped activities, then each activity group's header followed by its
-- activities. `collapsed` maps activityGroupID -> true/false for groups the player
-- has opened or closed; a group they have not touched starts closed when nothing
-- in it suits their level and there is more than one group.
function Model.GetActivityRows(categoryID, collapsed)
	local rows = {}

	local loose = {}
	for _, activityID in ipairs(Model.GetFilteredActivities(categoryID, 0)) do
		loose[#loose + 1] = ActivityRow(activityID, false)
	end
	table.sort(loose, ActivityBefore)
	for _, row in ipairs(loose) do
		rows[#rows + 1] = row
	end

	local level = UnitLevel("player")
	local groupIDs = C_LFGList.GetAvailableActivityGroups(categoryID)
	local severalGroups = #groupIDs > 1
	local groups = {}
	for _, groupID in ipairs(groupIDs) do
		local activityIDs = Model.GetFilteredActivities(categoryID, groupID)
		if #activityIDs > 0 then
			local name, orderIndex = C_LFGList.GetActivityGroupInfo(groupID)
			local children, suitsLevel = {}, false
			for _, activityID in ipairs(activityIDs) do
				local row = ActivityRow(activityID, true)
				children[#children + 1] = row
				suitsLevel = suitsLevel or (row.minLevel <= level and level <= row.maxLevel)
			end
			table.sort(children, ActivityBefore)

			local sortedIDs = {}
			for i, row in ipairs(children) do
				sortedIDs[i] = row.activityID
			end

			local isCollapsed = collapsed[groupID]
			if isCollapsed == nil then
				isCollapsed = severalGroups and not suitsLevel
			end

			groups[#groups + 1] = {
				kind = "group",
				groupID = groupID,
				name = name,
				orderIndex = orderIndex or 0,
				canCollapse = severalGroups,
				collapsed = isCollapsed,
				activityIDs = sortedIDs,
				children = children,
			}
		end
	end
	table.sort(groups, GroupBefore)

	for _, group in ipairs(groups) do
		rows[#rows + 1] = group
		if not group.collapsed then
			for _, row in ipairs(group.children) do
				rows[#rows + 1] = row
			end
		end
	end
	return rows
end

---------------------------------------------------------------------------
-- What is ticked. A selection is a plain table of activityID -> true.
---------------------------------------------------------------------------

function Model.SelectedList(selected)
	local out = {}
	for activityID, on in pairs(selected) do
		if on then
			out[#out + 1] = activityID
		end
	end
	table.sort(out)
	return out
end

function Model.SetMany(selected, activityIDs, on)
	for _, activityID in ipairs(activityIDs) do
		selected[activityID] = on or nil
	end
end

-- "all", "some" or "none" of the given activities are ticked.
function Model.GroupState(activityIDs, selected)
	local ticked = 0
	for _, activityID in ipairs(activityIDs) do
		if selected[activityID] then
			ticked = ticked + 1
		end
	end
	if ticked == 0 then
		return "none"
	end
	return ticked == #activityIDs and "all" or "some"
end

-- The category of the player's current listing, if they have one.
function Model.GetActiveCategory()
	local entry = C_LFGList.GetActiveEntryInfo()
	local info = entry and entry.activityIDs[1] and C_LFGList.GetActivityInfoTable(entry.activityIDs[1])
	return info and info.categoryID or nil
end

-- What should be ticked when the create view opens for a category.
function Model.InitialSelection(categoryID)
	local selected = {}
	local entry = C_LFGList.GetActiveEntryInfo()
	if entry and Model.GetActiveCategory() == categoryID then
		Model.SetMany(selected, entry.activityIDs, true)
		return selected
	end

	local info = C_LFGList.GetLfgCategoryInfo(categoryID)
	if info and info.autoChooseActivity then
		Model.SetMany(selected, Model.GetFilteredActivities(categoryID), true)
	end
	return selected
end

---------------------------------------------------------------------------
-- Listing
---------------------------------------------------------------------------

-- Whether the selection may be posted. Returns ok, and when it may not and the
-- player deserves to know why, the text to show them.
function Model.CanList(selected, comment, commentRequired)
	local hasEntry = C_LFGList.HasActiveEntryInfo()
	if not CanEdit() then
		return false, hasEntry and LFG_LIST_ONLY_LEADER_UPDATE or LFG_LIST_ONLY_LEADER_CREATE
	end

	local activityIDs = Model.SelectedList(selected)
	if #activityIDs > Constants.LFGConstsExposed.GROUP_FINDER_MAX_ACTIVITY_CAPACITY then
		return false, LFG_LIST_TOO_MANY_ACTIVITIES_SELECTED
	end
	if #activityIDs == 0 then
		-- With a listing up, posting nothing takes it down. Without one there is
		-- nothing to post.
		return hasEntry
	end
	if commentRequired and (comment == nil or comment == "") then
		return false
	end

	if IsInGroup(LE_PARTY_CATEGORY_HOME) then
		local groupSize = GetNumGroupMembers(LE_PARTY_CATEGORY_HOME)
		local smallest, full = 0, false
		for _, activityID in ipairs(activityIDs) do
			local info = C_LFGList.GetActivityInfoTable(activityID)
			local maxPlayers = info and info.maxNumPlayers or 0
			if maxPlayers ~= 0 then
				full = full or maxPlayers <= groupSize
				if smallest == 0 or maxPlayers < smallest then
					smallest = maxPlayers
				end
			end
		end
		if full then
			return false, LFG_LIST_TOO_MANY_FOR_ACTIVITY:format(smallest)
		end
	end

	return true
end

-- Posts, updates or removes the listing to match the selection. Returns "create",
-- "update" or "remove", or nil when there was nothing to do. Must be called from a
-- click: the server calls need a hardware event. The comment is not passed here;
-- the client reads it from Blizzard's own comment box.
function Model.Submit(selected, newPlayerFriendly, questID, playstyle)
	local activityIDs = Model.SelectedList(selected)
	local hasEntry = C_LFGList.HasActiveEntryInfo()

	if #activityIDs == 0 then
		if hasEntry then
			C_LFGList.RemoveListing()
			return "remove"
		end
		return nil
	end

	-- The server silently drops a listing that carries a quest it has no quest
	-- groups for (nothing is listed and no failure is reported), so the quest
	-- goes along only when the game says it may. Otherwise the listing is an
	-- ordinary one for the zone.
	local canCarryQuest = questID ~= nil and C_LFGList.CanCreateQuestGroup ~= nil
		and C_LFGList.CanCreateQuestGroup(questID) == true

	local data = {
		activityIDs = activityIDs,
		newPlayerFriendly = newPlayerFriendly and true or false,
		questID = canCarryQuest and questID or nil,
		-- Left out entirely when none is chosen, so a listing made here is then
		-- identical to one made in the stock window, which never sends one.
		generalPlaystyle = Model.CleanPlaystyle(playstyle),
	}
	if hasEntry then
		C_LFGList.UpdateListing(data)
		return "update"
	end
	C_LFGList.CreateListing(data)
	return "create"
end

---------------------------------------------------------------------------
-- Playstyle: retail's four-way "what kind of group is this" setting
---------------------------------------------------------------------------

-- The values of Enum.LFGEntryGeneralPlaystyle, in menu order, with the client's
-- string for each and a fallback for a client that has none.
Model.PLAYSTYLES = {
	{ value = 1, key = "GROUP_FINDER_GENERAL_PLAYSTYLE1", fallback = "Learning" },
	{ value = 2, key = "GROUP_FINDER_GENERAL_PLAYSTYLE2", fallback = "Fun (Relaxed)" },
	{ value = 3, key = "GROUP_FINDER_GENERAL_PLAYSTYLE3", fallback = "Fun (Serious)" },
	{ value = 4, key = "GROUP_FINDER_GENERAL_PLAYSTYLE4", fallback = "Expert" },
}

-- A real playstyle value, or nil for "none" (which the server sends as 0).
function Model.CleanPlaystyle(playstyle)
	for _, entry in ipairs(Model.PLAYSTYLES) do
		if entry.value == playstyle then
			return playstyle
		end
	end
	return nil
end

-- The text for a playstyle, or nil when there is none.
function Model.PlaystyleName(playstyle)
	for _, entry in ipairs(Model.PLAYSTYLES) do
		if entry.value == playstyle then
			local text = _G[entry.key]
			return type(text) == "string" and text ~= "" and text or entry.fallback
		end
	end
	return nil
end

-- Narrows search results to the ticked playstyles. `wanted` maps playstyle value
-- -> true; nothing ticked means no filtering. As on retail, a listing with no
-- playstyle at all always stays -- on Forever that is every listing made from the
-- stock window, and every lone player.
function Model.FilterByPlaystyle(resultIDs, wanted)
	if next(wanted) == nil then
		return resultIDs
	end
	local out = {}
	for _, resultID in ipairs(resultIDs) do
		local info = C_LFGList.GetSearchResultInfo(resultID)
		local playstyle = info and Model.CleanPlaystyle(info.generalPlaystyle)
		if info and (playstyle == nil or wanted[playstyle]) then
			out[#out + 1] = resultID
		end
	end
	return out
end

-- Roles, in the order the game lists them, with the key each goes by in a lone
-- player's listing.
Model.ROLES = {
	{ role = "TANK", key = "tank" },
	{ role = "HEALER", key = "healer" },
	{ role = "DAMAGER", key = "dps" },
}

-- How many more of a role a group has room for. The server says so outright;
-- if it ever does not, fall back to a five-player group's one tank, one healer
-- and three damage.
local ROLE_ROOM = { TANK = 1, HEALER = 1, DAMAGER = 3 }
local function RoleSpotsLeft(counts, role)
	local remaining = counts[role .. "_REMAINING"]
	if type(remaining) == "number" then
		return remaining
	end
	return ROLE_ROOM[role] - (counts[role] or 0)
end

-- Narrows search results by role. `wanted` maps role ("TANK", ...) -> true.
--   A lone player stays if they can fill one of the ticked roles.
--   A group stays if it still has room for one of them.
-- `playersOnly` drops every group, for a leader who is only recruiting. With no
-- role ticked and playersOnly off, nothing is filtered.
function Model.FilterByRole(resultIDs, wanted, playersOnly)
	local anyRole = next(wanted) ~= nil
	if not anyRole and not playersOnly then
		return resultIDs
	end
	local out = {}
	for _, resultID in ipairs(resultIDs) do
		local info = C_LFGList.GetSearchResultInfo(resultID)
		local keep = false
		if info and info.numMembers == 1 then
			local member = C_LFGList.GetSearchResultPlayerInfo(resultID, 1)
			local roles = member and member.lfgRoles
			keep = not anyRole
			for _, entry in ipairs(Model.ROLES) do
				if wanted[entry.role] and roles and roles[entry.key] then
					keep = true
				end
			end
		elseif info and not playersOnly then
			local counts = C_LFGList.GetSearchResultMemberCounts(resultID)
			for _, entry in ipairs(Model.ROLES) do
				if wanted[entry.role] and counts and RoleSpotsLeft(counts, entry.role) > 0 then
					keep = true
				end
			end
		end
		if keep then
			out[#out + 1] = resultID
		end
	end
	return out
end

-- Narrows search results to the ones in `zone`, the zone the player is in:
-- where a group's leader, or a lone player, is standing. Meeting stones do not
-- summon on Forever, so this is "who could I be standing next to soon". Both
-- names come from the game in the player's own language, so they are compared
-- as they are. A result with no known location is not nearby. The player's own
-- listing always stays. With no zone, nothing is narrowed.
function Model.FilterByArea(resultIDs, zone)
	if type(zone) ~= "string" or zone == "" then
		return resultIDs
	end
	local wanted = zone:lower()
	local out = {}
	for _, resultID in ipairs(resultIDs) do
		local info = C_LFGList.GetSearchResultInfo(resultID)
		if info then
			local leader = C_LFGList.GetSearchResultLeaderInfo(resultID)
			local member = info.numMembers == 1 and C_LFGList.GetSearchResultPlayerInfo(resultID, 1) or nil
			local area = Model.CleanArea((leader and leader.areaName) or (member and member.areaName))
			if info.hasSelf or (area and area:lower() == wanted) then
				out[#out + 1] = resultID
			end
		end
	end
	return out
end

-- The playstyle of the player's current listing, if it has one.
function Model.GetActivePlaystyle()
	local entry = C_LFGList.GetActiveEntryInfo()
	return entry and Model.CleanPlaystyle(entry.generalPlaystyle) or nil
end

-- What the player's own listing says, for the "your group" screen: a title (the
-- quest, the one activity, or how many activities), the note and the playstyle.
-- Nil when nothing is listed.
function Model.DescribeActiveEntry()
	local entry = C_LFGList.GetActiveEntryInfo()
	if not entry then
		return nil
	end

	local activityIDs = entry.activityIDs or {}
	local questID = type(entry.questID) == "number" and entry.questID > 0 and entry.questID or nil
	local title = questID and ns.Quest.Title(questID) or nil
	if not title and #activityIDs == 1 then
		local activity = C_LFGList.GetActivityInfoTable(activityIDs[1])
		title = activity and ActivityName(activity) or nil
	end
	if not title then
		title = LFGBROWSE_ACTIVITY_COUNT:format(#activityIDs)
	end

	return {
		title = title,
		comment = type(entry.comment) == "string" and entry.comment or "",
		playstyle = Model.PlaystyleName(entry.generalPlaystyle),
	}
end

-- How many of each role the player's own group has, and how many players in all.
-- Alone, that is just the player.
function Model.MyGroupCounts()
	local counts = { TANK = 0, HEALER = 0, DAMAGER = 0, total = 0 }
	local function Count(unit)
		if UnitExists(unit) then
			counts.total = counts.total + 1
			local role = UnitGroupRolesAssigned(unit)
			if counts[role] and role ~= "total" then
				counts[role] = counts[role] + 1
			end
		end
	end

	if IsInRaid() then
		for index = 1, GetNumGroupMembers() do
			Count("raid" .. index)
		end
	else
		Count("player")
		for index = 1, 4 do
			Count("party" .. index)
		end
	end
	return counts
end

-- The player's own party, one entry each ({ classFilename, role }), tanks first,
-- then healers, damage and anyone with no role: what a search result's member
-- list looks like, for drawing your group the same way. Empty in a raid.
function Model.MyGroupMembers()
	local members = {}
	if IsInRaid() then
		return members
	end
	local order = { TANK = 1, HEALER = 2, DAMAGER = 3 }
	local units = { "player", "party1", "party2", "party3", "party4" }
	for index, unit in ipairs(units) do
		if UnitExists(unit) then
			local _, classFilename = UnitClass(unit)
			local role = UnitGroupRolesAssigned(unit)
			members[#members + 1] = {
				classFilename = classFilename or "",
				role = role,
				rank = (order[role] or 4) * 10 + index,
			}
		end
	end
	table.sort(members, function(a, b) return a.rank < b.rank end)
	return members
end

-- Someone listed on their own, in the same shape: one entry for each role they
-- are listed as able to fill (`roles` has tank, healer and dps flags), all in
-- their class, or a single entry with no role if they ticked none.
function Model.SoloMembers(classFilename, roles)
	local members = {}
	for _, entry in ipairs(Model.ROLES) do
		if roles and roles[entry.key] == true then
			members[#members + 1] = { classFilename = classFilename or "", role = entry.role }
		end
	end
	if #members == 0 then
		members[1] = { classFilename = classFilename or "" }
	end
	return members
end

-- The player themselves, listed on their own.
function Model.MySoloMembers()
	local _, classFilename = UnitClass("player")
	return Model.SoloMembers(classFilename, C_LFGListRoles.GetRoles())
end

-- The role to take up on joining or forming a group: the one role the player
-- ticked when listing on their own, if they are now in a group with no role
-- set. Nil when they have a role already, or ticked none or several (then
-- there is no telling which they mean to play).
function Model.RoleToAssume()
	if not IsInGroup() or UnitGroupRolesAssigned("player") ~= "NONE" then
		return nil
	end
	local saved = C_LFGListRoles.GetSavedRoles() or {}
	local only
	for _, entry in ipairs(Model.ROLES) do
		if saved[entry.key] == true then
			if only then
				return nil
			end
			only = entry.role
		end
	end
	return only
end

---------------------------------------------------------------------------
-- Searching
---------------------------------------------------------------------------

-- Searches a category. `filter` is a selection; empty means everything in the
-- category. Returns whether a search was sent. Needs a hardware event.
function Model.Search(categoryID, filter)
	if not categoryID then
		return false
	end
	local activityIDs = Model.SelectedList(filter)
	if #activityIDs == 0 then
		activityIDs = Model.GetFilteredActivities(categoryID)
	end

	local filters, preferredFilters, languageFilter, crossFaction, advancedFilter = 0, 0, nil, false, nil
	C_LFGList.Search(categoryID, filters, preferredFilters, languageFilter, crossFaction, advancedFilter, activityIDs)
	return true
end

-- Everything a result row needs to draw itself, or nil if the result has gone.
function Model.DescribeResult(resultID)
	local info = C_LFGList.GetSearchResultInfo(resultID)
	if not info then
		return nil
	end

	local isSolo = info.numMembers == 1
	local leader = C_LFGList.GetSearchResultLeaderInfo(resultID)
	local member = isSolo and C_LFGList.GetSearchResultPlayerInfo(resultID, 1) or nil

	local activityText
	if #info.activityIDs == 1 then
		local activity = C_LFGList.GetActivityInfoTable(info.activityIDs[1])
		activityText = activity and ActivityName(activity) or ""
	else
		activityText = LFGBROWSE_ACTIVITY_COUNT:format(#info.activityIDs)
	end

	return {
		resultID = resultID,
		leaderName = info.leaderName,
		numMembers = info.numMembers,
		isSolo = isSolo,
		isDelisted = info.isDelisted and true or false,
		hasSelf = info.hasSelf and true or false,
		newPlayerFriendly = info.newPlayerFriendly and true or false,
		activityIDs = info.activityIDs,
		activityText = activityText,
		comment = info.comment or "",
		playstyle = Model.PlaystyleName(info.generalPlaystyle),
		-- The quest this group was listed for, when it was listed from a quest.
		questID = type(info.questID) == "number" and info.questID > 0 and info.questID or nil,
		classFilename = (leader and leader.classFilename) or (member and member.classFilename) or nil,
		level = member and member.level or nil,
		soloRoles = member and member.lfgRoles or nil,
		-- Where the leader (or the lone player) is standing. Meeting stones do
		-- not summon on Forever, so how far away someone is matters.
		area = Model.CleanArea((leader and leader.areaName) or (member and member.areaName)),
	}
end

-- The server sends an empty string for "unknown"; treat that as no location.
function Model.CleanArea(areaName)
	if type(areaName) == "string" and areaName ~= "" then
		return areaName
	end
	return nil
end

local ROLE_RANK = { TANK = 1, HEALER = 2, DAMAGER = 3 }
local MAX_MEMBERS_LISTED = 40

-- Everyone in a result, tanks first, then healers, then damage, with the leader
-- ahead of others in the same role. Each entry has name, level, classFilename,
-- role, area and isLeader.
function Model.GetResultMembers(resultID)
	local info = C_LFGList.GetSearchResultInfo(resultID)
	if not info then
		return {}
	end

	local members = {}
	for index = 1, math.min(info.numMembers or 0, MAX_MEMBERS_LISTED) do
		local member = C_LFGList.GetSearchResultPlayerInfo(resultID, index)
		if member and member.classFilename then
			members[#members + 1] = {
				name = member.name,
				level = member.level,
				classFilename = member.classFilename,
				role = member.assignedRole,
				lfgRoles = member.lfgRoles,
				area = Model.CleanArea(member.areaName),
				isLeader = member.isLeader and true or false,
				index = index,
			}
		end
	end

	table.sort(members, function(a, b)
		local rankA, rankB = ROLE_RANK[a.role] or 4, ROLE_RANK[b.role] or 4
		if rankA ~= rankB then
			return rankA < rankB
		elseif a.isLeader ~= b.isLeader then
			return a.isLeader
		end
		return a.index < b.index
	end)
	return members
end

-- What the main button does for a result: "invite" for a lone player the local
-- player is allowed to invite, otherwise nil (a group can only be whispered --
-- Forever has no sign-up).
function Model.ResultAction(result)
	if not result or not result.isSolo or result.isDelisted or result.hasSelf then
		return nil
	end
	if IsInGroup() and not (UnitIsGroupLeader("player") or UnitIsGroupAssistant("player")) then
		return nil
	end
	return "invite"
end
