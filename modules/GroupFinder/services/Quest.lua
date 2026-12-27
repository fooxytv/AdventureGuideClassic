local _, ns = ...
local Quest = {}
ns.Quest = Quest
local Model = ns.Model

Quest.CATEGORY_ID = 116

local NOTHING_COLLAPSED = setmetatable({}, {
	__index = function()
		return false
	end,
})

function Quest.IsGroupQuest(questID)
	if type(questID) ~= "number" or questID <= 0 or not C_QuestLog then
		return false
	end
	if
		C_QuestLog.GetSuggestedGroupSize
		and (C_QuestLog.GetSuggestedGroupSize(questID) or 0) > 1
	then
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

function Quest.GetCategory()
	for _, categoryID in ipairs(C_LFGList.GetAvailableCategories()) do
		if categoryID == Quest.CATEGORY_ID then
			return categoryID
		end
	end
	return nil
end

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
			if
				Quest.ResultQuestID(info) == questID
				or (titlePattern and comment:find(titlePattern))
			then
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

function Quest.TitlePattern(title)
	if type(title) ~= "string" or title == "" then
		return nil
	end
	local lowered = title:lower()
	local pattern = lowered:gsub("%p", "%%%0")
	if lowered:find("^%w") then
		pattern = "%f[%w]" .. pattern
	end
	if lowered:find("%w$") then
		pattern = pattern .. "%f[%W]"
	end
	return pattern
end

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
