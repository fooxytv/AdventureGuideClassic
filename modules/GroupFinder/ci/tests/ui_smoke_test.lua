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
	elseif template == "EyeTemplate" then
		frame.StartSearchingAnimation = function(self) self.anim = "searching" end
		frame.StartHoverAnimation = function(self) self.anim = "hover" end
		frame.StopAnimating = function(self) self.anim = nil end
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
RAID_CLASS_COLORS = { WARRIOR = { r = 1, g = 1, b = 1 } }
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
C_PartyInfo = { InviteUnit = record("InviteUnit") }
ChatFrameUtil = { SendTell = record("SendTell") }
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
local function check(condition, what)
	checks = checks + 1
	if not condition then
		failures = failures + 1
		print("FAIL " .. what)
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
check(#loaded == 16,"the .toc reaches every file (" .. #loaded .. " loaded)")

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
local tankCheck, healerCheck, playersOnlyCheck = search.RoleChecks[1], search.RoleChecks[2], search.PlayersOnly
Click(tankCheck)
check(#search.ScrollBox.rows == 1 and search.ScrollBox.rows[1].resultID == 1, "ticking Tank shows the player who can tank, hides the group that has one")
Click(tankCheck)
Click(healerCheck)
check(#search.ScrollBox.rows == 1 and search.ScrollBox.rows[1].resultID == 2, "ticking Healer shows the group that needs one, hides the tank")
Click(tankCheck)
check(#search.ScrollBox.rows == 2, "ticking both shows both")
Click(playersOnlyCheck)
check(state.playersOnly and #search.ScrollBox.rows == 1 and search.ScrollBox.rows[1].resultID == 1, "players only hides the group")
Click(tankCheck)
Click(healerCheck)
check(#search.ScrollBox.rows == 1 and search.ScrollBox.rows[1].resultID == 1, "players only with no role ticked lists every lone player")
Click(playersOnlyCheck)
check(next(state.roleFilter) == nil and not state.playersOnly and #search.ScrollBox.rows == 2, "clearing the role filter shows everything")

-- Nearby: only who is in the zone you are in. Result 1 is in Westfall, result
-- 2 in Duskwood, and the player starts out in Wailing Caverns.
RESULTS[2].leaderArea = "Duskwood"
-- A tick box is also clicked through its label, and no further: a reach wider
-- than the label lands on the next tick box along.
check(search.PlayersOnly.hitRight == -(search.PlayersOnly.Label:GetStringWidth() + 4), "Players only is clickable as far as its label and no further")
check(search.Nearby.hitRight == -(search.Nearby.Label:GetStringWidth() + 4), "and so is Nearby")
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

Click(requests.FindPlayersButton)
check(search:IsVisible() and count("Search") == searchesWhenListed + 1, "Find Players searches for who else is looking")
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
Click(search.PlayersOnly)
Click(search.RoleChecks[1])
local hiddenByFilter = #search.ScrollBox.rows == 0
check(not hiddenByFilter or not search.StartGroupButton:IsShown(), "nor when it is only our filters hiding them")
Click(search.RoleChecks[1])
Click(search.PlayersOnly)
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
check(requests.Columns[1].Label.text == "Name" and requests.Columns[3].Label.text == "Level", "the list has column headings")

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
check(bobRow.Status.text == "2 min ago" and annaRow.Status.text == "", "an older request says how long ago")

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

print(("%d checks, %d failed"):format(checks, failures))
os.exit(failures == 0 and 0 or 1)
