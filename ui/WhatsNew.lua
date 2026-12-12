--[[
Copyright (C) 2023 FooxyTV (simon@fooxy.tv)
All rights reserved.

Programming by: FooxyTV
]]
select(2, ...).SetupGlobalFacade()

--[[
	The what's-new window, built as a copy of retail's What's New splash
	(SplashFrame.xml): a parchment frame with a big round picture on the right and
	two smaller ones on the left, each with its title and text over the bottom of
	the picture. "See all changes" swaps the pictures for a scrolling list of the
	version's changes, with a dropdown to read any earlier version's notes.

	Standalone rather than a UI component. It opens at login, and `UI.Init()` runs
	only from the first `/agc`, so nothing here may assume the journal exists. The
	frame is built the first time anything asks for it.

	The notes themselves are data/WhatsNew.lua; when to show them is
	WhatsNewService. This file only draws, and marks a version seen when the login
	trigger -- never a manual open -- has shown it.

	Not skinned by EllesmereUI: the splash is painted art, not a panel, and a flat
	skin over it would leave nothing of it.
]]
WhatsNewWindow = { }

--[[
	The frame art is retail's splash sheet for 11.1.7 (Interface/Splash/Splash1117,
	shipped as images/WhatsNewSplash.png, 512x1024) with its three painted
	pictures taken out: the insets and the ring's opening are plain dark, and the
	art that spilled over the parchment and the ring (the candle and books above
	the top-left inset, the lightning and the chest lid) is replaced with bare
	parchment and ring from the other splash sheets. Without that the old pictures
	showed around ours. The bottom edge line is from
	the generic sheet (Interface/Splash/Splash, images/WhatsNewSplashEdge.png,
	512x128). SetAtlas cannot be used: the atlas names are retail-only. Cuts are in
	pixels, { left, right, top, bottom }, as Blizzard's atlas table records them.
]]
local SHEET, SHEET_W, SHEET_H = I.WhatsNewSplash, 512, 1024
local EDGE, EDGE_W, EDGE_H = I.WhatsNewSplashEdge, 512, 128
-- splash-1117-topleft: the left parchment with the two small painted insets.
local CUT_TOPLEFT = { 1, 372, 587, 1021, width = 371, height = 434 }
-- splash-1117-right: the right parchment, the ringed circle and the red banner.
local CUT_RIGHT = { 1, 511, 1, 585, width = 510, height = 584 }
-- splash-1117-botleft: stored on its side, 137x371; drawn turned to 371x137.
local CUT_BOTLEFT = { 374, 511, 587, 958, width = 371, height = 137 }
-- splash-botleft: the dark edge under the bottom-left piece.
local CUT_EDGE = { 1, 369, 1, 16, width = 368, height = 15 }

-- Retail's numbers, from SplashFrame.xml.
local FRAME_WIDTH, FRAME_HEIGHT = 882, 584
local SMALL_WIDTH, SMALL_HEIGHT = 286, 177
local BIG_SIZE = 410
local TOPLEFT_X, TOPLEFT_Y = 67, -122
local SMALL_GAP = 27
--[[
	Not retail's 45, -90: that put the circle 2px left of and 6px below the
	ring's opening, so the painted picture showed in a crescent along the top and
	the circle ran over the gold at the bottom. The opening, measured where the
	gold starts, is a 205.5 radius circle centred on (605.4, 294.1) from the
	frame's top left; these put the 410 circle's centre on (605, 294.5).
]]
local BIG_X, BIG_Y = 47, -84
local BIG_TEXT_WIDTH = 260
--[[
	The shade behind each slot's text: images/WhatsNewTextShade.png, 8x64, black
	from alpha 0 at the top to 0.85 at the bottom, stretched over the bottom of
	the slot. A PNG rather than a gradient call, because SetGradientAlpha is gone
	on newer clients and SetGradient's arguments changed with it.
]]
local SHADE = I.WhatsNewTextShade
local SMALL_SHADE, BIG_SHADE = 90, 260
local TEXT_COLOR = { 0.13, 0.07, 0 } -- retail's Label: dark brown on parchment
local FONT = "Fonts\\FRIZQT__.TTF"

--[[
	The filler for an empty slot: the Hall of Thanes lore art, which ships in
	images/ and has a centred subject. It is a 512x512 sheet whose picture sits in
	about 28..362 x 40..297, so each slot shape takes a cut from inside that.
]]
local FILLER = I.UIEJLoreBGTheHallOfThanes
local FILLER_SMALL = { 40 / 512, 350 / 512, 72 / 512, 264 / 512 } -- 310x192, the 286x177 shape
local FILLER_BIG = { 75 / 512, 315 / 512, 48 / 512, 288 / 512 } -- 240x240, square

-- The changes page: a parchment sheet laid over the three pictures.
-- Interface/EncounterJournal/AdventureGuide's large pane, as ui/Suggest.lua uses,
-- turned upside down (top and bottom swapped) so the small seal in its top-left
-- corner ends up in the bottom-left, below the list, instead of under the title.
local PAGE = I.AdventureGuide
local PAGE_COORDS = { 0, 0.654297, 0.980469, 0.322266 }
local PAGE_LEFT, PAGE_TOP, PAGE_WIDTH, PAGE_HEIGHT = 40, -58, 806, 464
local PAGE_PAD = 44
local LIST_WIDTH = PAGE_WIDTH - PAGE_PAD * 2 - 24 -- room for the scroll bar
local BULLET = "\226\128\162"
-- Long enough to land after the other login popups rather than under them.
local LOGIN_DELAY = 3

local frame
local current -- the entry on show
local changeRows = { }

local function SetCut(texture, cut, width, height)
	texture:SetTexCoord(cut[1] / width, cut[2] / width, cut[3] / height, cut[4] / height)
	texture:SetSize(cut.width, cut.height)
end

--[[
	The bottom-left piece is stored turned on its side. Retail draws it with
	UL=(1,0) LL=(0,0) UR=(1,1) LR=(0,1) in the piece's own coordinates: across the
	screen runs down the piece, and down the screen runs from its right edge to its
	left. The same corners, in the sheet's coordinates:
]]
local function SetTurnedCut(texture, cut)
	local l, r = cut[1] / SHEET_W, cut[2] / SHEET_W
	local t, b = cut[3] / SHEET_H, cut[4] / SHEET_H
	texture:SetTexCoord(r, t, l, t, r, b, l, b)
	texture:SetSize(cut.width, cut.height)
end

local function SetDarkText(fontString)
	fontString:SetTextColor(TEXT_COLOR[1], TEXT_COLOR[2], TEXT_COLOR[3])
	fontString:SetShadowColor(0, 0, 0, 0)
end

--[[
	Holds a string to `lines` lines, so long text is cut with an ellipsis rather
	than growing up the picture from its BOTTOM anchor. SetMaxLines is guarded; a
	client without it gets a fixed height, which clips instead.
]]
local function CapLines(fontString, lines, lineHeight)
	if fontString.SetWordWrap then fontString:SetWordWrap(true) end
	if fontString.SetMaxLines then
		fontString:SetMaxLines(lines)
	else
		fontString:SetHeight(lines * lineHeight)
		fontString:SetJustifyV("BOTTOM")
	end
end

--[[
	One picture slot: the image, a dark shade up from its bottom edge, and the
	title and text over the shade. Retail relies on its art being dark there; ours
	(the filler especially) is not, so the shade keeps white text readable.
]]
local function CreateSlot(width, height, big)
	local slot = CreateFrame("Frame", nil, frame)
	slot:SetSize(width, height)
	slot.image = slot:CreateTexture(nil, "ARTWORK")
	slot.image:SetAllPoints(slot)
	slot.big = big

	-- Clear at the top to black at the bottom, the slot's full width.
	slot.shade = slot:CreateTexture(nil, "ARTWORK", nil, 1)
	slot.shade:SetTexture(SHADE)
	slot.shade:SetPoint("BOTTOMLEFT")
	slot.shade:SetPoint("BOTTOMRIGHT")
	slot.shade:SetHeight(big and BIG_SHADE or SMALL_SHADE)

	slot.text = slot:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	slot.title = slot:CreateFontString(nil, "OVERLAY", big and "GameFontNormal" or "GameFontNormalLarge")
	if big then
		-- Retail uses Game72Font and SystemFont_Shadow_Med2, both retail-only.
		slot.text:SetFont(FONT, 14, "")
		-- Narrower than retail's 300, so the bottom line stays inside the circle.
		slot.text:SetWidth(BIG_TEXT_WIDTH)
		slot.text:SetPoint("BOTTOM", 0, 40)
		CapLines(slot.text, 3, 16)
		slot.title:SetFont(FONT, 30, "")
		slot.title:SetShadowOffset(1, -1)
		slot.title:SetShadowColor(0, 0, 0, 1)
		slot.title:SetWidth(BIG_TEXT_WIDTH)
		slot.title:SetPoint("BOTTOM", slot.text, "TOP", 0, 10)
		CapLines(slot.title, 2, 32)
	else
		slot.text:SetWidth(250)
		slot.text:SetPoint("BOTTOM", 0, 20)
		CapLines(slot.text, 2, 14)
		slot.title:SetWidth(250)
		slot.title:SetPoint("BOTTOM", slot.text, "TOP", 0, 6)
		CapLines(slot.title, 1, 18)
	end
	slot.text:SetSpacing(2)
	slot.text:SetJustifyH("CENTER")
	slot.title:SetJustifyH("CENTER")

	--[[
		The big picture is cut to a circle to fill the painted ring, and its shade
		with it. Masks exist on every client this addon supports (ui/Map.lua masks
		with the same file), but guard anyway: without one the picture is drawn
		square, which the ring's parchment hides only in part.
	]]
	if big and slot.CreateMaskTexture and slot.image.AddMaskTexture then
		local mask = slot:CreateMaskTexture()
		mask:SetAllPoints(slot.image)
		mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
		slot.image:AddMaskTexture(mask)
		slot.shade:AddMaskTexture(mask)
		slot.mask = mask
	end
	return slot
end

-- Fills a slot from a feature, or with the filler and no text when there is none.
local function FillSlot(slot, feature)
	local coords
	if feature and feature.image then
		slot.image:SetTexture(feature.image)
		coords = feature.texCoords
	else
		slot.image:SetTexture(FILLER)
		coords = slot.big and FILLER_BIG or FILLER_SMALL
	end
	if coords then
		slot.image:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
	else
		slot.image:SetTexCoord(0, 1, 0, 1)
	end
	slot.title:SetText(feature and feature.title or "")
	slot.text:SetText(feature and feature.text or "")
end

local function GetChangeRow(index)
	local row = changeRows[index]
	if row then return row end
	local content = frame.changesContent
	row = { }
	row.bullet = content:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	row.bullet:SetText(BULLET)
	SetDarkText(row.bullet)
	row.text = content:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	row.text:SetWidth(LIST_WIDTH - 14)
	row.text:SetJustifyH("LEFT")
	row.text:SetJustifyV("TOP")
	SetDarkText(row.text)
	changeRows[index] = row
	return row
end

local function RenderChanges()
	local changes = current.changes
	frame.changesTitle:SetText("Changes in " .. current.version)
	frame.noChanges:SetShown(#changes == 0)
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
		y = y + (row.text:GetStringHeight() or 14) + 8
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

-- Shows the pictures, or the changes page laid over them.
local function ShowPage(changes)
	frame.onChanges = changes
	for _, slot in ipairs(frame.slots) do
		slot:SetShown(not changes)
	end
	frame.label:SetShown(not changes)
	frame.changesPage:SetShown(changes)
	frame.backButton:SetShown(changes)
	frame.changesButton:SetShown(not changes)
end

local function Render(entry)
	current = entry
	frame.label:SetText("Adventure Guide " .. entry.version)
	for i, slot in ipairs(frame.slots) do
		FillSlot(slot, entry.features[i])
	end
	RenderChanges()
	UIDropDownMenu_SetText(frame.versions, entry.version)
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

local function CreateArt()
	local left = frame:CreateTexture(nil, "BACKGROUND")
	left:SetTexture(SHEET)
	SetCut(left, CUT_TOPLEFT, SHEET_W, SHEET_H)
	left:SetPoint("TOPLEFT")

	local right = frame:CreateTexture(nil, "BACKGROUND")
	right:SetTexture(SHEET)
	SetCut(right, CUT_RIGHT, SHEET_W, SHEET_H)
	right:SetPoint("TOPLEFT", left, "TOPRIGHT", 0, -1)

	local bottom = frame:CreateTexture(nil, "BACKGROUND")
	bottom:SetTexture(SHEET)
	SetTurnedCut(bottom, CUT_BOTLEFT)
	bottom:SetPoint("TOPLEFT", left, "BOTTOMLEFT")

	local edge = frame:CreateTexture(nil, "BACKGROUND")
	edge:SetTexture(EDGE)
	SetCut(edge, CUT_EDGE, EDGE_W, EDGE_H)
	edge:SetPoint("TOPLEFT", bottom, "BOTTOMLEFT", 3, 0)

	frame.art = { left = left, right = right, bottom = bottom, edge = edge }
end

local function CreateChangesPage(name)
	local page = CreateFrame("Frame", nil, frame)
	page:SetPoint("TOPLEFT", PAGE_LEFT, PAGE_TOP)
	page:SetSize(PAGE_WIDTH, PAGE_HEIGHT)
	frame.changesPage = page

	local bg = page:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints(page)
	bg:SetTexture(PAGE)
	bg:SetTexCoord(PAGE_COORDS[1], PAGE_COORDS[2], PAGE_COORDS[3], PAGE_COORDS[4])

	frame.changesTitle = page:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	frame.changesTitle:SetPoint("TOPLEFT", PAGE_PAD, -36)
	SetDarkText(frame.changesTitle)

	-- Named, as the loot filters are.
	frame.versions = CreateFrame("Frame", "AGCWhatsNewVersions", page, "UIDropDownMenuTemplate")
	-- UIDropDownMenuTemplate carries ~16px of invisible padding either side.
	frame.versions:SetPoint("TOPRIGHT", page, "TOPRIGHT", -(PAGE_PAD - 16), -28)
	UIDropDownMenu_SetWidth(frame.versions, 90)
	UIDropDownMenu_Initialize(frame.versions, InitializeVersionDropdown)
	local versionsLabel = page:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	versionsLabel:SetPoint("RIGHT", frame.versions, "LEFT", 10, 2)
	versionsLabel:SetText("Older versions")
	SetDarkText(versionsLabel)

	local scroll = CreateFrame("ScrollFrame", name .. "Changes", page, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", page, "TOPLEFT", PAGE_PAD, -72)
	-- The bar hangs off the right edge, so leave it room inside the sheet.
	scroll:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -(PAGE_PAD + 24), 60)
	frame.changesContent = CreateFrame("Frame", nil, scroll)
	frame.changesContent:SetSize(LIST_WIDTH, 1)
	scroll:SetScrollChild(frame.changesContent)
	frame.changesScroll = scroll

	frame.noChanges = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	frame.noChanges:SetPoint("TOPLEFT", scroll, "TOPLEFT")
	frame.noChanges:SetText("No changes listed for this version.")
	SetDarkText(frame.noChanges)

	-- Rows laid out while the page was hidden were measured off screen; measure
	-- them again now that it is shown.
	page:SetScript("OnShow", function()
		if current then RenderChanges() end
	end)
end

local function Build()
	local name = addonName .. "_WhatsNew"
	frame = CreateFrame("Frame", name, UIParent)
	frame:SetSize(FRAME_WIDTH, FRAME_HEIGHT)
	frame:SetPoint("CENTER", 0, 60)
	frame:SetFrameStrata("DIALOG")
	frame:SetToplevel(true)
	frame:EnableMouse(true)
	frame:SetMovable(true)
	frame:SetClampedToScreen(true)
	-- Hidden before the sound scripts go on, or building it would play the close sound.
	frame:Hide()

	CreateArt()

	-- On the red banner. Retail's SplashHeaderFont is retail-only.
	frame.header = frame:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	frame.header:SetFont(FONT, 22, "")
	frame.header:SetPoint("TOP", -9, -16)
	frame.header:SetText("What's New")

	-- Retail's Label line, on the parchment between the banner and the pictures.
	frame.label = frame:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	frame.label:SetFont(FONT, 16, "")
	frame.label:SetSize(400, 45)
	frame.label:SetJustifyH("LEFT")
	frame.label:SetJustifyV("MIDDLE")
	frame.label:SetPoint("LEFT", 61, 211)
	SetDarkText(frame.label)

	-- features[1] is the big round one, then top left, then bottom left.
	local topLeft = CreateSlot(SMALL_WIDTH, SMALL_HEIGHT, false)
	topLeft:SetPoint("TOPLEFT", TOPLEFT_X, TOPLEFT_Y)
	local bottomLeft = CreateSlot(SMALL_WIDTH, SMALL_HEIGHT, false)
	bottomLeft:SetPoint("TOP", topLeft, "BOTTOM", 0, -SMALL_GAP)
	local big = CreateSlot(BIG_SIZE, BIG_SIZE, true)
	big:SetPoint("LEFT", topLeft, "RIGHT", BIG_X, BIG_Y)
	frame.slots = { big, topLeft, bottomLeft }

	CreateChangesPage(name)

	-- Dragged by the banner only, so a drag meant for the changes list stays there.
	local banner = CreateFrame("Frame", nil, frame)
	banner:SetPoint("TOP", -9, -4)
	banner:SetSize(300, 44)
	banner:EnableMouse(true)
	banner:RegisterForDrag("LeftButton")
	banner:SetScript("OnDragStart", function() frame:StartMoving() end)
	banner:SetScript("OnDragStop", function() frame:StopMovingOrSizing() end)
	frame.banner = banner

	frame.closeButton = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
	frame.closeButton:SetPoint("TOPRIGHT", -14, -10)
	frame.closeButton:SetScript("OnClick", function() frame:Hide() end)

	frame.bottomCloseButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	frame.bottomCloseButton:SetSize(132, 22)
	frame.bottomCloseButton:SetPoint("BOTTOM", 0, 34)
	frame.bottomCloseButton:SetText("Close")
	frame.bottomCloseButton:SetScript("OnClick", function() frame:Hide() end)

	-- "See all changes" and "Back" share the place left of Close.
	frame.changesButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	frame.changesButton:SetSize(132, 22)
	frame.changesButton:SetPoint("RIGHT", frame.bottomCloseButton, "LEFT", -6, 0)
	frame.changesButton:SetText("See all changes")
	frame.changesButton:SetScript("OnClick", function()
		PlaySound(SOUNDKIT.IG_ABILITY_PAGE_TURN)
		ShowPage(true)
	end)

	frame.backButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	frame.backButton:SetSize(132, 22)
	frame.backButton:SetPoint("RIGHT", frame.bottomCloseButton, "LEFT", -6, 0)
	frame.backButton:SetText("Back")
	frame.backButton:SetScript("OnClick", function()
		PlaySound(SOUNDKIT.IG_ABILITY_PAGE_TURN)
		ShowPage(false)
	end)

	frame:SetScript("OnShow", function() PlaySound(SOUNDKIT.IG_CHARACTER_INFO_OPEN) end)
	frame:SetScript("OnHide", function() PlaySound(SOUNDKIT.IG_CHARACTER_INFO_CLOSE) end)

	table.insert(UISpecialFrames, name)
end

--[[
	Opens on the pictures, unless the entry has none to show -- an entry that is
	only a list of changes opens on that list.
]]
local function Open(entry)
	if not frame then Build() end
	-- Shown first, so the change rows are measured on a frame that is on screen.
	frame:Show()
	Render(entry)
	ShowPage(#entry.features == 0)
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

-- `/run AGC_WhatsNewReset()`: forget the seen version, so the next login or
-- /reload opens the current notes as a fresh install would.
_G.AGC_WhatsNewReset = function()
	WhatsNewService.ResetSeen()
	print("|cff00ff00[AGC]|r What's new will open at the next login or /reload.")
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
