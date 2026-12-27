local _, ns = ...

local UI = ns.UI
local L = ns.L

local function OnClick(self)
	PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
	ns.OpenQuest(self.questID)
end

local function OnEnter(self)
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:SetText(L("TOOLTIP_TRACKER_FIND_GROUP_BUTTON", "Find Group"), 1, 1, 1)
	GameTooltip:Show()
end

function UI.CreateTrackerFindGroupButton(parent)
	local button = CreateFrame("Button", nil, parent, "QuestObjectiveFindGroupButtonTemplate")
	button:SetScript("OnClick", OnClick)
	button:SetScript("OnEnter", OnEnter)
	button:SetScript("OnLeave", GameTooltip_Hide)
	return button
end
