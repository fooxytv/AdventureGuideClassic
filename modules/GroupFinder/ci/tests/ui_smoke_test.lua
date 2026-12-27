-- Loads the whole addon against a fake client and drives the window the way a
-- player would: open it, pick a category, search, pick a result, create a listing.
--
--     lua ci/tests/ui_smoke_test.lua        (from the repo root)
--
-- What this proves: the addon's own wiring holds together -- every view builds,
-- every button's handler runs, the right server calls are made. What it cannot
-- prove: that a Blizzard template, texture or API behaves as the fake assumes, or
-- how any of it looks. That needs the game.

---------------------------------------------------------------------------
-- Fake frames
---------------------------------------------------------------------------
local allFrames = {}
local Frame = {}

local function noop() end

local METHOD_PATTERNS = { "^Set%u", "^Get%u", "^Is%u", "^Clear%u", "^Enable%u", "^Register", "^Unregister", "^Start%u", "^Stop%u", "^Add%u" }

local function NewFrame(frameType, name, parent, template)
	local frame = setmetatable({
		frameType = frameType, parent = parent, template = template,
		shown = true, enabled = true, checked = false, scripts = {}, text = "",
	}, {
		__index = function(_, key)
			if Frame[key] then
				return Frame[key]
			end
			-- Any other widget method is accepted and does nothing. A key that is
			-- not a method name stays nil, so a typo in a field name still fails.
			if type(key) == "string" then
				for _, pattern in ipairs(METHOD_PATTERNS) do
					if key:match(pattern) then
						return noop
					end
				end
			end
			return nil
		end,
	})
	allFrames[#allFrames + 1] = frame
	if name then
		_G[name] = frame
	end
	if template == "PortraitFrameTemplate" then
		frame.TitleContainer = NewFrame("Frame", nil, frame)
		frame.TitleContainer.TitleText = NewFrame("FontString", nil, frame)
	elseif template == "LargeSideTabButtonTemplate" then
		frame.Icon = NewFrame("Texture", nil, frame)
	end
	return frame
end

local function Fire(frame, script, ...)
	for _, handler in ipairs(frame.scripts[script] or {}) do
		handler(frame, ...)
	end
end

function Frame:SetScript(script, handler) self.scripts[script] = { handler } end
function Frame:HookScript(script, handler)
	self.scripts[script] = self.scripts[script] or {}
	table.insert(self.scripts[script], handler)
end
function Frame:Show() if not self.shown then self.shown = true Fire(self, "OnShow") end end
function Frame:Hide() if self.shown then self.shown = false Fire(self, "OnHide") end end
function Frame:SetShown(shown) if shown then self:Show() else self:Hide() end end
function Frame:IsShown() return self.shown end
function Frame:IsVisible() return self.shown and (self.parent == nil or self.parent:IsVisible()) end
function Frame:GetParent() return self.parent end
function Frame:SetParent(parent) self.parent = parent end
function Frame:SetEnabled(enabled) self.enabled = enabled and true or false end
function Frame:IsEnabled() return self.enabled end
function Frame:SetChecked(checked) self.checked = checked and true or false end
function Frame:GetChecked() return self.checked end
function Frame:SetText(text) self.text = text end
function Frame:GetText() return self.text end
function Frame:GetWidth() return 100 end
function Frame:SetWidth(width) self.width = width end
function Frame:SetHitRectInsets(_, right) self.hitRight = right end
-- A font string's natural width: about six pixels a letter.
function Frame:GetStringWidth() return #(self.text or "") * 6 end
-- Tooltip: remember the two-column lines so a test can read them back.
function Frame:SetOwner() self.lines = {} end
function Frame:AddDoubleLine(left, right) table.insert(self.lines, { left = left, right = right }) end
-- Single-column lines are kept apart, so tests that count the pairs are not thrown.
function Frame:AddLine(text)
	self.plainLines = self.plainLines or {}
	table.insert(self.plainLines, text)
end
-- Animations: a group remembers whether it is playing.
function Frame:CreateAnimationGroup() return NewFrame("AnimationGroup", nil, self) end
function Frame:CreateAnimation(kind) return NewFrame(kind, nil, self) end
function Frame:Play() self.playing = true end
function Frame:Stop() self.playing = false end
function Frame:IsPlaying() return self.playing == true end
function Frame:CreateTexture() return NewFrame("Texture", nil, self) end
function Frame:CreateFontString() return NewFrame("FontString", nil, self) end
function Frame:GetNormalTexture() self.normal = self.normal or NewFrame("Texture", nil, self) return self.normal end
function Frame:GetHighlightTexture() self.highlight = self.highlight or NewFrame("Texture", nil, self) return self.highlight end

-- Dropdown: build the menu straight away and remember its checkboxes.
function Frame:SetupMenu(generator)
	self.menuGenerator = generator
	self:GenerateMenu()
end
function Frame:GenerateMenu()
	self.menuItems = {}
	local items = self.menuItems
	local root = {}
	function root:CreateCheckbox(text, isSelected, setSelected, data)
		items[#items + 1] = { text = text, isSelected = isSelected, setSelected = setSelected, data = data }
		return root
	end
	root.CreateRadio = root.CreateCheckbox
	root.CreateDivider = noop
	root.CreateTitle = noop
	self.menuGenerator(self, root)
end

-- Right-click menu: remember the last one opened, with its buttons.
local contextMenu
local function OpenContextMenu(owner, generator)
	contextMenu = { owner = owner, buttons = {} }
	local root = {}
	function root:CreateTitle(text) contextMenu.title = text end
	function root:CreateButton(text, onClick)
		local button = { text = text, onClick = onClick, enabled = true }
		function button:SetEnabled(enabled) self.enabled = enabled and true or false end
		contextMenu.buttons[#contextMenu.buttons + 1] = button
		return button
	end
	generator(owner, root)
end

-- Scroll list: one fake row per element, filled in by the view's initializer.
function Frame:SetDataProvider(elements)
	self.rows = {}
	for index, element in ipairs(elements) do
		local row = NewFrame(self.view.frameType, nil, self)
		self.view.initializer(row, element)
		self.rows[index] = row
	end
end
function Frame:ForEachFrame(callback)
	for _, row in ipairs(self.rows or {}) do
		callback(row)
	end
end

local function Click(frame)
	assert(frame, "clicked a widget that does not exist")
	if not frame.enabled then
		return false
	end
	if frame.frameType == "CheckButton" then
		frame.checked = not frame.checked
	end
	Fire(frame, "OnClick", "LeftButton")
	return true
end

---------------------------------------------------------------------------
-- Fake client
---------------------------------------------------------------------------
local calls = {}
local function record(name)
	return function(...)
		calls[#calls + 1] = { name = name, args = { ... } }
		return true
	end
end
local function count(name)
	local n = 0
	for _, call in ipairs(calls) do
		if call.name == name then
			n = n + 1
		end
	end
	return n
end
local function last(name)
	for i = #calls, 1, -1 do
		if calls[i].name == name then
			return calls[i]
		end
	end
end

local activeEntry = nil
local timers = {}

unpack = unpack or table.unpack
CreateFrame = NewFrame
UIParent = NewFrame("Frame")
WorldFrame = NewFrame("Frame")
GameTooltip = NewFrame("GameTooltip")
GameTooltip_Hide = noop
UIPanelWindows = {}
UISpecialFrames = {}
SlashCmdList = {}
SOUNDKIT = setmetatable({}, { __index = function() return 1 end })
PlaySound = noop
InCombatLockdown = function() return false end
ShowUIPanel = function(frame) frame:Show() end
HideUIPanel = function(frame) frame:Hide() end
ScrollBoxConstants = { RetainScrollPosition = true }
ScrollUtil = { InitScrollBoxListWithScrollBar = function(box, _, view) box.view = view end }
CreateDataProvider = function(elements) return elements end
CreateScrollBoxListLinearView = function()
	return {
		SetElementExtent = noop,
		SetElementInitializer = function(self, frameType, initializer)
			self.frameType, self.initializer = frameType, initializer
		end,
	}
end
GetTexCoordsForRole = function() return 0, 1, 0, 1 end
CreateAtlasMarkup = function(atlas) return "<" .. atlas .. ">" end
-- This client has the role icons but not retail's class-coloured discs, which is
-- the case the addon has to cope with by tinting a plain disc.
C_Texture = { GetAtlasInfo = function(atlas) return atlas:find("role%-micro") and {} or nil end }
RAID_CLASS_COLORS = { WARRIOR = { r = 1, g = 1, b = 1 }, PRIEST = { r = 1, g = 1, b = 1 } }
NORMAL_FONT_COLOR = { r = 1, g = 0.8, b = 0 }
HIGHLIGHT_FONT_COLOR = { r = 1, g = 1, b = 1 }
GRAY_FONT_COLOR = { r = 0.5, g = 0.5, b = 0.5 }
RED_FONT_COLOR = { r = 1, g = 0, b = 0 }
GREEN_FONT_COLOR = { r = 0, g = 1, b = 0 }
LE_PARTY_CATEGORY_HOME = 1
LFGBROWSE_ACTIVITY_COUNT = "%d activities"
LFG_LIST_TOO_MANY_FOR_ACTIVITY = "%d"
Constants = { LFGConstsExposed = { GROUP_FINDER_MAX_ACTIVITY_CAPACITY = 20 } }
Enum = { QuestTag = { Group = 1 }, PremadeGroupFinderStyle = { Vanilla = 1 }, LFGListDisplayType = { Comment = 1, RoleCount = 2, RoleEnumerate = 3, ClassEnumerate = 4 } }

local inGroup, isLeader, assignedRole = false, false, "NONE"
local QUESTS = {
	[900] = { title = "The Defias Brotherhood", groupSize = 5 },
	[901] = { title = "Wanted: Hogger", tagID = 1 },
	[902] = { title = "Kobold Candles" },
}

MenuUtil = { CreateContextMenu = OpenContextMenu }
-- Additions addons make to the game's own menus, by menu tag.
local menuAdditions = {}
Menu = { ModifyMenu = function(tag, callback) menuAdditions[tag] = callback end }
local playerZone = "Wailing Caverns"
GetRealZoneText = function() return playerZone end
hooksecurefunc = function(object, method, hook)
	-- The two-argument form hooks a global function by name.
	if type(object) == "string" then
		object, method, hook = _G, object, method
	end
	local original = object[method]
	object[method] = function(...)
		original(...)
		hook(...)
	end
end
UnitGroupRolesAssigned = function() return assignedRole end
UnitClass = function() return "Warrior", "WARRIOR" end
UnitSetRole = record("UnitSetRole")
InitiateRolePoll = record("InitiateRolePoll")
C_QuestLog = {
	GetSuggestedGroupSize = function(id) return QUESTS[id] and QUESTS[id].groupSize or 0 end,
	GetQuestTagInfo = function(id) return QUESTS[id] and QUESTS[id].tagID and { tagID = QUESTS[id].tagID } or nil end,
	GetTitleForQuestID = function(id) return QUESTS[id] and QUESTS[id].title end,
}

-- The quest tracker: one block per quest, drawn by UpdateSingle.
local trackerBlocks = {}
local hoveredBlock
QuestObjectiveTracker = {
	UpdateSingle = function(_, quest)
		local id = quest:GetID()
		trackerBlocks[id] = trackerBlocks[id] or NewFrame("Frame")
		trackerBlocks[id].IsMouseOver = function(self) return self == hoveredBlock end
	end,
	GetExistingBlock = function(_, id) return trackerBlocks[id] end,
	MarkDirty = record("TrackerMarkDirty"),
}
local function TrackQuest(id, block)
	trackerBlocks[id] = block or trackerBlocks[id]
	QuestObjectiveTracker:UpdateSingle({ GetID = function() return id end })
	trackerBlocks[id].id = id
	return trackerBlocks[id]
end
-- Right-click a quest in the tracker: the game builds its menu, then addons add to it.
local function OpenTrackerMenu(block)
	hoveredBlock = block
	OpenContextMenu(UIParent, function(owner, root)
		local addition = menuAdditions.MENU_QUEST_OBJECTIVE_TRACKER
		if addition then
			addition(owner, root)
		end
	end)
	hoveredBlock = nil
end
local function QuestButton(block)
	for _, frame in ipairs(allFrames) do
		if frame.parent == block and frame.template == "QuestObjectiveFindGroupButtonTemplate" then
			return frame
		end
	end
end

UnitLevel = function() return 20 end
IsInGroup = function() return inGroup end
UnitIsGroupLeader = function() return isLeader end
UnitIsGroupAssistant = function() return false end
-- Whispers: who is already in the group, and what class a sender is.
local groupMembers, now = {}, 1000
Ambiguate = function(name) return (name:gsub("%-.*$", "")) end
UnitName = function() return "Me" end
UnitInParty = function(name) return groupMembers[name] == true end
UnitInRaid = function() return false end
GetPlayerInfoByGUID = function(guid) return "Class", guid == "guid-anna" and "WARRIOR" or nil end
GetTime = function() return now end
GetNumGroupMembers = function() return 0 end
IsInRaid = function() return false end
-- The Who list: what the last search found.
local whoResults, whoTotal = {}, 0
C_FriendList = {
	SendWho = record("SendWho"),
	SetWhoToUi = record("SetWhoToUi"),
	GetNumWhoResults = function() return #whoResults, whoTotal end,
	GetWhoInfo = function(index) return whoResults[index] end,
}
-- Hidden messages between two copies of the addon, and who is ignored.
local ignored = {}
C_FriendList.IsIgnored = function(name) return ignored[name] == true end
C_ChatInfo = { RegisterAddonMessagePrefix = record("RegisterPrefix"), SendAddonMessage = record("AddonMessage") }
GetMaxPlayerLevel = function() return 60 end
local clientLocale = "enUS"
GetLocale = function() return clientLocale end
FriendsFrame_ShowDropdown = record("PlayerMenu")
-- In a group there is one other member.
UnitExists = function(unit) return unit == "player" or (inGroup and unit == "party1") end
strcmputf8i = function(a, b) return a < b and -1 or (a > b and 1 or 0) end

C_Timer = { After = function(_, callback) timers[#timers + 1] = callback end }
local cvars = {}
C_CVar = {
	GetCVarBool = function(name) return cvars[name] == "1" end,
	SetCVar = function(name, value) cvars[name] = value end,
}
C_AddOns = { IsAddOnLoaded = function() return true end, LoadAddOn = noop }
C_LFGInfo = { CanPlayerUsePremadeGroup = function() return true end }
C_PartyInfo = { InviteUnit = record("InviteUnit"), ConvertToRaid = record("ConvertToRaid"), UninviteUnit = record("UninviteUnit") }
StaticPopupDialogs = {}
StaticPopup_Show = record("PopupShow")
local chatFilters = {}
ChatFrameUtil = {
	SendTell = record("SendTell"),
	AddMessageEventFilter = function(event, callback) chatFilters[event] = callback end,
}
ERR_CHAT_PLAYER_NOT_FOUND_S = "No player named '%s' is currently playing."
ERR_ALREADY_IN_GROUP_S = "%s is already in a group."
ERR_DECLINE_GROUP_S = "%s declines your group invitation."
ERR_BAD_PLAYER_NAME_S = "Cannot find player '%s'."
C_LFGListRoles = {
	GetRoles = function() return { tank = true } end,
	GetSavedRoles = function() return { tank = true } end,
	SetRoles = record("SetRoles"),
}

local ACTIVITIES = {
	[101] = { fullName = "The Deadmines", shortName = "", categoryID = 2, groupFinderActivityGroupID = 10, minLevelSuggestion = 17, maxLevelSuggestion = 26, maxNumPlayers = 5, orderIndex = 0 },
	[102] = { fullName = "Wailing Caverns", shortName = "", categoryID = 2, groupFinderActivityGroupID = 10, minLevelSuggestion = 17, maxLevelSuggestion = 24, maxNumPlayers = 5, orderIndex = 0 },
	[201] = { fullName = "Molten Core", shortName = "", categoryID = 114, groupFinderActivityGroupID = 20, minLevelSuggestion = 60, maxLevelSuggestion = 60, maxNumPlayers = 40, orderIndex = 0 },
}
local RESULTS = {
	[1] = { leaderName = "Tanky", numMembers = 1, activityIDs = { 101 }, comment = "lf dm" },
	[2] = { leaderName = "Leader", numMembers = 3, activityIDs = { 101, 102 }, comment = "", generalPlaystyle = 1 },
}
local visibleResults = { 1, 2 }
-- Raids are on offer too, but the player (level 20) is too low for the only one.
local categories = { 2, 114 }

-- The questing category is given the dungeon activities too: what matters here is
-- the flow, not which zones exist.
C_LFGList = {
	GetPremadeGroupFinderStyle = function() return 1 end,
	GetAvailableCategories = function() return categories end,
	GetLfgCategoryInfo = function(id)
		if id == 2 then
			return { name = "Dungeons", autoChooseActivity = false }
		elseif id == 114 then
			return { name = "Raids", autoChooseActivity = false }
		elseif id == 116 then
			return { name = "Quests & Zones", autoChooseActivity = false }
		end
	end,
	GetActivityInfoTable = function(id) return ACTIVITIES[id] end,
	GetActivityGroupInfo = function() return "Classic Dungeons", 1 end,
	GetAvailableActivityGroups = function() return { 10 } end,
	GetAvailableActivities = function(categoryID, groupID)
		if categoryID == 114 then
			return { 201 }
		end
		return (groupID == nil or groupID == 10) and { 101, 102 } or {}
	end,
	CanCreateQuestGroup = function() return false end,
	HasActiveEntryInfo = function() return activeEntry ~= nil end,
	GetActiveEntryInfo = function() return activeEntry end,
	CreateListing = record("CreateListing"),
	UpdateListing = record("UpdateListing"),
	RemoveListing = record("RemoveListing"),
	Search = record("Search"),
	CopyActiveEntryInfoToCreationFields = record("CopyActiveEntryInfoToCreationFields"),
	ClearCreationTextFields = record("ClearCreationTextFields"),
	IsPlayerAuthenticatedForLFG = function() return true end,
	GetFilteredSearchResults = function() return #visibleResults, { unpack(visibleResults) } end,
	GetSearchResultInfo = function(id) return RESULTS[id] end,
	GetSearchResultLeaderInfo = function(id)
		return { classFilename = "WARRIOR", areaName = RESULTS[id] and RESULTS[id].leaderArea or "Westfall" }
	end,
	GetSearchResultPlayerInfo = function(_, index)
		return {
			name = "Member" .. index, classFilename = "WARRIOR", level = 19, lfgRoles = { tank = true },
			assignedRole = index == 1 and "TANK" or "DAMAGER", areaName = index == 2 and "Elwynn Forest" or "Westfall",
			isLeader = index == 1,
		}
	end,
	GetSearchResultMemberCounts = function()
		return { TANK = 1, HEALER = 0, DAMAGER = 2, TANK_REMAINING = 0, HEALER_REMAINING = 1, DAMAGER_REMAINING = 1 }
	end,
	GetSearchResultEncounterInfo = function() return nil end,
}

-- The pieces of Blizzard's finder the addon leans on.
-- Blizzard's Who list, which opens its window whenever it hears who results.
LFGWhoListFrame = NewFrame("Frame")
LFGWhoListFrame.listening = true
LFGWhoListFrame.RegisterEvent = function(self) self.listening = true end
LFGWhoListFrame.UnregisterEvent = function(self) self.listening = false end
LFGParentFrame = NewFrame("Frame")
LFGParentFrame.shown = false
local commentHome = NewFrame("Frame")
LFGListingComment = NewFrame("ScrollFrame", nil, commentHome)
LFGListingComment.EditBox = NewFrame("EditBox", nil, LFGListingComment)
LFGListingComment.EditBox.Instructions = NewFrame("FontString")
LFGVanilla_ToggleFrame = record("BlizzardToggle")
LFGVanilla_ShowFrame = record("BlizzardShow")
LFGBrowseUtil_SortSearchResults = record("BlizzardSort")
LFGBrowseUtil_GetBestDisplayTypeForActivityIDs = function() return 3, 5 end
LFGBrowseGroupDataDisplay_Update = record("BlizzardDataDisplay")
LFGBrowseUtil_ReportListing = record("ReportListing")
LFGBrowseUtil_ReportAdvertisement = record("ReportAdvertisement")

---------------------------------------------------------------------------
-- Harness
---------------------------------------------------------------------------
local failures, checks = 0, 0
-- The real print: parts of this file stand in for it to see what the addon
-- says in chat, and a failure in one of those must still be shown.
local say = print
local function check(condition, what)
	checks = checks + 1
	if not condition then
		failures = failures + 1
		say("FAIL " .. what)
	end
end

local function FireEvent(event, ...)
	for _, frame in ipairs(allFrames) do
		Fire(frame, "OnEvent", event, ...)
	end
end

-- Load order comes from the .toc and the XML files it names, the way the client
-- reads them, so a file missing from them fails here too.
local ns = {}
local loaded = {}
local function LoadManifest(path)
	local dir = path:match("^(.*/)") or ""
	local isToc = path:match("%.toc$") ~= nil
	for line in io.lines(path) do
		local kind, file = line:match('<(%a+) file="([^"]+)"')
		-- A .toc names one file per line; "##" lines are its header.
		if isToc and not line:match("^%s*#") then
			file = line:gsub("\r", ""):match("^%s*(%S.-)%s*$")
			kind = file and (file:match("%.xml$") and "Include" or "Script")
		end
		if file then
			file = dir .. file:gsub("\\", "/")
			if kind == "Include" then
				LoadManifest(file)
			elseif kind == "Script" then
				loaded[#loaded + 1] = file
				assert(loadfile(file))("LFGModern", ns)
			end
		end
	end
end
LoadManifest("LFGModern.toc")
local UI, state = ns.UI, ns.state
check(#loaded == 28, "the .toc reaches every file (" .. #loaded .. " loaded)")

---------------------------------------------------------------------------
-- Opening
---------------------------------------------------------------------------
FireEvent("PLAYER_LOGIN")
check(count("BlizzardToggle") == 0, "nothing opens at login")

LFGVanilla_ToggleFrame(1)
check(LFGModernFrame ~= nil and LFGModernFrame:IsShown(), "the game's open call shows our window")
check(count("BlizzardToggle") == 0, "and not Blizzard's")
check(UIPanelWindows.LFGModernFrame ~= nil, "registered as a game panel")

LFGVanilla_ToggleFrame(1)
check(not LFGModernFrame:IsShown(), "the same call closes it again")

LFGVanilla_ToggleFrame(3)
check(count("BlizzardToggle") == 0 and LFGModernFrame:IsShown() and UI.panels.who:IsVisible(), "a call for the Who tab opens our Who screen, not Blizzard's window")
LFGVanilla_ToggleFrame(3)
check(not LFGModernFrame:IsShown(), "and the same call closes it")
UI.ShowPanel("category")

LFGVanilla_ShowFrame()
check(LFGModernFrame:IsShown(), "show call opens ours")

---------------------------------------------------------------------------
-- Category screen
---------------------------------------------------------------------------
local category = UI.panels.category
check(category:IsVisible(), "opens on the category screen")
check(#category.CategoryButtons == 1 and category.CategoryButtons[1].Label.text == "Dungeons", "one button per category")
check(not category.FindGroupButton:IsEnabled(), "Find a Group waits for a category")
check(not category.StartGroupButton:IsEnabled(), "Start a Group waits for a category")

-- Raids are hidden at this level until "ignore suggested level" is ticked.
check(not category.IgnoreLevel:GetChecked(), "ignore suggested level starts as the game has it")
Click(category.IgnoreLevel)
check(cvars.disableSuggestedLevelActivityFilter == "1", "ticking it changes the game's own setting")
check(#category.CategoryButtons == 2 and category.CategoryButtons[2]:IsShown() and category.CategoryButtons[2].Label.text == "Raids", "and Raids appears")
Click(category.IgnoreLevel)
check(cvars.disableSuggestedLevelActivityFilter == "0" and not category.CategoryButtons[2]:IsShown(), "unticking hides it again")

Click(category.CategoryButtons[1])
check(state.categoryID == 2, "clicking a category picks it")
check(category.CategoryButtons[1].SelectedTexture:IsShown(), "and highlights it")
check(category.FindGroupButton:IsEnabled() and category.StartGroupButton:IsEnabled(), "both buttons light up")

---------------------------------------------------------------------------
-- Search screen
---------------------------------------------------------------------------
Click(category.FindGroupButton)
local search = UI.panels.search
check(search:IsVisible() and not category:IsVisible(), "Find a Group goes to the search screen")
check(count("Search") == 1 and last("Search").args[1] == 2, "and searches the category")
check(search.Status.text ~= "", "says it is searching")
check(#search.ScrollBox.rows == 0, "no rows while searching")

FireEvent("LFG_LIST_SEARCH_RESULTS_RECEIVED")
check(#search.ScrollBox.rows == 2, "a row per result")
check(search.Status.text == "", "status clears")
check(search.ScrollBox.rows[1].Name.text:find("Tanky", 1, true) ~= nil, "row shows the leader")
check(search.ScrollBox.rows[2].ActivityName.text:find("2 activities", 1, true) == 1, "row shows the activity")
do
	-- Where the leader is has its own text at the right of the activity line,
	-- so a long activity name cannot push it off the row.
	local row = search.ScrollBox.rows[1]
	check(row.Area:IsShown() and row.Area.text:find("Westfall", 1, true) ~= nil, "row shows where the leader is")
	check(row.ActivityName.text:find("Westfall", 1, true) == nil, "in a text of its own, not on the end of the activity")
	check(row.Area.width == 48, "which is as wide as the zone's name")
	check(row.ActivityName.width + row.Area.width < row.Name.width, "and the activity gives up the room for it")
end

local soloRow, groupRow = search.ScrollBox.rows[1], search.ScrollBox.rows[2]
check(groupRow.Comment.text:find("Learning", 1, true) ~= nil, "row shows the group's playstyle")
check(soloRow.Comment.text == "lf dm", "a listing without one just shows its note")
do
	-- A lone player shows the same class-coloured discs a group does, one for
	-- each role they list (the stand-in player lists tank only).
	local shown = 0
	for _, icon in ipairs(soloRow.ClassRoles.Icons) do
		shown = shown + (icon:IsShown() and 1 or 0)
	end
	check(soloRow.ClassRoles:IsShown() and shown == 1, "a lone player shows a class-coloured disc for each role they list")
	check(not soloRow.DataDisplay:IsShown(), "in place of Blizzard's role strip")
	check(soloRow.Name.width == groupRow.Name.width, "and its text has the same room as a group's, so the zones line up")
end
check(groupRow.ClassRoles:IsShown() and not groupRow.DataDisplay:IsShown(), "a group gets class-coloured role icons instead")
check(#groupRow.ClassRoles.Icons == 5, "one icon per group slot")
check(not groupRow.RoleCounts:IsShown(), "and no role counts")

-- A group too big for that (a ten-player dungeon, a raid) shows counts per
-- role, drawn by the addon at the same scale and not by Blizzard's larger strip.
local bestDisplay = LFGBrowseUtil_GetBestDisplayTypeForActivityIDs
LFGBrowseUtil_GetBestDisplayTypeForActivityIDs = function() return 2, 10 end
local stripDraws = count("BlizzardDataDisplay")
FireEvent("LFG_LIST_SEARCH_RESULTS_RECEIVED")
local bigRow = search.ScrollBox.rows[2]
check(bigRow.RoleCounts:IsShown() and not bigRow.ClassRoles:IsShown() and not bigRow.DataDisplay:IsShown(), "a bigger group shows our own role counts")
check(bigRow.RoleCounts.Slots[1].Count.text == 1 and bigRow.RoleCounts.Slots[2].Count.text == 0 and bigRow.RoleCounts.Slots[3].Count.text == 2, "one tank, no healer, two damage")
check(not search.ScrollBox.rows[1].RoleCounts:IsShown() and search.ScrollBox.rows[1].ClassRoles:IsShown() and count("BlizzardDataDisplay") == stripDraws,
	"a lone player keeps their discs there too, and Blizzard's strip draws nothing")
LFGBrowseUtil_GetBestDisplayTypeForActivityIDs = bestDisplay
FireEvent("LFG_LIST_SEARCH_RESULTS_RECEIVED")
check(groupRow.ClassRoles.Icons[1].RoleIcon:IsShown() and groupRow.ClassRoles.Icons[3].RoleIcon:IsShown(), "members show their role")
check(not groupRow.ClassRoles.Icons[4].RoleIcon:IsShown(), "open slots are empty")

Fire(groupRow, "OnEnter")
check(#GameTooltip.lines == 3, "tooltip lists every member")
check(GameTooltip.lines[1].left:find("Member1", 1, true) and GameTooltip.lines[1].right == "Westfall", "leader first, with their location")
check(GameTooltip.lines[2].right == "Elwynn Forest", "each member has their own location")
check(GameTooltip.lines[1].left:find("role-micro-tank", 1, true) ~= nil, "and their role icon")
Fire(groupRow, "OnLeave")
check(not search.MessageButton:IsEnabled() and not search.InviteButton:IsEnabled(), "nothing selected, nothing to do")

Click(search.ScrollBox.rows[1])
check(state.selectedResult == 1, "clicking a row selects it")
check(search.MessageButton:IsEnabled() and search.InviteButton:IsEnabled(), "a lone player can be messaged and invited")
Click(search.InviteButton)
check(last("InviteUnit").args[1] == "Tanky", "invite goes to that player")

Click(search.ScrollBox.rows[2])
check(search.MessageButton:IsEnabled() and not search.InviteButton:IsEnabled(), "a group can only be messaged")
Click(search.MessageButton)
check(last("SendTell").args[1] == "Leader", "message goes to the leader")

FireEvent("LFG_LIST_SEARCH_RESULT_UPDATED", 2)

-- Right-click menu
Fire(soloRow, "OnClick", "RightButton")
check(contextMenu and contextMenu.title == "Tanky" and #contextMenu.buttons == 4, "right-click opens a menu: message, invite and two reports")
check(state.selectedResult == 2, "without changing the selection")
check(contextMenu.buttons[2].enabled, "a lone player can be invited from it")
contextMenu.buttons[1].onClick()
check(last("SendTell").args[1] == "Tanky", "Send Message whispers that player")
contextMenu.buttons[3].onClick()
check(last("ReportListing").args[1] == 1 and last("ReportListing").args[2] == "Tanky", "Report Group hands the listing to Blizzard's report window")
contextMenu.buttons[4].onClick()
check(count("ReportAdvertisement") == 1, "as does Report Advertisement")
Fire(groupRow, "OnClick", "RightButton")
check(contextMenu.title == "Leader" and not contextMenu.buttons[2].enabled, "a group's menu cannot invite")

check(#search.FilterDropdown.menuItems == 8, "filter lists the group, its activities, the four playstyles and ignore suggested level")

-- The role filter is a row of tick boxes on the screen itself.
-- Result 1 is a lone tank; result 2 is a group with a tank and no healer.
check(#search.RoleChecks == 3 and search.RoleChecks[2].role == "HEALER", "a tick box per role")
local tankCheck, healerCheck = search.RoleChecks[1], search.RoleChecks[2]
-- A tick means two things, so hovering says both: who can fill the role, and
-- which groups still want it.
check(type(tankCheck.detail) == "string" and tankCheck.detail:find("can tank", 1, true) ~= nil
	and tankCheck.detail:find("need a tank", 1, true) ~= nil, "the tank tick box says what ticking it shows")
check(type(healerCheck.detail) == "string" and healerCheck.detail:find("need a healer", 1, true) ~= nil
	and search.RoleChecks[3].detail ~= healerCheck.detail, "and each role has its own wording")
-- Who to show is one dropdown: everyone, lone players only, or groups only.
local function ShowOnly(what)
	for _, item in ipairs(search.ShowDropdown.menuItems) do
		if item.data == what then
			item.setSelected(item.data)
			return item
		end
	end
	error("the show dropdown has no entry for " .. tostring(what))
end
local showItems = search.ShowDropdown.menuItems
check(#showItems == 3 and showItems[1].text == "Everyone" and showItems[2].text == "Players only" and showItems[3].text == "Groups only",
	"one dropdown offers everyone, players only and groups only")
check(showItems[1].isSelected(showItems[1].data) and not showItems[2].isSelected(showItems[2].data), "and starts on everyone")
Click(tankCheck)
check(#search.ScrollBox.rows == 1 and search.ScrollBox.rows[1].resultID == 1, "ticking Tank shows the player who can tank, hides the group that has one")
Click(tankCheck)
Click(healerCheck)
check(#search.ScrollBox.rows == 1 and search.ScrollBox.rows[1].resultID == 2, "ticking Healer shows the group that needs one, hides the tank")
Click(tankCheck)
check(#search.ScrollBox.rows == 2, "ticking both shows both")
ShowOnly("players")
check(state.playersOnly and #search.ScrollBox.rows == 1 and search.ScrollBox.rows[1].resultID == 1, "players only hides the group")
Click(tankCheck)
Click(healerCheck)
check(#search.ScrollBox.rows == 1 and search.ScrollBox.rows[1].resultID == 1, "players only with no role ticked lists every lone player")
local groupsItem = ShowOnly("groups")
check(state.groupsOnly and not state.playersOnly and groupsItem.isSelected(groupsItem.data), "choosing groups only takes the place of players only")
check(#search.ScrollBox.rows == 1 and search.ScrollBox.rows[1].resultID == 2, "groups only hides the lone player")
Click(tankCheck)
check(#search.ScrollBox.rows == 0, "with Tank ticked too, a group that already has one is hidden as well")
Click(tankCheck)
ShowOnly("all")
check(next(state.roleFilter) == nil and not state.playersOnly and not state.groupsOnly and #search.ScrollBox.rows == 2, "back on everyone, with no role ticked, everything shows")

-- Nearby: only who is in the zone you are in. Result 1 is in Westfall, result
-- 2 in Duskwood, and the player starts out in Wailing Caverns.
RESULTS[2].leaderArea = "Duskwood"
-- A tick box is also clicked through its label, and no further: a reach wider
-- than the label lands on the next tick box along.
check(search.Nearby.hitRight == -(search.Nearby.Label:GetStringWidth() + 4), "Nearby is clickable as far as its label and no further")
local searchesBeforeNearby = count("Search")
Click(search.Nearby)
check(state.nearbyOnly and #search.ScrollBox.rows == 0, "nearby hides everyone who is in another zone")
check(count("Search") == searchesBeforeNearby, "without sending a search")
playerZone = "Westfall"
FireEvent("ZONE_CHANGED_NEW_AREA")
check(#search.ScrollBox.rows == 1 and search.ScrollBox.rows[1].resultID == 1, "walking into a zone brings in who is there")
playerZone = "Duskwood"
FireEvent("ZONE_CHANGED_NEW_AREA")
check(#search.ScrollBox.rows == 1 and search.ScrollBox.rows[1].resultID == 2, "and each zone shows its own")
RESULTS[1].leaderArea = "Duskwood"
FireEvent("LFG_LIST_SEARCH_RESULT_UPDATED", 1)
check(#search.ScrollBox.rows == 2, "a leader who walks into your zone joins the list")
RESULTS[1].leaderArea = nil
FireEvent("LFG_LIST_SEARCH_RESULT_UPDATED", 1)
check(#search.ScrollBox.rows == 1 and search.ScrollBox.rows[1].resultID == 2, "and one who leaves it drops off")
Click(search.Nearby)
check(not state.nearbyOnly and #search.ScrollBox.rows == 2, "unticking nearby shows everyone again")
RESULTS[2].leaderArea = nil
playerZone = "Wailing Caverns"
check(count("Search") == 1, "all without sending a new search")
Click(healerCheck)
healerCheck:SetChecked(false)
UI.ShowPanel("category")
UI.ShowPanel("search")
check(healerCheck:GetChecked() and not tankCheck:GetChecked(), "the ticks are redrawn from what is filtered when the screen comes back")
Click(healerCheck)
check(#search.ScrollBox.rows == 2, "and unticking shows everything again")

-- Result 2 is a "Learning" group; result 1 has no playstyle.
local expert = search.FilterDropdown.menuItems[7]
expert.setSelected(expert.data)
check(#search.ScrollBox.rows == 1 and search.ScrollBox.rows[1].resultID == 1, "ticking Expert hides the Learning group, keeps the listing with none")
check(count("Search") == 1, "without sending a new search")
local learning = search.FilterDropdown.menuItems[4]
learning.setSelected(learning.data)
check(#search.ScrollBox.rows == 2, "ticking Learning as well brings it back")
expert.setSelected(expert.data)
learning.setSelected(learning.data)
check(next(state.playstyleFilter) == nil and #search.ScrollBox.rows == 2, "unticking both shows everything")
local item = search.FilterDropdown.menuItems[2]
item.setSelected(item.data)
check(item.isSelected(item.data), "ticking a filter sticks")
check(count("Search") == 2 and #last("Search").args[7] == 1, "and searches just that activity")

Click(search.RefreshButton)
check(count("Search") == 3, "refresh searches again")

for _, callback in ipairs(timers) do
	callback()
end
check(not state.searching, "a search nobody answers stops saying Searching")

Click(search.BackButton)
check(category:IsVisible(), "Back returns to the categories")

---------------------------------------------------------------------------
-- Create screen
---------------------------------------------------------------------------
Click(category.StartGroupButton)
local create = UI.panels.create
local requests = UI.panels.requests
check(create:IsVisible(), "Start a Group goes to the create screen")
check(count("ClearCreationTextFields") == 1, "a new listing starts with an empty note")
check(LFGListingComment:GetParent() == create, "Blizzard's note box is moved into our screen")
check(#create.ScrollBox.rows == 3, "group header plus its activities")
check(not create.PostButton:IsEnabled(), "nothing ticked, cannot list")
check(create.RoleButtons[1].Check:GetChecked(), "saved roles are loaded")
check(create.RoleButtons[1]:IsShown() and not create.GroupRoleDropdown:IsShown() and not create.RolePollButton:IsShown(), "on your own: role ticks, no group role controls")

-- In a group the ticks give way to a role dropdown and the role check.
inGroup, isLeader = true, false
FireEvent("GROUP_ROSTER_UPDATE")
check(not create.RoleButtons[1]:IsShown() and create.GroupRoleDropdown:IsShown() and create.RolePollButton:IsShown(), "in a group: role dropdown and role check instead")
check(not create.RolePollButton:IsEnabled(), "only the leader can start a role check")
local roleItems = create.GroupRoleDropdown.menuItems
check(#roleItems == 3 and roleItems[2].data == "HEALER", "the dropdown offers the three roles")
roleItems[2].setSelected(roleItems[2].data)
check(last("UnitSetRole").args[1] == "player" and last("UnitSetRole").args[2] == "HEALER", "picking one sets your role in the group")
assignedRole = "HEALER"
FireEvent("PLAYER_ROLES_ASSIGNED")
roleItems = create.GroupRoleDropdown.menuItems
check(roleItems[2].isSelected("HEALER") and not roleItems[1].isSelected("TANK"), "and it shows the role you have")
isLeader = true
FireEvent("PARTY_LEADER_CHANGED")
check(create.RolePollButton:IsEnabled(), "the leader can")
Click(create.RolePollButton)
check(count("InitiateRolePoll") == 1, "Role Check asks the group for their roles")
inGroup, isLeader, assignedRole = false, false, "NONE"
FireEvent("GROUP_ROSTER_UPDATE")
check(create.RoleButtons[1]:IsShown() and not create.RolePollButton:IsShown(), "leaving the group brings the ticks back")

Click(create.ScrollBox.rows[2].Check)
check(state.selected[101] == true, "ticking an activity selects it")
check(create.PostButton:IsEnabled(), "and the list button lights up")

Click(create.ScrollBox.rows[1].Check)
check(state.selected[101] == nil and state.selected[102] == nil, "a part-ticked header clears its group")
Click(create.ScrollBox.rows[1].Check)
check(state.selected[101] and state.selected[102], "and ticks it all on the next click")

Click(create.RoleButtons[2])
check(last("SetRoles").args[1].healer == true, "clicking a role icon saves it")

local playstyles = create.PlaystyleDropdown.menuItems
check(#playstyles == 5 and playstyles[1].text == "Learning", "playstyle menu offers retail's four, plus none")
playstyles[3].setSelected(playstyles[3].data)
check(playstyles[3].isSelected(playstyles[3].data) and not playstyles[1].isSelected(playstyles[1].data), "picking a playstyle selects only it")

Click(create.NewPlayerFriendly)
Click(create.PostButton)
local listing = last("CreateListing").args[1]
check(#listing.activityIDs == 2 and listing.newPlayerFriendly == true, "List sends the selection")
check(listing.generalPlaystyle == 3, "and the playstyle")

activeEntry = { activityIDs = { 101, 102 }, newPlayerFriendly = true }
FireEvent("LFG_LIST_ACTIVE_ENTRY_UPDATE", true)
check(requests:IsVisible(), "once listed, shows your group")
check(UI.eye:IsShown() and UI.eye.anim == "searching", "and the eye in the corner starts looking around")
Fire(UI.eye.Hover, "OnEnter")
check(UI.eye.anim == "hover", "it reacts to the mouse over it")
Fire(UI.eye.Hover, "OnLeave")
check(UI.eye.anim == "searching", "and goes back to looking around")
-- Each animation is its own part of the eye: one shown and playing at a time.
local eyeParts = UI.eye.parts
check(eyeParts.searching:IsShown() and eyeParts.searching.Anim:IsPlaying() and not eyeParts.hover:IsShown()
	and not eyeParts.hover.Anim:IsPlaying(), "only the animation in use is shown and playing")
-- Clicked, it gets annoyed, as the game's own eye does: a click or two is
-- nothing, three quickly set it off, and it calms down when left alone.
Fire(UI.eye.Hover, "OnMouseUp", "RightButton")
Fire(UI.eye.Hover, "OnMouseUp", "RightButton")
Fire(UI.eye, "OnUpdate", 0.01)
check(UI.eye.anim == "searching", "right clicks do not bother it")
Fire(UI.eye.Hover, "OnMouseUp", "LeftButton")
Fire(UI.eye, "OnUpdate", 0.01)
check(UI.eye.anim == "searching", "nor does one click")
Fire(UI.eye.Hover, "OnMouseUp", "LeftButton")
Fire(UI.eye, "OnUpdate", 0.1)
check(UI.eye.anim == "searching", "nor a second")
Fire(UI.eye.Hover, "OnMouseUp", "LeftButton")
Fire(UI.eye, "OnUpdate", 0.01)
check(UI.eye.anim == "pokeStart" and eyeParts.pokeStart:IsShown() and not eyeParts.searching:IsShown(), "three quick clicks annoy it")
Fire(UI.eye.Hover, "OnEnter")
check(UI.eye.anim == "pokeStart", "the mouse moving over it does not interrupt that")
Fire(UI.eye.Hover, "OnLeave")
check(UI.eye.anim == "pokeStart" and UI.eye:IsShown(), "nor does it moving away")
Fire(UI.eye.Hover, "OnMouseUp", "LeftButton")
eyeParts.pokeStart.Anim.playing = false
Fire(UI.eye, "OnUpdate", 0.01)
check(UI.eye.anim == "pokeLoop", "still being clicked when that ends, it stays annoyed")
Fire(UI.eye, "OnUpdate", 1)
Fire(UI.eye, "OnUpdate", 0.01)
check(UI.eye.anim == "pokeEnd", "left alone, it starts to calm down")
eyeParts.pokeEnd.Anim.playing = false
Fire(UI.eye, "OnUpdate", 0.01)
check(UI.eye.anim == "searching" and eyeParts.searching:IsShown() and not eyeParts.pokeEnd:IsShown(), "and goes back to looking around")
-- Clicked a long time apart, it is never annoyed.
Fire(UI.eye.Hover, "OnMouseUp", "LeftButton")
Fire(UI.eye, "OnUpdate", 1)
Fire(UI.eye.Hover, "OnMouseUp", "LeftButton")
Fire(UI.eye, "OnUpdate", 0.01)
check(UI.eye.anim == "searching", "clicks a second apart do not add up")
Fire(UI.eye, "OnUpdate", 1)
check(LFGListingComment:GetParent() == commentHome, "and the note box goes back to Blizzard")
check(state.filter[101] and state.filter[102], "with the search filtered to what was listed")
check(requests.Heading.text == "2 activities", "your group is headed by what it is listed for")
local shownDiscs = 0
for _, icon in ipairs(requests.ClassRoles.Icons) do
	shownDiscs = shownDiscs + (icon:IsShown() and 1 or 0)
end
check(requests.ClassRoles:IsShown() and shownDiscs == 1 and not requests.RoleCounts[1]:IsShown(), "on your own it shows a class-coloured disc for each role you are listed as: tank")
check(requests.Status.text ~= "" and #requests.ScrollBox.rows == 0, "with nobody asking yet")
check(requests.UnlistButton:IsEnabled() and requests.EditButton:IsEnabled(), "Unlist and Edit are on offer")

-- An edited listing is confirmed by the server, not by a click: no search may
-- be sent from there (the game blocks it).
local searchesWhenListed = count("Search")
state.submitted = true
FireEvent("LFG_LIST_ACTIVE_ENTRY_UPDATE", false)
check(requests:IsVisible() and count("Search") == searchesWhenListed, "a confirmed edit sends no search of its own")

state.groupsOnly = true
Click(requests.FindPlayersButton)
check(search:IsVisible() and count("Search") == searchesWhenListed + 1, "Find Players searches for who else is looking")
check(state.groupsOnly == false, "and a Groups only filter left on does not hide the players it is there to find")
Click(search.BackButton)
check(requests:IsVisible(), "and Back returns to your group, not the categories")

LFGModernFrame:Hide()
UI.ShowPanel("category")
SlashCmdList.LFGMODERN("")
check(requests:IsVisible(), "reopening the window while listed lands on your group")
UI.ShowPanel("category")
check(category.StartGroupButton.text ~= "Start a Group", "on the category screen the button edits the listing")

UI.ShowPanel("requests")
Click(requests.EditButton)
check(create:IsVisible(), "Edit opens the create screen")
check(count("CopyActiveEntryInfoToCreationFields") == 1, "editing loads the current note")
check(create.UnlistButton:IsShown(), "Unlist is offered")
Click(create.UnlistButton)
check(count("RemoveListing") == 1, "Unlist removes the listing")

activeEntry = nil
FireEvent("LFG_LIST_ACTIVE_ENTRY_UPDATE", false)
check(category:IsVisible(), "after unlisting, back to the categories")

---------------------------------------------------------------------------
-- The game asking for a search (LFG_LIST_SHOW_SEARCH)
---------------------------------------------------------------------------
LFGModernFrame:Hide()
FireEvent("LFG_LIST_SHOW_SEARCH", { 102 })
check(LFGModernFrame:IsShown() and search:IsVisible(), "opens straight on results")
check(state.categoryID == 2 and state.filter[102], "for the activity asked for")

-- A dungeon search, as the quest one: with groups listed they are shown, and
-- with nobody listed Start a Group is offered for what was searched.
FireEvent("LFG_LIST_SEARCH_RESULTS_RECEIVED")
check(#search.ScrollBox.rows == 2 and not search.StartGroupButton:IsShown(), "with groups listed for the dungeon, no Start a Group")
ShowOnly("players")
Click(search.RoleChecks[1])
local hiddenByFilter = #search.ScrollBox.rows == 0
check(not hiddenByFilter or not search.StartGroupButton:IsShown(), "nor when it is only our filters hiding them")
Click(search.RoleChecks[1])
ShowOnly("all")
visibleResults = {}
FireEvent("LFG_LIST_SEARCH_RESULTS_RECEIVED")
check(#search.ScrollBox.rows == 0 and search.StartGroupButton:IsShown(), "nobody listed for the dungeon: Start a Group is offered")
Click(search.StartGroupButton)
check(create:IsVisible() and state.questID == nil, "which opens the create screen")
check(state.selected[102] == true and state.selected[101] == nil, "with the dungeon searched for already ticked")
Click(create.BackButton)
check(search:IsVisible() and state.filter[102], "Back returns to the dungeon search")
-- A search the server never answers leaves an empty list too, and is no
-- reason to start a group.
UI.ExpectResults()
state.searching = false
search:UpdateResults()
check(not search.StartGroupButton:IsShown(), "no Start a Group on a search that was never answered")
visibleResults = { 1, 2 }
FireEvent("LFG_LIST_SEARCH_RESULTS_RECEIVED")

SlashCmdList.LFGMODERN("stock")
check(not LFGModernFrame:IsShown() and count("BlizzardShow") == 1, "/lfgmodern stock opens Blizzard's window instead")
Fire(LFGParentFrame, "OnHide")

---------------------------------------------------------------------------
-- Moving the window
---------------------------------------------------------------------------
SlashCmdList.LFGMODERN("")
check(LFGModernFrame:IsShown() and LFGModernDB == nil, "opens docked, with nothing saved")
local titleBar = LFGModernFrame.TitleContainer
LFGModernFrame.GetLeft = function() return 300 end
LFGModernFrame.GetTop = function() return 700 end
Fire(titleBar, "OnDragStart")
Fire(titleBar, "OnDragStop")
check(LFGModernDB.position.x == 300 and LFGModernDB.position.y == 700, "dragging the title bar saves where it was dropped")
check(UIPanelWindows.LFGModernFrame == nil and UISpecialFrames[1] == "LFGModernFrame", "it stops being a docked panel but still closes on Escape")
check(LFGModernFrame:IsShown(), "and stays open")
SlashCmdList.LFGMODERN("")
SlashCmdList.LFGMODERN("")
check(LFGModernFrame:IsShown() and #UISpecialFrames == 1, "closing and reopening keeps it free")
SlashCmdList.LFGMODERN("reset")
check(LFGModernDB.position == nil and UIPanelWindows.LFGModernFrame ~= nil and #UISpecialFrames == 0, "/lfgmodern reset docks it again")
check(LFGModernFrame:IsShown(), "without closing it")
SlashCmdList.LFGMODERN("")
check(not LFGModernFrame:IsShown(), "and it closes as before")

---------------------------------------------------------------------------
-- Quest tracker button
---------------------------------------------------------------------------
check(count("TrackerMarkDirty") == 1, "the tracker is redrawn once so tracked quests get their button")
check(type(LFGListUtil_FindQuestGroup) == "function", "Blizzard's own find-group button has somewhere to land")

local plainBlock = TrackQuest(902)
check(QuestButton(plainBlock) == nil, "an ordinary quest gets no button")
check(QuestButton(TrackQuest(900)) == nil, "nor does a group quest when the Questing category is not on offer")

categories = { 2, 116 }
local groupBlock = TrackQuest(900)
local eye = QuestButton(groupBlock)
check(eye ~= nil and eye:IsShown() and eye.questID == 900, "a quest that suggests a group gets the button")
check(QuestButton(TrackQuest(901)) ~= nil, "so does one tagged as a group quest")

-- A block is recycled for an ordinary quest: its button goes.
TrackQuest(902, groupBlock)
check(not eye:IsShown(), "a recycled block loses the button when its new quest is not a group quest")
TrackQuest(900, groupBlock)
check(eye:IsShown() and QuestButton(groupBlock) == eye, "and gets the same one back, not a second")

-- Right-clicking any quest, group quest or not, offers Find Group in its menu.
OpenTrackerMenu(plainBlock)
local findGroup = contextMenu.buttons[1]
check(#contextMenu.buttons == 1 and findGroup.text == "Find Group", "an ordinary quest's right-click menu offers Find Group")
local menuSearches = count("Search")
findGroup.onClick()
check(count("Search") == menuSearches + 1 and state.questID == 902, "which searches for groups for that quest")
check(search.CategoryName.text == "Kobold Candles", "under that quest's name")
OpenTrackerMenu(nil)
check(#contextMenu.buttons == 0, "nothing is added when the menu is not on a quest")
categories = { 2 }
OpenTrackerMenu(plainBlock)
check(#contextMenu.buttons == 0, "nor when the Questing category is not on offer")
categories = { 2, 116 }

-- Questie replaces the game's tracker with its own, which loads after us. Its
-- lines are recycled buttons: a zone heading, a quest title, an objective...
do
	local lines = {}
	local function Line(mode, questID)
		local line = NewFrame("Button")
		line.mode = mode
		line.Quest = questID and { Id = questID } or nil
		line.label = NewFrame("FontString", nil, line)
		line:Show()
		lines[#lines + 1] = line
		return line
	end
	local zoneLine, groupLine, objectiveLine, plainLine = Line("zone"), Line("quest", 900), Line("objective"), Line("quest", 902)
	local questieTracker = { Update = function() end, UpdateFormatting = function() end }
	local questieMenu = {
		GetMenuForQuest = function() return { { text = "Kobold Candles", isTitle = true }, { text = "Cancel" } } end,
	}
	local modules = {
		QuestieTracker = questieTracker,
		TrackerLinePool = { GetHighestIndex = function() return #lines end, GetLine = function(index) return lines[index] end },
		TrackerMenu = questieMenu,
	}
	check(QuestButton(groupLine) == nil, "without Questie, nothing is put on its tracker")
	QuestieLoader = { ImportModule = function(_, name) return modules[name] end }
	FireEvent("ADDON_LOADED", "Questie")

	questieTracker:Update()
	local questieEye = QuestButton(groupLine)
	check(questieEye ~= nil and questieEye:IsShown() and questieEye.questID == 900, "a group quest on Questie's tracker gets the button")
	check(QuestButton(plainLine) == nil and QuestButton(zoneLine) == nil and QuestButton(objectiveLine) == nil, "and nothing else does")

	-- The line is handed to an objective, then to another group quest.
	groupLine.mode, groupLine.Quest = "objective", nil
	questieTracker:UpdateFormatting()
	check(not questieEye:IsShown(), "a line recycled for something else loses the button")
	groupLine.mode, groupLine.Quest = "quest", { Id = 901 }
	questieTracker:Update()
	check(questieEye:IsShown() and questieEye.questID == 901 and QuestButton(groupLine) == questieEye, "and gets the same one back for its next group quest")

	local questieSearches = count("Search")
	Click(questieEye)
	check(count("Search") == questieSearches + 1 and state.questID == 901, "clicking it searches for groups for that quest")

	-- Questie's right-click menu on a quest gains Find Group, above its Cancel.
	local menu = questieMenu:GetMenuForQuest({ Id = 902 })
	check(#menu == 3 and menu[2].text == "Find Group" and menu[3].text == "Cancel", "Questie's right-click menu offers Find Group, above Cancel")
	menu[2].func()
	check(count("Search") == questieSearches + 2 and state.questID == 902, "which searches for groups for that quest")
	categories = { 2 }
	check(#questieMenu:GetMenuForQuest({ Id = 902 }) == 2, "nothing is added when the Questing category is not on offer")
	questieTracker:Update()
	check(not questieEye:IsShown(), "and the button goes too")
	categories = { 2, 116 }
	QuestieLoader = nil
end

-- EllesmereUI draws a tracker of its own too, and gives other addons a slot on
-- each quest's title row: it calls us back with the slot and the quest.
do
	local hooks = {}
	EllesmereUI = {
		RegisterQuestTrackerRow = function(id, fn, width)
			hooks[#hooks + 1] = { id = id, fn = fn, width = width }
			return true
		end,
	}
	local redraws = 0
	EllesmereUI.RefreshQuestTrackerRows = function() redraws = redraws + 1 end
	FireEvent("ADDON_LOADED", "EllesmereUIQuestTracker")
	-- (This stand-in hands every event to every frame; the game only the one
	-- registered for.)
	local redrawsBefore = redraws
	FireEvent("LFG_LIST_AVAILABILITY_UPDATE")
	check(redraws == redrawsBefore + 1, "and to draw its rows again when the game says what groups are on offer")
	FireEvent("ADDON_LOADED", "SomethingElse")
	check(#hooks == 1 and hooks[1].id == "LFGModern" and hooks[1].width > 0, "EllesmereUI's tracker is asked for one row slot, once")

	local slot = NewFrame("Frame")
	slot:Show()
	hooks[1].fn(slot, 902)
	check(QuestButton(slot) == nil, "a quest that is not a group quest gets no button there")
	hooks[1].fn(slot, 900)
	local ellesmereEye = QuestButton(slot)
	check(ellesmereEye ~= nil and ellesmereEye:IsShown() and ellesmereEye.questID == 900, "a group quest on EllesmereUI's tracker gets the button")
	local ellesmereSearches = count("Search")
	Click(ellesmereEye)
	check(count("Search") == ellesmereSearches + 1 and state.questID == 900, "clicking it searches for groups for that quest")
	-- The row is recycled for a plain quest, then for another group quest.
	hooks[1].fn(slot, 902)
	check(not ellesmereEye:IsShown(), "a row recycled for a plain quest loses the button")
	hooks[1].fn(slot, 901)
	check(ellesmereEye:IsShown() and ellesmereEye.questID == 901, "and gets the same one back for its next group quest")
	categories = { 2 }
	hooks[1].fn(slot, 901)
	check(not ellesmereEye:IsShown(), "no button when the Questing category is not on offer")
	categories = { 2, 116 }
	EllesmereUI = nil
end

-- Clicking it: search the Questing category, show only groups for this quest.
RESULTS[3] = { leaderName = "Quester", numMembers = 2, activityIDs = { 101 }, comment = "", questID = 900 }
visibleResults = { 1, 2, 3 }
local searchesBefore = count("Search")
Click(eye)
check(LFGModernFrame:IsShown() and search:IsVisible(), "clicking it opens the window on search results")
check(count("Search") == searchesBefore + 1 and last("Search").args[1] == 116, "and searches the Questing category")
check(search.CategoryName.text == "The Defias Brotherhood", "under the quest's name")
FireEvent("LFG_LIST_SEARCH_RESULTS_RECEIVED")
-- The player is in Wailing Caverns (activity 102). Result 3 is for the quest,
-- result 2 is listed for the zone, result 1 is neither.
check(#search.ScrollBox.rows == 2 and search.ScrollBox.rows[1].resultID == 3, "the group listed for that quest comes first")
check(search.ScrollBox.rows[2].resultID == 2, "then those listed for the zone you are in; the rest are left out")
check(search.ScrollBox.rows[1].ActivityName.text:find("The Defias Brotherhood", 1, true) == 1, "and the quest's row names the quest")
check(not search.StartGroupButton:IsShown(), "with a group to join, no Start a Group")
-- Nearby left ticked: every leader here is in another zone. The quest's own
-- group stays, and only the zone's other listings are narrowed.
Click(search.Nearby)
check(#search.ScrollBox.rows == 1 and search.ScrollBox.rows[1].resultID == 3, "nearby keeps a group for the quest wherever its leader is")
check(not search.StartGroupButton:IsShown(), "so Start a Group is not offered over it")
Click(search.Nearby)

-- A note that names the quest counts as a group for it.
RESULTS[1].comment = "need 2 for the defias brotherhood"
Click(search.RefreshButton)
FireEvent("LFG_LIST_SEARCH_RESULTS_RECEIVED")
check(#search.ScrollBox.rows == 3 and search.ScrollBox.rows[1].resultID == 1 and search.ScrollBox.rows[3].resultID == 2,
	"a listing whose note names the quest is shown, ahead of the zone's others")
RESULTS[1].comment = "lf dm"

-- Others are listed for the zone but nobody for the quest: they are shown, and
-- starting a group for the quest is still on offer.
visibleResults = { 1, 2 }
Click(search.RefreshButton)
FireEvent("LFG_LIST_SEARCH_RESULTS_RECEIVED")
check(#search.ScrollBox.rows == 1 and search.ScrollBox.rows[1].resultID == 2, "with nobody for the quest, the zone's listings are still shown")
check(search.StartGroupButton:IsShown(), "and Start a Group is offered beside them")
-- One of them then edits their note to name the quest.
RESULTS[1].comment = "the defias brotherhood, need dps"
FireEvent("LFG_LIST_SEARCH_RESULT_UPDATED", 1)
check(#search.ScrollBox.rows == 2 and search.ScrollBox.rows[1].resultID == 1, "a note edited to name the quest brings that listing in, at the top")
check(not search.StartGroupButton:IsShown(), "and there is then a group to join")
RESULTS[1].comment = "lf dm"

-- Nobody has a group up for it or in the zone: offer to start one.
visibleResults = { 1 }
Click(search.RefreshButton)
FireEvent("LFG_LIST_SEARCH_RESULTS_RECEIVED")
check(#search.ScrollBox.rows == 0 and search.StartGroupButton:IsShown(), "no groups for the quest: Start a Group is offered")
Click(search.StartGroupButton)
check(create:IsVisible() and create.CategoryName.text == "The Defias Brotherhood", "which opens the create screen for the quest")
check(state.selected[102] == true and state.selected[101] == nil, "with the zone you are standing in already ticked")
Click(create.PostButton)
local questListing = last("CreateListing").args[1]
-- The game has no quest groups for this quest (CanCreateQuestGroup is false),
-- and the server drops a listing that names one anyway.
check(questListing.questID == nil and questListing.activityIDs[1] == 102, "the listing goes up for the zone, without a quest the server would refuse")

Click(create.BackButton)
check(search:IsVisible(), "Back from a quest listing returns to the quest search")
Click(search.BackButton)
check(category:IsVisible() and state.questID == nil, "Back again leaves the quest behind")
visibleResults = { 1, 2 }
Click(category.CategoryButtons[1])
Click(category.FindGroupButton)
FireEvent("LFG_LIST_SEARCH_RESULTS_RECEIVED")
check(#search.ScrollBox.rows == 2, "an ordinary search is no longer narrowed to the quest")

---------------------------------------------------------------------------
-- Requests: whispers to a listed leader
---------------------------------------------------------------------------
local function Whisper(sender, message, guid)
	FireEvent("CHAT_MSG_WHISPER", message, sender, nil, nil, nil, nil, nil, nil, nil, nil, nil, guid)
end
categories = { 2 }
inGroup, isLeader = false, false
activeEntry = nil
visibleResults = { 1, 2 }
LFGModernFrame:Hide()

Whisper("Anna", "hello", "guid-anna")
check(ns.Requests.Count() == 0, "a whisper with no listing up is not a request")

-- Listed, window closed: the whisper is kept for when it opens.
activeEntry = { activityIDs = { 101 } }
local invitesBefore = count("InviteUnit")
Whisper("Anna", "inv pls, warrior tank", "guid-anna")
Whisper("Bob-OtherRealm", "healer lf group", nil)
check(ns.Requests.Count() == 2, "whispers while listed are kept with the window closed")

state.categoryID = 2
ns.Open("search")
check(search.RequestsButton:IsShown() and search.RequestsButton.text == "Requests (2)", "the search screen shows how many are waiting")
Click(search.RequestsButton)
check(requests:IsVisible() and #requests.ScrollBox.rows == 2, "which opens the list, one row each")
local bobRow, annaRow = requests.ScrollBox.rows[1], requests.ScrollBox.rows[2]
check(bobRow.Name.text == "Bob-OtherRealm" and annaRow.Name.text == "Anna", "newest first")
check(annaRow.Message == nil and annaRow.Level.text == "", "a row is one line: no message, and no level when that is not known")
GameTooltip.plainLines = nil
Fire(annaRow, "OnEnter")
local function tooltipHas(text)
	for _, line in ipairs(GameTooltip.plainLines or {}) do
		if line == text then
			return true
		end
	end
	return false
end
check(tooltipHas("\"inv pls, warrior tank\""), "what they said is in the tooltip")
check(annaRow.Roles.text:find("tank", 1, true) ~= nil and bobRow.Roles.text:find("heal", 1, true) ~= nil, "a role named in the whisper shows on the row straight away")
local function tooltipFact(label)
	for _, line in ipairs(GameTooltip.lines or {}) do
		if line.left == label then
			return line.right
		end
	end
	return nil
end
check(tooltipHas("<Click to look up level and location>") and tooltipHas("<Right click for options>"), "which says what clicking does")
check(requests.Columns[1].Label.text == "Name" and requests.Columns[2].Label.text == "Role"
	and requests.Columns[3].Label.text == "iLvl" and requests.Columns[4].Label.text == "Level",
	"the list has column headings, item level after role as on retail")
check(annaRow.ItemLevel.text == "", "a whisperer's item level is not known, so the column is empty for them")

-- Nobody has to ask: the player's next click in the game world looks up the
-- newest request, since a who search is only allowed during a click.
local whoBefore = count("SendWho")
Fire(WorldFrame, "OnMouseDown", "LeftButton")
check(count("SendWho") == whoBefore + 1 and last("SendWho").args[1] == "n-\"Bob\"", "the next click in the world looks up the newest request")
Fire(WorldFrame, "OnMouseDown", "LeftButton")
check(count("SendWho") == whoBefore + 1, "one search at a time: a second click straight after sends nothing")
whoResults, whoTotal = {}, 0
FireEvent("WHO_LIST_UPDATE")

-- A click on the row looks that player up there and then, unless a search has
-- only just gone out: the server would drop a second one.
local whoSent = count("SendWho")
Fire(annaRow, "OnClick", "LeftButton")
check(count("SendWho") == whoSent, "a click straight after another search sends nothing")
now = now + 10
Fire(annaRow, "OnClick", "LeftButton")
check(last("SendWho").args[1] == "n-\"Anna\"" and last("SetWhoToUi").args[1] == true, "clicking a request looks that player up by name")
-- The game asks for the Who list when results arrive. For a lookup of ours
-- that must not pop anything up or move the window off this screen.
local stockShows = count("BlizzardShow")
LFGVanilla_ShowFrame(3)
check(requests:IsVisible() and count("BlizzardShow") == stockShows, "the answer to a lookup opens no Who list: it updates in the background")
whoResults = { { fullName = "Anna", fullGuildName = "Night Shift", level = 21, raceStr = "Human", classStr = "Warrior", area = "Westfall", filename = "WARRIOR" } }
whoTotal = 1
FireEvent("WHO_LIST_UPDATE")
check(last("SetWhoToUi").args[1] == false, "and who results go back to chat afterwards")
annaRow = requests.ScrollBox.rows[2]
check(annaRow.Level.text == 21, "the row then shows their level")
GameTooltip.plainLines, GameTooltip.lines = nil, {}
Fire(annaRow, "OnEnter")
check(tooltipHas("Level 21 Human Warrior"), "and the tooltip their level, race and class")
check(tooltipFact("Zone") == "Westfall" and tooltipFact("Guild") == "Night Shift" and tooltipFact("Role") ~= nil, "with a labelled line for each thing known: zone, guild and the role they named")
check(not tooltipHas("<Click to look up level and location>"), "and no more offer to look them up")

-- Refresh does one thing per click, as the game blocks a second request made
-- in the same click: a lookup while someone needs one, otherwise a new search.
local refreshSearches, whoSearches = count("Search"), count("SendWho")
Click(requests.RefreshButton)
check(count("Search") == refreshSearches + 1 and count("SendWho") == whoSearches, "with everyone asked about, Refresh searches again and looks nobody up twice")
Whisper("Cara", "room?", nil)
now = now + 10
Click(requests.RefreshButton)
check(last("SendWho").args[1] == "n-\"Cara\"" and count("Search") == refreshSearches + 1, "with someone new, Refresh looks them up and sends no search in the same click")
whoResults, whoTotal = {}, 0
FireEvent("WHO_LIST_UPDATE")
ns.Requests.Remove("Cara")
requests:Refresh()
check(requests.Status.text == "", "and no empty-list message")

-- Anna whispers again while the list is open.
now = 1130
Whisper("Anna", "still looking?", "guid-anna")
check(#requests.ScrollBox.rows == 2 and requests.ScrollBox.rows[1].Name.text == "Anna", "a second whisper keeps one row and moves it up")
annaRow, bobRow = requests.ScrollBox.rows[1], requests.ScrollBox.rows[2]
check(bobRow.Status.text == "2m ago" and annaRow.Status.text == "", "an older request says how long ago")

-- Result 1 is a solo listing; make it Anna's so her level and role are known.
RESULTS[1].leaderName = "Anna"
requests:Refresh()
annaRow, bobRow = requests.ScrollBox.rows[1], requests.ScrollBox.rows[2]
check(annaRow.Roles.text:find("tank", 1, true) ~= nil, "a requester with their own listing shows their role")
check(bobRow.Level.text == "", "one with no listing who could not be looked up shows no level")
RESULTS[1].leaderName = "Tanky"

Click(annaRow.InviteButton)
check(count("InviteUnit") == invitesBefore + 1 and last("InviteUnit").args[1] == "Anna", "the Invite button invites that player")
check(ns.Requests.Count() == 2, "and keeps the request until they join")
check(requests.ScrollBox.rows[1].Status.text == "Invited", "marked as invited")
check(not requests.ScrollBox.rows[1].InviteButton:IsShown() and requests.ScrollBox.rows[2].InviteButton:IsShown(), "with the Invite button gone from that row only")

-- The game answers that the invite did not take: the row says why, and Invite
-- is offered again.
local invitesSent = count("InviteUnit")
FireEvent("CHAT_MSG_SYSTEM", "Bob is already in a group.")
check(requests.ScrollBox.rows[1].Status.text == "Invited", "the game's line about someone not invited changes nothing")
FireEvent("CHAT_MSG_SYSTEM", "Anna is already in a group.")
annaRow = requests.ScrollBox.rows[1]
check(annaRow.Status.text == "In a group", "an invite to someone already in a group says so")
check(annaRow.InviteButton:IsShown(), "and offers Invite again")
Click(annaRow.InviteButton)
FireEvent("CHAT_MSG_SYSTEM", "Anna declines your group invitation.")
check(requests.ScrollBox.rows[1].Status.text == "Declined", "an invite turned down says so")
Click(requests.ScrollBox.rows[1].InviteButton)
FireEvent("CHAT_MSG_SYSTEM", "Cannot find player 'Anna'.")
check(requests.ScrollBox.rows[1].Status.text == "Offline", "an invite to someone who has gone says so")
Click(requests.ScrollBox.rows[1].InviteButton)
check(count("InviteUnit") == invitesSent + 3 and requests.ScrollBox.rows[1].Status.text == "Invited", "inviting again reads Invited again")
bobRow = requests.ScrollBox.rows[2]

-- Everything else is on the right-click menu.
Fire(bobRow, "OnClick", "RightButton")
check(contextMenu.title == "Bob-OtherRealm" and #contextMenu.buttons == 3, "right-click offers message, invite and decline")
contextMenu.buttons[1].onClick()
check(last("SendTell") ~= nil and last("SendTell").args[1] == "Bob-OtherRealm", "Send Message opens a reply to them")
contextMenu.buttons[2].onClick()
check(last("InviteUnit").args[1] == "Bob-OtherRealm", "a player on another realm is invited by full name")

-- Anna accepts and joins.
inGroup, isLeader = true, true
groupMembers.Anna = true
FireEvent("GROUP_ROSTER_UPDATE")
check(#requests.ScrollBox.rows == 1 and requests.ScrollBox.rows[1].Name.text == "Bob-OtherRealm", "a player who joins leaves the list")
check(last("UnitSetRole") ~= nil and last("UnitSetRole").args[2] == "TANK", "and you take up the role you listed as: tank")
local setRoles = count("UnitSetRole")
FireEvent("GROUP_ROSTER_UPDATE")
check(count("UnitSetRole") == setRoles, "once only")

-- An ordinary member sees who asked but cannot invite, and is told why.
isLeader = false
requests:Refresh()
local memberRow = requests.ScrollBox.rows[1]
check(not memberRow.InviteButton:IsEnabled() and memberRow.InviteButton.reason == "Only the group leader can invite.",
	"a member's Invite button is greyed and says only the leader can invite")
isLeader = true
requests:Refresh()
check(requests.ScrollBox.rows[1].InviteButton:IsEnabled() and requests.ScrollBox.rows[1].InviteButton.reason == nil, "the leader's is not")

-- In a group you do not lead, you cannot invite.
isLeader = false
FireEvent("PARTY_LEADER_CHANGED")
check(not requests.ScrollBox.rows[1].InviteButton:IsEnabled(), "Invite is off when you are not the leader")
isLeader = true
FireEvent("PARTY_LEADER_CHANGED")
check(requests.ScrollBox.rows[1].InviteButton:IsEnabled(), "and back on when you are")

Click(requests.ScrollBox.rows[1].DeclineButton)
check(ns.Requests.Count() == 0 and #requests.ScrollBox.rows == 0, "the cross clears the request")
check(requests.Status.text:find("No requests yet", 1, true) == 1, "and the list says it is empty")
check(requests.ClassRoles:IsShown() and #requests.ClassRoles.Icons == 5 and not requests.RoleCounts[1]:IsShown(), "in a party the header draws the group member by member, as search results do")
Click(requests.FindPlayersButton)
check(search:IsVisible() and not search.RequestsButton:IsShown(), "Find Players goes to search, with no Requests button left")

-- Unlist from your group.
UI.ShowPanel("requests")
local removalsBefore = count("RemoveListing")
Click(requests.UnlistButton)
check(count("RemoveListing") == removalsBefore + 1 and state.submitted, "Unlist My Group removes the listing")
state.submitted = false
UI.ShowPanel("search")

-- Taking the listing down clears whatever is waiting.
Whisper("Dana", "room for one more?", nil)
check(search.RequestsButton:IsShown() and search.RequestsButton.text == "Requests (1)", "a new request shows on the search screen straight away")
activeEntry = nil
FireEvent("LFG_LIST_ACTIVE_ENTRY_UPDATE")
check(ns.Requests.Count() == 0 and not search.RequestsButton:IsShown(), "unlisting clears the requests")
check(not UI.eye:IsShown() and UI.eye.anim == nil, "and the eye goes still")
check(LFGWhoListFrame.listening == false, "Blizzard's Who list is not listening, so who results cannot pop its window up")
inGroup, isLeader = false, false

---------------------------------------------------------------------------
-- Side tabs and the Who list
---------------------------------------------------------------------------
local who = UI.panels.who
local groupsTab, whoTab = UI.tabs[1], UI.tabs[2]
check(#UI.tabs == 2 and groupsTab.checked and not whoTab.checked, "two side tabs, with the group screens' one lit")
check(search:IsVisible(), "(on the search screen)")

Fire(whoTab, "OnMouseUp", "LeftButton", true)
check(who:IsVisible() and whoTab.checked and not groupsTab.checked, "the Who tab shows the Who list and lights up")
check(last("SetWhoToUi").args[1] == true, "who results are sent to the window, not to chat")
check(who.Totals.text == "" and who.Status.text == "" and not who.MessageButton:IsEnabled(), "empty until a search is made")

who.SearchBox.text = "priest"
Click(who.SearchButton)
check(last("SendWho").args[1] == "priest", "Search sends what was typed, as /who would")
whoResults = {
	{ fullName = "Zed", fullGuildName = "Night Shift", level = 24, raceStr = "Dwarf", classStr = "Priest", area = "Redridge Mountains", filename = "PRIEST" },
	{ fullName = "Yara", fullGuildName = "", level = 25, raceStr = "Human", classStr = "Priest", area = "Duskwood" },
}
whoTotal = 60
FireEvent("WHO_LIST_UPDATE")
check(#who.ScrollBox.rows == 2 and who.ScrollBox.rows[1].Name.text == "Zed" and who.ScrollBox.rows[1].Zone.text == "Redridge Mountains", "the results are listed with level, class and zone")
check(who.Totals.text == "60 Players Total  (50 shown)", "with how many matched and how many were sent")

Fire(who.ScrollBox.rows[1], "OnClick", "LeftButton")
check(who.selected == "Zed" and who.ScrollBox.rows[1].Selected:IsShown() and who.MessageButton:IsEnabled(), "clicking a player selects them")
Click(who.MessageButton)
check(last("SendTell").args[1] == "Zed", "Send Message whispers them")
Click(who.InviteButton)
check(last("InviteUnit").args[1] == "Zed", "Group Invite invites them")
Fire(who.ScrollBox.rows[2], "OnClick", "RightButton")
check(last("PlayerMenu").args[1] == "Yara" and who.selected == "Yara", "right-click opens the game's player menu for them")

whoResults, whoTotal = {}, 0
FireEvent("WHO_LIST_UPDATE")
check(#who.ScrollBox.rows == 0 and who.Status.text == "No results found." and who.selected == nil, "a search that finds nobody says so")

Fire(groupsTab, "OnMouseUp", "LeftButton", true)
check(search:IsVisible() and groupsTab.checked and not whoTab.checked, "the first tab goes back to the group screen that was up")
check(last("SetWhoToUi").args[1] == false, "and who results go back to chat")
Fire(whoTab, "OnMouseUp", "LeftButton", false)
check(search:IsVisible(), "letting go off the tab does nothing")

-- Who results the player asked for some other way (a /who too long for chat)
-- have nowhere to go now Blizzard's list is not listening: ours opens.
whoResults = { { fullName = "Zed", level = 20, raceStr = "Human", classStr = "Mage", area = "Elwynn", filename = "MAGE" } }
whoTotal = 1
FireEvent("WHO_LIST_UPDATE")
check(who:IsVisible() and #who.ScrollBox.rows == 1, "who results that are not a lookup of ours open our Who screen")

---------------------------------------------------------------------------
-- Sign-up messages
---------------------------------------------------------------------------
-- A message from another player's copy of the addon arriving.
local function Receive(sender, text, channel)
	FireEvent("CHAT_MSG_ADDON", "LFGModern", text, channel or "WHISPER", sender)
end

do
	local Comm = ns.Comm
	FireEvent("PLAYER_LOGIN")
	check(count("RegisterPrefix") >= 1 and last("RegisterPrefix").args[1] == "LFGModern", "the addon asks the game for its messages")
	-- A ping that is heard is answered with a pong, so the pongs sent count
	-- the pings heard.
	local got = setmetatable({}, { __len = function()
		local pongs = 0
		for _, call in ipairs(calls) do
			if call.name == "AddonMessage" and call.args[2]:find("^1\tPONG") then
				pongs = pongs + 1
			end
		end
		return pongs
	end })
	check(Comm.Send("Anna", "PING", {}) and last("AddonMessage").args[1] == "LFGModern" and last("AddonMessage").args[2] == "1\tPING"
		and last("AddonMessage").args[3] == "WHISPER" and last("AddonMessage").args[4] == "Anna", "a ping goes out as a hidden whisper to one player")
	local sent = count("AddonMessage")
	check(not Comm.Send("", "PING", {}) and not Comm.Send("Anna", "DANCE", {}) and count("AddonMessage") == sent,
		"nothing is sent to nobody, or that does not encode")
	Receive("Anna-Realm", "1\tPING")
	check(#got == 1 and last("AddonMessage").args[4] == "Anna-Realm", "a ping that arrives is heard, and answered to its sender")
	Receive("Anna-Realm", "1\tPING")
	Receive("Anna-Realm", "1\tPING")
	check(#got == 3, "a few in quick succession are all heard: someone changing their mind in a hurry")
	Receive("Anna-Realm", "1\tPING")
	Receive("anna", "1\tPING")
	check(#got == 3, "but a flood is dropped, however the name is written")
	now = now + 3
	Receive("Anna-Realm", "1\tPING")
	check(#got == 4, "and after a pause they are heard again")
	now = now + 3
	Receive("Anna-Realm", "1\tPING", "PARTY")
	FireEvent("CHAT_MSG_ADDON", "OtherAddon", "1\tPING", "WHISPER", "Anna-Realm")
	Receive(UnitName("player"), "1\tPING")
	ignored["Bob"] = true
	Receive("Bob", "1\tPING")
	Receive("Cara", "1\tDANCE")
	check(#got == 4, "other channels, other addons, yourself, ignored players and rubbish are all dropped")
	ignored["Bob"] = nil
	check(Comm.SameName("Anna-Realm", "anna") and not Comm.SameName("Anna", "Hanna") and not Comm.SameName(nil, nil),
		"names match without realm or capitals")
	check(Comm.SameName("Foxy Fo", "foxy fo") and not Comm.SameName("Foxy Fo", "Foxy"), "a first name and surname are one name")

	-- A message to someone who has logged off makes the game say so in chat.
	-- The player did not whisper anyone, so that line is kept from them.
	local hide = chatFilters.CHAT_MSG_SYSTEM
	check(type(hide) == "function", "the game's chat is asked to let us filter system lines")
	Comm.Send("Foxy Fo", "PING", {})
	check(hide(nil, "CHAT_MSG_SYSTEM", "No player named 'Foxy Fo' is currently playing.") == true, "the 'no player named' line for someone just messaged is hidden")
	check(not hide(nil, "CHAT_MSG_SYSTEM", "No player named 'Someone Else' is currently playing."), "but not for a name the player whispered themselves")
	check(not hide(nil, "CHAT_MSG_SYSTEM", "Foxy Fo has come online."), "nor any other line about them")
	now = now + 6
	check(not hide(nil, "CHAT_MSG_SYSTEM", "No player named 'Foxy Fo' is currently playing."), "and only for a few seconds after the message")
end

---------------------------------------------------------------------------
-- Options
---------------------------------------------------------------------------
do
	local printed = {}
	local realPrint = print
	print = function(...) printed[#printed + 1] = table.concat({ ... }, " ") end

	-- No options pages on this client: the command changes the setting.
	LFGModernDB = nil
	SlashCmdList.LFGMODERN("options")
	check(ns.Options.Get("oneClickSignUp") == true and #printed == 1, "without options pages, /lfgmodern options turns the setting on and says so")
	SlashCmdList.LFGMODERN("options")
	check(ns.Options.Get("oneClickSignUp") == false, "and off again")

	-- With them: one page, made once, opened by the command.
	local pages, boxes, opened = {}, {}, {}
	Settings = {
		RegisterVerticalLayoutCategory = function(name)
			pages[#pages + 1] = name
			return { GetID = function() return 77 end }
		end,
		RegisterProxySetting = function(_, variable, _, name, _, get, set) return { variable = variable, name = name, get = get, set = set } end,
		CreateCheckbox = function(_, setting, tooltip) boxes[#boxes + 1] = { setting = setting, tooltip = tooltip } end,
		RegisterAddOnCategory = record("RegisterAddOnCategory"),
		OpenToCategory = function(id) opened[#opened + 1] = id end,
	}
	FireEvent("ADDON_LOADED", "Blizzard_Settings")
	FireEvent("ADDON_LOADED", "SomethingElse")
	check(#pages == 1 and pages[1] == "LFGModern" and count("RegisterAddOnCategory") == 1, "the options page is made once")
	check(#boxes == 3 and boxes[1].setting.name == "Sign up with one click" and boxes[1].tooltip ~= nil, "with the one-click tick box on it")
	check(boxes[3].setting.name == "Remove players Auto Accept invited at the wrong level" and boxes[3].tooltip ~= nil,
		"and one for removing players Auto Accept invited at the wrong level")
	check(boxes[2] ~= nil and boxes[2].setting.name == "Accept invites from groups I signed up to" and boxes[2].tooltip ~= nil, "and the one for accepting invites")
	check(ns.Options.Get("autoAcceptInvites") == false and boxes[2].setting.get() == false, "which starts off")
	boxes[2].setting.set(true)
	check(ns.Options.Get("autoAcceptInvites") == true and boxes[2].setting.get() == true, "and saves and reads its setting")
	boxes[2].setting.set(false)
	local said = #printed
	SlashCmdList.LFGMODERN("autoaccept")
	check(ns.Options.Get("autoAcceptInvites") == true and #printed == said + 1, "/lfgmodern autoaccept turns it on and says so")
	SlashCmdList.LFGMODERN("autoaccept")
	check(ns.Options.Get("autoAcceptInvites") == false, "and off again")

	-- /lfgmodern test: made-up requests, to try the list without real players.
	local before = ns.Requests.Count()
	activeEntry = nil
	said = #printed
	SlashCmdList.LFGMODERN("test")
	check(ns.Requests.Count() == before and #printed == said + 1, "/lfgmodern test with nothing listed adds nothing and says why")
	activeEntry = { activityIDs = { 101 } }
	FireEvent("LFG_LIST_ACTIVE_ENTRY_UPDATE", true)
	before = ns.Requests.Count()
	local invitesBeforeTest = count("InviteUnit")
	SlashCmdList.LFGMODERN("test 6")
	check(ns.Requests.Count() == before + 6, "/lfgmodern test 6 adds six requests (" .. (ns.Requests.Count() - before) .. ")")
	local signUps, whispers, withItemLevel = 0, 0, 0
	-- A digit in each name: no character can be called that, so nothing the
	-- list does with a made-up row can reach a real player.
	for _, name in ipairs({ "Test 1", "Test 2", "Test 3", "Test 4", "Test 5", "Test 6" }) do
		local request = ns.Requests.Get(name)
		if request and request.signUp then
			signUps = signUps + 1
			withItemLevel = withItemLevel + (request.signUp.itemLevel and 1 or 0)
		elseif request then
			whispers = whispers + 1
		end
	end
	check(signUps > 0 and whispers > 0 and signUps + whispers == 6, "a mix of sign-ups and whispers, under names nobody has")
	check(withItemLevel == signUps, "the sign-ups carry an item level")
	check(count("InviteUnit") == invitesBeforeTest, "with Auto Accept off, nobody is invited")
	SlashCmdList.LFGMODERN("test 500")
	check(ns.Requests.Count() <= before + 40, "however many are asked for, no more than forty")
	activeEntry = nil
	FireEvent("LFG_LIST_ACTIVE_ENTRY_UPDATE", false)
	check(ns.Requests.Count() == 0, "and they go with the listing, like any other request")
	boxes[1].setting.set(true)
	check(ns.Options.Get("oneClickSignUp") == true and boxes[1].setting.get() == true, "which saves and reads the setting")
	boxes[1].setting.set(false)
	SlashCmdList.LFGMODERN("options")
	check(#opened == 1 and opened[1] == 77 and ns.Options.Get("oneClickSignUp") == false, "and /lfgmodern options opens the page, changing nothing")

	print = realPrint
	LFGModernDB = nil
	Settings = nil
end

---------------------------------------------------------------------------
-- Signing up to a group whose leader has the addon too
---------------------------------------------------------------------------
do
	local function RunTimers()
		local due = timers
		timers = {}
		for _, callback in ipairs(due) do
			callback()
		end
	end
	local function Row(resultID)
		for _, row in ipairs(search.ScrollBox.rows) do
			if row.resultID == resultID then
				return row
			end
		end
	end
	local function Sent() return last("AddonMessage").args[2], last("AddonMessage").args[4] end
	local button = search.MessageButton

	-- A paladin for this part: a class that can play every role, so any of
	-- the sign-up window's tick boxes can be ticked.
	local realClass = UnitClass
	UnitClass = function() return "Paladin", "PALADIN" end
	RAID_CLASS_COLORS.PALADIN = { r = 1, g = 1, b = 1 }

	-- Forever's names are a first name and a surname.
	RESULTS[2].leaderName = "Foxy Fo"
	LFGModernDB = nil
	activeEntry = nil
	state.categoryID, state.selectedResult = 2, nil
	visibleResults = { 1, 2 }
	ns.Open("search")
	FireEvent("LFG_LIST_SEARCH_RESULTS_RECEIVED")
	RunTimers()
	now = now + 400

	-- Selecting a listing asks its leader's copy, without a word in chat.
	local tells = count("SendTell")
	Click(Row(2))
	local text, target = Sent()
	check(text == "1\tPING" and target == "Foxy Fo", "selecting a listing quietly asks its leader's copy of the addon")
	check(button.text == "Send Message", "until it answers the button is Send Message, as ever")
	Receive("Foxy Fo-Realm", "1\tPONG\t1")
	check(button.text == "Sign Up" and button:IsEnabled(), "a leader with the addon and a listing can be signed up to")

	-- The dialog: roles and a note.
	Click(button)
	local dialog = UI.signUp
	check(dialog ~= nil and dialog:IsShown() and dialog.Leader.text == "Foxy Fo", "Sign Up asks for roles and a note first")
	check(dialog.RoleChecks[1]:GetChecked() and not dialog.RoleChecks[2]:GetChecked() and dialog.ConfirmButton:IsEnabled(),
		"starting from the roles saved for listing")
	Click(dialog.RoleChecks[1])
	check(not dialog.ConfirmButton:IsEnabled(), "with no role ticked there is nothing to sign up as")
	local sentBefore = count("AddonMessage")
	Click(dialog.CancelButton)
	check(not dialog:IsShown() and count("AddonMessage") == sentBefore and button.text == "Sign Up", "Cancel sends nothing")
	Click(button)
	Click(dialog.RoleChecks[1])
	Click(dialog.RoleChecks[2])
	dialog.Note:SetText("can |cffff0000heal|r")
	Click(dialog.ConfirmButton)
	text, target = Sent()
	check(text == "1\tAPPLY\tPALADIN\t20\tH\tWailing Caverns\tcan cffff0000healr" and target == "Foxy Fo",
		"signing up sends class, level, roles, zone and the note, with colour codes defused")
	check(not dialog:IsShown() and LFGModernDB.options.signUpRoles.healer == true and not LFGModernDB.options.signUpRoles.tank,
		"and remembers the roles for next time")
	check(Row(2).Comment.text == "Applied" and button.text == "Cancel Sign Up", "the listing then reads Applied, and the button cancels")
	check(count("SendTell") == tells, "all without a whisper")

	-- The leader answers.
	Receive("Foxy Fo", "1\tSTATUS\tinvited")
	check(Row(2).Comment.text == "Invited" and button.text == "Sign Up", "an invite shows on the listing, and signing up again is open should it not arrive")
	now = now + 301
	RunTimers()
	check(Row(2).Comment.text ~= "Invited", "and clears after five minutes")

	-- Declined, with one click this time.
	Click(Row(2))
	Click(Row(2))
	now = now + 1
	Receive("Foxy Fo", "1\tPONG\t1")
	ns.Options.Set("oneClickSignUp", true)
	Click(button)
	text = Sent()
	check(not dialog:IsShown() and text == "1\tAPPLY\tPALADIN\t20\tH\tWailing Caverns\t", "with one click on, Sign Up sends the roles last used and no note")
	Receive("Foxy Fo", "1\tSTATUS\tdeclined")
	check(Row(2).Comment.text == "Declined" and button.text == "Send Message", "a decline shows too")
	ns.Options.Set("oneClickSignUp", false)

	-- Cancelling.
	now = now + 301
	RunTimers()
	Click(Row(2))
	Click(Row(2))
	now = now + 1
	Receive("Foxy Fo", "1\tPONG\t1")
	Click(button)
	Click(dialog.ConfirmButton)
	check(button.text == "Cancel Sign Up", "signed up again")
	Click(button)
	text, target = Sent()
	check(text == "1\tCANCEL" and target == "Foxy Fo" and button.text == "Sign Up" and Row(2).Comment.text ~= "Applied", "Cancel Sign Up tells the leader and clears it")

	-- The window belongs to the listing it was opened for.
	Click(button)
	check(dialog:IsShown(), "the window is open for Foxy Fo")
	Click(Row(1))
	check(not dialog:IsShown(), "selecting another listing closes the sign-up window")
	-- A listing of one: a leader who has only just listed reads the same as a
	-- lone player looking, so it is asked like any other.
	text, target = Sent()
	check(text == "1\tPING" and target == "Tanky" and button.text == "Send Message", "a listing of one is asked too")
	Receive("Tanky", "1\tPONG\t1")
	check(button.text == "Sign Up", "and can be signed up to when its copy answers")
	Click(Row(2))
	Click(button)
	check(dialog:IsShown(), "open again")
	search:Hide()
	check(not dialog:IsShown(), "leaving the screen closes it too")
	search:Show()

	-- A listing that ends while signed up.
	Click(button)
	Click(dialog.ConfirmButton)
	now = now + 3
	Receive("Foxy Fo", "1\tSTATUS\tgone")
	check(Row(2).Comment.text ~= "Applied" and button.text == "Send Message", "a listing that ends takes the sign-up with it")
	Click(Row(2))
	Click(Row(2))
	text, target = Sent()
	check(text == "1\tPING" and target == "Foxy Fo", "and the next look at that leader asks afresh")
	now = now + 1
	Receive("Foxy Fo", "1\tPONG\t1")
	check(button.text == "Sign Up", "so a listing put straight back up can be signed up to")

	-- A decline lasts as long as the listing it was about, and no longer.
	Click(button)
	Click(dialog.ConfirmButton)
	now = now + 3
	Receive("Foxy Fo", "1\tSTATUS\tdeclined")
	check(Row(2).Comment.text == "Declined" and button.text == "Send Message", "declined: nothing more to ask of this listing")
	now = now + 3
	Receive("Foxy Fo", "1\tSTATUS\tgone")
	check(Row(2).Comment.text ~= "Declined", "when the listing that declined you ends, so does the decline")
	Click(Row(2))
	Click(Row(2))
	now = now + 1
	Receive("Foxy Fo", "1\tPONG\t1")
	check(button.text == "Sign Up", "and the leader's next listing can be signed up to")

	-- Joining a group withdraws what is still waiting.
	Click(button)
	Click(dialog.ConfirmButton)
	check(button.text == "Cancel Sign Up", "signed up, then invited elsewhere")
	inGroup = true
	FireEvent("GROUP_ROSTER_UPDATE")
	text, target = Sent()
	check(text == "1\tCANCEL" and target == "Foxy Fo" and Row(2).Comment.text ~= "Applied" and button.text == "Send Message",
		"joining a group withdraws the sign-up, and in a group there is nothing to sign up to")
	inGroup = false
	FireEvent("GROUP_ROSTER_UPDATE")

	-- The game asks for a role again on its invite window. For an invite from
	-- a leader signed up to, the roles signed up as are already ticked there.
	local function RoleButton()
		local roleButton = CreateFrame("Button")
		roleButton.checkButton = CreateFrame("CheckButton")
		roleButton.checkButton:SetEnabled(true)
		return roleButton
	end
	LFGInvitePopupRoleButtonTank, LFGInvitePopupRoleButtonHealer, LFGInvitePopupRoleButtonDPS = RoleButton(), RoleButton(), RoleButton()
	LFGInvitePopup = { allowMultipleRoles = true }
	LFGInvitePopup_UpdateAcceptButton = record("UpdateAcceptButton")
	-- The game's own: one role open means it is ticked, otherwise none are.
	LFGInvitePopup_Update = function()
		LFGInvitePopupRoleButtonTank.checkButton:SetChecked(false)
		LFGInvitePopupRoleButtonHealer.checkButton:SetChecked(false)
		LFGInvitePopupRoleButtonDPS.checkButton:SetChecked(false)
	end
	UI.InstallInviteRoles()
	local function Ticked()
		return (LFGInvitePopupRoleButtonTank.checkButton:GetChecked() and "T" or "")
			.. (LFGInvitePopupRoleButtonHealer.checkButton:GetChecked() and "H" or "")
			.. (LFGInvitePopupRoleButtonDPS.checkButton:GetChecked() and "D" or "")
	end
	LFGInvitePopup_Update("Foxy Fo", true, true, true, true)
	check(Ticked() == "", "an invite from someone not signed up to is left as the game shows it")
	Click(Row(2))
	Click(Row(2))
	Click(button)
	Click(dialog.RoleChecks[3])
	Click(dialog.ConfirmButton)
	check(last("AddonMessage").args[2]:find("\tHD\t", 1, true) ~= nil, "signed up as healer and damage")
	local accepts = count("UpdateAcceptButton")
	LFGInvitePopup_Update("|cff00ff00Foxy Fo|r", true, true, true, true)
	check(Ticked() == "HD" and count("UpdateAcceptButton") == accepts + 1, "the game's invite window comes with the signed-up roles ticked, ready to accept")
	LFGInvitePopupRoleButtonHealer.checkButton:SetEnabled(false)
	LFGInvitePopup_Update("Foxy Fo", true, false, true, true)
	check(Ticked() == "D", "a role the group has no room for is not ticked")
	LFGInvitePopupRoleButtonHealer.checkButton:SetEnabled(true)
	LFGInvitePopup.allowMultipleRoles = false
	LFGInvitePopup_Update("Foxy Fo", true, true, true, false)
	check(Ticked() == "", "where only one role may be taken and two were offered, the choice is left to the player")
	LFGInvitePopup_Update("Stranger", true, true, true, true)
	check(Ticked() == "", "and another player's invite is untouched")

	-- With the option on, that invite is accepted too, as the roles ticked.
	AcceptGroup = record("AcceptGroup")
	StaticPopupSpecial_Hide = record("PopupHide")
	local realPrint, said = print, {}
	print = function(...) said[#said + 1] = table.concat({ ... }, " ") end
	LFGInvitePopup.allowMultipleRoles = true
	LFGInvitePopup_Update("Foxy Fo", true, true, true, true)
	check(count("AcceptGroup") == 0, "an invite is not accepted for the player unless they asked for that")
	ns.Options.Set("autoAcceptInvites", true)
	LFGInvitePopup_Update("Stranger", true, true, true, true)
	check(count("AcceptGroup") == 0, "nor, when they did, one from someone not signed up to")
	LFGInvitePopup_Update("Foxy Fo", true, true, true, false)
	check(count("AcceptGroup") == 0, "nor one where the role is still to be chosen")
	LFGInvitePopup_Update("Foxy Fo", true, true, true, true, true)
	check(count("AcceptGroup") == 0, "nor one that comes with a quest session to agree to")
	LFGInvitePopup_Update("Foxy Fo", true, true, true, true)
	local accepted = last("AcceptGroup")
	check(count("AcceptGroup") == 1 and accepted.args[1] == false and accepted.args[2] == true and accepted.args[3] == true,
		"an invite from the leader signed up to is accepted, as the roles signed up with")
	check(#said == 1 and said[1]:find("Foxy Fo", 1, true) ~= nil, "and chat says whose")
	check(count("PopupHide") == 0, "the game's window stays until the invite has taken")
	inGroup = true
	FireEvent("GROUP_ROSTER_UPDATE")
	check(count("PopupHide") == 1 and last("PopupHide").args[1] == LFGInvitePopup, "and closes once in the group")
	FireEvent("GROUP_ROSTER_UPDATE")
	check(count("PopupHide") == 1, "once")
	text, target = Sent()
	check(text == "1\tCANCEL" and target == "Foxy Fo", "the sign-up it came of is withdrawn, as on joining any group")
	inGroup = false
	FireEvent("GROUP_ROSTER_UPDATE")
	ns.Options.Set("autoAcceptInvites", false)
	print = realPrint
	dialog.RoleChecks[3]:SetChecked(false)
	ns.Options.Set("signUpRoles", { healer = true })

	-- A leader without the addon: nothing changes for them or for you.
	now = now + 301
	Click(Row(2))
	Click(Row(2))
	text, target = Sent()
	check(text == "1\tPING" and target == "Foxy Fo", "a leader not heard from lately is asked")
	now = now + 4
	RunTimers()
	check(button.text == "Send Message", "no answer: the button stays Send Message")
	Click(button)
	check(count("SendTell") == tells + 1 and last("SendTell").args[1] == "Foxy Fo", "and whispers, exactly as before")

	-- Nobody can make it look otherwise.
	Receive("Stranger", "1\tSTATUS\tinvited")
	Receive("Foxy Fo", "1\tSTATUS\tinvited")
	check(Row(1).Comment.text ~= "Invited" and Row(2).Comment.text ~= "Invited", "a status from someone never signed up to shows nowhere")
	Receive("Tanky", "1\tPONG\t1")
	Click(Row(1))
	check(button.text ~= "Sign Up", "and an answer nobody asked for is not believed")
	Click(Row(2))

	-- A leader whose answer is slow (a loading screen, a busy server) still
	-- has the addon: the answer counts when it comes.
	check(button.text == "Send Message", "still Send Message while unanswered")
	Receive("Foxy Fo", "1\tPONG\t1")
	check(button.text == "Sign Up", "a slow answer still turns the button to Sign Up")

	-- A sign-up that cannot be sent says so; it is not dropped in silence.
	Click(button)
	now = now + 400
	local realPrint, said = print, {}
	print = function(...) said[#said + 1] = table.concat({ ... }, " ") end
	local sentBefore = count("AddonMessage")
	Click(dialog.ConfirmButton)
	text, target = Sent()
	check(#said == 1 and said[1]:find("Foxy Fo", 1, true) ~= nil, "a sign-up written after the leader's answer went stale tells the player it was not sent")
	check(count("AddonMessage") == sentBefore + 1 and text == "1\tPING" and target == "Foxy Fo", "and asks the leader afresh")
	print = realPrint
	now = now + 70
	state.selectedResult = nil
	UnitClass = realClass
end

---------------------------------------------------------------------------
-- Sign-ups arriving for your own listing
---------------------------------------------------------------------------
do
	local function Sent() return last("AddonMessage").args[2], last("AddonMessage").args[4] end
	local function RequestRow(name)
		for _, row in ipairs(requests.ScrollBox.rows) do
			if row.requestName == name then
				return row
			end
		end
	end
	now = now + 10

	-- Not listed: a ping says so, and a sign-up goes nowhere.
	activeEntry = nil
	Receive("Finn Fo", "1\tPING")
	local text, target = Sent()
	check(text == "1\tPONG\t0" and target == "Finn Fo", "with no listing, a ping is answered 'not listed'")
	Receive("Finn Fo", "1\tAPPLY\tPRIEST\t30\tH\tDuskwood\thello")
	text, target = Sent()
	check(ns.Requests.Count() == 0 and text == "1\tSTATUS\tgone" and target == "Finn Fo",
		"and a sign-up to nothing is not listed: their copy is told there is no listing")

	-- Listed.
	now = now + 3
	activeEntry = { activityIDs = { 101 } }
	FireEvent("LFG_LIST_ACTIVE_ENTRY_UPDATE", true)
	Receive("Finn Fo", "1\tPING")
	text, target = Sent()
	check(text == "1\tPONG\t1" and target == "Finn Fo", "listed, a ping is answered 'listed'")
	local whoSearches = count("SendWho")
	Receive("Finn Fo", "1\tAPPLY\tPRIEST\t30\tH\tDuskwood\thello |cffff0000x|r |Hitem:1|h[y]|h\t187")
	check(ns.Requests.Count() == 1, "a sign-up is a request")
	ns.Open("requests")
	local finn = RequestRow("Finn Fo")
	check(finn ~= nil and finn.SignUpMark:IsShown() and finn.Level.text == 30 and finn.Roles.text:find("heal", 1, true) ~= nil,
		"on the list at once with its mark, level and role")
	check(finn.ItemLevel.text == 187, "and the item level their copy of the addon sent")
	local linesBefore = #(GameTooltip.plainLines or {})
	Fire(finn, "OnEnter")
	local sawNote, sawLink, sawLookup = false, false, false
	for index = linesBefore + 1, #GameTooltip.plainLines do
		local shown = tostring(GameTooltip.plainLines[index])
		sawNote = sawNote or shown:find("hello", 1, true) ~= nil
		sawLink = sawLink or shown:find("|", 1, true) ~= nil and shown:find("hello", 1, true) ~= nil
		sawLookup = sawLookup or shown:find("look up", 1, true) ~= nil
	end
	check(sawNote and not sawLink, "its tooltip shows the note as plain text, links and colours defused")
	check(not sawLookup and count("SendWho") == whoSearches, "and there is nothing to look up")
	Fire(finn, "OnLeave")

	-- A whisperer beside them has no mark.
	Whisper("Hal", "inv pls", nil)
	check(RequestRow("Hal") ~= nil and not RequestRow("Hal").SignUpMark:IsShown(), "a whisperer's row has no sign-up mark")

	-- Invite and decline tell the applicant; a whisperer is told nothing.
	local invites = count("InviteUnit")
	Click(RequestRow("Finn Fo").InviteButton)
	text, target = Sent()
	check(count("InviteUnit") == invites + 1 and last("InviteUnit").args[1] == "Finn Fo" and text == "1\tSTATUS\tinvited" and target == "Finn Fo",
		"Invite invites, and tells their copy so")
	Receive("Gus", "1\tAPPLY\tWARRIOR\t20\tTD\tWestfall\t")
	Click(RequestRow("Gus").DeclineButton)
	text, target = Sent()
	check(text == "1\tSTATUS\tdeclined" and target == "Gus" and RequestRow("Gus") == nil, "Decline tells them and clears the row")
	-- Their copy cannot put them back, or ring the bell again.
	now = now + 3
	local sounds = count("PlaySound")
	Receive("Gus", "1\tAPPLY\tWARRIOR\t20\tTD\tWestfall\t")
	text, target = Sent()
	check(RequestRow("Gus") == nil and count("PlaySound") == sounds and text == "1\tSTATUS\tdeclined" and target == "Gus",
		"someone declined who signs up again is told no again, with no row and no sound")
	local sentBefore = count("AddonMessage")
	Click(RequestRow("Hal").DeclineButton)
	check(count("AddonMessage") == sentBefore and RequestRow("Hal") == nil, "declining a whisperer sends nothing to anyone")

	-- The applicant cancels.
	Receive("Finn Fo", "1\tCANCEL")
	check(RequestRow("Finn Fo") == nil, "a cancelled sign-up leaves the list")
	Whisper("Ida", "inv", nil)
	Receive("Ida", "1\tCANCEL")
	check(RequestRow("Ida") ~= nil, "but a cancel cannot remove someone who only whispered")
	Receive("Ida", "1\tAPPLY\tPRIEST\t30\tH\tDuskwood\t")
	check(RequestRow("Ida").SignUpMark:IsShown(), "a whisperer who then signs up gets the mark")
	now = now + 3
	Receive("Ida", "1\tCANCEL")
	check(RequestRow("Ida") ~= nil and not RequestRow("Ida").SignUpMark:IsShown(), "and withdrawing the sign-up leaves their whisper on the list")

	-- The listing ends: sign-ups and those declined are told, whisperers are not.
	Receive("Jo", "1\tAPPLY\tPRIEST\t30\tH\tDuskwood\t")
	local callsBefore = #calls
	activeEntry = nil
	FireEvent("LFG_LIST_ACTIVE_ENTRY_UPDATE", false)
	local told = {}
	for index = callsBefore + 1, #calls do
		if calls[index].name == "AddonMessage" then
			told[#told + 1] = calls[index].args[4] .. ":" .. calls[index].args[2]
		end
	end
	table.sort(told)
	check(table.concat(told, " ") == "Gus:1\tSTATUS\tgone Jo:1\tSTATUS\tgone",
		"when the listing ends, those who signed up and those it declined are told, and nobody else (" .. table.concat(told, " ") .. ")")
	check(ns.Requests.Count() == 0, "and the list is cleared")

	-- A new listing is a new chance for someone declined on the last.
	now = now + 3
	activeEntry = { activityIDs = { 101 } }
	FireEvent("LFG_LIST_ACTIVE_ENTRY_UPDATE", true)
	Receive("Gus", "1\tAPPLY\tWARRIOR\t20\tTD\tWestfall\t")
	check(ns.Requests.Get("Gus") ~= nil and ns.Requests.Get("Gus").signUp ~= nil, "on the next listing, someone declined before can sign up")

	-- Auto Accept, as on retail's create screen: a sign-up is invited as it
	-- arrives, without the leader's click.
	local create = UI.panels.create
	check(create.AutoAccept ~= nil and create.AutoAccept.Label.text == "Auto Accept", "the create screen has an Auto Accept tick box")
	local invites = count("InviteUnit")
	check(count("InviteUnit") == invites and ns.Requests.Get("Gus").invited == nil, "unticked, a sign-up waits for the leader")
	Click(create.AutoAccept)
	check(ns.Options.Get("autoAcceptSignUps") == true, "ticking it turns auto accept on")
	now = now + 3
	Receive("Kay", "1\tAPPLY\tPRIEST\t20\tH\tDuskwood\t")
	text, target = Sent()
	check(count("InviteUnit") == invites + 1 and last("InviteUnit").args[1] == "Kay" and text == "1\tSTATUS\tinvited" and target == "Kay",
		"ticked, a sign-up is invited as it arrives and told so")
	check(ns.Requests.Get("Kay").invited == true, "and reads Invited on the list")
	now = now + 3
	Receive("Kay", "1\tAPPLY\tPRIEST\t20\tH\tDuskwood\t")
	check(count("InviteUnit") == invites + 1 and ns.Requests.Get("Kay").invited == true, "signing up again while that invite is out sends no second one")
	Whisper("Lee", "inv pls", nil)
	check(count("InviteUnit") == invites + 1, "a whisper still waits for the leader")
	-- No room: three in the party and one invite out already. A dungeon and
	-- a raid are listed together, so the listing does not say which this is.
	local realMembers = GetNumGroupMembers
	activeEntry = { activityIDs = { 101, 201 } }
	inGroup, isLeader = true, true
	GetNumGroupMembers = function() return 4 end
	local popups, converts = count("PopupShow"), count("ConvertToRaid")
	Receive("Max", "1\tAPPLY\tWARRIOR\t20\tD\tDuskwood\t")
	check(count("InviteUnit") == invites + 1 and ns.Requests.Get("Max") ~= nil, "with no room left a sign-up is listed, not invited")
	check(count("PopupShow") == popups, "four in the party and an invite out is not a full party: nothing is asked")
	-- A full party: one more needs a raid, and that is the leader's call. The
	-- pop-up warns what a raid costs; nothing converts without its button.
	-- If the game has no pop-up free to show, that does not count as asked.
	GetNumGroupMembers = function() return 5 end
	local realPopup = StaticPopup_Show
	StaticPopup_Show = function() return nil end
	Receive("Mo", "1\tAPPLY\tWARRIOR\t20\tD\tDuskwood\t")
	StaticPopup_Show = realPopup
	now = now + 3
	Receive("Max", "1\tAPPLY\tWARRIOR\t20\tD\tDuskwood\t")
	check(count("ConvertToRaid") == converts, "Auto Accept never converts a full party on its own")
	check(count("PopupShow") == popups + 1 and last("PopupShow").args[1] == "LFGMODERN_CONVERT_TO_RAID" and last("PopupShow").args[4] == "Max",
		"it asks the leader whether to convert, for that player")
	local dialog = StaticPopupDialogs.LFGMODERN_CONVERT_TO_RAID
	check(dialog ~= nil and dialog.text:find("raid", 1, true) ~= nil and dialog.text:find("quest", 1, true) ~= nil,
		"and the pop-up warns what a raid means for quests")
	GetNumGroupMembers = function() return 3 end
	isLeader = false
	Receive("Ned", "1\tAPPLY\tWARRIOR\t20\tD\tDuskwood\t")
	check(count("InviteUnit") == invites + 1 and ns.Requests.Get("Ned") ~= nil, "nor by someone who may not invite")
	isLeader = true
	Receive("Oz", "1\tAPPLY\tWARRIOR\t20\tD\tDuskwood\t")
	check(count("InviteUnit") == invites + 2 and last("InviteUnit").args[1] == "Oz", "with room, and leading, the next one is")
	GetNumGroupMembers = realMembers
	activeEntry = { activityIDs = { 101 } }
	inGroup, isLeader = false, false

	-- Auto Accept keeps to a level range: the listing's own (the Deadmines,
	-- 17 to 26) unless the leader types another. Outside it, a sign-up waits.
	invites = count("InviteUnit")
	ns.state.selected = { [101] = true }
	create:UpdateLevels()
	check(create.MinLevel.text == "17" and create.MaxLevel.text == "26",
		"the level boxes start at what the ticked activities suggest (" .. tostring(create.MinLevel.text) .. "-" .. tostring(create.MaxLevel.text) .. ")")
	ns.state.selected = { [101] = true, [201] = true }
	create:UpdateLevels()
	check(create.MinLevel.text == "17" and create.MaxLevel.text == "60", "and follow what is ticked")
	ns.state.selected = {}
	create:UpdateLevels()
	check(create.MinLevel.text == "" and create.MaxLevel.text == "", "blank where nothing suggests a level")
	Receive("Pip", "1\tAPPLY\tWARRIOR\t1\tD\tElwynn\t")
	check(count("InviteUnit") == invites and ns.Requests.Get("Pip") ~= nil and ns.Requests.Get("Pip").invited == nil,
		"a level 1 is listed, not invited: the leader still decides")
	Receive("Quin", "1\tAPPLY\tWARRIOR\t27\tD\tDuskwood\t")
	check(count("InviteUnit") == invites and ns.Requests.Get("Quin") ~= nil, "nor is someone above the range")
	create.MaxLevel.text = "40"
	Fire(create.MaxLevel, "OnTextChanged", true)
	check(ns.Options.Get("autoAcceptMaxLevel") == 40, "a typed maximum is kept")
	Receive("Rex", "1\tAPPLY\tWARRIOR\t35\tD\tDuskwood\t")
	check(count("InviteUnit") == invites + 1 and last("InviteUnit").args[1] == "Rex", "and widens who is invited")
	check(ns.Requests.Get("Pip").invited == nil, "the typed maximum leaves the minimum where the listing put it")
	create.MinLevel.text = ""
	Fire(create.MinLevel, "OnTextChanged", true)
	check(ns.Options.Get("autoAcceptMinLevel") == 0, "an emptied box is no limit")
	create.MinLevel.text = "17"
	Fire(create.MinLevel, "OnTextChanged", false)
	check(ns.Options.Get("autoAcceptMinLevel") == 0, "the screen filling a box in is not the leader typing")
	ns.state.selected = { [101] = true }
	create:UpdateLevels()
	check(create.MinLevel.text == "" and create.MaxLevel.text == "40", "the boxes show what was typed over what is suggested")

	-- The party full again, later in the same listing: asked once already
	-- (above), so Auto Accept does not ask again. A click on Invite does.
	local realRaid = IsInRaid
	activeEntry = { activityIDs = { 101, 201 } }
	inGroup, isLeader = true, true
	GetNumGroupMembers = function() return 5 end
	invites = count("InviteUnit")
	popups, converts = count("PopupShow"), count("ConvertToRaid")
	Receive("Tia", "1\tAPPLY\tWARRIOR\t20\tD\tDuskwood\t")
	check(count("PopupShow") == popups and count("InviteUnit") == invites and ns.Requests.Get("Tia") ~= nil,
		"asked once for a listing: later sign-ups wait on the list without asking again")
	popups = popups - 1
	requests:Refresh()
	Click(RequestRow("Tia").InviteButton)
	check(count("InviteUnit") == invites and count("PopupShow") == popups + 2 and last("PopupShow").args[4] == "Tia",
		"clicking Invite with the party full asks too, and sends nothing yet")
	-- The pop-up can sit there while things change: its button goes by what
	-- is true when it is clicked.
	dialog.OnAccept(nil, "Nobody")
	check(count("ConvertToRaid") == converts and count("InviteUnit") == invites,
		"Convert for someone no longer on the list does nothing")
	isLeader = false
	dialog.OnAccept(nil, "Tia")
	check(count("ConvertToRaid") == converts and count("InviteUnit") == invites, "nor for a player who may no longer invite")
	isLeader = true
	dialog.OnAccept(nil, "Tia")
	check(count("ConvertToRaid") == converts + 1 and count("InviteUnit") == invites + 1 and last("InviteUnit").args[1] == "Tia",
		"Convert makes it a raid and sends that invite")
	-- Someone left while it was up: there is room, so no raid is needed.
	GetNumGroupMembers = function() return 3 end
	Receive("Vic", "1\tAPPLY\tWARRIOR\t1\tD\tElwynn\t")
	dialog.OnAccept(nil, "Vic")
	check(count("ConvertToRaid") == converts + 1 and count("InviteUnit") == invites + 2 and last("InviteUnit").args[1] == "Vic",
		"with room again, Convert just invites: the party stays a party")
	invites = invites + 1
	GetNumGroupMembers = function() return 5 end
	IsInRaid = function() return true end
	Receive("Uma", "1\tAPPLY\tWARRIOR\t20\tD\tDuskwood\t")
	check(count("InviteUnit") == invites + 2 and last("InviteUnit").args[1] == "Uma" and count("PopupShow") == popups + 2,
		"in a raid Auto Accept carries on, with nothing more to ask")
	IsInRaid = realRaid
	GetNumGroupMembers = realMembers
	activeEntry = { activityIDs = { 101 } }
	inGroup, isLeader = false, false

	-- What a full party means follows what is listed, by the size the game
	-- gives each activity.
	-- A five-player dungeon (the Deadmines): a raid could not go in, so no
	-- raid is offered. Invite is greyed and says why.
	inGroup, isLeader = true, true
	GetNumGroupMembers = function() return 5 end
	invites, popups, converts = count("InviteUnit"), count("PopupShow"), count("ConvertToRaid")
	now = now + 3
	Receive("Wes", "1\tAPPLY\tWARRIOR\t20\tD\tDuskwood\t")
	requests:Refresh()
	local wes = RequestRow("Wes").InviteButton
	check(count("InviteUnit") == invites and ns.Requests.Get("Wes") ~= nil, "a dungeon listed and five in the party: a sign-up is listed, not invited")
	check(not wes:IsEnabled() and wes.reason == "Your group is full.", "its Invite button is greyed and says the group is full (" .. tostring(wes.reason) .. ")")
	Fire(wes, "OnClick", "LeftButton")
	check(count("PopupShow") == popups and count("InviteUnit") == invites and count("ConvertToRaid") == converts,
		"and a click that got through would offer no raid and send nothing")
	Fire(RequestRow("Wes"), "OnClick", "RightButton")
	check(contextMenu.title == "Wes" and contextMenu.buttons[2].text == "Group Invite" and not contextMenu.buttons[2].enabled,
		"nor can the right-click menu's Group Invite be used")
	GetNumGroupMembers = function() return 4 end
	requests:Refresh()
	wes = RequestRow("Wes").InviteButton
	check(wes:IsEnabled() and wes.reason == nil, "with a place free the button is back")
	isLeader = false
	GetNumGroupMembers = function() return 5 end
	requests:Refresh()
	wes = RequestRow("Wes").InviteButton
	check(not wes:IsEnabled() and wes.reason == "Only the group leader can invite.", "a member is told only the leader can invite, full or not")
	isLeader = true

	-- A raid (Molten Core): the party becomes a raid when the first player
	-- joins, without asking, and once only.
	activeEntry = { activityIDs = { 201 } }
	GetNumGroupMembers = function() return 2 end
	FireEvent("LFG_LIST_ACTIVE_ENTRY_UPDATE", false)
	FireEvent("GROUP_ROSTER_UPDATE")
	check(count("ConvertToRaid") == converts, "a party that was there before the raid was listed is left a party")
	inGroup, isLeader = false, false
	FireEvent("GROUP_ROSTER_UPDATE")
	inGroup, isLeader = true, false
	FireEvent("GROUP_ROSTER_UPDATE")
	check(count("ConvertToRaid") == converts, "a group formed for the raid, but not led: nothing is converted")
	isLeader = true
	FireEvent("GROUP_ROSTER_UPDATE")
	check(count("ConvertToRaid") == converts + 1 and count("PopupShow") == popups, "leading, with the first player in, the party is converted without asking")
	FireEvent("GROUP_ROSTER_UPDATE")
	check(count("ConvertToRaid") == converts + 1, "it is tried once for a group, whatever the server made of it")
	-- The server may refuse: still a party at five, so the leader is asked,
	-- and that pop-up's button is a click.
	GetNumGroupMembers = function() return 5 end
	now = now + 3
	Receive("Xan", "1\tAPPLY\tWARRIOR\t20\tD\tDuskwood\t")
	requests:Refresh()
	check(RequestRow("Xan").InviteButton:IsEnabled(), "a raid listed and still a party of five: Invite is not greyed")
	Click(RequestRow("Xan").InviteButton)
	check(count("PopupShow") == popups + 1 and last("PopupShow").args[4] == "Xan" and count("InviteUnit") == invites,
		"and clicking it asks to convert, as before")
	-- Once it is a raid, the sign-ups Auto Accept had no room for are
	-- invited: Xan just now, Wes from when the party was full, and those
	-- left waiting further up.
	IsInRaid = function() return true end
	GetNumGroupMembers = function() return 10 end
	FireEvent("GROUP_ROSTER_UPDATE")
	check(count("InviteUnit") >= invites + 2 and ns.Requests.Get("Xan").invited == true and ns.Requests.Get("Wes").invited == true,
		"becoming a raid invites the sign-ups that were waiting for room")
	invites = count("InviteUnit")
	FireEvent("GROUP_ROSTER_UPDATE")
	check(count("InviteUnit") == invites, "each of them once")
	-- In the raid, Auto Accept goes by the size that was listed.
	now = now + 61
	Receive("Yul", "1\tAPPLY\tWARRIOR\t20\tD\tDuskwood\t")
	check(count("InviteUnit") == invites + 1 and last("InviteUnit").args[1] == "Yul", "a raid of ten for a 40-player listing has room")
	FireEvent("GROUP_ROSTER_UPDATE")
	check(count("InviteUnit") == invites + 1 and ns.Requests.Get("Xan").invited == nil,
		"an invite that went unanswered is not sent a second time")
	ACTIVITIES[201].maxNumPlayers = 10
	now = now + 61
	Receive("Abe", "1\tAPPLY\tWARRIOR\t20\tD\tDuskwood\t")
	check(count("InviteUnit") == invites + 1 and ns.Requests.Get("Abe") ~= nil, "the same raid for a ten-player listing is full: the next waits on the list")
	ACTIVITIES[201].maxNumPlayers = 40
	IsInRaid = realRaid

	-- A new group, for a new raid listing, is converted again.
	inGroup, isLeader = false, false
	GetNumGroupMembers = realMembers
	FireEvent("GROUP_ROSTER_UPDATE")
	inGroup, isLeader = true, true
	GetNumGroupMembers = function() return 2 end
	FireEvent("GROUP_ROSTER_UPDATE")
	check(count("ConvertToRaid") == converts + 2, "the next group formed for a raid is converted too")
	-- Without a listing, joining a group converts nothing.
	inGroup, isLeader = false, false
	FireEvent("GROUP_ROSTER_UPDATE")
	GetNumGroupMembers = realMembers
	activeEntry = { activityIDs = { 101 } }
	FireEvent("LFG_LIST_ACTIVE_ENTRY_UPDATE", false)
	inGroup, isLeader = true, true
	FireEvent("GROUP_ROSTER_UPDATE")
	check(count("ConvertToRaid") == converts + 2, "a group for a dungeon listing is left a party")
	inGroup, isLeader = false, false
	FireEvent("GROUP_ROSTER_UPDATE")
	-- Alone, with a raid listed since the game last said anything (a reload):
	-- inviting from the list is what says a group is being formed for it.
	activeEntry = { activityIDs = { 201 } }
	requests:Refresh()
	Click(RequestRow("Abe").InviteButton)
	inGroup, isLeader = true, true
	GetNumGroupMembers = function() return 2 end
	FireEvent("GROUP_ROSTER_UPDATE")
	check(count("ConvertToRaid") == converts + 3, "a group that starts with an invite from the list, for a raid, is converted")
	inGroup, isLeader = false, false
	GetNumGroupMembers = realMembers
	activeEntry = { activityIDs = { 101 } }
	FireEvent("GROUP_ROSTER_UPDATE")

	Click(create.AutoAccept)
	check(ns.Options.Get("autoAcceptSignUps") == false, "unticking turns it off")
	-- It is for the one listing, as on retail: gone when that comes down.
	Click(create.AutoAccept)
	activeEntry = nil
	FireEvent("LFG_LIST_ACTIVE_ENTRY_UPDATE", false)
	check(ns.Options.Get("autoAcceptSignUps") == false, "Auto Accept ends with the listing it was ticked for")
	check(ns.Options.Get("autoAcceptMinLevel") == nil and ns.Options.Get("autoAcceptMaxLevel") == nil,
		"and so do the levels typed for it")
	-- Levels typed and then left (Back, or a log out) are not waiting for
	-- some later listing: the create screen opens on what is ticked.
	ns.Options.Set("autoAcceptMaxLevel", 26)
	ns.state.selected = { [201] = true }
	UI.ShowPanel("create")
	check(ns.Options.Get("autoAcceptMaxLevel") == nil and create.MaxLevel.text == "60",
		"levels typed for a listing that never went up are gone when the create screen next opens")
	-- Ticked ahead of listing, it waits for that listing.
	ns.Options.Set("autoAcceptSignUps", true)
	FireEvent("GROUP_ROSTER_UPDATE")
	check(ns.Options.Get("autoAcceptSignUps") == true, "ticked before listing, it is kept for the listing to come")
	ns.Options.Set("autoAcceptSignUps", false)
end

---------------------------------------------------------------------------
-- 0.1.5: an expired listing, a level that was not what it said, the range on
-- a listing, the roles a class can sign up as, and who else has the addon
---------------------------------------------------------------------------
do
	local function Sent() return last("AddonMessage").args[2], last("AddonMessage").args[4] end
	local function Row(resultID)
		for _, row in ipairs(search.ScrollBox.rows) do
			if row.resultID == resultID then
				return row
			end
		end
	end
	local printed = {}
	local realPrint = print
	print = function(...) printed[#printed + 1] = table.concat({ ... }, " ") end
	local dialogs = StaticPopupDialogs
	local Apps = ns.Applications
	LFGModernDB = nil

	-- The server takes a listing down after a while and says nothing a lone
	-- player sees. It is offered again, as it was.
	activeEntry = nil
	ns.Model.Submit({ [101] = true }, false, nil, nil)
	local posted = last("CreateListing").args[1]
	activeEntry = { activityIDs = { 101 } }
	FireEvent("LFG_LIST_ACTIVE_ENTRY_UPDATE", true)
	local popups, listings = count("PopupShow"), count("CreateListing")
	local function RunTimers()
		local due = timers
		timers = {}
		for _, callback in ipairs(due) do
			callback()
		end
	end
	-- Auto Accept on with typed levels, and two people waiting.
	ns.Options.Set("autoAcceptSignUps", true)
	ns.Options.Set("autoAcceptMinLevel", 30)
	ns.Options.Set("autoAcceptMaxLevel", 40)
	Whisper("Wait Ing", "inv pls", nil)
	Receive("Sign Up", "1\tAPPLY\tWARRIOR\t20\tD\tDuskwood\t")
	check(ns.Requests.Count() == 2, "two people waiting on the listing")
	-- The listing goes first, then the word that it timed out.
	activeEntry = nil
	FireEvent("LFG_LIST_ACTIVE_ENTRY_UPDATE", false)
	check(count("PopupShow") == popups, "a listing going is not by itself a timeout")
	FireEvent("LFG_LIST_ENTRY_EXPIRED_TIMEOUT")
	check(count("PopupShow") == popups + 1 and last("PopupShow").args[1] == "LFGMODERN_LISTING_EXPIRED",
		"a listing the server timed out asks whether to list it again")
	check(count("CreateListing") == listings, "and lists nothing without the click")
	check(ns.Options.Get("autoAcceptSignUps") ~= true and ns.Requests.Count() == 0, "Auto Accept and the list went with the listing")
	dialogs.LFGMODERN_LISTING_EXPIRED.OnAccept(nil, last("PopupShow").args[4])
	check(count("CreateListing") == listings + 1 and last("CreateListing").args[1].activityIDs[1] == posted.activityIDs[1],
		"List Again lists what was listed")
	activeEntry = { activityIDs = { 101 } }
	dialogs.LFGMODERN_LISTING_EXPIRED.OnAccept(nil, last("PopupShow").args[4])
	check(count("CreateListing") == listings + 1, "with a listing up already the button does nothing")
	FireEvent("LFG_LIST_ACTIVE_ENTRY_UPDATE", true)
	check(ns.Options.Get("autoAcceptSignUps") == true and ns.Options.Get("autoAcceptMinLevel") == 30
		and ns.Options.Get("autoAcceptMaxLevel") == 40, "listed again, Auto Accept and its typed levels are as they were")
	check(ns.Requests.Count() == 2, "and so are the people who were waiting")
	ns.Options.Set("autoAcceptMinLevel", nil)
	ns.Options.Set("autoAcceptMaxLevel", nil)
	ns.Options.Set("autoAcceptSignUps", false)

	-- The word first, then the listing going: asked all the same.
	now = now + 400
	popups = count("PopupShow")
	FireEvent("LFG_LIST_ENTRY_EXPIRED_TIMEOUT")
	check(count("PopupShow") == popups, "told of a timeout while the listing still shows, it waits")
	activeEntry = nil
	FireEvent("LFG_LIST_ACTIVE_ENTRY_UPDATE", false)
	check(count("PopupShow") == popups + 1, "and asks once the listing has gone")
	-- Cancel, then a listing made afresh: nothing of the old one comes back.
	activeEntry = { activityIDs = { 101 } }
	FireEvent("LFG_LIST_ACTIVE_ENTRY_UPDATE", true)
	check(ns.Requests.Count() == 0 and ns.Options.Get("autoAcceptSignUps") ~= true, "a listing made afresh starts empty, Auto Accept off")

	-- Taken down by hand: no word of a timeout, so nothing is asked.
	now = now + 400
	popups = count("PopupShow")
	activeEntry = nil
	FireEvent("LFG_LIST_ACTIVE_ENTRY_UPDATE", false)
	check(count("PopupShow") == popups, "unlisting by hand asks nothing")

	-- A listing that is not what this copy last sent (made in the game's own
	-- window, or a group leader's): not ours to list again.
	now = now + 400
	activeEntry = { activityIDs = { 202 } }
	FireEvent("LFG_LIST_ACTIVE_ENTRY_UPDATE", true)
	activeEntry = nil
	FireEvent("LFG_LIST_ACTIVE_ENTRY_UPDATE", false)
	FireEvent("LFG_LIST_ENTRY_EXPIRED_TIMEOUT")
	check(count("PopupShow") == popups, "a listing this copy did not send is not offered again")
	-- Nor one in a group the player does not lead.
	now = now + 400
	activeEntry = { activityIDs = { 101 } }
	FireEvent("LFG_LIST_ACTIVE_ENTRY_UPDATE", true)
	inGroup, isLeader = true, false
	activeEntry = nil
	FireEvent("LFG_LIST_ACTIVE_ENTRY_UPDATE", false)
	FireEvent("LFG_LIST_ENTRY_EXPIRED_TIMEOUT")
	check(count("PopupShow") == popups, "a member is not asked to list their leader's group again")
	inGroup, isLeader = false, false

	for _, scenario in ipairs({ "different activity", "fresh submission", "late confirmation", "failed update" }) do
		now = now + 400
		ns.Model.Submit({ [101] = true }, false)
		activeEntry = { activityIDs = { 101 } }
		FireEvent("LFG_LIST_ACTIVE_ENTRY_UPDATE", true)
		ns.Options.Set("autoAcceptSignUps", true)
		ns.Options.Set("autoAcceptMinLevel", 30)
		Whisper("Old Request", "inv pls", nil)
		activeEntry = nil
		FireEvent("LFG_LIST_ACTIVE_ENTRY_UPDATE", false)
		FireEvent("LFG_LIST_ENTRY_EXPIRED_TIMEOUT")
		dialogs.LFGMODERN_LISTING_EXPIRED.OnAccept(nil, last("PopupShow").args[4])
		if scenario == "fresh submission" then
			ns.Model.Submit({ [101] = true }, false)
		elseif scenario == "late confirmation" then
			now = now + 600
		elseif scenario == "failed update" then
			FireEvent("LFG_LIST_ACTIVE_ENTRY_UPDATE", false)
		end
		activeEntry = { activityIDs = { scenario == "different activity" and 202 or 101 } }
		FireEvent("LFG_LIST_ACTIVE_ENTRY_UPDATE", true)
		check(ns.Options.Get("autoAcceptSignUps") ~= true and ns.Options.Get("autoAcceptMinLevel") == nil
			and ns.Requests.Count() == 0, scenario .. " does not inherit expired listing settings or requests")
		activeEntry = nil
		FireEvent("LFG_LIST_ACTIVE_ENTRY_UPDATE", false)
	end
	now = now + 400
	activeEntry = { activityIDs = { 101 } }
	FireEvent("LFG_LIST_ACTIVE_ENTRY_UPDATE", true)

	-- A ping is answered with the levels Auto Accept keeps to, while it is on.
	now = now + 400
	ns.Options.Set("autoAcceptSignUps", true)
	Receive("Finn Fo", "1\tPING")
	local text, target = Sent()
	check(text == "1\tPONG\t1\t17\t26" and target == "Finn Fo", "with Auto Accept on, a ping's answer carries its level range (" .. tostring(text) .. ")")
	ns.Options.Set("autoAcceptSignUps", false)
	now = now + 3
	Receive("Finn Fo", "1\tPING")
	check(Sent() == "1\tPONG\t1", "with it off there is no range to tell")
	ns.Options.Set("autoAcceptSignUps", true)

	-- Auto Accept goes by the level a sign-up says. Once they are in the
	-- group the game says their real one: outside the range, the leader is
	-- asked whether to remove them.
	local realLevel, realMembers = UnitLevel, GetNumGroupMembers
	local levels = { ["Liar Li"] = 12, ["Fibb Er"] = 40, ["Clic Ked"] = 5 }
	UnitLevel = function(unit) return levels[unit] or 20 end
	GetNumGroupMembers = function() return 2 end
	now = now + 3
	Receive("Liar Li", "1\tAPPLY\tWARRIOR\t20\tD\tDuskwood\t")
	check(last("InviteUnit").args[1] == "Liar Li", "a sign-up saying level 20 is invited by Auto Accept")
	inGroup, isLeader = true, true
	groupMembers["Liar Li"] = true
	popups = count("PopupShow")
	local kicks = count("UninviteUnit")
	FireEvent("GROUP_ROSTER_UPDATE")
	check(count("PopupShow") == popups + 1 and last("PopupShow").args[1] == "LFGMODERN_OUT_OF_RANGE" and last("PopupShow").args[4] == "Liar Li",
		"joined, and really level 12: the leader is asked whether to remove them")
	local asked = dialogs.LFGMODERN_OUT_OF_RANGE and dialogs.LFGMODERN_OUT_OF_RANGE.text or ""
	check(asked:find("Liar Li", 1, true) ~= nil and asked:find("12", 1, true) ~= nil and asked:find("17-26", 1, true) ~= nil,
		"the pop-up names them, their level and the range (" .. asked .. ")")
	check(count("UninviteUnit") == kicks, "nobody is removed without the click")
	FireEvent("GROUP_ROSTER_UPDATE")
	check(count("PopupShow") == popups + 1, "asked once for a player, not at every change to the group")
	dialogs.LFGMODERN_OUT_OF_RANGE.OnAccept(nil, "Liar Li")
	check(count("UninviteUnit") == kicks + 1 and last("UninviteUnit").args[1] == "Liar Li", "Remove removes them")
	groupMembers["Liar Li"] = nil
	dialogs.LFGMODERN_OUT_OF_RANGE.OnAccept(nil, "Liar Li")
	check(count("UninviteUnit") == kicks + 1, "and does nothing for someone who has already left")
	-- In range: nothing to ask.
	now = now + 3
	Receive("Hon Est", "1\tAPPLY\tWARRIOR\t20\tD\tDuskwood\t")
	groupMembers["Hon Est"] = true
	FireEvent("GROUP_ROSTER_UPDATE")
	check(count("PopupShow") == popups + 1 and count("UninviteUnit") == kicks + 1, "someone whose level is what they said is left alone")
	-- Invited by a click: the leader chose them, whatever their level.
	Whisper("Clic Ked", "inv pls", nil)
	requests:Refresh()
	for _, row in ipairs(requests.ScrollBox.rows) do
		if row.Name.text and row.Name.text:find("Clic Ked", 1, true) then
			Click(row.InviteButton)
		end
	end
	check(last("InviteUnit").args[1] == "Clic Ked", "a whisperer invited by a click")
	groupMembers["Clic Ked"] = true
	FireEvent("GROUP_ROSTER_UPDATE")
	check(count("PopupShow") == popups + 1 and count("UninviteUnit") == kicks + 1, "is never checked: the leader chose them")
	-- Auto Accept's invite was not taken up, and the leader then invites
	-- with a click: that is the leader's choice too.
	levels["Sec Ond"] = 5
	now = now + 3
	Receive("Sec Ond", "1\tAPPLY\tWARRIOR\t20\tD\tDuskwood\t")
	check(last("InviteUnit").args[1] == "Sec Ond", "Auto Accept invites a sign-up")
	FireEvent("CHAT_MSG_SYSTEM", "Sec Ond declines your group invitation.")
	requests:Refresh()
	local invites = count("InviteUnit")
	for _, row in ipairs(requests.ScrollBox.rows) do
		if row.Name.text and row.Name.text:find("Sec Ond", 1, true) then
			Click(row.InviteButton)
		end
	end
	check(count("InviteUnit") == invites + 1, "they decline, and the leader clicks Invite on their row")
	groupMembers["Sec Ond"] = true
	FireEvent("GROUP_ROSTER_UPDATE")
	check(count("PopupShow") == popups + 1 and count("UninviteUnit") == kicks + 1,
		"one the leader then invited with a click is not checked either")
	-- A level gained between signing up and joining is not a lie.
	levels["Grew Up"] = 27
	now = now + 3
	Receive("Grew Up", "1\tAPPLY\tWARRIOR\t26\tD\tDuskwood\t")
	groupMembers["Grew Up"] = true
	FireEvent("GROUP_ROSTER_UPDATE")
	check(count("PopupShow") == popups + 1 and count("UninviteUnit") == kicks + 1,
		"someone who said 26 and joined at 27 levelled up, and is left alone")
	-- A level the game does not have yet (they are far away) is looked for
	-- again shortly, without waiting for the group to change.
	levels["Far Away"] = 0
	now = now + 3
	Receive("Far Away", "1\tAPPLY\tWARRIOR\t20\tD\tDuskwood\t")
	now = now + 89
	groupMembers["Far Away"] = true
	FireEvent("GROUP_ROSTER_UPDATE")
	check(count("PopupShow") == popups + 1, "nothing is asked while their level is unknown")
	levels["Far Away"] = 9
	now = now + 2
	RunTimers()
	check(count("PopupShow") == popups + 2 and last("PopupShow").args[4] == "Far Away", "a late joiner's level is still checked after the invite window ends")
	popups = popups + 1
	-- An unavailable level must not keep the timer alive for the whole group session.
	do
		local reads, levelFor, tracked, reported = 0, UnitLevel, "Never Near", 0
		UnitLevel = function(unit)
			if unit == tracked then reads = reads + 1; return reported end
			return levelFor(unit)
		end
		now = now + 3
		Receive("Never Near", "1\tAPPLY\tWARRIOR\t20\tD\tDuskwood\t")
		groupMembers["Never Near"] = true
		FireEvent("GROUP_ROSTER_UPDATE")
		check(reads > 0, "a joined player's unknown level is checked initially")
		local before, prompts, removals = reads, count("PopupShow"), count("UninviteUnit")
		now = now + 10
		RunTimers()
		before = reads
		RunTimers()
		RunTimers()
		check(reads == before and count("PopupShow") == prompts and count("UninviteUnit") == removals,
			"after the deadline an unknown level is not polled on a timer or used to remove anyone")
		-- They stay on the list: a disconnect or a long loading screen must
		-- not let a false level through. The next roster change looks again.
		FireEvent("GROUP_ROSTER_UPDATE")
		check(reads > before and count("PopupShow") == prompts, "a roster change looks again, and still asks nothing while unknown")
		before = reads
		RunTimers()
		check(reads == before, "without starting the timer again")
		reported = 9
		now = now + 60
		FireEvent("GROUP_ROSTER_UPDATE")
		check(count("PopupShow") == prompts + 1 and last("PopupShow").args[4] == "Never Near",
			"once the game reports the level, however late, the leader is asked")
		popups = popups + 1
		reported = 0
		groupMembers["Never Near"] = nil
		for _, name in ipairs({ "Late Arrival", "Left Early" }) do
			tracked = name
			now = now + 3
			Receive(name, "1\tAPPLY\tWARRIOR\t20\tD\tDuskwood\t")
			check(last("InviteUnit").args[1] == name, name .. ": invite sent")
			if name == "Late Arrival" then
				now = now + 90
			else
				groupMembers[name] = true
				FireEvent("GROUP_ROSTER_UPDATE")
				groupMembers[name] = nil
				FireEvent("GROUP_ROSTER_UPDATE")
			end
			before = reads
			groupMembers[name] = true
			FireEvent("GROUP_ROSTER_UPDATE")
			RunTimers()
			check(reads == before, name .. ": joining does not restart verification")
			groupMembers[name] = nil
		end
		UnitLevel = levelFor
	end
	-- The option: removed without asking, and chat says who and why once
	-- they have gone.
	ns.Options.Set("autoRemoveOutOfRange", true)
	now = now + 3
	Receive("Fibb Er", "1\tAPPLY\tWARRIOR\t20\tD\tDuskwood\t")
	groupMembers["Fibb Er"] = true
	local said = #printed
	FireEvent("GROUP_ROSTER_UPDATE")
	check(count("UninviteUnit") == kicks + 2 and last("UninviteUnit").args[1] == "Fibb Er" and count("PopupShow") == popups + 1,
		"with the option on, someone out of range is removed without asking")
	check(#printed == said, "chat does not say removed before they have gone")
	groupMembers["Fibb Er"] = nil
	FireEvent("GROUP_ROSTER_UPDATE")
	check(#printed == said + 1 and printed[#printed]:find("Fibb Er", 1, true) ~= nil and printed[#printed]:find("40", 1, true) ~= nil,
		"and chat says who and why")
	-- The game may not let an addon remove a player without a click. Then
	-- they are still there a moment later, and the leader is asked instead.
	levels["Stay Er"] = 50
	now = now + 3
	Receive("Stay Er", "1\tAPPLY\tWARRIOR\t20\tD\tDuskwood\t")
	groupMembers["Stay Er"] = true
	said = #printed
	FireEvent("GROUP_ROSTER_UPDATE")
	check(count("UninviteUnit") == kicks + 3 and count("PopupShow") == popups + 1, "a removal is tried")
	now = now + 3
	RunTimers()
	check(count("PopupShow") == popups + 2 and last("PopupShow").args[4] == "Stay Er" and #printed == said,
		"a removal that did not happen asks the leader, and chat does not claim it")
	ns.Options.Set("autoRemoveOutOfRange", false)
	ns.Options.Set("autoAcceptSignUps", false)
	groupMembers["Hon Est"], groupMembers["Clic Ked"], groupMembers["Fibb Er"] = nil, nil, nil
	groupMembers["Sec Ond"], groupMembers["Grew Up"], groupMembers["Far Away"], groupMembers["Stay Er"] = nil, nil, nil, nil
	inGroup, isLeader = false, false
	UnitLevel, GetNumGroupMembers = realLevel, realMembers
	activeEntry = nil
	FireEvent("LFG_LIST_ACTIVE_ENTRY_UPDATE", false)

	-- The applicant's side of that range.
	now = now + 400
	check(Apps.Ask("Ran Ge", now), "asking a leader")
	Receive("Ran Ge", "1\tPONG\t1\t17\t26")
	local min, max = Apps.Range("Ran Ge", now)
	check(min == 17 and max == 26, "their answer's level range is remembered with it")
	check(Apps.Ask("Pla In", now), "asking another")
	Receive("Pla In", "1\tPONG\t1")
	check(Apps.Range("Pla In", now) == nil and Apps.Range("No Body", now) == nil, "no range from a leader who sent none, or was never asked")

	-- Signing up: only the roles the player's class can play (a warrior here).
	ns.Options.Set("signUpRoles", { tank = true, healer = true })
	local offered = UI.SignUpRoles()
	check(offered.tank == true and offered.healer == nil, "a role the class cannot play is not offered, even if it was saved")
	UI.ShowSignUp("Ran Ge", function() end)
	local roleChecks = UI.signUp.RoleChecks
	check(roleChecks[1]:IsEnabled() and not roleChecks[2]:IsEnabled() and roleChecks[3]:IsEnabled() and not roleChecks[2]:GetChecked(),
		"and its tick box in the sign-up window is greyed")
	UI.HideSignUp()
	ns.Options.Set("signUpRoles", nil)

	-- The search screen asks the leaders it lists, and marks who answers.
	now = now + 400
	RESULTS[2].leaderName = "Foxy Fo"
	state.categoryID, state.selectedResult = 2, nil
	state.roleFilter, state.playersOnly, state.groupsOnly, state.nearbyOnly = {}, false, false, false
	visibleResults = { 1, 2 }
	local sent = count("AddonMessage")
	ns.Open("search")
	FireEvent("LFG_LIST_SEARCH_RESULTS_RECEIVED")
	check(count("AddonMessage") == sent + 1 and Sent() == "1\tPING", "results coming in quietly ask a leader's copy of the addon")
	FireEvent("LFG_LIST_SEARCH_RESULTS_RECEIVED")
	check(count("AddonMessage") == sent + 1, "one at a time: the list drawn again does not send a second at once")
	now = now + 1
	RunTimers()
	check(count("AddonMessage") == sent + 2 and Sent() == "1\tPING", "and the next a second later")
	check(Row(2).Name.text:find("groupfinder-eye-frame", 1, true) == nil, "nobody is marked before they answer")
	Receive("Foxy Fo", "1\tPONG\t1")
	check(Row(2).Name.text:find("groupfinder-eye-frame", 1, true) ~= nil, "a leader who answers gets the addon's eye before their name")
	check(Row(1).Name.text:find("groupfinder-eye-frame", 1, true) == nil, "one who does not is left unmarked")
	sent = count("AddonMessage")
	FireEvent("LFG_LIST_SEARCH_RESULTS_RECEIVED")
	now = now + 100
	FireEvent("LFG_LIST_SEARCH_RESULTS_RECEIVED")
	check(count("AddonMessage") == sent, "the same leaders are not asked again a moment later")
	inGroup = true
	now = now + 400
	FireEvent("LFG_LIST_SEARCH_RESULTS_RECEIVED")
	check(count("AddonMessage") == sent, "nor is anyone asked by a player already in a group, who cannot sign up")
	inGroup = false
	RESULTS[2].leaderName = "Leader"

	-- A message the game dropped (too many at once) was not sent, and is
	-- not remembered as sent.
	local realSend = C_ChatInfo.SendAddonMessage
	C_ChatInfo.SendAddonMessage = function() return 9 end
	now = now + 400
	check(Apps.Ask("Thro Ttled", now) == false, "a ping the game dropped is not counted as asked")
	C_ChatInfo.SendAddonMessage = function() return 0 end
	now = now + 3
	check(Apps.Ask("Thro Ttled", now) == true, "and can be asked properly afterwards")
	C_ChatInfo.SendAddonMessage = realSend

	print = realPrint
end

---------------------------------------------------------------------------
-- The addon's own words in the client's language
---------------------------------------------------------------------------
do
	check(ns.strings == nil, "an English client loads no translation")
	check(ns.L("LFGMODERN_KEEP", "Keep") == "Keep", "and reads the English given where a string is used")

	-- Each file is for its own language and does nothing on any other.
	local function Load(file, locale)
		local scratch = {}
		clientLocale = locale
		assert(loadfile("locales/" .. file .. ".lua"))("LFGModern", scratch)
		clientLocale = "enUS"
		return scratch.strings
	end
	check(Load("deDE", "frFR") == nil, "the German file leaves a French client alone")
	local german = Load("deDE", "deDE")
	check(type(german) == "table" and german.LFGMODERN_KEEP == "Behalten", "and gives a German client its words")
	check(Load("esES", "esMX") ~= nil and Load("esES", "esES") ~= nil, "Spanish serves both Spanish clients")
	check(Load("frFR", "frFR") ~= nil and Load("ruRU", "ruRU") ~= nil, "French and Russian load on their own clients")

	-- Where the game has a word of its own, in its own language, that wins.
	ns.strings = german
	check(ns.L("LFGMODERN_KEEP", "Keep") == "Behalten", "a translated string is shown in place of the English")
	SIGN_UP = "Bewerben"
	check(ns.L("SIGN_UP", "Sign Up") == "Bewerben", "the game's own word wins over the addon's translation of it")
	SIGN_UP = nil
	check(ns.L("SIGN_UP", "Sign Up") == "Anmelden", "which is used only where the game has none")
	check(ns.L("LFGMODERN_NOT_A_KEY", "English") == "English", "and a string with no translation stays English")
	ns.strings = nil
end

---------------------------------------------------------------------------
-- Both ends together: what one copy sends, the other understands
---------------------------------------------------------------------------
do
	-- Every message this copy sends is handed back to it as if another player
	-- had sent it, so the same code plays applicant and leader in turn.
	local function Loop(asFrom)
		local text = last("AddonMessage").args[2]
		now = now + 1
		Receive(asFrom, text)
	end
	local Apps = ns.Applications
	now = now + 400
	activeEntry = { activityIDs = { 101 } }
	check(Apps.Ask("Kit Ka", now), "applicant: ask")
	Loop("Lee Lo") -- the leader hears the ping, and answers
	Loop("Kit Ka") -- the applicant hears the pong
	check(Apps.Presence("Kit Ka", now) == "yes", "leader's answer understood")
	check(Apps.Apply("Kit Ka", { tank = true, dps = true }, "a note", now), "applicant: sign up")
	Loop("Lee Lo") -- the leader hears the sign-up
	local request = ns.Requests.Get("Lee Lo")
	check(request ~= nil and request.signUp.roles.tank and request.signUp.roles.dps and request.signUp.note == "a note"
		and request.signUp.zone == "Wailing Caverns", "the sign-up arrives whole")
	ns.Open("requests")
	for _, row in ipairs(requests.ScrollBox.rows) do
		if row.requestName == "Lee Lo" then
			Click(row.InviteButton)
		end
	end
	Loop("Kit Ka") -- the applicant hears the answer
	check(Apps.Status("Kit Ka", now) == "invited", "and the leader's invite is understood")
	activeEntry = nil
	FireEvent("LFG_LIST_ACTIVE_ENTRY_UPDATE", false)
end

print(("%d checks, %d failed"):format(checks, failures))
os.exit(failures == 0 and 0 or 1)
