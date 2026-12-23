-- Quest groups: which quests get a "find a group" button in the tracker, and how a
-- quest maps onto the group finder. No frames in here.
--
-- Retail has an activity per quest. Forever does not: its Questing category lists
-- zones, and its server drops a listing that names a quest it has no quest
-- groups for. So a quest group here is an ordinary listing for the quest's zone,
-- and finding one is a search of the category narrowed to listings that carry
-- the quest's ID or name it in their note, then the rest of that zone.

local _, ns = ...

local Quest = {}
ns.Quest = Quest

local Model = ns.Model

-- Forever's "Quests & Zones" category.
Quest.CATEGORY_ID = 116

-- A quest worth grouping for: the game suggests more than one player, or tags it
-- as a group quest.
function Quest.IsGroupQuest(questID)
	if type(questID) ~= "number" or questID <= 0 or not C_QuestLog then
		return false
	end
	if C_QuestLog.GetSuggestedGroupSize and (C_QuestLog.GetSuggestedGroupSize(questID) or 0) > 1 then
		return true
	end
	local tag = C_QuestLog.GetQuestTagInfo and C_QuestLog.GetQuestTagInfo(questID)
	local groupTag = Enum.QuestTag and Enum.QuestTag.Group
	return tag ~= nil and groupTag ~= nil and tag.tagID == groupTag
end

function Quest.Title(questID)
	if not questID or not C_QuestLog or not C_QuestLog.GetTitleForQuestID then
		return nil
	end
	local title = C_QuestLog.GetTitleForQuestID(questID)
	if type(title) == "string" and title ~= "" then
		return title
	end
	return nil
end

-- The category quest groups are listed under, or nil if this character cannot
-- use it.
function Quest.GetCategory()
	for _, categoryID in ipairs(C_LFGList.GetAvailableCategories()) do
		if categoryID == Quest.CATEGORY_ID then
			return categoryID
		end
	end
	return nil
end

-- The quest a search result was listed for, if any.
function Quest.ResultQuestID(info)
	local questID = info and info.questID
	if type(questID) == "number" and questID > 0 then
		return questID
	end
	return nil
end

local function ListedForAny(info, activities)
	for _, activityID in ipairs(info.activityIDs or {}) do
		if activities[activityID] then
			return true
		end
	end
	return false
end

-- Narrows search results to the ones for this quest, keeping the order they
-- came in. The server only lets a few quests ride on a listing, so "for this
-- quest" is: listed with its ID, or with a note that names it. After those
-- come the results listed for any of `zoneActivities` (activityID -> true, the
-- zone the quest is being done in), since those players are in the right
-- place even if their note says nothing. The second return is how many of
-- the results are for the quest itself.
function Quest.FilterResults(resultIDs, questID, zoneActivities)
	if not questID then
		return resultIDs, 0
	end
	local titlePattern = Quest.TitlePattern(Quest.Title(questID))

	local forQuest, forZone = {}, {}
	for _, resultID in ipairs(resultIDs) do
		local info = C_LFGList.GetSearchResultInfo(resultID)
		if info then
			local comment = type(info.comment) == "string" and info.comment:lower() or ""
			if Quest.ResultQuestID(info) == questID or (titlePattern and comment:find(titlePattern)) then
				forQuest[#forQuest + 1] = resultID
			elseif zoneActivities and ListedForAny(info, zoneActivities) then
				forZone[#forZone + 1] = resultID
			end
		end
	end
	local questCount = #forQuest
	for _, resultID in ipairs(forZone) do
		forQuest[#forQuest + 1] = resultID
	end
	return forQuest, questCount
end

-- A pattern that finds a quest's title in a lower-cased note as whole words, so
-- "The Hunt" is not found in "the hunter". Nil for no title.
function Quest.TitlePattern(title)
	if type(title) ~= "string" or title == "" then
		return nil
	end
	local lowered = title:lower()
	local pattern = lowered:gsub("%p", "%%%0")
	-- A word edge only makes sense next to a letter or digit: "Wanted!" ends in
	-- punctuation, which is its own edge.
	if lowered:find("^%w") then
		pattern = "%f[%w]" .. pattern
	end
	if lowered:find("%w$") then
		pattern = pattern .. "%f[%W]"
	end
	return pattern
end

local NOTHING_COLLAPSED = setmetatable({}, { __index = function() return false end })

-- The activities to tick when starting a group for a quest: the one named after
-- the zone the player is standing in, when there is one. Returns a selection
-- table (activityID -> true), empty if nothing matches.
function Quest.ZoneSelection(categoryID, zoneName)
	local selected = {}
	if type(zoneName) ~= "string" or zoneName == "" then
		return selected
	end
	local wanted = zoneName:lower()
	for _, row in ipairs(Model.GetActivityRows(categoryID, NOTHING_COLLAPSED)) do
		if row.kind == "activity" and row.name and row.name:lower() == wanted then
			selected[row.activityID] = true
		end
	end
	return selected
end
