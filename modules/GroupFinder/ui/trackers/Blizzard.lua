local _, ns = ...

local UI = ns.UI
local L = ns.L
local Quest = ns.Quest

local buttons = setmetatable({}, { __mode = "k" })

local function HasStockButton(questID)
	return C_LFGList.CanCreateQuestGroup ~= nil and C_LFGList.CanCreateQuestGroup(questID) == true
end

local function CanFindQuestGroups()
	return ns.Compat.IsForever()
		and C_LFGInfo.CanPlayerUsePremadeGroup()
		and Quest.GetCategory() ~= nil
end

UI.CanFindQuestGroups = CanFindQuestGroups

function UI.WantsQuestButton(questID)
	return CanFindQuestGroups() and Quest.IsGroupQuest(questID) and not HasStockButton(questID)
end

local blocks = setmetatable({}, { __mode = "k" })

local function HoveredQuestID()
	for block in pairs(blocks) do
		if block.id and block:IsShown() and block:IsMouseOver() then
			return block.id
		end
	end
end

local function AddMenuEntry(_, rootDescription)
	local questID = CanFindQuestGroups() and HoveredQuestID()
	if not questID then
		return
	end
	rootDescription:CreateButton(L("TOOLTIP_TRACKER_FIND_GROUP_BUTTON", "Find Group"), function()
		ns.OpenQuest(questID)
	end)
end

local function UpdateBlock(tracker, quest)
	local questID = quest and quest.GetID and quest:GetID()
	local block = questID and tracker.GetExistingBlock and tracker:GetExistingBlock(questID)
	if not block then
		return
	end
	blocks[block] = true

	local button = buttons[block]
	if not UI.WantsQuestButton(questID) then
		if button then
			button:Hide()
		end
		return
	end

	if not button then
		button = UI.CreateTrackerFindGroupButton(block)
		buttons[block] = button
	end
	button.questID = questID
	button:ClearAllPoints()
	if block.rightEdgeFrame then
		button:SetPoint("RIGHT", block.rightEdgeFrame, "LEFT", -2, 0)
	else
		button:SetPoint("TOPRIGHT", block, "TOPRIGHT", 5, 2)
	end
	button:Show()
end

local installed = false

function UI.InstallQuestButton()
	if
		installed
		or type(QuestObjectiveTracker) ~= "table"
		or type(QuestObjectiveTracker.UpdateSingle) ~= "function"
	then
		return
	end
	installed = true

	hooksecurefunc(QuestObjectiveTracker, "UpdateSingle", UpdateBlock)

	if type(Menu) == "table" and type(Menu.ModifyMenu) == "function" then
		Menu.ModifyMenu("MENU_QUEST_OBJECTIVE_TRACKER", AddMenuEntry)
	end

	if LFGListUtil_FindQuestGroup == nil then
		LFGListUtil_FindQuestGroup = function(questID)
			ns.OpenQuest(questID)
		end
	end

	if QuestObjectiveTracker.MarkDirty then
		QuestObjectiveTracker:MarkDirty()
	end
end
