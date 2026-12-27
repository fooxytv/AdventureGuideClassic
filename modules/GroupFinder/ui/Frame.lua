local _, ns = ...

local UI = {}
ns.UI = UI

local L = ns.L
local Model = ns.Model

UI.WIDTH = 440
UI.HEIGHT = 500
UI.panels = {}
UI.current = "category"

local TABS = {
	{
		key = "groups",
		icon = "Interface\\ICONS\\INV_Helmet_08",
		tooltip = { "LFGLIST_NAME", "Premade Groups" },
	},
	{
		key = "who",
		icon = "Interface\\ICONS\\INV_OwlDragonMount",
		tooltip = { "WHO_LIST", "Who List" },
	},
}
local SEARCH_TIMEOUT = 5
local EYE_NATIVE_SIZE = 45
local EYE_STILL_SIZE = 50
local FRAME_NAME = "LFGModernFrame"
local PANEL_INFO = { area = "left", pushable = 7, whileDead = 1 }

function UI.NewPanel(name)
	local panel = CreateFrame("Frame", nil, UI.frame)
	panel:SetAllPoints()
	panel:Hide()
	UI.panels[name] = panel
	return panel
end

function UI.ShowPanel(name)
	UI.current = name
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
	local tab = CreateFrame("Frame", nil, frame, "LargeSideTabButtonTemplate")
	tab.key = info.key
	tab.tooltipText = L(info.tooltip[1], info.tooltip[2])
	tab.Icon:SetTexture(info.icon)
	tab.Icon:SetTexCoord(0.03125, 0.96875, 0.03125, 0.96875)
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
		if self.OnMouseUp then
			self:OnMouseUp(button, upInside)
		end
		if button == "LeftButton" and upInside then
			UI.SetTab(self.key)
		end
	end)
	return tab
end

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
		GameTooltip:SetText(
			tooltip,
			HIGHLIGHT_FONT_COLOR.r,
			HIGHLIGHT_FONT_COLOR.g,
			HIGHLIGHT_FONT_COLOR.b
		)
		GameTooltip:Show()
	end)
	button:SetScript("OnLeave", GameTooltip_Hide)
	return button
end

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
			GameTooltip:SetText(
				self.reason,
				RED_FONT_COLOR.r,
				RED_FONT_COLOR.g,
				RED_FONT_COLOR.b,
				1,
				true
			)
			GameTooltip:Show()
		end
	end)
	button:HookScript("OnLeave", GameTooltip_Hide)
end

function UI.CategoryName(categoryID)
	local info = categoryID and C_LFGList.GetLfgCategoryInfo(categoryID)
	return info and info.name or ""
end

function UI.StartSearch()
	local state = ns.state
	if Model.Search(state.categoryID, state.filter) then
		UI.ExpectResults()
	end
end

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

-- The eye's animations, as the game's own eye has them: the sheets, their
-- grids and timings are those of its EyeTemplate. The addon plays them itself
-- so the eye does not depend on which template a client happens to have.
local EYE_ANIMS = {
	searching = { atlas = "groupfinder-eye-flipbook-searching", rows = 8, columns = 11, frames = 80, duration = 2, loop = true },
	hover = { atlas = "groupfinder-eye-flipbook-mouseover", rows = 1, columns = 12, frames = 12, duration = 0.4 },
	pokeStart = { atlas = "groupfinder-eye-flipbook-poke-initial", rows = 6, columns = 11, frames = 66, duration = 1.5 },
	pokeLoop = { atlas = "groupfinder-eye-flipbook-poke-loop", rows = 6, columns = 11, frames = 62, duration = 1.5, loop = true },
	pokeEnd = { atlas = "groupfinder-eye-flipbook-poke-end", rows = 4, columns = 11, frames = 38, duration = 1.2 },
}
local EYE_POKES = { pokeStart = true, pokeLoop = true, pokeEnd = true }

-- Being clicked annoys it. Each click adds to its anger, which drains away
-- in about a second: two quick clicks set it off, and it stays annoyed while
-- the clicking goes on.
local EYE_ANGER_PER_CLICK = 30
local EYE_ANGER_PER_SECOND = 60
local EYE_ANGER_STARTS = 60
local EYE_ANGER_ENDS = 75
local EYE_ANGER_MOST = 90

local function CreateEyePart(eye, info)
	local part = CreateFrame("Frame", nil, eye)
	part:SetAllPoints(eye)
	part:Hide()
	part.Texture = part:CreateTexture(nil, "ARTWORK")
	part.Texture:SetAtlas(info.atlas)
	part.Texture:SetSize(44, 44)
	part.Texture:SetPoint("CENTER")
	part.Anim = part:CreateAnimationGroup()
	part.Anim:SetLooping(info.loop and "REPEAT" or "NONE")
	part.Anim:SetToFinalAlpha(true)
	local flip = part.Anim:CreateAnimation("FlipBook")
	flip:SetTarget(part.Texture)
	flip:SetDuration(info.duration)
	flip:SetOrder(1)
	flip:SetFlipBookRows(info.rows)
	flip:SetFlipBookColumns(info.columns)
	flip:SetFlipBookFrames(info.frames)
	flip:SetFlipBookFrameWidth(0)
	flip:SetFlipBookFrameHeight(0)
	return part
end

local function PlayEye(eye, name)
	if eye.anim == name then
		return
	end
	local was = eye.anim and eye.parts[eye.anim]
	if was then
		was.Anim:Stop()
		was:Hide()
	end
	eye.anim = name
	local part = name and eye.parts[name]
	if part then
		part:Show()
		part.Anim:Play()
	end
end

-- What the eye does when nothing has annoyed it.
local function RestingEye(eye)
	return eye.hovered and "hover" or (C_LFGList.HasActiveEntryInfo() and "searching") or nil
end

local function UpdateEyeMood(eye, elapsed)
	local anim = eye.anim
	local finished = anim and not eye.parts[anim].Anim:IsPlaying()
	if anim == "pokeStart" and finished then
		PlayEye(eye, eye.anger >= EYE_ANGER_ENDS and "pokeLoop" or "pokeEnd")
	elseif anim == "pokeLoop" and eye.anger < EYE_ANGER_ENDS then
		PlayEye(eye, "pokeEnd")
	elseif anim == "pokeEnd" and finished then
		eye.anim = nil
		eye.parts.pokeEnd:Hide()
		UI.UpdateEye()
	elseif (anim == "hover" or anim == "searching") and eye.anger >= EYE_ANGER_STARTS then
		PlayEye(eye, "pokeStart")
	end
	eye.anger = math.max(eye.anger - EYE_ANGER_PER_SECOND * (elapsed or 0), 0)
end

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
	-- The frame that hears the mouse sits above the eye's own parts. Below
	-- them it never hears it where one of those parts takes the mouse.
	if eye.Hover then
		if strata then
			eye.Hover:SetFrameStrata(strata)
		end
		eye.Hover:SetFrameLevel(level + 1)
	end
end

local function CreateEye(frame)
	local container = frame.PortraitContainer or frame
	local eye = CreateFrame("Frame", nil, container)
	eye:SetSize(EYE_NATIVE_SIZE, EYE_NATIVE_SIZE)
	eye.anger = 0
	eye.parts = {}
	for name, info in pairs(EYE_ANIMS) do
		eye.parts[name] = CreateEyePart(eye, info)
	end
	eye:SetScript("OnUpdate", UpdateEyeMood)
	-- The stock window draws the still eye at 50 and plays the animation on
	-- it at its own 44. Here the still eye fills the portrait, and the
	-- animation is scaled by the same amount so the two line up. Stretching
	-- the animation to the portrait's full width, as this once did, made it
	-- bigger than the eye beneath it and visibly soft. The portrait itself is
	-- a black disc behind them, so nothing shows through around the art.
	local portrait = container.portrait
	local width = portrait and portrait:GetWidth() or 0
	if type(width) ~= "number" or width < 20 then
		width = 62
	end
	if portrait then
		portrait:SetColorTexture(0, 0, 0, 1)
	end
	eye.Still = container:CreateTexture(nil, "OVERLAY", nil, 7)
	eye.Still:SetAtlas("groupfinder-eye-frame")
	eye.Still:SetSize(width, width)
	eye.Still:SetPoint("CENTER", portrait or container, "CENTER", 0, 0)
	eye:SetScale(width / EYE_STILL_SIZE)
	eye:SetPoint("CENTER", portrait or container, "CENTER", 0, 0)
	eye:Hide()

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
	eye.Hover:SetScript("OnMouseUp", function(_, button)
		if button == "LeftButton" and eye.anim then
			eye.anger = math.min(eye.anger + EYE_ANGER_PER_CLICK, EYE_ANGER_MOST)
		end
	end)
	return eye
end

function UI.UpdateEye()
	local eye = UI.eye
	if not eye then
		return
	end
	RaiseEye(eye)
	-- Annoyed, it finishes that first: UpdateEyeMood comes back here after.
	if EYE_POKES[eye.anim] then
		return
	end
	local mode = RestingEye(eye)
	eye:SetShown(mode ~= nil)
	PlayEye(eye, mode)
end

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
		GameTooltip:SetText(
			tooltip,
			HIGHLIGHT_FONT_COLOR.r,
			HIGHLIGHT_FONT_COLOR.g,
			HIGHLIGHT_FONT_COLOR.b
		)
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
		state.submitted = false
		if C_LFGList.HasActiveEntryInfo() then
			local createdNew = ...
			local entry = C_LFGList.GetActiveEntryInfo()
			state.categoryID = Model.GetActiveCategory() or state.categoryID
			state.filter = {}
			Model.SetMany(state.filter, entry.activityIDs, true)
			if not createdNew then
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

local function SavedPosition()
	return type(LFGModernDB) == "table" and LFGModernDB.position or nil
end

function UI.IsFree()
	return SavedPosition() ~= nil
end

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

local function ApplyPlacement(frame)
	local position = SavedPosition()
	frame:ClearAllPoints()
	if position then
		UIPanelWindows[FRAME_NAME] = nil
		SetEscapeCloses(true)
		frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", position.x, position.y)
	else
		SetEscapeCloses(false)
		UIPanelWindows[FRAME_NAME] = PANEL_INFO
		frame:SetPoint("TOPLEFT", 16, -116)
	end
end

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

	UI.eye = CreateEye(frame)
	frame.TitleContainer.TitleText:SetText(L("LFG_TITLE", "Looking For Group"))

	ApplyPlacement(frame)
	frame:SetMovable(true)
	frame:SetClampedToScreen(true)
	frame.TitleContainer:EnableMouse(true)
	frame.TitleContainer:RegisterForDrag("LeftButton")
	frame.TitleContainer:SetScript("OnDragStart", function()
		StartMove(frame)
	end)
	frame.TitleContainer:SetScript("OnDragStop", function()
		StopMove(frame)
	end)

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

	frame:SetScript("OnShow", function()
		if not UI.quiet then
			PlaySound(SOUNDKIT.IG_CHARACTER_INFO_OPEN)
		end
		if UI.current == "category" and C_LFGList.HasActiveEntryInfo() then
			UI.current = "requests"
		end
		UI.UpdateEye()
		UI.ShowPanel(UI.current)
	end)
	frame:SetScript("OnHide", function()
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
