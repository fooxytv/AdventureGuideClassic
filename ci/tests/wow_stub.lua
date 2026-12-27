--[[
	A WoW client, in as little Lua as the addon's service and data layer needs.

	luacheck parses and check_globals approximates; this lets the addon actually run.
	It catches what neither can see -- load-order mistakes, indexing a nil table, an
	API branch never taken -- which otherwise surface only after a /reload in game.

	Deliberately small. It covers the roughly forty globals Compat.lua, services/ and
	data/ touch, taken from .luacheckrc's read_globals. The ui/ layer needs ScrollUtil,
	CreateDataProvider and CreateScrollBoxListLinearView on top of this; see the issue.

	__SetClient() is the point of the whole thing: the client's identity is four
	globals and one namespace, so one stub can present itself as Era, SoD, BCC or
	Forever and the addon can be loaded once per client. That is behaviour which
	otherwise needs four machines to check.
]]

--[[
	setfenv does not exist past Lua 5.1, and every addon file opens with
	SetupGlobalFacade(), whose whole body is setfenv(2, globalFacade).

	Rather than reimplement the facade, this captures it: the harness loads
	GlobalFacade.lua, calls the SetupGlobalFacade it exports, and takes the table
	handed to setfenv here. Every later file is then loaded with that table as its
	_ENV, which is what setfenv(2, ...) would have done. So the addon's own facade
	construction is under test, not a replica of it that could drift from it.
]]
_G.__CapturedFacade = nil
_G.setfenv = function(_, env)
	if env ~= nil then
		_G.__CapturedFacade = env
	end
end
_G.getfenv = function() return _G end

--------------------------------------------------------------------------------
-- Items
--------------------------------------------------------------------------------

--[[
	The items the client knows, and what the character is wearing, settable so the
	upgrade rule can be driven: AGC_TEST_ITEMS[id] = { ilvl = 30, minLevel = 25,
	equipLoc = "INVTYPE_CHEST", classID = 4, subclassID = 4 }, and
	AGC_TEST_EQUIPPED[slot] = id. Both empty by default, which is a client that knows
	nothing -- what every earlier assertion was written against.

	`uncached = true` is an item whose static data answers (GetItemInfoInstant) while
	GetItemInfo and the item-level calls still return nil, which is a real client
	before GET_ITEM_INFO_RECEIVED.

	Where these functions live differs by client and is set in __SetClient.
]]
_G.AGC_TEST_ITEMS = {}
_G.AGC_TEST_EQUIPPED = {}

local function TestItem(itemID)
	return itemID and _G.AGC_TEST_ITEMS[tonumber(itemID) or itemID]
end

local function ItemInfo(itemID)
	local item = TestItem(itemID)
	if not item or item.uncached then return nil end
	return "Item " .. tostring(itemID), "item:" .. tostring(itemID), item.quality or 3,
		item.ilvl, item.minLevel or 1, nil, nil, 1, item.equipLoc or "",
		100000 + itemID, 0, item.classID, item.subclassID
end

local function ItemInfoInstant(itemID)
	local item = TestItem(itemID)
	if not item then return nil end
	return itemID, nil, nil, item.equipLoc or "", 100000 + itemID,
		item.classID, item.subclassID
end

local function DetailedItemLevel(itemID)
	local item = TestItem(itemID)
	if not item or item.uncached then return nil end
	return item.ilvl, false, item.ilvl
end

--[[
	The character's skills, settable: AGC_TEST_SKILLS = { { name = "Professions",
	header = true }, { name = "Mining", rank = 250, max = 300 } }. Empty by default,
	a character with no professions.

	Read through the skill-line API on the Classic line and through GetProfessions on
	Forever (set in __SetClient). Like the item-level split, not a claim about Forever:
	which it has is what /agcprobe is for, and each Compat branch needs a client that
	only answers through it.
]]
_G.AGC_TEST_SKILLS = {}

local function NumSkillLines() return #_G.AGC_TEST_SKILLS end

local function SkillLineInfo(index)
	local row = _G.AGC_TEST_SKILLS[index]
	if not row then return nil end
	return row.name, row.header == true, true, row.rank or 0, 0, 0, row.max or 0
end

-- prof1, prof2, archaeology, fishing, cooking: the first two non-header rows, then a
-- third in the cooking slot, so the holes a real character has are there too.
local function Professions()
	local found = {}
	for index, row in ipairs(_G.AGC_TEST_SKILLS) do
		if not row.header then found[#found + 1] = index end
	end
	return found[1], found[2], nil, nil, found[3]
end

local function ProfessionInfo(index)
	local row = _G.AGC_TEST_SKILLS[index]
	if not row then return nil end
	return row.name, 1, row.rank or 0, row.max or 0
end

--------------------------------------------------------------------------------
-- Client identity
--------------------------------------------------------------------------------

--[[
	Forever reported WOW_PROJECT_MAINLINE until build 1.60.1.70205, which reports 18 --
	neither mainline nor classic. That change is what broke detection in 1.8.0 and is
	why "forever" and "forever_old" are both here: a fix has to satisfy both.
]]
local CLIENTS = {
	era = {
		version = "1.15.9", build = "60000", toc = 11509,
		projectID = 2, season = 0, tocFlavor = "vanilla", retailShaped = false,
	},
	sod = {
		version = "1.15.9", build = "60000", toc = 11509,
		projectID = 2, season = 2, tocFlavor = "vanilla", retailShaped = false,
	},
	tbc = {
		version = "2.5.4", build = "45000", toc = 20506,
		projectID = 2, season = 0, tocFlavor = "tbc", retailShaped = false,
	},
	forever = {
		version = "1.60.1", build = "70205", toc = 16001,
		projectID = 18, season = nil, tocFlavor = "camelot", retailShaped = true,
	},
	forever_old = {
		version = "1.60.1", build = "60000", toc = 16001,
		projectID = 1, season = nil, tocFlavor = "camelot", retailShaped = true,
	},
}

local client

function _G.__SetClient(name)
	client = assert(CLIENTS[name], "unknown client: " .. tostring(name))

	_G.WOW_PROJECT_MAINLINE = 1
	_G.WOW_PROJECT_CLASSIC = 2
	_G.WOW_PROJECT_ID = client.projectID

	_G.GetBuildInfo = function()
		return client.version, client.build, "Oct 2026", client.toc
	end

	-- The level cap: 70 on TBC, 60 everywhere else here. Present on every client,
	-- Forever included; Compat reads it only on the Classic line.
	_G.GetMaxPlayerLevel = function()
		return client.tocFlavor == "tbc" and 70 or 60
	end

	-- C_Seasons is a Classic-line namespace and is simply absent on Forever, where
	-- reaching it unguarded is a hard error rather than a nil result. Leaving it nil
	-- is the whole point: it is what Compat.GetActiveSeason exists to survive.
	if client.season == nil then
		_G.C_Seasons = nil
	else
		_G.C_Seasons = {
			GetActiveSeason = function() return client.season end,
			HasActiveSeason = function() return client.season ~= 0 end,
		}
	end

	--[[
		Forever is mainline-derived, so its API surface is retail-shaped where the
		Classic line's is not. Presenting one shape to every client would leave half
		of every shim untested -- and the shim is the part most likely to be wrong.

		Only the three divergences this addon documents are modelled:

		- GetSpellInfo. The global is gone on the mainline family, Forever included,
		  where calling it is a nil-value error; C_Spell.GetSpellInfo replaces it and
		  returns a table rather than a list. Both Compat.GetSpellInfo branches are
		  therefore reachable, one per client. GetSpellDescription splits the same
		  way, and returns "" for an unknown spell as the client does before spell
		  data has loaded.
		- C_Seasons, above.
		- The tab template. CharacterFrameTabButtonTemplate's defining file is gated
		  to the cata and mists game types, so on Forever it does not exist and the
		  mainline family's PanelTabButtonTemplate is what does.

		Deliberately not modelled: C_Item, C_KeyBindings and GetItemSubClassInfo. The
		addon guards all three, but which clients actually carry them is not recorded
		anywhere here, and a stub that guesses makes a test assert a fiction. They stay
		present everywhere until someone checks on a real client.
	]]
	if client.retailShaped then
		_G.GetSpellInfo = nil
		_G.GetSpellDescription = nil
		_G.C_Spell = {
			GetSpellInfo = function(spellID)
				if not spellID then return nil end
				return { name = "Spell " .. tostring(spellID), iconID = 1 }
			end,
			GetSpellTexture = function() return 1 end,
			GetSpellDescription = function(spellID)
				if not spellID or spellID == 0 then return "" end
				return "Description of spell " .. tostring(spellID)
			end,
			RequestLoadSpellData = function() end,
		}
		_G.PanelTabButtonTemplate = {}
		_G.CharacterFrameTabButtonTemplate = nil
		-- Confirmed in game on Forever (16001): the GetItemIcon global is nil. The
		-- icon is reachable through C_Item and GetItemInfoInstant instead.
		_G.GetItemIcon = nil
		_G.C_Item.GetItemIconByID = function(itemID)
			if not itemID then return nil end
			return 100000 + itemID
		end
		--[[
			Item level and static item data through C_Item, globals gone. Not a claim
			about Forever -- which of these it has is what /agcprobe is there to find
			out -- but the namespace half of each Compat accessor needs a client that
			only answers there, and the Classic line below covers the global half.
		]]
		_G.C_Item.GetDetailedItemLevelInfo = DetailedItemLevel
		_G.C_Item.GetItemInfoInstant = ItemInfoInstant
		_G.GetDetailedItemLevelInfo = nil
		_G.GetItemInfoInstant = nil
		-- Professions through GetProfessions; no skill-line API.
		_G.GetProfessions = Professions
		_G.GetProfessionInfo = ProfessionInfo
		_G.GetNumSkillLines = nil
		_G.GetSkillLineInfo = nil
	else
		-- The Classic line still has the global, and no C_Item.GetItemIconByID.
		_G.GetItemIcon = function(itemID)
			if not itemID then return nil end
			return 100000 + itemID
		end
		_G.C_Item.GetItemIconByID = nil
		-- Item level and static item data through the globals.
		_G.C_Item.GetDetailedItemLevelInfo = nil
		_G.C_Item.GetItemInfoInstant = nil
		_G.GetDetailedItemLevelInfo = DetailedItemLevel
		_G.GetItemInfoInstant = ItemInfoInstant
		-- Professions through the skill-line API; no GetProfessions.
		_G.GetNumSkillLines = NumSkillLines
		_G.GetSkillLineInfo = SkillLineInfo
		_G.GetProfessions = nil
		_G.GetProfessionInfo = nil
		-- The Classic global returns a list, and its third value is the icon.
		_G.GetSpellInfo = function(spellID)
			if not spellID then return nil end
			return "Spell " .. tostring(spellID), nil, 1
		end
		_G.GetSpellDescription = function(spellID)
			if not spellID or spellID == 0 then return "" end
			return "Description of spell " .. tostring(spellID)
		end
		_G.C_Spell = nil
		_G.PanelTabButtonTemplate = nil
		_G.CharacterFrameTabButtonTemplate = {}
	end

	--[[
		The group finder, defined further down with the widgets it builds. Absent only
		on the stub's own first __SetClient, which the call at the bottom of this file
		makes once it exists.
	]]
	if _G.__ResetLFG then _G.__ResetLFG(client.retailShaped) end
end

function _G.__ClientName()
	return client and client.tocFlavor or nil
end

--------------------------------------------------------------------------------
-- Widgets
--------------------------------------------------------------------------------

--[[
	Any method not spelled out is a no-op returning nil, and every call is counted so
	a test can assert something was invoked.

	An unknown PascalCase key is treated as a method the stub has not bothered to
	implement; anything else stays nil. That distinction matters: a lower-case key is
	what the addon hangs its own child widgets off, and nil is exactly what an absent
	child looks like in the real client -- which is what the addon's `if frame.x then`
	guards are there to test.
]]
local calls = {}

local function record(name)
	calls[name] = (calls[name] or 0) + 1
end

function _G.__CallCount(name)
	return calls[name] or 0
end

local Widget = {}
Widget.__index = function(self, key)
	local method = rawget(Widget, key)
	if method then return method end
	if type(key) == "string" and key:match("^%u") then
		return function(...)
			record(key)
			return nil
		end
	end
	return nil
end

function Widget:SetScript(script, handler)
	self.__scripts = self.__scripts or {}
	self.__scripts[script] = handler
end

function Widget:GetScript(script)
	return self.__scripts and self.__scripts[script]
end

function Widget:HookScript(script, handler)
	self:SetScript(script, handler)
end

function Widget:RegisterEvent(event)
	self.__events = self.__events or {}
	self.__events[event] = true
end

function Widget:UnregisterEvent(event)
	if self.__events then self.__events[event] = nil end
end

function Widget:UnregisterAllEvents()
	self.__events = {}
end

function Widget:IsEventRegistered(event)
	return (self.__events and self.__events[event]) == true
end

function Widget:GetName() return self.__name end
function Widget:GetParent() return self.__parent end
function Widget:GetObjectType() return self.__kind end
function Widget:GetWidth() return 100 end
function Widget:GetHeight() return 100 end
function Widget:GetFrameLevel() return 1 end
function Widget:IsShown() return self.__shown == true end
function Widget:IsVisible() return self.__shown == true end
function Widget:Show() self.__shown = true; record("Show") end
function Widget:Hide() self.__shown = false; record("Hide") end
function Widget:SetShown(shown) self.__shown = shown and true or false end

local frames = {}

local function NewWidget(kind, name, parent)
	local frame = setmetatable({
		__kind = kind or "Frame",
		__name = name,
		__parent = parent,
		__shown = false,
	}, Widget)
	table.insert(frames, frame)
	if name then _G[name] = frame end
	return frame
end

-- Every frame ever created, so a test can reach one the addon keeps to itself. The
-- services' event frames are file-locals with no name, and the events they register
-- are the seam the restricted-event bugs hid in.
function _G.__Frames()
	return frames
end

function _G.__FireEvent(event, ...)
	local fired = 0
	for _, frame in ipairs(frames) do
		if frame.__events and frame.__events[event] then
			local handler = frame.__scripts and frame.__scripts.OnEvent
			if handler then
				handler(frame, event, ...)
				fired = fired + 1
			end
		end
	end
	return fired
end

_G.CreateFrame = function(kind, name, parent, template)
	record("CreateFrame")
	return NewWidget(kind, name, parent)
end

_G.UIParent = NewWidget("Frame", "UIParent")
_G.GameTooltip = NewWidget("GameTooltip", "GameTooltip")

--------------------------------------------------------------------------------
-- Looking For Group, combat and the chat edit box
--------------------------------------------------------------------------------

--[[
	The group finder as Compat.FindGroup expects to find it: Blizzard's Classic
	"LFGBrowse" UI -- LFGParentFrame with numbered tabs, the second of which shows
	LFGBrowseFrame -- and C_LFGList with the Classic Search(categoryID, activityIDs).
	On Forever (__SetClient's retailShaped) the window is the one AGC_ProbeLFG
	recorded in game, below; it lacks ToggleLFGParentFrame, and Search takes the
	mainline argument shape. A test takes the rest away a piece at a
	time to walk the degradation chain, then calls __ResetLFG to put it back.

	AGC_TEST_LFG records what was done: each search as { categoryID, ids, byFrame },
	how the tab was switched (tabRoute) and how many tab buttons were Clicked, which
	opener ran ("toggle" or "panel"), the text left in the chat edit box, and how many
	chat messages were sent -- which must stay 0. AGC_TEST_IN_COMBAT is combat lockdown.
]]
_G.AGC_TEST_LFG = {}
_G.AGC_TEST_IN_COMBAT = false
_G.InCombatLockdown = function() return _G.AGC_TEST_IN_COMBAT == true end

--[[
	Wailing Caverns twice, as a zone (category 116, "Quests & Zones", where Forever
	keeps its zones) listed first and as the dungeon: the instance must find the
	dungeon. The zone entry is made up; the categories are Forever's, from
	AGC_ProbeLFG.
]]
local LFG_ACTIVITIES = {
	[1] = { fullName = "The Deadmines", shortName = "Deadmines", categoryID = 2 },
	[2] = { fullName = "Hellfire Ramparts (Normal)", categoryID = 2 },
	[3] = { fullName = "Hellfire Ramparts (Heroic)", categoryID = 2 },
	[4] = { fullName = "Molten Core", shortName = "MC", categoryID = 114 },
	[5] = { fullName = "Wailing Caverns", shortName = "Wailing Caverns", categoryID = 116 },
	[6] = { fullName = "Wailing Caverns", shortName = "Wailing Caverns", categoryID = 2 },
}

--[[
	Two shapes of window. retailShaped is Forever as AGC_ProbeLFG recorded it on the
	real client (16001), stock UI: tabs "Create Listing" and "Group Browser",
	numTabs 2 although a third global, "Who List", exists; a Tabs array (its contents
	were not printed, so it holds all three here, the harder case); selectedTab 1
	while closed; and LFGBrowseFrame answering IsShown() true while the window is
	hidden, because a child keeps its own shown flag. BROWSE = "Browse" is assumed
	(a long-standing global string; the probe now prints it) and is what made an
	exact-label match miss "Group Browser". The other shape is the documented
	Classic one, not a recording: "Listing" and "Browse", no Tabs array, no label
	globals.

	Opening the window shows its selected tab, the FrameXML convention; hiding it
	leaves the children's flags alone, as the real client does. IsVisible is shown
	and parent shown, as in the game.
]]
function _G.__ResetLFG(retailShaped)
	local record = { searches = {}, opener = nil, chatText = nil, sent = 0, tabClicks = 0 }
	_G.LFG_LIST_BROWSE, _G.LFG_BROWSE = nil, nil
	_G.BROWSE = retailShaped and "Browse" or nil
	_G.AGC_TEST_LFG = record

	local parent = NewWidget("Frame", "LFGParentFrame")
	local listing = NewWidget("Frame", "LFGListingFrame", parent)
	local browse = NewWidget("Frame", "LFGBrowseFrame", parent)
	local who = NewWidget("Frame", "LFGWhoListFrame", parent)
	local function visible(self)
		return self.__shown == true and parent.__shown == true
	end
	listing.IsVisible, browse.IsVisible, who.IsVisible = visible, visible, visible
	local function showTab(index)
		listing.__shown = index == 1
		browse.__shown = index == 2
		who.__shown = index == 3
	end
	parent.numTabs = 2
	parent.selectedTab = 1
	parent.UpdateTabs = function() end
	--[[
		Tab switching as Blizzard_GroupFinder_VanillaStyle has it (read from the
		public wow-ui-source mirror, branch live): a function local to the parent
		frame's file does the work, reachable only through the globals
		LFGParentFrameTab<n>_OnClick. On Forever (the Mainline family) the tab
		buttons' own OnClick is a mixin method in another file that calls that local
		as if it were a global, so Click raises -- recorded in game, at
		Templates.lua:17. On the Classic family the button's OnClick is the global
		handler. tabClicks counts Clicks, which must stay 0; tabRoute is how the tab
		was last switched: "handler", or "panel" for PanelTemplates_SetTab by hand.
	]]
	_G.PanelTemplates_SetTab = function(frame, index)
		frame.selectedTab = index
		record.tabRoute = "panel"
	end
	local labels = retailShaped and { "Create Listing", "Group Browser", "Who List" }
		or { "Listing", "Browse", "Who List" }
	local tabs = {}
	for index = 1, 3 do
		local handler = "LFGParentFrameTab" .. index .. "_OnClick"
		_G[handler] = function()
			_G.PanelTemplates_SetTab(parent, index)
			showTab(index)
			parent:UpdateTabs()
			record.tabRoute = "handler"
		end
		local tab = NewWidget("Button", "LFGParentFrameTab" .. index, parent)
		tab.__text = labels[index]
		tab.GetText = function(self) return self.__text end
		tab.Click = function()
			record.tabClicks = record.tabClicks + 1
			if retailShaped then
				error("Blizzard_GroupFinder_VanillaStyle/Mainline/Templates.lua:17: "
					.. "attempt to call a nil value")
			end
			_G[handler]()
		end
		tabs[index] = tab
	end

	--[[
		The Browse frame's selection and search, after the same source:
		SetSelectedSearchActivities(activityIDs) sets the category dropdown from the
		first activity, selects each id in that category and calls the global
		LFGBrowse_DoSearch(), which reads the dropdowns, searches unless a search is
		in flight, and marks the frame searching. Its Search is made in this stub
		client's own shape, and recorded with byFrame so a test can tell it from one
		Compat made itself. An empty selection searching the whole category is left out.
	]]
	local inFrameSearch = false
	browse.searching = false
	browse.CategoryDropdown = {
		selectedCategoryID = 0,
		GetValue = function(self) return self.selectedCategoryID end,
		SetValue = function(self, value) self.selectedCategoryID = value end,
	}
	browse.ActivityDropdown = {
		selectedValues = {},
		ValueReset = function(self) self.selectedValues = {} end,
		ValueSetSelected = function(self, value, selected)
			for position, held in ipairs(self.selectedValues) do
				if held == value then
					if not selected then table.remove(self.selectedValues, position) end
					return
				end
			end
			if selected then self.selectedValues[#self.selectedValues + 1] = value end
		end,
		SetEnabled = function() end,
	}
	_G.LFGBrowse_DoSearch = function()
		if browse.searching then return end
		local categoryID = browse.CategoryDropdown:GetValue()
		if categoryID > 0 then
			local ids = browse.ActivityDropdown.selectedValues
			inFrameSearch = true
			local ok, problem
			if retailShaped then
				ok, problem = pcall(_G.C_LFGList.Search, categoryID, 0, 0, nil, false, nil, ids)
			else
				ok, problem = pcall(_G.C_LFGList.Search, categoryID, ids)
			end
			inFrameSearch = false
			if not ok then error(problem, 0) end
			browse.searching = true
		end
	end
	browse.SetSelectedSearchActivities = function(self, activityIDs)
		if not self.CategoryDropdown or not self.ActivityDropdown then return end
		local firstCategoryID = 0
		if activityIDs then
			self.ActivityDropdown:ValueReset()
			for _, activityID in ipairs(activityIDs) do
				local info = activityID ~= 0 and _G.C_LFGList.GetActivityInfoTable(activityID)
				if info then
					if firstCategoryID == 0 then
						firstCategoryID = info.categoryID
						self.CategoryDropdown:SetValue(info.categoryID)
					end
					if info.categoryID == firstCategoryID then
						self.ActivityDropdown:ValueSetSelected(activityID, true)
					end
				end
			end
		end
		self.ActivityDropdown:SetEnabled(true)
		_G.LFGBrowse_DoSearch()
	end
	if retailShaped then
		parent.Tabs = tabs
		browse.__shown = true
	end
	parent.Show = function(self)
		self.__shown = true
		showTab(self.selectedTab)
	end
	parent.Hide = function(self)
		self.__shown = false
	end

	if retailShaped then
		_G.ToggleLFGParentFrame = nil
	else
		_G.ToggleLFGParentFrame = function()
			record.opener = "toggle"
			if parent.__shown then parent:Hide() else parent:Show() end
		end
	end
	_G.ShowUIPanel = function(frame)
		record.opener = "panel"
		frame:Show()
	end

	_G.C_LFGList = {
		GetAvailableCategories = function() return { 2, 114, 116 } end,
		GetAvailableActivities = function(categoryID)
			local ids = {}
			for id, info in pairs(LFG_ACTIVITIES) do
				if not categoryID or info.categoryID == categoryID then ids[#ids + 1] = id end
			end
			table.sort(ids)
			return ids
		end,
		GetActivityInfoTable = function(id)
			local info = LFG_ACTIVITIES[id]
			if not info then return nil end
			return { fullName = info.fullName, shortName = info.shortName,
				categoryID = info.categoryID }
		end,
		--[[
			Two shapes. The Classic line's Search(categoryID, activityIDs), and on
			Forever the mainline one the Group Finder module calls (its
			services/Model.lua): Search(categoryID, filters, preferredFilters,
			languageFilter, crossFaction, advancedFilter, activityIDs). A table where
			Forever wants its filters number is rejected, as a typed C API would.
		]]
		Search = function(categoryID, second, ...)
			local ids = second
			if retailShaped then
				if type(second) ~= "number" then
					error("bad argument #2 to 'Search' (number expected)")
				end
				ids = select(5, ...)
			end
			record.searches[#record.searches + 1] = { categoryID = categoryID, ids = ids,
				byFrame = inFrameSearch }
		end,
	}

	local editBox = NewWidget("EditBox", "ChatFrame1EditBox")
	editBox.SetText = function(self, text)
		self.__text = text
		record.chatText = text
	end
	editBox.GetText = function(self) return self.__text end
	_G.DEFAULT_CHAT_FRAME = { editBox = editBox }
	_G.ChatEdit_ActivateChat = function(box)
		record.chatVia = "activate"
		box:Show()
	end
	_G.ChatEdit_ChooseBoxForSend = function() return editBox end
	_G.ChatFrame_OpenChat = function(text)
		record.chatVia = "open"
		editBox:Show()
		editBox:SetText(text)
	end
	_G.ChatFrameUtil = nil
	_G.SendChatMessage = function() record.sent = record.sent + 1 end
end

--------------------------------------------------------------------------------
-- C_* namespaces
--------------------------------------------------------------------------------

_G.C_AddOns = {
	-- The loaded .toc is the client's own answer about what it is, and the only
	-- reliable Forever signal once the project id started moving between builds.
	GetAddOnMetadata = function(_, field)
		if field == "X-TocFlavor" then return client and client.tocFlavor end
		if field == "Version" then return "0.0.0-test" end
		return nil
	end,
	GetAddOnInfo = function(name)
		return name, name, "", true, nil
	end,
	IsAddOnLoaded = function() return false end,
}

local timers = {}

_G.C_Timer = {
	After = function(delay, callback)
		table.insert(timers, { delay = delay, callback = callback })
	end,
	NewTicker = function() return { Cancel = function() end } end,
}

-- Timers are queued rather than run, so a test decides when deferred work happens.
function _G.__RunTimers()
	local queued = timers
	timers = {}
	for _, timer in ipairs(queued) do
		timer.callback()
	end
	return #queued
end

_G.C_Seasons = nil   -- set by __SetClient

_G.C_Item = {
	DoesItemExistByID = function() return true end,
	IsItemDataCachedByID = function() return true end,
	RequestLoadItemDataByID = function() end,
	GetItemInfo = ItemInfo,
}

_G.C_Map = {
	GetMapInfo = function(mapID)
		if not mapID then return nil end
		return { mapID = mapID, name = "Zone " .. tostring(mapID), mapType = 3 }
	end,
	GetBestMapForUnit = function() return 1 end,
}

--[[
	The Encounter Journal, cold.

	Blizzard's UI calls C_EncounterJournal.OnOpen() when its frame is shown, and that
	UI does not load on Forever, so a first read genuinely reports nothing. Returning
	empty is therefore the honest default and the case ForeverContentService's
	"unknown beats hidden" rule is written for. __SetJournal() fills it when a test
	wants the other branch.
]]
local journal = {}

function _G.__SetJournal(instanceIDs)
	journal = instanceIDs or {}
end

_G.C_EncounterJournal = {
	InstanceHasLoot = function() return false end,
}

_G.EJ_GetNumTiers = function() return #journal > 0 and 1 or 0 end

_G.EJ_GetInstanceByIndex = function(index, isRaid)
	if isRaid then return nil end
	local id = journal[index]
	if not id then return nil end
	return id, "Journal instance " .. tostring(id)
end

_G.EJ_GetEncounterInfoByIndex = function() return nil end

--[[
	Quests this character has handed in, settable by a test. Nothing is completed by
	default, which is the state a fresh character is in and the one most assertions
	want; a test that needs the other branch puts the id in here.
]]
_G.AGC_TEST_COMPLETED_QUESTS = {}

-- Quests in this character's log, by id, settable by a test the same way. Empty by
-- default: nobody is on anything.
_G.AGC_TEST_ON_QUESTS = {}

--[[
	The quest log, as the rows a test puts in it: { title = ..., isHeader = true }
	for a zone header and { title = ... } for a quest under the one above it. The
	levelling reminder counts a character's open quests by zone that way, so the
	grouping is the part worth driving.
]]
_G.AGC_TEST_QUEST_LOG = {}

_G.C_QuestLog = {
	IsQuestFlaggedCompleted = function(questID)
		return _G.AGC_TEST_COMPLETED_QUESTS[questID] == true
	end,
	IsOnQuest = function(questID) return _G.AGC_TEST_ON_QUESTS[questID] == true end,
	GetNumQuestLogEntries = function() return #_G.AGC_TEST_QUEST_LOG end,
	GetInfo = function(index) return _G.AGC_TEST_QUEST_LOG[index] end,
	GetQuestIDForLogIndex = function() return nil end,
}

_G.C_CombatLog = {
	GetCurrentEventInfo = function() return nil end,
}

--------------------------------------------------------------------------------
-- Loose globals
--------------------------------------------------------------------------------

--[[
	The instance the player is standing in, settable so the dungeon tracker can be
	put inside one: AGC_TEST_INSTANCE = { name = "The Deadmines", type = "party" }.
	nil leaves the default every earlier test was written against.
]]
_G.AGC_TEST_INSTANCE = nil
_G.GetInstanceInfo = function()
	local instance = _G.AGC_TEST_INSTANCE
	if instance then
		return instance.name, instance.type or "party", instance.difficultyID or 1, "Normal", 5
	end
	return "Test Instance", "party", 1, "Normal", 5
end
_G.GetRealmName = function() return "TestRealm" end
_G.UnitName = function() return "Tester" end
--[[
	The player's class and level are settable, because what a class can wear and
	wield is exactly the kind of rule worth checking as more than one character.
	A test sets AGC_TEST_CLASS / AGC_TEST_LEVEL and the defaults stand otherwise.
]]
_G.AGC_TEST_CLASS = "WARRIOR"
_G.AGC_TEST_LEVEL = 60
_G.UnitClass = function()
	local token = _G.AGC_TEST_CLASS or "WARRIOR"
	return token:sub(1, 1) .. token:sub(2):lower(), token, 1
end
_G.UnitLevel = function() return _G.AGC_TEST_LEVEL or 60 end
_G.UnitFactionGroup = function() return "Alliance", "Alliance" end
--[[
	Where the player is standing, and whether that counts as an instance. The
	levelling reminder records the zone an XP gain happened in and throws away
	gains earned inside a dungeon, so a test needs both halves.
]]
_G.AGC_TEST_ZONE = "Elwynn Forest"
_G.AGC_TEST_IN_INSTANCE = false
_G.GetRealZoneText = function() return _G.AGC_TEST_ZONE end
_G.GetZoneText = function() return _G.AGC_TEST_ZONE end
_G.IsInInstance = function()
	if _G.AGC_TEST_IN_INSTANCE then return true, "party" end
	return false, "none"
end
_G.UnitGUID = function() return "Player-1-00000001" end
-- Whether the player is dead or a ghost, for a corpse run: AGC_TEST_DEAD = true.
_G.AGC_TEST_DEAD = false
_G.UnitIsDeadOrGhost = function() return _G.AGC_TEST_DEAD == true end
--[[
	The client's error handler, counting what reaches it, so a test can tell an
	error that was reported from one that was swallowed.
]]
_G.AGC_TEST_ERRORS = {}
_G.geterrorhandler = function()
	return function(err)
		table.insert(_G.AGC_TEST_ERRORS, tostring(err))
	end
end
_G.GetInventoryItemID = function(_, slot) return _G.AGC_TEST_EQUIPPED[slot] end
--[[
	The equipped item's link, whose second field is its enchant: AGC_TEST_ENCHANTS[slot]
	= enchantID for an enchanted item, nothing for a bare one. Empty by default.

	Two spellings of "no enchant", because links have carried both: the empty fields
	of the modern client on Forever, zeros on the Classic line. Like the item-level
	split this is not a claim about which client writes which -- it is so each
	spelling is read on some client.
]]
_G.AGC_TEST_ENCHANTS = {}
_G.GetInventoryItemLink = function(_, slot)
	local itemID = _G.AGC_TEST_EQUIPPED[slot]
	if not itemID then return nil end
	local enchant = _G.AGC_TEST_ENCHANTS[slot]
	local fields
	if client and client.retailShaped then
		fields = ("%d:%s::::::::60:::::"):format(itemID, enchant and tostring(enchant) or "")
	else
		fields = ("%d:%d:0:0:0:0:0:0:60"):format(itemID, enchant or 0)
	end
	return ("|cffa335ee|Hitem:%s|h[Item %d]|h|r"):format(fields, itemID)
end
_G.GetItemInfo = ItemInfo
_G.GetItemInfoInstant = ItemInfoInstant   -- moved to C_Item by __SetClient on Forever
_G.GetNumLootItems = function() return 0 end
_G.GetLootSlotLink = function() return nil end
--[[
	Saved instances, settable: AGC_TEST_SAVED = { { name = "Molten Core", locked = true,
	resetsIn = 3600, isRaid = true } }. Empty by default, which is a character saved to
	nothing -- what every earlier assertion was written against. RequestRaidInfo only
	counts its calls; the server's answer, UPDATE_INSTANCE_INFO, is fired by a test.

	Present on every client. Whether Forever has these is what /agcprobe is there to
	find out, so a client without them is driven inside the test by removing them.
]]
_G.AGC_TEST_SAVED = {}
_G.AGC_TEST_RAID_INFO_REQUESTS = 0
_G.GetNumSavedInstances = function() return #_G.AGC_TEST_SAVED end
_G.GetSavedInstanceInfo = function(index)
	local saved = _G.AGC_TEST_SAVED[index]
	if not saved then return nil end
	-- name, id, reset, difficulty, locked, extended, instanceIDMostSig, isRaid,
	-- maxPlayers, difficultyName, numEncounters, encounterProgress. The last two are
	-- nil unless a test sets them, which is a client that does not report progress.
	return saved.name, index, saved.resetsIn or 0, 9, saved.locked == true,
		saved.extended == true, 0, saved.isRaid == true, 40, "Normal",
		saved.numEncounters, saved.progress
end
_G.RequestRaidInfo = function()
	_G.AGC_TEST_RAID_INFO_REQUESTS = _G.AGC_TEST_RAID_INFO_REQUESTS + 1
end
_G.CombatLogGetCurrentEventInfo = function() return nil end
_G.PlaySoundFile = function() end
_G.GetTime = function() return 1000.0 end
_G.INSTANCE_RESET_SUCCESS = "%s has been reset."
_G.RAID_CLASS_COLORS = setmetatable({}, {
	__index = function() return { r = 1, g = 1, b = 1, colorStr = "ffffffff" } end,
})
_G.Settings = {
	RegisterAddOnCategory = function() end,
	RegisterVerticalLayoutCategory = function() return {} end,
	CreateCheckbox = function() end,
	RegisterAddOnSetting = function() return {} end,
}
_G.SlashCmdList = {}

-- Blizzard's own, verbatim in behaviour: the widget types are built with it, so a
-- stub that merged differently would test a different inheritance chain.
_G.Mixin = function(object, ...)
	for i = 1, select("#", ...) do
		for key, value in pairs((select(i, ...))) do
			object[key] = value
		end
	end
	return object
end

-- ui/Component.lua builds every component with it.
_G.CreateFromMixins = function(...)
	return _G.Mixin({}, ...)
end

_G.strsplit = function(sep, text)
	local out = {}
	for piece in tostring(text):gmatch("([^" .. sep .. "]+)") do
		table.insert(out, piece)
	end
	return table.unpack(out)
end

_G.wipe = function(t)
	for key in pairs(t) do t[key] = nil end
	return t
end

_G.time = os.time
_G.date = os.date
--[[
	The server's clock, settable so the tracker's run timer can be checked to the
	second: AGC_TEST_NOW = 1000. nil falls back to the real clock.
]]
_G.AGC_TEST_NOW = nil
_G.GetServerTime = function() return _G.AGC_TEST_NOW or os.time() end

-- WoW's string metatable carries these; Lua's does not.
local stringMeta = getmetatable("")
stringMeta.__index.trim = function(self)
	return (self:gsub("^%s+", ""):gsub("%s+$", ""))
end

_G.__SetClient("era")
