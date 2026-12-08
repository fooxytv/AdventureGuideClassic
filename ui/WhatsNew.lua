--[[
Copyright (C) 2023 FooxyTV (simon@fooxy.tv)
All rights reserved.

Programming by: FooxyTV
]]
select(2, ...).SetupGlobalFacade()

--[[
	The what's-new window: a carousel of headline features above a scrolling list
	of smaller changes, with a dropdown to read any earlier version's notes.

	Standalone rather than a UI component. It opens at login, and `UI.Init()` runs
	only from the first `/agc`, so nothing here may assume the journal exists. The
	frame is built the first time anything asks for it.

	The notes themselves are data/WhatsNew.lua; when to show them is
	WhatsNewService. This file only draws, and marks a version seen when the login
	trigger -- never a manual open -- has shown it.
]]
WhatsNewWindow = { }

local WINDOW_WIDTH, WINDOW_HEIGHT = 560, 620
local INSET_TOP, INSET_BOTTOM = 60, 36
local PAD = 16
-- The inset sits 4px in from each side of the window, as the journal's does.
local CONTENT_WIDTH = WINDOW_WIDTH - 8 - PAD * 2
-- Screenshots are authored at 512x256; shrink to the inset if it is narrower, keeping 2:1.
local IMAGE_WIDTH = math.min(512, CONTENT_WIDTH)
local IMAGE_HEIGHT = IMAGE_WIDTH / 2
local NAV_WIDTH = 100
local TITLE_HEIGHT = 20
-- A feature's text is held to this many lines so every page of a carousel is the same height.
local TEXT_LINES, TEXT_LINE_HEIGHT = 3, 15
-- Room for UIPanelScrollFrameTemplate's bar, which hangs off the frame's right edge.
local CHANGES_WIDTH = CONTENT_WIDTH - 24
local BULLET = "\226\128\162"
-- Long enough to land after the other login popups rather than under them.
local LOGIN_DELAY = 3

local frame
local current -- the entry on show
local featureIndex = 1
local changeRows = { }
local skinned = false

local function GetSkin()
	return UI and UI.GetComponent and UI.GetComponent("EllesmereUISkin")
end

local function SetTitle(entry)
	if frame.title then
		frame.title:SetText("What's new in " .. entry.version)
	end
end

--[[
	The carousel is one height for the whole entry, so paging never moves the
	changes list beneath it: room for a screenshot if any feature has one, a title
	row, and TEXT_LINES of text. An entry with no features has no carousel, and the
	changes start at the top of the inset.
]]
local function LayoutCarousel()
	local features = current.features
	frame.changesHeader:ClearAllPoints()
	if #features == 0 then
		frame.carousel:Hide()
		frame.changesHeader:SetPoint("TOPLEFT", frame.inset, "TOPLEFT", PAD, -PAD)
		return
	end
	local hasImage = false
	for _, feature in ipairs(features) do
		if feature.image then hasImage = true end
	end
	local height = PAD + TITLE_HEIGHT + 6 + TEXT_LINES * TEXT_LINE_HEIGHT
	if hasImage then height = height + IMAGE_HEIGHT + 10 end
	frame.carousel:SetHeight(height)
	frame.carousel:Show()
	frame.changesHeader:SetPoint("TOPLEFT", frame.carousel, "BOTTOMLEFT", PAD, -10)
end

local function RenderFeature()
	local features = current.features
	local count = #features
	if count == 0 then return end
	featureIndex = math.min(math.max(featureIndex, 1), count)
	local feature = features[featureIndex]

	--[[
		The image area collapses only when a feature has no `image`. `I` returns a
		path for any key, so a misspelt or unshipped screenshot is a blank 512x256
		area rather than a collapsed one -- see data/WhatsNew.lua.
	]]
	local titleY = -PAD
	if feature.image then
		frame.image:SetTexture(feature.image)
		frame.image:Show()
		titleY = -(PAD + IMAGE_HEIGHT + 10)
	else
		frame.image:Hide()
	end
	frame.featureTitle:ClearAllPoints()
	frame.featureTitle:SetPoint("TOPLEFT", frame.inset, "TOPLEFT", PAD, titleY)
	frame.featureTitle:SetText(feature.title or "")
	frame.featureText:SetText(feature.text or "")

	frame.nav:ClearAllPoints()
	frame.nav:SetPoint("TOPRIGHT", frame.inset, "TOPRIGHT", -PAD, titleY + 5)
	if count > 1 then
		frame.nav:Show()
		frame.counter:SetText(featureIndex .. "/" .. count)
		frame.prev:SetEnabled(featureIndex > 1)
		frame.next:SetEnabled(featureIndex < count)
	else
		frame.nav:Hide()
	end
end

local function GetChangeRow(index)
	local row = changeRows[index]
	if row then return row end
	local content = frame.changesContent
	row = { }
	row.bullet = content:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	row.bullet:SetText(BULLET)
	row.text = content:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	row.text:SetWidth(CHANGES_WIDTH - 14)
	row.text:SetJustifyH("LEFT")
	row.text:SetJustifyV("TOP")
	changeRows[index] = row
	return row
end

local function RenderChanges()
	local changes = current.changes
	local shown = #changes > 0
	frame.changesHeader:SetShown(shown)
	frame.changesScroll:SetShown(shown)
	local y = 0
	for i, change in ipairs(changes) do
		local row = GetChangeRow(i)
		row.bullet:ClearAllPoints()
		row.bullet:SetPoint("TOPLEFT", frame.changesContent, "TOPLEFT", 0, -y)
		row.text:ClearAllPoints()
		row.text:SetPoint("TOPLEFT", frame.changesContent, "TOPLEFT", 14, -y)
		row.text:SetText(change)
		row.bullet:Show()
		row.text:Show()
		-- The width is set explicitly, so the height is known as soon as the text is.
		y = y + (row.text:GetStringHeight() or 14) + 6
	end
	for i = #changes + 1, #changeRows do
		changeRows[i].bullet:Hide()
		changeRows[i].text:Hide()
	end
	frame.changesContent:SetHeight(math.max(y, 1))
	if frame.changesScroll.SetVerticalScroll then
		frame.changesScroll:SetVerticalScroll(0)
	end
end

local function Render(entry)
	current = entry
	featureIndex = 1
	SetTitle(entry)
	LayoutCarousel()
	RenderFeature()
	RenderChanges()
	UIDropDownMenu_SetText(frame.versions, entry.version)
end

local function Step(by)
	local wanted = math.min(math.max(featureIndex + by, 1), #current.features)
	if wanted == featureIndex then return end
	featureIndex = wanted
	PlaySound(SOUNDKIT.IG_ABILITY_PAGE_TURN)
	RenderFeature()
end

local function OnVersionSelected(self)
	CloseDropDownMenus()
	local entry = WhatsNewService.GetEntry(self.value)
	if entry then Render(entry) end
end

local function InitializeVersionDropdown()
	for _, entry in ipairs(WhatsNewService.GetEntries()) do
		local info = UIDropDownMenu_CreateInfo()
		info.text = entry.version
		info.value = entry.version
		info.func = OnVersionSelected
		info.checked = (current ~= nil and current.version == entry.version)
		UIDropDownMenu_AddButton(info)
	end
end

local function CreatePageButton(parent, direction)
	local button = CreateFrame("Button", nil, parent)
	button:SetSize(26, 26)
	local base = "Interface\\Buttons\\UI-SpellbookIcon-" .. direction .. "Page-"
	button:SetNormalTexture(base .. "Up")
	button:SetPushedTexture(base .. "Down")
	button:SetDisabledTexture(base .. "Disabled")
	return button
end

local function Build()
	local name = addonName .. "_WhatsNew"
	frame = CreateFrame("Frame", name, UIParent, "PortraitFrameTemplate")
	frame:SetSize(WINDOW_WIDTH, WINDOW_HEIGHT)
	frame:SetPoint("CENTER")
	frame:SetFrameStrata("DIALOG")
	frame:SetToplevel(true)
	frame:EnableMouse(true)
	frame:SetMovable(true)
	frame:SetClampedToScreen(true)
	-- Hidden before the sound scripts go on, or building it would play the close sound.
	frame:Hide()

	-- PortraitFrameTemplate's parts are named globals on some clients and keys on others.
	frame.title = _G[name .. "TitleText"] or frame.TitleText
		or (frame.TitleContainer and frame.TitleContainer.TitleText)
	frame.portrait = _G[name .. "Portrait"] or frame.portrait
		or (frame.PortraitContainer and frame.PortraitContainer.portrait)
	if frame.portrait then
		-- The addon's own icon, as the journal and the minimap button use.
		frame.portrait:SetTexture("Interface\\EncounterJournal\\UI-EJ-PortraitIcon")
		local mask = frame:CreateMaskTexture()
		mask:SetAllPoints(frame.portrait)
		mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
		frame.portrait:AddMaskTexture(mask)
	end
	frame.closeButton = frame.CloseButton or _G[name .. "CloseButton"]

	-- Dragged by the title bar only, so a drag meant for the changes list stays there.
	local titleBar = CreateFrame("Frame", nil, frame)
	titleBar:SetPoint("TOPLEFT", 60, 0)
	titleBar:SetPoint("TOPRIGHT", -28, 0)
	titleBar:SetHeight(24)
	titleBar:EnableMouse(true)
	titleBar:RegisterForDrag("LeftButton")
	titleBar:SetScript("OnDragStart", function() frame:StartMoving() end)
	titleBar:SetScript("OnDragStop", function() frame:StopMovingOrSizing() end)
	frame.titleBar = titleBar

	frame:SetScript("OnShow", function() PlaySound(SOUNDKIT.IG_CHARACTER_INFO_OPEN) end)
	frame:SetScript("OnHide", function() PlaySound(SOUNDKIT.IG_CHARACTER_INFO_CLOSE) end)

	local inset = CreateFrame("Frame", name .. "Inset", frame, "InsetFrameTemplate")
	inset:SetPoint("TOPLEFT", 4, -INSET_TOP)
	inset:SetPoint("BOTTOMRIGHT", -4, INSET_BOTTOM)
	frame.inset = inset

	-- Everything the carousel draws hangs off this, so hiding it hides the lot.
	-- Its height is set per entry in LayoutCarousel.
	local carousel = CreateFrame("Frame", nil, inset)
	carousel:SetPoint("TOPLEFT", inset, "TOPLEFT")
	carousel:SetPoint("TOPRIGHT", inset, "TOPRIGHT")
	frame.carousel = carousel

	frame.image = carousel:CreateTexture(nil, "ARTWORK")
	frame.image:SetSize(IMAGE_WIDTH, IMAGE_HEIGHT)
	frame.image:SetPoint("TOP", inset, "TOP", 0, -PAD)

	frame.featureTitle = carousel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	frame.featureTitle:SetWidth(CONTENT_WIDTH - NAV_WIDTH)
	frame.featureTitle:SetJustifyH("LEFT")

	frame.featureText = carousel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	frame.featureText:SetPoint("TOPLEFT", frame.featureTitle, "BOTTOMLEFT", 0, -6)
	frame.featureText:SetWidth(CONTENT_WIDTH)
	frame.featureText:SetJustifyH("LEFT")
	frame.featureText:SetJustifyV("TOP")
	-- Longer text is cut at TEXT_LINES with an ellipsis rather than pushing into the changes.
	frame.featureText:SetHeight(TEXT_LINES * TEXT_LINE_HEIGHT)
	if frame.featureText.SetWordWrap then frame.featureText:SetWordWrap(true) end
	if frame.featureText.SetMaxLines then frame.featureText:SetMaxLines(TEXT_LINES) end

	local nav = CreateFrame("Frame", nil, carousel)
	nav:SetSize(NAV_WIDTH, 26)
	frame.nav = nav
	frame.next = CreatePageButton(nav, "Next")
	frame.next:SetPoint("RIGHT")
	frame.next:SetScript("OnClick", function() Step(1) end)
	frame.counter = nav:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	frame.counter:SetPoint("RIGHT", frame.next, "LEFT", -4, 0)
	frame.prev = CreatePageButton(nav, "Prev")
	frame.prev:SetPoint("RIGHT", frame.counter, "LEFT", -4, 0)
	frame.prev:SetScript("OnClick", function() Step(-1) end)

	frame.changesHeader = inset:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	frame.changesHeader:SetText("Changes")

	local scroll = CreateFrame("ScrollFrame", name .. "Changes", inset, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", frame.changesHeader, "BOTTOMLEFT", 0, -6)
	-- 20 from the bottom so the scroll bar's down button stays inside the inset.
	scroll:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -(PAD + 22), 20)
	frame.changesContent = CreateFrame("Frame", nil, scroll)
	frame.changesContent:SetSize(CHANGES_WIDTH, 1)
	scroll:SetScrollChild(frame.changesContent)
	frame.changesScroll = scroll

	local versionsLabel = frame:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	versionsLabel:SetPoint("BOTTOMLEFT", 16, 13)
	versionsLabel:SetText("Older versions")
	-- Named, as the loot filters are, so the skin can reach it.
	frame.versions = CreateFrame("Frame", "AGCWhatsNewVersions", frame, "UIDropDownMenuTemplate")
	-- UIDropDownMenuTemplate carries ~16px of invisible padding either side.
	frame.versions:SetPoint("LEFT", versionsLabel, "RIGHT", -8, -2)
	UIDropDownMenu_SetWidth(frame.versions, 90)
	UIDropDownMenu_Initialize(frame.versions, InitializeVersionDropdown)

	table.insert(UISpecialFrames, name)
end

--[[
	Tried on every open until it takes, so an EllesmereUI skin that registers after
	the window was first built is still picked up. Apply is idempotent, and once
	applied this is one boolean test.
]]
local function ApplySkin()
	if skinned then return end
	local skin = GetSkin()
	if not (skin and skin.Apply and skin.IsSkinned and skin.IsSkinned()) then return end
	skin.Apply("Shell", frame)
	skin.Apply("Inset", frame.inset)
	skin.Apply("Font", frame.title)
	skin.Apply("CloseButton", frame.closeButton)
	skin.Apply("Dropdown", frame.versions)
	skinned = true
end

local function Open(entry)
	if not frame then Build() end
	ApplySkin()
	-- Shown first, so the change rows are measured on a frame that is on screen.
	frame:Show()
	Render(entry)
	if frame.Raise then frame:Raise() end
end

--[[
	Opens a version's notes, or the current version's, falling back to the newest
	there are. Leaves the seen version alone: only the login trigger records that.
	Returns whether anything opened.
]]
function WhatsNewWindow.Show(version)
	local entry
	if version then
		entry = WhatsNewService.GetEntry(version)
		if not entry then
			print("|cffff5555[AGC]|r No what's-new notes for " .. tostring(version) .. ".")
			return false
		end
	else
		entry = WhatsNewService.GetEntry(WhatsNewService.GetCurrentVersion())
			or WhatsNewService.GetEntries()[1]
		if not entry then
			print("|cffff5555[AGC]|r No what's-new notes to show.")
			return false
		end
	end
	Open(entry)
	return true
end

function WhatsNewWindow.Hide()
	if frame then frame:Hide() end
end

function WhatsNewWindow.IsShown()
	return frame ~= nil and frame:IsShown()
end

-- `/run AGC_WhatsNew("1.10.0")`, or no argument for the current version.
_G.AGC_WhatsNew = function(version)
	return WhatsNewWindow.Show(version)
end

--[[
	The login trigger. Asks once, a few seconds after PLAYER_LOGIN; in combat (a
	reload mid-fight) it waits for PLAYER_REGEN_ENABLED and asks again then.
	WhatsNewService decides; marking the version seen is what stops it asking on
	the next login or reload.
]]
local loginFrame = CreateFrame("Frame")

local function ShowOnLogin()
	if InCombatLockdown() then
		loginFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
		return
	end
	local entry = WhatsNewService.ShouldShowOnLogin()
	if not entry then return end
	Open(entry)
	WhatsNewService.MarkSeen(entry.version)
end

loginFrame:RegisterEvent("PLAYER_LOGIN")
loginFrame:SetScript("OnEvent", function(self, event)
	self:UnregisterEvent(event)
	if event == "PLAYER_LOGIN" then
		C_Timer.After(LOGIN_DELAY, ShowOnLogin)
	else
		ShowOnLogin()
	end
end)
