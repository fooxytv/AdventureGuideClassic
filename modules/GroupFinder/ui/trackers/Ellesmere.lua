local _, ns = ...

local UI = ns.UI
local Quest = ns.Quest

local SLOT_WIDTH = 18

local BUTTON_SCALE = 0.7

local buttons = setmetatable({}, { __mode = "k" })

local function CreateButton(slot)
	local button = UI.CreateTrackerFindGroupButton(slot)
	button:SetScale(BUTTON_SCALE)
	button:SetPoint("CENTER", slot, "CENTER", 0, 0)
	buttons[slot] = button
	return button
end

local function Row(slot, questID)
	local button = buttons[slot]
	if type(questID) == "number" and UI.CanFindQuestGroups() and Quest.IsGroupQuest(questID) then
		button = button or CreateButton(slot)
		button.questID = questID
		button:Show()
	elseif button then
		button:Hide()
	end
end

local installed = false

function UI.InstallEllesmereButton()
	if
		installed
		or type(EllesmereUI) ~= "table"
		or type(EllesmereUI.RegisterQuestTrackerRow) ~= "function"
	then
		return
	end
	EllesmereUI.RegisterQuestTrackerRow("LFGModern", Row, SLOT_WIDTH)
	installed = true

	local watcher = CreateFrame("Frame")
	watcher:RegisterEvent("LFG_LIST_AVAILABILITY_UPDATE")
	watcher:SetScript("OnEvent", function()
		if
			type(EllesmereUI) == "table"
			and type(EllesmereUI.RefreshQuestTrackerRows) == "function"
		then
			EllesmereUI.RefreshQuestTrackerRows()
		end
	end)
end
