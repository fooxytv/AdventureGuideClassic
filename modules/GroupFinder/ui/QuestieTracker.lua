-- The "find a group" eye and menu entry on Questie's quest tracker.
--
-- Questie draws a tracker of its own and empties the game's, so the button in
-- QuestTracker.lua has nothing to sit on while Questie's is in use. This puts
-- the same button on Questie's quest lines. Nothing of Questie's is edited: we
-- run after its tracker has drawn, and add one entry to the menu it builds.
--
-- Everything here is looked up at run time and checked before use, because
-- Questie is someone else's addon and may change shape; if a piece is missing
-- the tracker is simply left as Questie drew it.

local _, ns = ...

local UI = ns.UI
local L = ns.L
local Quest = ns.Quest

-- Questie's lines are small; the game's button is made for its own tracker.
local BUTTON_SCALE = 0.75

-- One button per Questie line, made on first use. Lines are recycled between
-- quests, zone headings and objectives, so each redraw decides again.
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

local function CreateButton(line)
	local button = CreateFrame("Button", nil, line, "QuestObjectiveFindGroupButtonTemplate")
	button:SetScale(BUTTON_SCALE)
	-- At the right-hand end of the title: Questie keeps its own buttons (fold,
	-- quest item, voice-over) at the left.
	button:SetPoint("RIGHT", line.label or line, "RIGHT", 0, 0)
	button:SetScript("OnClick", OnClick)
	button:SetScript("OnEnter", OnEnter)
	button:SetScript("OnLeave", GameTooltip_Hide)
	buttons[line] = button
	return button
end

-- The quest a line is the title of, or nil for any other kind of line.
local function LineQuestID(line)
	if line.mode ~= "quest" or type(line.Quest) ~= "table" then
		return nil
	end
	local questID = line.Quest.Id
	return type(questID) == "number" and questID or nil
end

local linePool

-- Runs after Questie has drawn its tracker.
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

-- Questie builds a fresh menu table each time a quest is right-clicked; ours
-- goes in above its last entry (Cancel).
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

-- Safe to call again and again: it does nothing until Questie is there, and
-- nothing once it has attached.
function UI.InstallQuestieButton()
	if installed or type(QuestieLoader) ~= "table" or type(QuestieLoader.ImportModule) ~= "function" then
		return
	end
	local tracker = QuestieLoader:ImportModule("QuestieTracker")
	local pool = QuestieLoader:ImportModule("TrackerLinePool")
	if type(tracker) ~= "table" or type(tracker.Update) ~= "function"
		or type(pool) ~= "table" or type(pool.GetLine) ~= "function" or type(pool.GetHighestIndex) ~= "function" then
		return
	end
	installed = true
	linePool = pool

	hooksecurefunc(tracker, "Update", Refresh)
	-- Some of Questie's redraws (its header) skip Update and end here instead.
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
