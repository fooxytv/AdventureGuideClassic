local _, ns = ...

local Model = {}
ns.Model = Model

local CATEGORY_ATLAS = {
	[2] = "groupfinder-button-dungeons",
	[114] = "groupfinder-button-raids-warlords",
	[116] = "groupfinder-button-questing",
	[118] = "groupfinder-button-battlegrounds",
	[120] = "groupfinder-button-custom-pve",
}
local CATEGORY_ATLAS_DEFAULT = "groupfinder-button-questing"

local LEVEL_FILTER_CVAR = "disableSuggestedLevelActivityFilter"
local ROLE_ROOM = { TANK = 1, HEALER = 1, DAMAGER = 3 }
local ROLE_RANK = { TANK = 1, HEALER = 2, DAMAGER = 3 }
local MAX_MEMBERS_LISTED = 40
local CLASS_ROLES = {
	WARRIOR = { tank = true, dps = true },
	PALADIN = { tank = true, healer = true, dps = true },
	DRUID = { tank = true, healer = true, dps = true },
	PRIEST = { healer = true, dps = true },
	SHAMAN = { healer = true, dps = true },
	HUNTER = { dps = true },
	ROGUE = { dps = true },
	MAGE = { dps = true },
	WARLOCK = { dps = true },
}

local function CanEdit()
	return not IsInGroup(LE_PARTY_CATEGORY_HOME)
		or UnitIsGroupLeader("player", LE_PARTY_CATEGORY_HOME)
end
Model.CanEdit = CanEdit

local function ActivityName(info)
	return info.shortName ~= "" and info.shortName or info.fullName
end
Model.ActivityName = ActivityName

function Model.IgnoresSuggestedLevel()
	return C_CVar.GetCVarBool(LEVEL_FILTER_CVAR) and true or false
end

function Model.SetIgnoreSuggestedLevel(ignore)
	C_CVar.SetCVar(LEVEL_FILTER_CVAR, ignore and "1" or "0")
end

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

function Model.LevelRange(activityIDs)
	local low, high
	for _, activityID in ipairs(activityIDs) do
		local info = C_LFGList.GetActivityInfoTable(activityID)
		local min = info and info.minLevelSuggestion or 0
		local max = info and info.maxLevelSuggestion or 0
		low = math.min(low or min, min)
		high = (high == 0 or max == 0) and 0 or math.max(high or max, max)
	end
	return low or 0, high or 0
end

function Model.AutoAcceptLevels(activityIDs, typedMin, typedMax)
	local min, max = Model.LevelRange(activityIDs)
	return typedMin or min, typedMax or max
end

-- What a listing is for, by the size the game gives each activity: "raid"
-- when every one takes more than five, "party" when every one takes exactly
-- five, nil for a mix or where the game gives no size. The size is the
-- game's word, so a dungeon it allows ten in is a raid here.
local PARTY_SIZE = 5

function Model.ListingSize(activityIDs)
	local kind, largest = nil, 0
	for index, activityID in ipairs(activityIDs or {}) do
		local info = C_LFGList.GetActivityInfoTable(activityID)
		local size = info and info.maxNumPlayers or 0
		local this = (size > PARTY_SIZE and "raid") or (size == PARTY_SIZE and "party") or "mixed"
		kind = (index == 1 or kind == this) and this or "mixed"
		largest = math.max(largest, size)
	end
	if kind == "mixed" then
		kind = nil
	end
	return kind, largest
end

function Model.LevelRangeText(min, max)
	if type(min) ~= "number" or type(max) ~= "number" or (min == 0 and max == 0) then
		return nil
	end
	if max == 0 then
		return ("%d+"):format(min)
	end
	return ("%d-%d"):format(math.max(min, 1), max)
end

function Model.LevelInRange(level, min, max)
	if min == 0 and max == 0 then
		return true
	end
	if type(level) ~= "number" then
		return false
	end
	return (min == 0 or level >= min) and (max == 0 or level <= max)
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

function Model.GetActiveCategory()
	local entry = C_LFGList.GetActiveEntryInfo()
	local info = entry
		and entry.activityIDs[1]
		and C_LFGList.GetActivityInfoTable(entry.activityIDs[1])
	return info and info.categoryID or nil
end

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

local RELIST_CONFIRM_WINDOW = 10
local lastListing
local relistDeadline

function Model.Submit(selected, newPlayerFriendly, questID, playstyle)
	relistDeadline = nil
	local activityIDs = Model.SelectedList(selected)
	local hasEntry = C_LFGList.HasActiveEntryInfo()

	if #activityIDs == 0 then
		if hasEntry then
			C_LFGList.RemoveListing()
			return "remove"
		end
		return nil
	end

	local canCarryQuest = questID ~= nil
		and C_LFGList.CanCreateQuestGroup ~= nil
		and C_LFGList.CanCreateQuestGroup(questID) == true

	local data = {
		activityIDs = activityIDs,
		newPlayerFriendly = newPlayerFriendly and true or false,
		questID = canCarryQuest and questID or nil,
		generalPlaystyle = Model.CleanPlaystyle(playstyle),
	}
	lastListing = data
	if hasEntry then
		C_LFGList.UpdateListing(data)
		return "update"
	end
	C_LFGList.CreateListing(data)
	return "create"
end

local function MatchesLastListing(activityIDs)
	if not lastListing or type(activityIDs) ~= "table" then
		return false
	end
	if #activityIDs ~= #lastListing.activityIDs then
		return false
	end
	local sent = {}
	for _, activityID in ipairs(lastListing.activityIDs) do
		sent[activityID] = true
	end
	for _, activityID in ipairs(activityIDs) do
		if not sent[activityID] then
			return false
		end
	end
	return true
end

function Model.CanRelist(activityIDs)
	return MatchesLastListing(activityIDs)
		and not C_LFGList.HasActiveEntryInfo()
		and Model.CanEdit()
end

function Model.Relist(activityIDs)
	if not Model.CanRelist(activityIDs) then
		return false
	end
	relistDeadline = GetTime() + RELIST_CONFIRM_WINDOW
	C_LFGList.CreateListing(lastListing)
	return true
end

function Model.ConfirmRelist(activityIDs)
	local deadline = relistDeadline
	relistDeadline = nil
	return deadline ~= nil and GetTime() < deadline and MatchesLastListing(activityIDs)
end

Model.PLAYSTYLES = {
	{ value = 1, key = "GROUP_FINDER_GENERAL_PLAYSTYLE1", fallback = "Learning" },
	{ value = 2, key = "GROUP_FINDER_GENERAL_PLAYSTYLE2", fallback = "Fun (Relaxed)" },
	{ value = 3, key = "GROUP_FINDER_GENERAL_PLAYSTYLE3", fallback = "Fun (Serious)" },
	{ value = 4, key = "GROUP_FINDER_GENERAL_PLAYSTYLE4", fallback = "Expert" },
}

function Model.CleanPlaystyle(playstyle)
	for _, entry in ipairs(Model.PLAYSTYLES) do
		if entry.value == playstyle then
			return playstyle
		end
	end
	return nil
end

function Model.PlaystyleName(playstyle)
	for _, entry in ipairs(Model.PLAYSTYLES) do
		if entry.value == playstyle then
			local text = _G[entry.key]
			return type(text) == "string" and text ~= "" and text or entry.fallback
		end
	end
	return nil
end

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

Model.ROLES = {
	{ role = "TANK", key = "tank" },
	{ role = "HEALER", key = "healer" },
	{ role = "DAMAGER", key = "dps" },
}

function Model.PlayableRoles(classFilename, roles)
	if type(roles) ~= "table" then
		return nil
	end
	local can = classFilename and CLASS_ROLES[classFilename]
	local out = {}
	for _, entry in ipairs(Model.ROLES) do
		if roles[entry.key] and (not can or can[entry.key]) then
			out[entry.key] = true
		end
	end
	return out
end

local function RoleSpotsLeft(counts, role)
	local remaining = counts[role .. "_REMAINING"]
	if type(remaining) == "number" then
		return remaining
	end
	return ROLE_ROOM[role] - (counts[role] or 0)
end

function Model.FilterByRole(resultIDs, wanted, playersOnly, groupsOnly)
	local anyRole = next(wanted) ~= nil
	if not anyRole and not playersOnly and not groupsOnly then
		return resultIDs
	end
	local out = {}
	for _, resultID in ipairs(resultIDs) do
		local info = C_LFGList.GetSearchResultInfo(resultID)
		local keep = false
		if info and info.numMembers == 1 and groupsOnly then
			keep = false
		elseif info and info.numMembers == 1 then
			local member = C_LFGList.GetSearchResultPlayerInfo(resultID, 1)
			local roles = member and Model.PlayableRoles(member.classFilename, member.lfgRoles)
			keep = not anyRole
			for _, entry in ipairs(Model.ROLES) do
				if wanted[entry.role] and roles and roles[entry.key] then
					keep = true
				end
			end
		elseif info and not playersOnly then
			local counts = C_LFGList.GetSearchResultMemberCounts(resultID)
			keep = not anyRole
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
			local member = info.numMembers == 1 and C_LFGList.GetSearchResultPlayerInfo(resultID, 1)
				or nil
			local area =
				Model.CleanArea((leader and leader.areaName) or (member and member.areaName))
			if info.hasSelf or (area and area:lower() == wanted) then
				out[#out + 1] = resultID
			end
		end
	end
	return out
end

function Model.GetActivePlaystyle()
	local entry = C_LFGList.GetActiveEntryInfo()
	return entry and Model.CleanPlaystyle(entry.generalPlaystyle) or nil
end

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
	table.sort(members, function(a, b)
		return a.rank < b.rank
	end)
	return members
end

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

function Model.MySoloMembers()
	local _, classFilename = UnitClass("player")
	return Model.SoloMembers(classFilename, C_LFGListRoles.GetRoles())
end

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

function Model.Search(categoryID, filter)
	if not categoryID then
		return false
	end
	local activityIDs = Model.SelectedList(filter)
	if #activityIDs == 0 then
		activityIDs = Model.GetFilteredActivities(categoryID)
	end

	local filters, preferredFilters, languageFilter, crossFaction, advancedFilter =
		0, 0, nil, false, nil
	C_LFGList.Search(
		categoryID,
		filters,
		preferredFilters,
		languageFilter,
		crossFaction,
		advancedFilter,
		activityIDs
	)
	return true
end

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
		questID = type(info.questID) == "number" and info.questID > 0 and info.questID or nil,
		classFilename = (leader and leader.classFilename)
			or (member and member.classFilename)
			or nil,
		level = member and member.level or nil,
		soloRoles = member and Model.PlayableRoles(
			(leader and leader.classFilename) or member.classFilename,
			member.lfgRoles
		) or nil,
		area = Model.CleanArea((leader and leader.areaName) or (member and member.areaName)),
	}
end

function Model.CleanArea(areaName)
	if type(areaName) == "string" and areaName ~= "" then
		return areaName
	end
	return nil
end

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

function Model.ResultAction(result)
	if not result or not result.isSolo or result.isDelisted or result.hasSelf then
		return nil
	end
	if IsInGroup() and not (UnitIsGroupLeader("player") or UnitIsGroupAssistant("player")) then
		return nil
	end
	return "invite"
end
