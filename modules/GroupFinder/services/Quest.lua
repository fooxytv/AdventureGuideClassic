-- Quest groups: which quests get a "find a group" button in the tracker, and how a
-- quest maps onto the group finder. No frames in here.
--
-- Retail has an activity per quest. Forever does not: its Questing category lists
-- zones. So a quest group here is a listing in that category that carries the
-- quest's ID, and finding one is a search of the category narrowed to that ID.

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

-- Narrows search results to the ones listed for this quest.
function Quest.FilterResults(resultIDs, questID)
	if not questID then
		return resultIDs
	end
	local out = {}
	for _, resultID in ipairs(resultIDs) do
		if Quest.ResultQuestID(C_LFGList.GetSearchResultInfo(resultID)) == questID then
			out[#out + 1] = resultID
		end
	end
	return out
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
