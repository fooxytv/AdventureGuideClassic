local _, ns = ...

local UI = ns.UI
local L = ns.L
local Quest = ns.Quest

local BUTTON_SCALE = 0.75

local buttons = setmetatable({}, { __mode = "k" })

local function CreateButton(line)
	local button = UI.CreateTrackerFindGroupButton(line)
	button:SetScale(BUTTON_SCALE)
	button:SetPoint("RIGHT", line.label or line, "RIGHT", 0, 0)
	buttons[line] = button
	return button
end

local function LineQuestID(line)
	if line.mode ~= "quest" or type(line.Quest) ~= "table" then
		return nil
	end
	local questID = line.Quest.Id
	return type(questID) == "number" and questID or nil
end

local linePool

local function Refresh()
	if not linePool then
		return
	end
	local canFind = UI.CanFindQuestGroups()
	for index = 1, linePool.GetHighestIndex() or 0 do
		local line = linePool.GetLine(index)
		if type(line) == "table" then
			local questID = LineQuestID(line)
			local button = buttons[line]
			if questID and canFind and Quest.IsGroupQuest(questID) then
				button = button or CreateButton(line)
				button.questID = questID
				button:Show()
			elseif button then
				button:Hide()
			end
		end
	end
end

local function AddMenuEntry(menu, quest)
	local questID = type(quest) == "table" and quest.Id
	if type(menu) ~= "table" or type(questID) ~= "number" or not UI.CanFindQuestGroups() then
		return
	end
	table.insert(menu, math.max(#menu, 1), {
		text = L("TOOLTIP_TRACKER_FIND_GROUP_BUTTON", "Find Group"),
		notCheckable = true,
		func = function()
			ns.OpenQuest(questID)
		end,
	})
end

local installed = false

function UI.InstallQuestieButton()
	if
		installed
		or type(QuestieLoader) ~= "table"
		or type(QuestieLoader.ImportModule) ~= "function"
	then
		return
	end
	local tracker = QuestieLoader:ImportModule("QuestieTracker")
	local pool = QuestieLoader:ImportModule("TrackerLinePool")
	if
		type(tracker) ~= "table"
		or type(tracker.Update) ~= "function"
		or type(pool) ~= "table"
		or type(pool.GetLine) ~= "function"
		or type(pool.GetHighestIndex) ~= "function"
	then
		return
	end
	installed = true
	linePool = pool

	hooksecurefunc(tracker, "Update", Refresh)
	if type(tracker.UpdateFormatting) == "function" then
		hooksecurefunc(tracker, "UpdateFormatting", Refresh)
	end

	local menus = QuestieLoader:ImportModule("TrackerMenu")
	if type(menus) == "table" and type(menus.GetMenuForQuest) == "function" then
		local buildMenu = menus.GetMenuForQuest
		menus.GetMenuForQuest = function(self, quest, ...)
			local menu = buildMenu(self, quest, ...)
			AddMenuEntry(menu, quest)
			return menu
		end
	end
end
