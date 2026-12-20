-- Wiring: decides whether this client is one the addon is for, and sends the game's
-- own "open Looking For Group" calls (micro button, keybind, the eye) to our window.

local _, ns = ...

local BLIZZARD_FINDER = "Blizzard_GroupFinder_VanillaStyle"

-- A translated string from the client, or the fallback when this client has no
-- string by that name. Text the player reads comes from here so it matches the
-- rest of the game and its language.
function ns.L(key, fallback)
	local text = _G[key]
	if type(text) == "string" and text ~= "" then
		return text
	end
	return fallback
end

-- What the window is currently showing. One table so the three views agree.
ns.state = {
	categoryID = nil, -- the category picked on the first screen
	selected = {}, -- activities ticked on the create screen
	filter = {}, -- activities ticked in the search filter
	playstyleFilter = {}, -- playstyles ticked in the search filter
	roleFilter = {}, -- roles ticked in the search filter
	playersOnly = false, -- search filter: hide groups, show lone players only
	collapsed = {}, -- activity groups the player has opened or closed
	selectedResult = nil, -- the search result that is highlighted
	searching = false,
	searchFailed = false,
	submitted = false, -- we sent a listing change and are waiting to hear back
	questID = nil, -- set when the window was opened for a quest
	playstyle = nil, -- the playstyle picked on the create screen, if any
}

local IsSupportedClient = ns.Compat.IsForever

local function CanOpen()
	return IsSupportedClient() and C_LFGInfo.CanPlayerUsePremadeGroup()
end

-- Our window borrows pieces of Blizzard's finder (its comment box, its result
-- tooltip, its role-count display), so that has to be loaded first.
local function EnsureBlizzardFinder()
	if not C_AddOns.IsAddOnLoaded(BLIZZARD_FINDER) then
		C_AddOns.LoadAddOn(BLIZZARD_FINDER)
	end
	return LFGParentFrame ~= nil
end

-- ShowUIPanel places the window where the game places its own panels. From addon
-- code it is refused in combat, so fall back to a plain show there. A window the
-- player has dragged somewhere is no longer a game panel and is just shown.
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

-- Opens straight onto search results for some activities. The game asks for this
-- with LFG_LIST_SHOW_SEARCH; the search itself has already been sent by then.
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

-- Opens on the groups listed for one quest, from the eye in the quest tracker.
-- Has to run from a click, because it sends a search.
function ns.OpenQuest(questID)
	local categoryID = ns.Quest.GetCategory()
	if not questID or not categoryID or not CanOpen() then
		return ns.Open()
	end
	local state = ns.state
	state.categoryID = categoryID
	state.questID = questID
	-- The whole category is searched and then narrowed to the quest: there is
	-- no telling which zone a leader filed their group under.
	state.filter = {}
	ns.UI.StartSearch()
	return ns.Open("search")
end

---------------------------------------------------------------------------
-- Taking over the game's "open the group finder" calls
---------------------------------------------------------------------------

-- Everything in the game that opens the finder goes through these two globals, so
-- wrapping them is the one place that catches the micro button, the keybind and
-- the minimap eye. The Who list lives in the same Blizzard window on Forever; a
-- request for that tab is passed through untouched.
local installed = false

local function WantsBlizzardWindow(tab)
	if ns.useBlizzardWindow then
		return true
	end
	-- nil is "whatever was open last"; 1 and 2 are listing and browsing.
	return tab ~= nil and tab ~= 1 and tab ~= 2
end

local function InstallOpeners()
	if installed or type(LFGVanilla_ToggleFrame) ~= "function" or type(LFGVanilla_ShowFrame) ~= "function" then
		return
	end
	installed = true

	local blizzardToggle, blizzardShow = LFGVanilla_ToggleFrame, LFGVanilla_ShowFrame
	ns.blizzardShow = blizzardShow

	LFGVanilla_ToggleFrame = function(tab)
		if WantsBlizzardWindow(tab) or not CanOpen() then
			return blizzardToggle(tab)
		end
		ns.Toggle()
	end

	LFGVanilla_ShowFrame = function(tab)
		if WantsBlizzardWindow(tab) or not CanOpen() then
			return blizzardShow(tab)
		end
		ns.Open()
	end

	-- Once the stock window has been asked for and then closed, go back to ours.
	LFGParentFrame:HookScript("OnHide", function()
		ns.useBlizzardWindow = false
	end)
end

-- The stock window, for the one thing ours does not have: the Who list.
function ns.OpenBlizzardWindow()
	if not EnsureBlizzardFinder() then
		return
	end
	InstallOpeners()
	ns.Close()
	ns.useBlizzardWindow = true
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
	end
end)
