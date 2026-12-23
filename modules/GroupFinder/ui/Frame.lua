-- The window itself: a standard Blizzard portrait frame holding three views
-- (pick a category, search results, create a listing), laid out the way retail's
-- Premade Groups is.

local _, ns = ...

local UI = {}
ns.UI = UI

local L = ns.L
local Model = ns.Model

UI.WIDTH = 440
UI.HEIGHT = 500
UI.panels = {}
UI.current = "category"

-- A view that fills the window. Each view gets :Refresh() when it is shown and
-- may define :OnEvent(event, ...).
function UI.NewPanel(name)
	local panel = CreateFrame("Frame", nil, UI.frame)
	panel:SetAllPoints()
	panel:Hide()
	UI.panels[name] = panel
	return panel
end

function UI.ShowPanel(name)
	UI.current = name
	-- The group screens share one side tab; remember which of them was up, so
	-- coming back from the Who tab returns to it.
	if name ~= "who" then
		UI.groupPanel = name
	end
	for panelName, panel in pairs(UI.panels) do
		panel:SetShown(panelName == name)
	end
	UI.UpdateTabs()
	local panel = UI.panels[name]
	if panel and panel:IsVisible() and panel.Refresh then
		panel:Refresh()
	end
end

---------------------------------------------------------------------------
-- Side tabs
---------------------------------------------------------------------------
-- The icon tabs down the window's right edge, as on the stock finder: one for
-- the group screens, one for the Who list.

local TABS = {
	{ key = "groups", icon = "Interface\\ICONS\\INV_Helmet_08", tooltip = { "LFGLIST_NAME", "Premade Groups" } },
	{ key = "who", icon = "Interface\\ICONS\\INV_OwlDragonMount", tooltip = { "WHO_LIST", "Who List" } },
}

function UI.CurrentTab()
	return UI.current == "who" and "who" or "groups"
end

function UI.SetTab(key)
	if key == UI.CurrentTab() then
		return
	end
	if key == "who" then
		UI.ShowPanel("who")
	else
		local panel = UI.groupPanel or "category"
		-- The listing may have come or gone while the Who tab was up.
		if panel == "category" and C_LFGList.HasActiveEntryInfo() then
			panel = "requests"
		end
		UI.ShowPanel(panel)
	end
end

function UI.UpdateTabs()
	local current = UI.CurrentTab()
	for _, tab in ipairs(UI.tabs or {}) do
		tab:SetChecked(tab.key == current)
	end
end

local function CreateTab(frame, info, previous)
	-- Blizzard's own side tab, the one the stock finder's tabs are made from.
	local tab = CreateFrame("Frame", nil, frame, "LargeSideTabButtonTemplate")
	tab.key = info.key
	tab.tooltipText = L(info.tooltip[1], info.tooltip[2])
	tab.Icon:SetTexture(info.icon)
	tab.Icon:SetTexCoord(0.03125, 0.96875, 0.03125, 0.96875)
	-- As the stock finder's tabs: the icon fills the tab and is cut to its shape
	-- by the template's mask. The template sizes it whenever the tab is (un)lit.
	tab.fillToInterior = true
	if previous then
		tab:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, -2)
	else
		tab:SetPoint("TOPLEFT", frame, "TOPRIGHT", 0, -60)
	end

	tab:EnableMouse(true)
	tab:SetScript("OnMouseDown", tab.OnMouseDown)
	tab:SetScript("OnEnter", tab.OnEnter)
	tab:SetScript("OnLeave", tab.OnLeave)
	tab:SetScript("OnMouseUp", function(self, button, upInside)
		-- The template's own handler presses the icon back out and plays the sound.
		if self.OnMouseUp then
			self:OnMouseUp(button, upInside)
		end
		if button == "LeftButton" and upInside then
			UI.SetTab(self.key)
		end
	end)
	return tab
end

-- The dark inset every view sits its content in, with retail's group finder art.
function UI.CreateInset(panel, top, bottom)
	local inset = CreateFrame("Frame", nil, panel, "InsetFrameTemplate")
	inset:SetPoint("TOPLEFT", 6, top)
	inset:SetPoint("BOTTOMRIGHT", -8, bottom)

	local art = inset:CreateTexture(nil, "BACKGROUND", nil, 1)
	art:SetAtlas("groupfinder-background")
	art:SetPoint("TOPLEFT", 3, -3)
	art:SetPoint("BOTTOMRIGHT", -3, 3)
	inset.CustomBG = art
	return inset
end

function UI.CreateButton(panel, text, width)
	local button = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	button:SetSize(width or 135, 22)
	button:SetText(text)
	return button
end

-- The square refresh button from retail's group finder: a real button that
-- presses in, with the refresh arrow on it.
function UI.CreateRefreshButton(panel, tooltip)
	local button = CreateFrame("Button", nil, panel)
	button:SetSize(32, 32)
	button:SetNormalTexture("Interface\\Buttons\\UI-SquareButton-Up")
	button:SetPushedTexture("Interface\\Buttons\\UI-SquareButton-Down")
	button:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
	button.Icon = button:CreateTexture(nil, "ARTWORK", nil, 5)
	button.Icon:SetTexture("Interface\\Buttons\\UI-RefreshButton")
	button.Icon:SetSize(16, 16)
	button.Icon:SetPoint("CENTER", -1, 0)
	button:SetScript("OnMouseDown", function(self)
		self.Icon:SetPoint("CENTER", -2, -1)
	end)
	button:SetScript("OnMouseUp", function(self)
		self.Icon:SetPoint("CENTER", -1, 0)
	end)
	button:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(tooltip, HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b)
		GameTooltip:Show()
	end)
	button:SetScript("OnLeave", GameTooltip_Hide)
	return button
end

-- A disabled button still explains itself on hover, as Blizzard's do.
function UI.SetButtonReason(button, reason)
	button.reason = reason
	if button.reasonHooked then
		return
	end
	button.reasonHooked = true
	button:SetMotionScriptsWhileDisabled(true)
	button:HookScript("OnEnter", function(self)
		if self.reason and not self:IsEnabled() then
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(self.reason, RED_FONT_COLOR.r, RED_FONT_COLOR.g, RED_FONT_COLOR.b, 1, true)
			GameTooltip:Show()
		end
	end)
	button:HookScript("OnLeave", GameTooltip_Hide)
end

function UI.CategoryName(categoryID)
	local info = categoryID and C_LFGList.GetLfgCategoryInfo(categoryID)
	return info and info.name or ""
end

-- Sends a search for the current category and filter, and puts the window in its
-- "searching" state. Has to run from a click or key press.
function UI.StartSearch()
	local state = ns.state
	if Model.Search(state.categoryID, state.filter) then
		UI.ExpectResults()
	end
end

-- Marks a search as under way. If the server never answers (a search sent without
-- a click is dropped silently), stop saying "Searching" after a few seconds.
local SEARCH_TIMEOUT = 5
local searchToken = 0

function UI.ExpectResults()
	local state = ns.state
	state.searching = true
	state.searchFailed = false
	state.searchAnswered = false
	state.selectedResult = nil

	searchToken = searchToken + 1
	local token = searchToken
	C_Timer.After(SEARCH_TIMEOUT, function()
		if token == searchToken and state.searching then
			state.searching = false
			local panel = UI.panels.search
			if panel and panel:IsVisible() then
				panel:UpdateResults()
			end
		end
	end)
end

-- The eye in the window's corner is Blizzard's own animated eye (the minimap
-- queue button's), laid over the still portrait: it looks around while you are
-- listed and reacts when the mouse is over it, and is hidden otherwise so the
-- still portrait shows. Drawn at the size its art was made for and scaled as a
-- whole, which is how it stays sharp.
local EYE_NATIVE_SIZE = 45

-- The same eye built by hand, for a client without Blizzard's template: the
-- sheet of frames it plays while searching, at the size the art was made for.
local function CreateFlipbookEye(container)
	local eye = CreateFrame("Frame", nil, container)
	eye:SetSize(EYE_NATIVE_SIZE, EYE_NATIVE_SIZE)
	eye.Texture = eye:CreateTexture(nil, "OVERLAY")
	eye.Texture:SetAtlas("groupfinder-eye-flipbook-searching")
	eye.Texture:SetSize(44, 44)
	eye.Texture:SetPoint("CENTER")
	-- 80 frames in 8 rows of 11, over two seconds: Blizzard's own numbers.
	eye.Anim = eye:CreateAnimationGroup()
	eye.Anim:SetLooping("REPEAT")
	local flip = eye.Anim:CreateAnimation("FlipBook")
	flip:SetTarget(eye.Texture)
	flip:SetDuration(2)
	flip:SetOrder(1)
	flip:SetFlipBookRows(8)
	flip:SetFlipBookColumns(11)
	flip:SetFlipBookFrames(80)
	flip:SetFlipBookFrameWidth(0)
	flip:SetFlipBookFrameHeight(0)
	local function play(self)
		if not self.Anim:IsPlaying() then
			self.Anim:Play()
		end
	end
	eye.StartSearchingAnimation = play
	eye.StartHoverAnimation = play
	eye.StopAnimating = function(self)
		self.Anim:Stop()
	end
	return eye
end

-- Blizzard's eye is made of several small frames, one per animation, each fixed
-- to the game's middle layer. Left like that they sit behind our window, where
-- they play unseen, so they are brought up to just above the portrait.
local function RaiseEye(eye)
	local container = eye:GetParent()
	if not container then
		return
	end
	local strata = container:GetFrameStrata()
	local level = (container:GetFrameLevel() or 0) + 10
	for _, part in ipairs({ eye, eye:GetChildren() }) do
		if strata then
			part:SetFrameStrata(strata)
		end
		part:SetFrameLevel(level)
	end
end

local function CreateEye(frame)
	local container = frame.PortraitContainer or frame
	local ok, eye = pcall(CreateFrame, "Frame", nil, container, "EyeTemplate")
	if not ok or not eye or not eye.StartSearchingAnimation then
		eye = CreateFlipbookEye(container)
	end
	local portrait = container.portrait
	local width = portrait and portrait:GetWidth() or 0
	if not width or width < 20 then
		width = 62
	end
	eye:SetScale(width / EYE_NATIVE_SIZE)
	eye:SetPoint("CENTER", portrait or container, "CENTER", 0, 0)
	eye:Hide()

	-- The mouse over the corner, whether or not the eye is showing.
	eye.Hover = CreateFrame("Frame", nil, container)
	eye.Hover:SetAllPoints(portrait or eye)
	eye.Hover:EnableMouse(true)
	eye.Hover:SetScript("OnEnter", function()
		eye.hovered = true
		UI.UpdateEye()
	end)
	eye.Hover:SetScript("OnLeave", function()
		eye.hovered = false
		UI.UpdateEye()
	end)
	return eye
end

function UI.UpdateEye()
	local eye = UI.eye
	if not eye then
		return
	end
	-- Each time, as a window that is brought to the front moves up a layer.
	RaiseEye(eye)
	local mode = eye.hovered and "hover" or (C_LFGList.HasActiveEntryInfo() and "searching") or nil
	if mode == eye.mode then
		return
	end
	eye.mode = mode
	eye:SetShown(mode ~= nil)
	if mode == "hover" then
		eye:StartHoverAnimation()
	elseif mode == "searching" then
		eye:StartSearchingAnimation()
	else
		eye:StopAnimating()
	end
end

-- A small square button with an icon on it, in the same art as the refresh
-- button: the tick and the cross on a request.
function UI.CreateSquareIconButton(parent, size, atlas, texture, tooltip)
	local button = CreateFrame("Button", nil, parent)
	button:SetSize(size, size)
	button:SetNormalTexture("Interface\\Buttons\\UI-SquareButton-Up")
	button:SetPushedTexture("Interface\\Buttons\\UI-SquareButton-Down")
	button:SetDisabledTexture("Interface\\Buttons\\UI-SquareButton-Disabled")
	button:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
	button.Icon = button:CreateTexture(nil, "ARTWORK", nil, 5)
	button.Icon:SetSize(size / 2, size / 2)
	button.Icon:SetPoint("CENTER", -1, 0)
	-- An atlas this client does not have leaves the plain texture.
	if not button.Icon:SetAtlas(atlas) then
		button.Icon:SetTexture(texture)
	end
	button:SetScript("OnMouseDown", function(self)
		if self:IsEnabled() then
			self.Icon:SetPoint("CENTER", -2, -1)
		end
	end)
	button:SetScript("OnMouseUp", function(self)
		self.Icon:SetPoint("CENTER", -1, 0)
	end)
	button:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(tooltip, HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b)
		GameTooltip:Show()
	end)
	button:SetScript("OnLeave", GameTooltip_Hide)
	return button
end

local function OnEvent(_, event, ...)
	local state = ns.state

	if event == "LFG_LIST_ACTIVE_ENTRY_UPDATE" then
		UI.UpdateEye()
	end

	if event == "LFG_LIST_SEARCH_RESULTS_RECEIVED" then
		state.searching, state.searchFailed = false, false
		state.searchAnswered = true
	elseif event == "LFG_LIST_SEARCH_FAILED" then
		state.searching, state.searchFailed = false, true
	elseif event == "LFG_LIST_ACTIVE_ENTRY_UPDATE" and state.submitted then
		-- The answer to a listing we posted, changed or removed.
		state.submitted = false
		if C_LFGList.HasActiveEntryInfo() then
			-- Listed: show "your group", as retail does. The filter is set to what
			-- was listed, so Find Players searches for who else is after the same
			-- thing. That search cannot be sent from here: the game only allows
			-- one from a click, and this is the server's answer arriving.
			local createdNew = ...
			local entry = C_LFGList.GetActiveEntryInfo()
			state.categoryID = Model.GetActiveCategory() or state.categoryID
			state.filter = {}
			Model.SetMany(state.filter, entry.activityIDs, true)
			if not createdNew then
				-- For a brand new listing Blizzard's finder, still loaded behind
				-- ours, plays this sound itself.
				PlaySound(SOUNDKIT.PVP_ENTER_QUEUE)
			end
			UI.ShowPanel("requests")
		else
			PlaySound(SOUNDKIT.LFG_DENIED)
			state.questID = nil
			UI.ShowPanel("category")
		end
		return
	end

	local panel = UI.panels[UI.current]
	if panel and panel:IsVisible() and panel.OnEvent then
		panel:OnEvent(event, ...)
	end
end

---------------------------------------------------------------------------
-- Where the window sits
---------------------------------------------------------------------------
-- To begin with it is docked: the game places it like one of its own panels.
-- Dragging it by the title bar sets it free; it then stays where it was dropped,
-- between sessions too, until "/lfgmodern reset" docks it again.

local FRAME_NAME = "LFGModernFrame"
local PANEL_INFO = { area = "left", pushable = 7, whileDead = 1 }

local function SavedPosition()
	return type(LFGModernDB) == "table" and LFGModernDB.position or nil
end

function UI.IsFree()
	return SavedPosition() ~= nil
end

-- A docked panel closes on Escape by itself; a free one has to be on this list.
local function SetEscapeCloses(closes)
	for index = #UISpecialFrames, 1, -1 do
		if UISpecialFrames[index] == FRAME_NAME then
			table.remove(UISpecialFrames, index)
		end
	end
	if closes then
		table.insert(UISpecialFrames, FRAME_NAME)
	end
end

-- Puts the window where the saved setting says. Only while it is hidden, or
-- already free: the game must not be left managing a panel that has moved.
local function ApplyPlacement(frame)
	local position = SavedPosition()
	frame:ClearAllPoints()
	if position then
		UIPanelWindows[FRAME_NAME] = nil
		SetEscapeCloses(true)
		frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", position.x, position.y)
	else
		SetEscapeCloses(false)
		-- Registering here is what makes the game treat this like one of its own
		-- panels: it docks on the left, pushes other panels along, and closes on Escape.
		UIPanelWindows[FRAME_NAME] = PANEL_INFO
		frame:SetPoint("TOPLEFT", 16, -116)
	end
end

-- Switches between docked (position nil) and free, closing and reopening the
-- window around the change so the game's panel manager lets go of it cleanly.
local function ChangePlacement(frame, position)
	local wasShown = frame:IsShown()
	UI.quiet = true
	if wasShown then
		ns.Close()
	end
	if type(LFGModernDB) ~= "table" then
		LFGModernDB = {}
	end
	LFGModernDB.position = position
	ApplyPlacement(frame)
	if wasShown then
		ns.Open()
	end
	UI.quiet = false
end

local function StartMove(frame)
	-- Undocking closes a game panel, which addon code may not do in combat.
	if not UI.IsFree() and InCombatLockdown() then
		return
	end
	frame.isMoving = true
	frame:StartMoving()
end

local function StopMove(frame)
	if not frame.isMoving then
		return
	end
	frame.isMoving = false
	frame:StopMovingOrSizing()
	-- The position is kept in our own saved setting, not the game's layout cache.
	frame:SetUserPlaced(false)

	local position = { x = frame:GetLeft(), y = frame:GetTop() }
	if not position.x or not position.y then
		return
	end
	if UI.IsFree() then
		LFGModernDB.position = position
		ApplyPlacement(frame)
	else
		ChangePlacement(frame, position)
	end
end

-- Docks the window again. False when that has to wait until combat is over.
function UI.ResetPosition()
	if not UI.IsFree() then
		return true
	end
	if not UI.frame then
		LFGModernDB.position = nil
		return true
	end
	if InCombatLockdown() then
		return false
	end
	ChangePlacement(UI.frame, nil)
	return true
end

function UI.Build()
	if UI.frame then
		return
	end

	local frame = CreateFrame("Frame", "LFGModernFrame", UIParent, "PortraitFrameTemplate")
	UI.frame = frame
	frame:SetSize(UI.WIDTH, UI.HEIGHT)
	frame:SetToplevel(true)
	frame:EnableMouse(true)
	frame:Hide()

	frame:SetPortraitAtlasRaw("groupfinder-eye-frame")
	UI.eye = CreateEye(frame)
	frame.TitleContainer.TitleText:SetText(L("LFG_TITLE", "Looking For Group"))

	-- Docked like a game panel, or wherever it was last dragged to.
	ApplyPlacement(frame)
	frame:SetMovable(true)
	frame:SetClampedToScreen(true)
	-- Dragged by its title bar, like the game's own movable windows.
	frame.TitleContainer:EnableMouse(true)
	frame.TitleContainer:RegisterForDrag("LeftButton")
	frame.TitleContainer:SetScript("OnDragStart", function() StartMove(frame) end)
	frame.TitleContainer:SetScript("OnDragStop", function() StopMove(frame) end)

	UI.BuildCategory()
	UI.BuildSearch()
	UI.BuildCreate()
	UI.BuildRequests()
	UI.BuildWho()

	UI.tabs = {}
	for index, info in ipairs(TABS) do
		UI.tabs[index] = CreateTab(frame, info, UI.tabs[index - 1])
	end
	UI.UpdateTabs()

	-- UI.quiet: the window is being closed and reopened by us, not by the player.
	frame:SetScript("OnShow", function()
		if not UI.quiet then
			PlaySound(SOUNDKIT.IG_CHARACTER_INFO_OPEN)
		end
		-- With a listing up, the window's home is "your group", not the categories.
		if UI.current == "category" and C_LFGList.HasActiveEntryInfo() then
			UI.current = "requests"
		end
		UI.UpdateEye()
		UI.ShowPanel(UI.current)
	end)
	frame:SetScript("OnHide", function()
		-- Closed in the middle of a drag (Escape): drop it where it is.
		StopMove(frame)
		if not UI.quiet then
			PlaySound(SOUNDKIT.IG_CHARACTER_INFO_CLOSE)
		end
	end)

	frame:RegisterEvent("LFG_LIST_AVAILABILITY_UPDATE")
	frame:RegisterEvent("LFG_LIST_ACTIVE_ENTRY_UPDATE")
	frame:RegisterEvent("LFG_LIST_SEARCH_RESULTS_RECEIVED")
	frame:RegisterEvent("LFG_LIST_SEARCH_FAILED")
	frame:RegisterEvent("LFG_LIST_SEARCH_RESULT_UPDATED")
	frame:RegisterEvent("LFG_LIST_ROLE_UPDATE")
	frame:RegisterEvent("GROUP_ROSTER_UPDATE")
	frame:RegisterEvent("PARTY_LEADER_CHANGED")
	frame:RegisterEvent("PLAYER_ROLES_ASSIGNED")
	frame:RegisterEvent("WHO_LIST_UPDATE")
	frame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
	frame:SetScript("OnEvent", OnEvent)
end
