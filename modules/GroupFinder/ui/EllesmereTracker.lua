-- The "find a group" eye on EllesmereUI's quest tracker.
--
-- EllesmereUI can draw a tracker of its own and mute the game's, so the button
-- in QuestTracker.lua has nothing to sit on while that one is in use. It offers
-- other addons a place on each quest's title row (its
-- EllesmereUI.RegisterQuestTrackerRow, described in its PLUGINS_API.md), and
-- this takes one. Nothing of EllesmereUI's is edited or hooked.
--
-- With EllesmereUI set to keep the game's tracker, its row hook never runs and
-- the button in QuestTracker.lua is the one in use.

local _, ns = ...

local UI = ns.UI
local L = ns.L
local Quest = ns.Quest

-- Kept free at the right of every quest title, in EllesmereUI's units. A hook's
-- room is the same on every row, so quests with no button have the gap too.
local SLOT_WIDTH = 18

-- EllesmereUI's rows are small; the game's button is made for its own tracker.
local BUTTON_SCALE = 0.7

-- One button per slot, made on first use. Rows are recycled between quests, so
-- each render decides again.
local buttons = setmetatable({}, { __mode = "k" })

local function OnClick(self)
	PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
	ns.OpenQuest(self.questID)
end

local function OnEnter(self)
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:SetText(L("TOOLTIP_TRACKER_FIND_GROUP_BUTTON", "Find Group"), 1, 1, 1)
	GameTooltip:Show()
end

local function CreateButton(slot)
	local button = CreateFrame("Button", nil, slot, "QuestObjectiveFindGroupButtonTemplate")
	button:SetScale(BUTTON_SCALE)
	button:SetPoint("CENTER", slot, "CENTER", 0, 0)
	button:SetScript("OnClick", OnClick)
	button:SetScript("OnEnter", OnEnter)
	button:SetScript("OnLeave", GameTooltip_Hide)
	buttons[slot] = button
	return button
end

-- EllesmereUI calls this for each quest title row, every time it draws.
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

-- Safe to call again and again: it does nothing until EllesmereUI's tracker is
-- there, and nothing once it has taken our row.
function UI.InstallEllesmereButton()
	if installed or type(EllesmereUI) ~= "table" or type(EllesmereUI.RegisterQuestTrackerRow) ~= "function" then
		return
	end
	-- Refused (false) only for a name already taken, which would be us.
	EllesmereUI.RegisterQuestTrackerRow("LFGModern", Row, SLOT_WIDTH)
	installed = true

	-- Whether quest groups can be looked for is not always known by the time
	-- the tracker first draws; when the game says what is on offer, have the
	-- rows drawn again.
	local watcher = CreateFrame("Frame")
	watcher:RegisterEvent("LFG_LIST_AVAILABILITY_UPDATE")
	watcher:SetScript("OnEvent", function()
		if type(EllesmereUI) == "table" and type(EllesmereUI.RefreshQuestTrackerRows) == "function" then
			EllesmereUI.RefreshQuestTrackerRows()
		end
	end)
end
