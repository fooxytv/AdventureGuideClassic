local _, ns = ...

local BLIZZARD_FINDER = "Blizzard_GroupFinder_VanillaStyle"
local WHO_TAB = 3

local IsSupportedClient = ns.Compat.IsForever
local installed = false

function ns.L(key, fallback)
	local text = _G[key]
	if type(text) == "string" and text ~= "" then
		return text
	end
	local own = ns.strings and ns.strings[key]
	if type(own) == "string" and own ~= "" then
		return own
	end
	return fallback
end

ns.state = {
	categoryID = nil,
	selected = {},
	filter = {},
	playstyleFilter = {},
	roleFilter = {},
	playersOnly = false,
	groupsOnly = false,
	nearbyOnly = false,
	collapsed = {},
	selectedResult = nil,
	searching = false,
	searchFailed = false,
	searchAnswered = false,
	createFromSearch = false,
	submitted = false,
	questID = nil,
	playstyle = nil,
}

local function CanOpen()
	return IsSupportedClient() and C_LFGInfo.CanPlayerUsePremadeGroup()
end

local function EnsureBlizzardFinder()
	if not C_AddOns.IsAddOnLoaded(BLIZZARD_FINDER) then
		C_AddOns.LoadAddOn(BLIZZARD_FINDER)
	end
	return LFGParentFrame ~= nil
end

local function ShowWindow(frame)
	if InCombatLockdown() or ns.UI.IsFree() then
		frame:Show()
	else
		ShowUIPanel(frame)
	end
end

local function HideWindow(frame)
	if InCombatLockdown() or ns.UI.IsFree() then
		frame:Hide()
	else
		HideUIPanel(frame)
	end
end

function ns.Open(panelName)
	if not CanOpen() or not EnsureBlizzardFinder() then
		return false
	end
	ns.UI.Build()
	if panelName then
		ns.UI.ShowPanel(panelName)
	end
	ShowWindow(ns.UI.frame)
	return true
end

function ns.Close()
	if ns.UI.frame then
		HideWindow(ns.UI.frame)
	end
end

function ns.Toggle()
	if ns.UI.frame and ns.UI.frame:IsShown() then
		ns.Close()
	else
		ns.Open()
	end
end

function ns.OpenSearch(activityIDs)
	local first = activityIDs and activityIDs[1] and C_LFGList.GetActivityInfoTable(activityIDs[1])
	if not first then
		return ns.Open()
	end
	local state = ns.state
	state.categoryID = first.categoryID
	state.questID = nil
	state.filter = {}
	ns.Model.SetMany(state.filter, activityIDs, true)
	ns.UI.ExpectResults()
	return ns.Open("search")
end

function ns.OpenQuest(questID)
	local categoryID = ns.Quest.GetCategory()
	if not questID or not categoryID or not CanOpen() then
		return ns.Open()
	end
	local state = ns.state
	state.categoryID = categoryID
	state.questID = questID
	state.filter = {}
	ns.UI.StartSearch()
	return ns.Open("search")
end

local function WantsBlizzardWindow()
	return ns.useBlizzardWindow == true
end

local function SetStockWhoListening(listening)
	local whoList = LFGWhoListFrame
	if not whoList then
		return
	end
	if listening then
		whoList:RegisterEvent("WHO_LIST_UPDATE")
	else
		whoList:UnregisterEvent("WHO_LIST_UPDATE")
	end
end

local function HandleWhoTab(tab, toggle)
	if tab ~= WHO_TAB then
		return false
	end
	if ns.UI.IsLookingUp() then
		return true
	end
	if toggle and ns.UI.frame and ns.UI.frame:IsShown() and ns.UI.current == "who" then
		ns.Close()
	else
		ns.Open("who")
	end
	return true
end

local function InstallOpeners()
	if
		installed
		or type(LFGVanilla_ToggleFrame) ~= "function"
		or type(LFGVanilla_ShowFrame) ~= "function"
	then
		return
	end
	installed = true

	local blizzardToggle, blizzardShow = LFGVanilla_ToggleFrame, LFGVanilla_ShowFrame
	ns.blizzardShow = blizzardShow

	LFGVanilla_ToggleFrame = function(tab)
		if WantsBlizzardWindow() or not CanOpen() then
			SetStockWhoListening(true)
			return blizzardToggle(tab)
		end
		if not HandleWhoTab(tab, true) then
			ns.Toggle()
		end
	end

	LFGVanilla_ShowFrame = function(tab)
		if WantsBlizzardWindow() or not CanOpen() then
			SetStockWhoListening(true)
			return blizzardShow(tab)
		end
		if not HandleWhoTab(tab, false) then
			ns.Open()
		end
	end

	LFGParentFrame:HookScript("OnHide", function()
		ns.useBlizzardWindow = false
		SetStockWhoListening(false)
	end)
	SetStockWhoListening(false)
end

function ns.OpenBlizzardWindow()
	if not EnsureBlizzardFinder() then
		return
	end
	InstallOpeners()
	ns.Close()
	ns.useBlizzardWindow = true
	SetStockWhoListening(true)
	ns.blizzardShow(1)
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:RegisterEvent("PLAYER_LOGIN")
loader:RegisterEvent("LFG_LIST_SHOW_SEARCH")
loader:SetScript("OnEvent", function(_, event, ...)
	if not IsSupportedClient() then
		return
	end
	if event == "LFG_LIST_SHOW_SEARCH" then
		ns.OpenSearch(...)
	else
		InstallOpeners()
		ns.UI.InstallQuestButton()
		ns.UI.InstallQuestieButton()
		ns.UI.InstallEllesmereButton()
		ns.UI.InstallOptions()
		ns.UI.InstallInviteRoles()
	end
end)
