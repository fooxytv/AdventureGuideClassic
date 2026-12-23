-- The "find a group" eye next to a group quest in the objective tracker, as on
-- retail. Clicking it opens the window on groups for that quest, with a button to
-- start one if there are none.
--
-- The tracker is Blizzard's and holds secure buttons (quest items), so nothing of
-- its is replaced: we wait for it to finish drawing a quest, then sit our own
-- button on that quest's block.

local _, ns = ...

local UI = ns.UI
local L = ns.L
local Quest = ns.Quest

-- One button per tracker block, made on first use. Blocks are recycled between
-- quests, so the button is re-pointed at whichever quest the block now shows.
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

local function CreateButton(block)
	-- Blizzard's own template, for its look. Its click handler belongs to
	-- retail's finder, so ours takes its place.
	local button = CreateFrame("Button", nil, block, "QuestObjectiveFindGroupButtonTemplate")
	button:SetScript("OnClick", OnClick)
	button:SetScript("OnEnter", OnEnter)
	button:SetScript("OnLeave", GameTooltip_Hide)
	buttons[block] = button
	return button
end

-- True when the game has already put its own find-group button on this quest.
local function HasStockButton(questID)
	return C_LFGList.CanCreateQuestGroup ~= nil and C_LFGList.CanCreateQuestGroup(questID) == true
end

-- True when a quest group can be looked for at all, whatever the quest.
local function CanFindQuestGroups()
	return ns.Compat.IsForever()
		and C_LFGInfo.CanPlayerUsePremadeGroup()
		and Quest.GetCategory() ~= nil
end

UI.CanFindQuestGroups = CanFindQuestGroups

function UI.WantsQuestButton(questID)
	return CanFindQuestGroups()
		and Quest.IsGroupQuest(questID)
		and not HasStockButton(questID)
end

-- Every tracker block seen so far, so the right-click menu can tell which quest
-- it was opened on.
local blocks = setmetatable({}, { __mode = "k" })

-- The quest whose tracker entry the mouse is over. The tracker's menu does not
-- say which quest it is for, and it opens on a click, so the mouse is on it.
local function HoveredQuestID()
	for block in pairs(blocks) do
		if block.id and block:IsShown() and block:IsMouseOver() then
			return block.id
		end
	end
end

-- Adds "Find Group" to the tracker's right-click menu, for any quest: plenty of
-- quests people group for are not marked as group quests.
local function AddMenuEntry(_, rootDescription)
	local questID = CanFindQuestGroups() and HoveredQuestID()
	if not questID then
		return
	end
	rootDescription:CreateButton(L("TOOLTIP_TRACKER_FIND_GROUP_BUTTON", "Find Group"), function()
		ns.OpenQuest(questID)
	end)
end

-- Runs after the tracker has drawn one quest.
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

	button = button or CreateButton(block)
	button.questID = questID
	button:ClearAllPoints()
	if block.rightEdgeFrame then
		-- Something is already in the corner (a quest item); go to its left.
		button:SetPoint("RIGHT", block.rightEdgeFrame, "LEFT", -2, 0)
	else
		button:SetPoint("TOPRIGHT", block, "TOPRIGHT", 5, 2)
	end
	button:Show()
end

local installed = false

function UI.InstallQuestButton()
	if installed or type(QuestObjectiveTracker) ~= "table" or type(QuestObjectiveTracker.UpdateSingle) ~= "function" then
		return
	end
	installed = true

	hooksecurefunc(QuestObjectiveTracker, "UpdateSingle", UpdateBlock)

	-- The game's supported way for an addon to add to one of its menus.
	if type(Menu) == "table" and type(Menu.ModifyMenu) == "function" then
		Menu.ModifyMenu("MENU_QUEST_OBJECTIVE_TRACKER", AddMenuEntry)
	end

	-- Blizzard's own button calls this, and Forever does not have it. Supplying
	-- it means that if the game does show its button, the click lands here.
	if LFGListUtil_FindQuestGroup == nil then
		LFGListUtil_FindQuestGroup = function(questID)
			ns.OpenQuest(questID)
		end
	end

	-- Draw the quests already being tracked again, so they get their buttons.
	if QuestObjectiveTracker.MarkDirty then
		QuestObjectiveTracker:MarkDirty()
	end
end
